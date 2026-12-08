import 'dart:typed_data';

import '../core/logger.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/scpi_parser.dart';
import '../waveform/scope_acquisition_session.dart';
import '../waveform/waveform_models.dart' show AcquisitionException;
import 'digital_models.dart';

/// Error raised when the digital (MSO) subsystem answers, but a transfer fails.
class DigitalAcquisitionException extends AcquisitionException {
  const DigitalAcquisitionException(super.command, super.reason);
}

/// Error raised when the instrument does not expose the digital subsystem.
class DigitalUnsupportedException extends DigitalAcquisitionException {
  const DigitalUnsupportedException([String reason = 'DI:SW? did not answer'])
    : super('DI:SW?', reason);
}

/// Signals that the user cancelled a running digital acquisition.
///
/// The acquisition session has restored the transfer setup and the trigger
/// mode before this exception reaches the caller.
class DigitalAcquisitionCancelled implements Exception {
  const DigitalAcquisitionCancelled();

  @override
  String toString() => 'Digital acquisition cancelled';
}

/// Performs digital-channel acquisitions and controls on a Siglent SDS scope.
class DigitalAcquisition {
  DigitalAcquisition(this.ipAddress);

  final String ipAddress;

  /// Reads the digital mode, channel visibility and thresholds without
  /// touching the trigger or transfer setup.
  Future<DigitalRawData> readState(Vxi11Instrument instr) async {
    final bool digitalEnabled = await _readDigitalSwitch(instr);
    final low = await _readThreshold(instr, 'L8');
    final high = await _readThreshold(instr, 'H8');
    final sampleRate = await _queryOptionalValue(instr, 'DI:SARA?') ?? 0.0;
    return DigitalRawData(
      digitalEnabled: digitalEnabled,
      traceEnabled: List<bool>.filled(16, false),
      lowThreshold: low,
      highThreshold: high,
      timebase: 0.0,
      trdl: 0.0,
      sampleRate: sampleRate,
      recordPoints: 0,
      sparsing: 1,
      packedChannels: List<Uint8List?>.filled(16, null),
      pointCounts: List<int>.filled(16, 0),
      acquiredAt: DateTime.now(),
    );
  }

  Future<void> setDigitalOn(Vxi11Instrument instr, bool on) =>
      instr.writeString('DI:SW ${on ? 'ON' : 'OFF'}');

  Future<void> setChannelVisible(
    Vxi11Instrument instr,
    int channel,
    bool visible,
  ) {
    if (channel < 0 || channel > 15) {
      throw ArgumentError.value(channel, 'channel');
    }
    return instr.writeString('D$channel:TRA ${visible ? 'ON' : 'OFF'}');
  }

  /// Sets the logic family and, for [DigitalLogicFamily.custom], the custom
  /// threshold voltage of one channel group.
  Future<void> setGroupThreshold(
    Vxi11Instrument instr,
    String group,
    DigitalLogicFamily family, {
    double? customVolts,
  }) async {
    final normalized = group.toUpperCase();
    if (normalized != 'L8' && normalized != 'H8') {
      throw ArgumentError.value(group, 'group');
    }
    await instr.writeString('$normalized:TSM ${family.scpiValue}');
    if (family == DigitalLogicFamily.custom && customVolts != null) {
      if (!customVolts.isFinite) {
        throw ArgumentError.value(customVolts, 'customVolts');
      }
      await instr.writeString(
        '$normalized:CUS ${customVolts.toStringAsFixed(3)}V',
      );
    }
  }

