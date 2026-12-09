/// SCPI driver for the native acquisition settings of the SDS1000X-E.
///
/// `ACQW` changes are accepted only while the acquisition is running. A write
/// in `TRMD STOP` is silently ignored by the firmware, so [apply] briefly
/// starts the acquisition when necessary and restores the stopped state
/// afterwards.
library;

import 'acquisition_settings.dart';
import 'scpi_parser.dart';

/// Queries one SCPI command.
typedef AcquisitionQuery =
    Future<String> Function(String command, {int maxLen, Duration? timeout});

/// Writes one SCPI command.
typedef AcquisitionWrite = Future<void> Function(String command);

/// Waits for the instrument to finish an asynchronous operation.
typedef AcquisitionSettle = Future<void> Function(Duration duration);

/// Gateway used by the acquisition-settings dialog; replaceable in tests.
abstract class AcquisitionSettingsGateway {
  Future<AcquisitionSnapshot> read();

  Future<AcquisitionApplyResult> apply(AcquisitionSettings settings);
}

/// SCPI implementation of [AcquisitionSettingsGateway].
class ScpiAcquisitionSettingsGateway implements AcquisitionSettingsGateway {
  ScpiAcquisitionSettingsGateway({
    required AcquisitionQuery query,
    required AcquisitionWrite write,
    required int channelCount,
    AcquisitionSettle? settle,
  }) : _query = query,
       _write = write,
       _channelCount = channelCount,
       _settle = settle ?? _defaultSettle;

  static Future<void> _defaultSettle(Duration duration) =>
      Future<void>.delayed(duration);

  final AcquisitionQuery _query;
  final AcquisitionWrite _write;
  final int _channelCount;
  final AcquisitionSettle _settle;

  @override
  Future<AcquisitionSnapshot> read() async {
    final warnings = <String>[];
    final rawAcqw = await _querySafe('ACQW?', warnings);
    final rawMsiz = await _querySafe('MSIZ?', warnings);
    final rawSxsa = await _querySafe('SXSA?', warnings);
    final rawTrmd = await _querySafe('TRMD?', warnings);
    final activeChannels = await _readActiveChannels(warnings);

    // The SANU query form depends on the firmware. The SDS1104X-E (four
    // channels) answers the parameter-free query and queues -108 "Parameter
    // not allowed" for a channel argument; repeating that read would overflow
    // the error queue (-350). Two-channel firmware (SDS1202X-E) does not
    // answer the parameter-free query at all - the transport read times out -
    // and answers `SANU? C1` instead.
    final rawSanu = await _querySafe(
      ScpiParser.sanuQuery(_channelCount),
      warnings,
      maxLen: 1024,
    );

    final parsedMode = rawAcqw == null
        ? null
        : parseAcquisitionModeResponse(rawAcqw);
    if (parsedMode == null) {
      warnings.add('The acquisition mode could not be read; assuming Normal.');
    }
    final mode = parsedMode?.mode ?? AcquisitionMode.sampling;

    var averageCount = parsedMode?.averageCount ?? 16;
    // `AVGA?` switches the scope into Average mode on this firmware. Only ask
    // for the count while the mode is already Average; outside Average mode
    // the ACQW response (or the default 16) is authoritative.
    if (mode == AcquisitionMode.average) {
      final rawAvga = await _querySafe('AVGA?', warnings);
      averageCount = parseAverageCountResponse(rawAvga ?? '') ?? averageCount;
    }
    if (!acquisitionAverageCounts.contains(averageCount)) {
      averageCount = 16;
    }

    final effectiveMemoryDepth =
        parseMemoryDepthResponse(rawMsiz ?? '') ?? '1.4M';
    if (rawMsiz != null && parseMemoryDepthResponse(rawMsiz) == null) {
      warnings.add('The effective memory depth could not be read.');
    }

    final interpolation =
        parseInterpolationResponse(rawSxsa ?? '') ??
        AcquisitionInterpolation.linear;

    final options = memoryDepthOptionsFor(
      channelCount: _channelCount,
      activeChannels: activeChannels,
    );
    final memoryDepth = initialMemoryDepth(effectiveMemoryDepth, options);

    final running = rawTrmd == null
        ? true
        : !rawTrmd.toUpperCase().contains('STOP');
    final recordPoints = rawSanu == null
        ? null
        : ScpiParser.parseSanu(rawSanu).$1;

    return AcquisitionSnapshot(
      settings: AcquisitionSettings(
        mode: mode,
        averageCount: averageCount,
        memoryDepth: memoryDepth,
        interpolation: interpolation,
      ),
      effectiveMemoryDepth: effectiveMemoryDepth,
      memoryDepthOptions: options,
      activeChannels: activeChannels,
      running: running,
      recordPoints: recordPoints != null && recordPoints > 0
          ? recordPoints
          : null,
      warnings: warnings,
    );
  }

