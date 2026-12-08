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

  /// Acquires the selected digital channels and, optionally, the analog
  /// channels as one coherent frame.
  ///
  /// [channels] defaults to all 16 digital lines. [analogChannels] selects
  /// CH1–CH4 (index 0 = CH1); an analog channel is read only when its trace
  /// is switched on at the scope. The analog payloads share the frozen frame
  /// of the digital record, so both lane types line up on the same time axis.
  /// [digitalChannelsAvailable] is `false` on two-channel instruments, which
  /// have no digital subsystem: the digital state, threshold and sample-rate
  /// queries are skipped and only the analog lanes are transferred.
  /// [isCancelled] is polled between the per-channel transfers, so a queued
  /// acquisition can stop without leaving the scope frozen.
  Future<DigitalRawData> acquire({
    List<bool>? channels,
    List<bool>? analogChannels,
    bool digitalChannelsAvailable = true,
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
      final requestedAnalog = analogChannels ?? List<bool>.filled(4, false);
      final bool wantAnalog = [
        for (var i = 0; i < 4 && i < requestedAnalog.length; i++)
          requestedAnalog[i],
      ].any((requested) => requested);
      final bool digitalEnabled = digitalChannelsAvailable
          ? await _readDigitalSwitch(activeInstr)
          : false;
      final low = digitalChannelsAvailable
          ? await _readThreshold(activeInstr, 'L8')
          : null;
      final high = digitalChannelsAvailable
          ? await _readThreshold(activeInstr, 'H8')
          : null;
      final stateSampleRate = digitalChannelsAvailable
          ? (await _queryOptionalValue(activeInstr, 'DI:SARA?') ?? 0.0)
          : 0.0;

      // Digital mode is off: the digital lines cannot be read, but the analog
      // lanes still can. Only skip the session when no analog channel was
      // requested.
      if (!digitalEnabled && !wantAnalog) {
        return _emptyResult(
          digitalEnabled: false,
          traceEnabled: requested,
          low: low,
          high: high,
          sampleRate: stateSampleRate,
        );
      }

      // Without digital mode no digital payloads are transferred; the local
      // line selection is still reported in the result.
      final List<int> digitalRead = digitalEnabled ? selected : const <int>[];

      // No channel selected: report the device state without freezing the
      // scope or transferring any channel data. Analog lanes alone still need
      // the frozen frame and are read below.
      if (digitalRead.isEmpty && !wantAnalog) {
        return _emptyResult(
          digitalEnabled: digitalEnabled,
          traceEnabled: requested,
          low: low,
          high: high,
          sampleRate: stateSampleRate,
        );
      }

      final bool readDigitalChannels = digitalRead.isNotEmpty;
      session = ScopeAcquisitionSession(activeInstr);
      await session.captureTriggerMode();
      final double timebase = await session.queryValue('TDIV?');
      final bool frameCompleted = readDigitalChannels
          ? await session.prepareFrozenFrame(timebase: timebase)
          : await session.freezeCurrentFrame();
      final double trdl = await session.queryValue('TRDL?');

      // Analog channels share the frozen frame. Only lines that are switched
      // on at the scope can deliver a payload.
      var analogSampleRate = 0.0;
      var analogSparsing = 1;
      final analogVdiv = List<double?>.filled(4, null);
      final analogVoffset = List<double?>.filled(4, null);
      final List<int> activeAnalog = <int>[];
      if (wantAnalog) {
        analogSampleRate =
            await _queryOptionalValue(activeInstr, 'SARA?') ?? 0.0;
        for (
          var channel = 0;
          channel < 4 && channel < requestedAnalog.length;
          channel++
        ) {
          if (!requestedAnalog[channel]) continue;
          if (!await _queryAnalogTraceEnabled(activeInstr, channel + 1)) {
            continue;
          }
          activeAnalog.add(channel);
          analogVdiv[channel] = await _queryOptionalValue(
            activeInstr,
            'C${channel + 1}:VDIV?',
          );
          analogVoffset[channel] = await _queryOptionalValue(
            activeInstr,
            'C${channel + 1}:OFST?',
          );
        }
      }

      var sampleRate = digitalChannelsAvailable
          ? (await _queryOptionalValue(activeInstr, 'DI:SARA?') ??
                stateSampleRate)
          : 0.0;
      var recordPoints = await _queryRecordPoints(
        activeInstr,
        channelArgument: !digitalChannelsAvailable,
      );
      if (recordPoints <= 0 && sampleRate > 0 && timebase > 0) {
        recordPoints = (timebase * 14 * sampleRate).round();
      }
      if (recordPoints <= 0 && analogSampleRate > 0 && timebase > 0) {
        // Two-channel firmware may not answer SANU? at all; the display
        // memory still follows TDIV, the 14 horizontal divisions and SARA.
        recordPoints = (timebase * 14 * analogSampleRate).round();
      }
      if (sampleRate <= 0 && recordPoints > 0 && timebase > 0) {
        sampleRate = recordPoints / (timebase * 14);
      }

      // Digital transfers ignore WFSU SP. With NP > 0 the scope returns only
      // the first NP points of the record, which would stretch the beginning
      // of the acquisition over the whole screen. Read the complete record
      // (NP=0) and decimate locally for rendering instead.
      savedTransferSetup = await session.saveTransferSetup();
      if (readDigitalChannels) {
        try {
          await activeInstr.writeWaveformTransferSetup('WFSU SP,1,NP,0,FP,0');
        } catch (e) {
          AppLogger().error('Digital WFSU setup failed: $e');
        }
      }

      var packed = List<Uint8List?>.filled(16, null);
      var pointCounts = List<int>.filled(16, 0);
      var analogPacked = List<Uint8List?>.filled(4, null);

      Future<void> readAll() async {
        packed = List<Uint8List?>.filled(16, null);
        pointCounts = List<int>.filled(16, 0);
        analogPacked = List<Uint8List?>.filled(4, null);
        var done = 0;
        final int total = digitalRead.length + activeAnalog.length;
        for (final channel in digitalRead) {
          if (isCancelled?.call() == true) {
            throw const DigitalAcquisitionCancelled();
          }
          final (points, payload) = await _readChannel(activeInstr, channel);
          pointCounts[channel] = points;
          packed[channel] = payload;
          done++;
          onProgress?.call(done, total);
        }
        if (activeAnalog.isEmpty) return;
        // The analog payloads need a bounded transfer. Changing WFSU only
        // affects the following WF? queries; the frozen frame stays intact.
        const int analogMaxTransferPoints = 50000;
        final int desired = recordPoints > 0 ? recordPoints : 1201;
        final int transferPoints = desired.clamp(1201, analogMaxTransferPoints);
        analogSparsing = desired > transferPoints
            ? (desired / transferPoints).ceil()
            : 1;
        try {
          await activeInstr.writeWaveformTransferSetup(
            'WFSU SP,$analogSparsing,NP,$transferPoints,FP,0',
          );
        } catch (e) {
          AppLogger().error('Analog WFSU setup failed: $e');
        }
        // The firmware may clamp the requested factor; the read-back value
        // keeps the analog time axis correct.
        analogSparsing = await session!.querySparsing(fallback: analogSparsing);
        for (final channel in activeAnalog) {
          if (isCancelled?.call() == true) {
            throw const DigitalAcquisitionCancelled();
          }
          analogPacked[channel] = await _readAnalogChannel(
            activeInstr,
            channel,
            isCancelled: isCancelled,
          );
          done++;
          onProgress?.call(done, total);
        }
      }

      await readAll();

      // No signal or an aborted frame: re-arm once and retry, mirroring the
      // analog acquisition safety net.
      bool allSelectedEmpty() => digitalRead.every(
        (channel) => packed[channel] == null || packed[channel]!.isEmpty,
      );

      if (digitalRead.isNotEmpty &&
          allSelectedEmpty() &&
          session.freshFrameRequired &&
          frameCompleted) {
        AppLogger().warning(
          'Digital transfer returned empty blocks at TDIV=$timebase; '
          're-arming the acquisition and retrying once.',
        );
        await session.armAndWaitForComplete(timebase: timebase);
        sampleRate =
            await _queryOptionalValue(activeInstr, 'DI:SARA?') ?? sampleRate;
        if (activeAnalog.isNotEmpty) {
          analogSampleRate =
              await _queryOptionalValue(activeInstr, 'SARA?') ??
              analogSampleRate;
        }
        final rearmedPoints = await _queryRecordPoints(
          activeInstr,
          channelArgument: !digitalChannelsAvailable,
        );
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
        'sparsing=$sparsing, selected=${digitalRead.join(',')}, '
        'points=${pointCounts.join(',')}, '
        'bytes=${packed.map((p) => p?.length ?? 0).join(',')}',
      );

      return DigitalRawData(
        digitalEnabled: digitalEnabled,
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
        analogPackedChannels: analogPacked,
        analogVdiv: analogVdiv,
        analogVoffset: analogVoffset,
        analogSampleRate: analogSampleRate,
        analogSparsing: analogSparsing,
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

  /// Record length from `SANU?`.
  ///
  /// Two-channel firmware variants time out on the parameter-free query but
  /// answer `SANU? C1`. Four-channel firmware answers the parameter-free form
  /// and queues an error for a channel argument, so the channel form is used
  /// only when the instrument has no digital subsystem.
  Future<int> _queryRecordPoints(
    Vxi11Instrument instr, {
    bool channelArgument = false,
  }) async {
    try {
      final raw = (await instr.queryString(
        channelArgument ? 'SANU? C1' : 'SANU?',
      )).trim();
      return ScpiParser.parseSanu(raw).$1;
    } catch (_) {
      return 0;
    }
  }

  /// Whether CH[channelNumber] is switched on at the scope.
  Future<bool> _queryAnalogTraceEnabled(
    Vxi11Instrument instr,
    int channelNumber,
  ) async {
    try {
      final response = await instr.queryString('C$channelNumber:TRACE?');
      return ScpiParser.parseStatus(response);
    } catch (_) {
      return false;
    }
  }

  /// Reads one analog channel payload from the frozen frame.
  Future<Uint8List?> _readAnalogChannel(
    Vxi11Instrument instr,
    int channel, {
    bool Function()? isCancelled,
  }) async {
    final command = 'C${channel + 1}:WF? DAT2';
    try {
      final payload = await instr.queryDataBlock(
        command,
        isCancelled: isCancelled,
      );
      return payload.isEmpty ? null : payload;
    } on ScpiTransferCancelled {
      throw const DigitalAcquisitionCancelled();
    } catch (e) {
      throw DigitalAcquisitionException(command, 'read failed: $e');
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