  /// Acquires the selected digital channels as one coherent frame.
  ///
  /// [channels] defaults to all 16. Only the selected channels are read; the
  /// caller's local selection is the source of truth for what the app shows.
  /// [isCancelled] is polled between the per-channel transfers, so a queued
  /// acquisition can stop without leaving the scope frozen.
  Future<DigitalRawData> acquire({
    List<bool>? channels,
    Vxi11Instrument? instr,
    void Function(int done, int total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final bool ownInstr = instr == null;
    final activeInstr =
        instr ?? Vxi11Instrument(ipAddress, sourceLabel: 'digitalAcq');
    ScopeAcquisitionSession? session;
    String? savedTransferSetup;
    try {
      if (isCancelled?.call() == true) {
        throw const DigitalAcquisitionCancelled();
      }
      if (ownInstr) {
        try {
          await activeInstr.open(timeoutSeconds: 10.0);
        } catch (e) {
          throw DigitalAcquisitionException('open', e.toString());
        }
      }

      final requested = channels ?? List<bool>.filled(16, true);
      final List<int> selected = [
        for (var i = 0; i < 16; i++)
          if (requested[i]) i,
      ];
      final bool digitalEnabled = await _readDigitalSwitch(activeInstr);
      final low = await _readThreshold(activeInstr, 'L8');
      final high = await _readThreshold(activeInstr, 'H8');
      final stateSampleRate =
          await _queryOptionalValue(activeInstr, 'DI:SARA?') ?? 0.0;

      // Digital mode is off: report the state without touching TRMD/WFSU/ARM.
      if (!digitalEnabled) {
        return _emptyResult(
          digitalEnabled: false,
          traceEnabled: requested,
          low: low,
          high: high,
          sampleRate: stateSampleRate,
        );
      }

      // No channel selected: report the device state without freezing the
      // scope or transferring any channel data.
      if (selected.isEmpty) {
        return _emptyResult(
          digitalEnabled: true,
          traceEnabled: requested,
          low: low,
          high: high,
          sampleRate: stateSampleRate,
        );
      }

      session = ScopeAcquisitionSession(activeInstr);
      await session.captureTriggerMode();
      final double timebase = await session.queryValue('TDIV?');
      final bool frameCompleted = await session.prepareFrozenFrame(
        timebase: timebase,
      );
      final double trdl = await session.queryValue('TRDL?');

      var sampleRate =
          await _queryOptionalValue(activeInstr, 'DI:SARA?') ?? stateSampleRate;
      var recordPoints = await _queryRecordPoints(activeInstr);
      if (recordPoints <= 0 && sampleRate > 0 && timebase > 0) {
        recordPoints = (timebase * 14 * sampleRate).round();
      }
      if (sampleRate <= 0 && recordPoints > 0 && timebase > 0) {
        sampleRate = recordPoints / (timebase * 14);
      }

      // Digital transfers ignore WFSU SP. With NP > 0 the scope returns only
      // the first NP points of the record, which would stretch the beginning
      // of the acquisition over the whole screen. Read the complete record
      // (NP=0) and decimate locally for rendering instead.
      savedTransferSetup = await session.saveTransferSetup();
      try {
        await activeInstr.writeWaveformTransferSetup('WFSU SP,1,NP,0,FP,0');
      } catch (e) {
        AppLogger().error('Digital WFSU setup failed: $e');
      }

      var packed = List<Uint8List?>.filled(16, null);
      var pointCounts = List<int>.filled(16, 0);

      Future<void> readAll() async {
        packed = List<Uint8List?>.filled(16, null);
        pointCounts = List<int>.filled(16, 0);
        var done = 0;
        for (final channel in selected) {
          if (isCancelled?.call() == true) {
            throw const DigitalAcquisitionCancelled();
          }
          final (points, payload) = await _readChannel(activeInstr, channel);
          pointCounts[channel] = points;
          packed[channel] = payload;
          done++;
          onProgress?.call(done, selected.length);
        }
      }

      await readAll();

      // No signal or an aborted frame: re-arm once and retry, mirroring the
      // analog acquisition safety net.
      bool allSelectedEmpty() => selected.every(
        (channel) => packed[channel] == null || packed[channel]!.isEmpty,
      );

      if (allSelectedEmpty() && session.freshFrameRequired && frameCompleted) {
        AppLogger().warning(
          'Digital transfer returned empty blocks at TDIV=$timebase; '
          're-arming the acquisition and retrying once.',
        );
        await session.armAndWaitForComplete(timebase: timebase);
        sampleRate =
            await _queryOptionalValue(activeInstr, 'DI:SARA?') ?? sampleRate;
        final rearmedPoints = await _queryRecordPoints(activeInstr);
        if (rearmedPoints > 0) recordPoints = rearmedPoints;
        await readAll();
      }

      // The scope ignores WFSU SP for digital transfers, so the decimation
      // between acquisition samples and transferred points is derived from
      // the record length and the declared point count.
      var transferredPoints = 0;
      for (final count in pointCounts) {
        if (count > transferredPoints) transferredPoints = count;
      }
      final int sparsing = (recordPoints > 0 && transferredPoints > 0)
          ? (recordPoints / transferredPoints).round().clamp(1, 1000000)
          : 1;

      AppLogger().info(
        'Digital transfer: TDIV=$timebase, DI:SARA=$sampleRate, '
        'SANU?=$recordPoints, transferred=$transferredPoints, '
        'sparsing=$sparsing, selected=${selected.join(',')}, '
        'points=${pointCounts.join(',')}, '
        'bytes=${packed.map((p) => p?.length ?? 0).join(',')}',
      );

      return DigitalRawData(
        digitalEnabled: true,
        traceEnabled: requested,
        lowThreshold: low,
        highThreshold: high,
        timebase: timebase,
        trdl: trdl,
        sampleRate: sampleRate,
        recordPoints: recordPoints,
        sparsing: sparsing,
        packedChannels: packed,
        pointCounts: pointCounts,
        acquiredAt: DateTime.now(),
      );
    } finally {
      if (session != null) {
        await session.restoreTransferSetup(savedTransferSetup);
        await session.restoreTriggerMode();
      }
      if (ownInstr) {
        await activeInstr.close();
      }
    }
  }

  DigitalRawData _emptyResult({
    required bool digitalEnabled,
    required List<bool> traceEnabled,
    required DigitalGroupThreshold? low,
    required DigitalGroupThreshold? high,
    required double sampleRate,
  }) => DigitalRawData(
    digitalEnabled: digitalEnabled,
    traceEnabled: traceEnabled,
    lowThreshold: low,
    highThreshold: high,
    timebase: 0.0,
    trdl: 0.0,
    sampleRate: sampleRate,
    recordPoints: 0,
    sparsing: 1,
    packedChannels: List<Uint8List?>.filled(16, null),
    pointCounts: List<int>.filled(16, 0),
    acquiredAt: DateTime.now(),
  );

  Future<bool> _readDigitalSwitch(Vxi11Instrument instr) async {
    String raw;
    try {
      raw = await instr.queryString('DI:SW?');
    } catch (e) {
      throw DigitalUnsupportedException('DI:SW? query failed: $e');
    }
    final state = ScpiParser.tryParseStatus(raw);
    if (state == null) {
      throw DigitalUnsupportedException('DI:SW? returned ${raw.trim()}');
    }
    return state;
  }

  Future<DigitalGroupThreshold?> _readThreshold(
    Vxi11Instrument instr,
    String group,
  ) async {
    final tsm = await _queryOptionalString(instr, '$group:TSM?');
    final cus = await _queryOptionalValue(instr, '$group:CUS?');
    final family = tsm == null ? null : DigitalLogicFamily.fromScpi(tsm);
    if (family == null) return null;
    return DigitalGroupThreshold(family: family, customVolts: cus ?? 0.0);
  }

  Future<int> _queryRecordPoints(Vxi11Instrument instr) async {
    try {
      // No channel argument: `SANU? D0` returns the same record length but
      // queues -108 "Parameter not allowed" on the SDS1104X-E, which would
      // overflow the error queue over time.
      final raw = (await instr.queryString('SANU?')).trim();
      return ScpiParser.parseSanu(raw).$1;
    } catch (_) {
      return 0;
    }
  }

  Future<(int points, Uint8List? payload)> _readChannel(
    Vxi11Instrument instr,
    int channel,
  ) async {
    final command = 'D$channel:WF? DAT2';
    Uint8List raw;
    try {
      raw = await instr.readRawResponse(command);
    } catch (e) {
      throw DigitalAcquisitionException(command, 'read failed: $e');
    }
    if (raw.isEmpty) return (0, null);
    try {
      final (points, payload) = ScpiParser.parseDigitalDataBlock(raw);
      return (points, payload);
    } on FormatException catch (e) {
      throw DigitalAcquisitionException(command, 'parse failed: $e');
    }
  }

  Future<String?> _queryOptionalString(
    Vxi11Instrument instr,
    String cmd,
  ) async {
    try {
      return (await instr.queryString(cmd)).trim();
    } catch (_) {
      return null;
    }
  }

  Future<double?> _queryOptionalValue(Vxi11Instrument instr, String cmd) async {
    try {
      return ScpiParser.parseValue(await instr.queryString(cmd));
    } catch (_) {
      return null;
    }
  }
}