  @override
  Future<AcquisitionApplyResult> apply(AcquisitionSettings settings) async {
    final warnings = <String>[];
    final errors = <String>[];
    final activeChannels = await _readActiveChannels(warnings);
    final options = memoryDepthOptionsFor(
      channelCount: _channelCount,
      activeChannels: activeChannels,
    );

    final memoryDepth = settings.memoryDepth.trim().toUpperCase();
    if (!options.contains(memoryDepth)) {
      errors.add(
        'The memory depth $memoryDepth is not available for the current '
        'channel configuration (${options.join(', ')}).',
      );
      return AcquisitionApplyResult(
        snapshot: await read(),
        errors: errors,
        warnings: warnings,
      );
    }
    if (settings.mode == AcquisitionMode.average &&
        !acquisitionAverageCounts.contains(settings.averageCount)) {
      errors.add(
        'The average count must be one of '
        '${acquisitionAverageCounts.join(', ')}.',
      );
      return AcquisitionApplyResult(
        snapshot: await read(),
        errors: errors,
        warnings: warnings,
      );
    }

    final normalized = AcquisitionSettings(
      mode: settings.mode,
      averageCount: settings.averageCount,
      memoryDepth: memoryDepth,
      interpolation: settings.interpolation,
    );

    await _drainErrors();

    var restoreStop = false;
    final rawTrmd = await _querySafe('TRMD?', warnings);
    if (rawTrmd != null && rawTrmd.toUpperCase().contains('STOP')) {
      restoreStop = true;
      await _writeSafe('TRMD AUTO', errors, warnings);
      await _settle(const Duration(milliseconds: 500));
    }

    for (final command in buildAcquisitionCommands(normalized)) {
      final written = await _writeSafe(command, errors, warnings);
      if (written) {
        await _settle(_commandSettle(command));
      }
      errors.addAll(await _drainErrors());
    }

    var snapshot = await read();
    warnings.addAll(snapshot.warnings);
    if (snapshot.settings.mode != normalized.mode) {
      errors.add(
        'The scope did not accept the acquisition mode '
        '(read back ${snapshot.settings.mode.label}).',
      );
    }
    if (normalized.mode == AcquisitionMode.average &&
        snapshot.settings.averageCount != normalized.averageCount) {
      errors.add(
        'The scope did not accept the average count '
        '(read back ${snapshot.settings.averageCount}).',
      );
    }
    if (snapshot.settings.interpolation != normalized.interpolation) {
      errors.add(
        'The scope did not accept the interpolation '
        '(read back ${snapshot.settings.interpolation.label}).',
      );
    }

    if (restoreStop) {
      await _writeSafe('TRMD STOP', errors, warnings);
      await _settle(const Duration(milliseconds: 300));
      snapshot = await read();
      warnings.addAll(snapshot.warnings);
    }

    return AcquisitionApplyResult(
      snapshot: snapshot,
      errors: errors,
      warnings: warnings,
    );
  }

  Future<Set<int>> _readActiveChannels(List<String> warnings) async {
    final active = <int>{};
    for (var channel = 1; channel <= _channelCount; channel++) {
      final raw = await _querySafe('C$channel:TRA?', warnings);
      if (raw != null && (ScpiParser.tryParseStatus(raw) ?? false)) {
        active.add(channel);
      }
    }
    return active;
  }

  Future<String?> _querySafe(
    String command,
    List<String> warnings, {
    int maxLen = 256,
  }) async {
    try {
      return await _query(command, maxLen: maxLen);
    } on Object catch (error) {
      warnings.add('$command failed: $error');
      return null;
    }
  }

  Future<bool> _writeSafe(
    String command,
    List<String> errors,
    List<String> warnings,
  ) async {
    try {
      await _write(command);
      return true;
    } on Object catch (error) {
      errors.add('$command failed: $error');
      return false;
    }
  }

  Future<List<String>> _drainErrors() async {
    final errors = <String>[];
    for (var attempt = 0; attempt < 6; attempt++) {
      try {
        final raw = (await _query('SYST:ERR?')).trim();
        if (raw.startsWith('0,') || raw.toLowerCase().contains('no error')) {
          break;
        }
        if (raw.isNotEmpty) errors.add(raw);
      } on Object {
        break;
      }
    }
    return errors;
  }

  Duration _commandSettle(String command) {
    // MSIZ and SXSA reinitialise the acquisition/display engine; the mode
    // write after them is only stable once that reconfiguration has finished
    // (measured ~3 s each on an SDS1104X-E, firmware 8.1.6.1.37R17).
    if (command.startsWith('MSIZ') || command.startsWith('SXSA')) {
      return const Duration(seconds: 3);
    }
    if (command.startsWith('ACQW')) {
      return const Duration(milliseconds: 500);
    }
    return const Duration(milliseconds: 300);
  }
}
