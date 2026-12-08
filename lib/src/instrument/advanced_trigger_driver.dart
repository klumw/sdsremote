/// SCPI driver for the native advanced triggers of the SDS1000X-E.
///
/// The gateway reads the current `TRSE?` state, follows it with the level,
/// slope, coupling and window-height queries that belong to the detected type,
/// and applies new settings with a read-back verification. In video mode the
/// level, slope and coupling queries are skipped: the firmware stops answering
/// them after `TRSE TV` and the VXI-11 call times out (measured).
library;

import '../trigger/trigger_models.dart';
import '../trigger/trigger_parser.dart';
import 'advanced_trigger_settings.dart';

/// Queries one SCPI command.
typedef AdvancedTriggerQuery =
    Future<String> Function(String command, {int maxLen, Duration? timeout});

/// Writes one SCPI command.
typedef AdvancedTriggerWrite = Future<void> Function(String command);

/// Waits for the instrument to finish an asynchronous operation.
typedef AdvancedTriggerSettle = Future<void> Function(Duration duration);

/// Pause after a trigger-type switch before the dependent settings.
const Duration advancedTriggerTypeSettle = Duration(milliseconds: 500);

/// Pause after an ordinary advanced-trigger setting.
const Duration advancedTriggerSettingSettle = Duration(milliseconds: 300);

const int _longReplyLength = 4096;
const int _shortReplyLength = 256;

/// State read from the instrument.
class AdvancedTriggerSnapshot {
  const AdvancedTriggerSnapshot({
    required this.settings,
    required this.activeTypeToken,
    this.warnings = const <String>[],
  });

  /// Settings of the detected advanced trigger, or null when the instrument
  /// currently uses a type this dialog does not model (for example EDGE or
  /// SERIAL).
  final AdvancedTriggerSettings? settings;

  /// Type token exactly as reported by `TRSE?`.
  final String activeTypeToken;

  final List<String> warnings;

  bool get isAdvanced => settings != null;
}

/// Result of an apply operation.
class AdvancedTriggerApplyResult {
  const AdvancedTriggerApplyResult({
    required this.success,
    this.verified,
    this.errors = const <String>[],
    this.warnings = const <String>[],
    this.sentCommands = const <String>[],
  });

  final bool success;
  final AdvancedTriggerSnapshot? verified;
  final List<String> errors;
  final List<String> warnings;
  final List<String> sentCommands;
}

/// Gateway used by the advanced-trigger dialog; replaceable in tests.
abstract class AdvancedTriggerGateway {
  Future<AdvancedTriggerSnapshot> read(AdvancedTriggerSettings fallback);

  Future<AdvancedTriggerApplyResult> apply(
    AdvancedTriggerSettings settings, {
    double levelToleranceVolts = 0.01,
  });
}

/// SCPI implementation of [AdvancedTriggerGateway].
class ScpiAdvancedTriggerGateway implements AdvancedTriggerGateway {
  ScpiAdvancedTriggerGateway({
    required AdvancedTriggerQuery query,
    required AdvancedTriggerWrite write,
    AdvancedTriggerSettle? settle,
  }) : _query = query,
       _write = write,
       _settle = settle ?? _defaultSettle;

  static Future<void> _defaultSettle(Duration duration) =>
      Future<void>.delayed(duration);

  final AdvancedTriggerQuery _query;
  final AdvancedTriggerWrite _write;
  final AdvancedTriggerSettle _settle;

  @override
  Future<AdvancedTriggerSnapshot> read(AdvancedTriggerSettings fallback) async {
    final warnings = <String>[];

    final rawSelect = await _querySafe(
      'TRSE?',
      warnings,
      maxLen: _longReplyLength,
    );
    if (rawSelect == null) {
      throw const AdvancedTriggerReadException(
        'Could not read the trigger selection.',
      );
    }
    final select = parseAdvancedTriggerSelect(rawSelect);

    final mode = await _readMode(warnings) ?? fallback.mode;
    var type = AdvancedTriggerType.fromToken(select.typeToken ?? '');
    final source = select.source ?? fallback.source;

    // A window trigger reports itself as `EDGE`; only `TRSL WINDOW` tells it
    // apart from a normal edge trigger.
    if (type == null && select.typeToken?.toUpperCase() == 'EDGE') {
      final slope = await _readSlope(source, warnings);
      if (slope == TriggerSlope.either) type = AdvancedTriggerType.window;
    }

    if (type == null) {
      return AdvancedTriggerSnapshot(
        settings: null,
        activeTypeToken: select.typeToken ?? '',
        warnings: warnings,
      );
    }

    if (type.isVideo) {
      // `TRLV?`, `TRSL?` and `TRCP?` time out after `TRSE TV`.
      return AdvancedTriggerSnapshot(
        settings: AdvancedTriggerSettings(
          type: type,
          source: source,
          mode: mode,
          coupling: fallback.coupling,
          slope: fallback.slope,
          level1Volts: fallback.level1Volts,
          level2Volts: fallback.level2Volts,
          condition: fallback.condition,
          time1Seconds: fallback.time1Seconds,
          time2Seconds: fallback.time2Seconds,
          windowHeightVolts: fallback.windowHeightVolts,
          videoStandard: select.videoStandard ?? fallback.videoStandard,
          videoSync: select.videoSync ?? fallback.videoSync,
          videoLine: select.videoLine ?? fallback.videoLine,
          videoField: select.videoField ?? fallback.videoField,
        ),
        activeTypeToken: select.typeToken ?? '',
        warnings: warnings,
      );
    }

    final level1 = await _readVolts(
      '${source.scpiToken}:TRLV?',
      warnings,
      'trigger level',
    );
    final level2 = type.usesDualLevels
        ? await _readVolts(
            '${source.scpiToken}:TRLV2?',
            warnings,
            'second trigger level',
          )
        : null;
    final slope = type.isWindow
        ? TriggerSlope.either
        : (await _readSlope(source, warnings) ?? fallback.slope);
    final coupling = await _readCoupling(source, warnings) ?? fallback.coupling;

    double? windowHeight;
    if (type.isWindow) {
      windowHeight = await _readVolts('TRWI?', warnings, 'window height');
    }

    final condition = type == AdvancedTriggerType.dropout
        ? fallback.condition
        : conditionFromToken(type, select.holdToken ?? '') ??
              fallback.condition;

    return AdvancedTriggerSnapshot(
      settings: AdvancedTriggerSettings(
        type: type,
        source: source,
        mode: mode,
        coupling: coupling,
        slope: slope,
        level1Volts: level1 ?? fallback.level1Volts,
        level2Volts: level2 ?? fallback.level2Volts,
        condition: condition,
        time1Seconds: select.time1Seconds ?? fallback.time1Seconds,
        time2Seconds: select.time2Seconds ?? fallback.time2Seconds,
        windowHeightVolts: windowHeight ?? fallback.windowHeightVolts,
        videoStandard: select.videoStandard ?? fallback.videoStandard,
        videoSync: select.videoSync ?? fallback.videoSync,
        videoLine: select.videoLine ?? fallback.videoLine,
        videoField: select.videoField ?? fallback.videoField,
      ),
      activeTypeToken: select.typeToken ?? '',
      warnings: warnings,
    );
  }

  @override
  Future<AdvancedTriggerApplyResult> apply(
    AdvancedTriggerSettings settings, {
    double levelToleranceVolts = 0.01,
  }) async {
    final validation = settings.validate();
    if (validation != null) {
      return AdvancedTriggerApplyResult(
        success: false,
        errors: <String>[validation],
      );
    }

    final warnings = <String>[];
    final errors = <String>[];
    final sent = <String>[];

    try {
      await _write('*CLS');
    } on Object catch (error) {
      warnings.add('Could not clear the error queue: $error');
    }
    await _drainErrors();

    final List<String> commands = buildAdvancedTriggerCommands(settings);
    var wroteAll = true;
    for (final command in commands) {
      sent.add(command);
      try {
        await _write(command);
      } on Object catch (error) {
        errors.add('$command failed: $error');
        wroteAll = false;
        break;
      }
      if (_selectsTriggerType(command)) {
        await _settle(advancedTriggerTypeSettle);
      } else {
        await _settle(advancedTriggerSettingSettle);
      }
      final queueErrors = await _drainErrors();
      if (queueErrors.isNotEmpty) errors.addAll(queueErrors);
    }

    AdvancedTriggerSnapshot? verified;
    if (wroteAll) {
      verified = await _tryRead(settings, warnings);
      if (verified == null ||
          !_matches(settings, verified, levelToleranceVolts)) {
        // The commands are idempotent; retry the whole set once.
        final retryErrors = <String>[];
        for (final command in commands) {
          sent.add(command);
          try {
            await _write(command);
          } on Object catch (error) {
            retryErrors.add('$command failed: $error');
            break;
          }
          if (_selectsTriggerType(command)) {
            await _settle(advancedTriggerTypeSettle);
          } else {
            await _settle(advancedTriggerSettingSettle);
          }
        }
        errors.addAll(retryErrors);
        verified = await _tryRead(settings, warnings);
        if (verified != null &&
            !_matches(settings, verified, levelToleranceVolts)) {
          errors.add(
            'The instrument did not accept the advanced trigger settings. '
            'Read back: ${verified.settings?.summaryLabel ?? verified.activeTypeToken}.',
          );
        }
      }
    }

    final success =
        errors.isEmpty &&
        verified != null &&
        _matches(settings, verified, levelToleranceVolts);

    return AdvancedTriggerApplyResult(
      success: success,
      verified: verified,
      errors: errors,
      warnings: warnings,
      sentCommands: sent,
    );
  }

  /// Whether [command] switches the trigger engine and needs a pause.
  static bool _selectsTriggerType(String command) =>
      command.trimLeft().toUpperCase().startsWith('TRSE');

  /// Whether the read-back values match [requested].
  bool _matches(
    AdvancedTriggerSettings requested,
    AdvancedTriggerSnapshot verified,
    double levelToleranceVolts,
  ) {
    final actual = verified.settings;
    if (actual == null || actual.type != requested.type) return false;
    if (actual.source != requested.source) return false;
    if (actual.mode != requested.mode) return false;

    if (requested.type.isVideo) {
      return actual.videoStandard == requested.videoStandard &&
          actual.videoSync == requested.videoSync &&
          (requested.videoSync != 'SELECT' ||
              (actual.videoLine == requested.videoLine &&
                  actual.videoField == requested.videoField));
    }

    if (actual.coupling != requested.coupling) return false;
    if (requested.type.isWindow) {
      if ((actual.level1Volts - requested.level1Volts).abs() >
          levelToleranceVolts) {
        return false;
      }
      return (actual.windowHeightVolts - requested.windowHeightVolts).abs() <=
          levelToleranceVolts;
    }

    if (actual.slope != requested.slope) return false;
    if ((actual.level1Volts - requested.level1Volts).abs() >
        levelToleranceVolts) {
      return false;
    }
    if (requested.type.usesDualLevels &&
        (actual.level2Volts - requested.level2Volts).abs() >
            levelToleranceVolts) {
      return false;
    }

    if (requested.type.usesCondition) {
      if (actual.condition != requested.condition) return false;
      final two = requested.condition.usesTwoTimes;
      if (!_timeMatches(actual.time1Seconds, requested.time1Seconds) ||
          (two && !_timeMatches(actual.time2Seconds, requested.time2Seconds))) {
        return false;
      }
    } else if (requested.type == AdvancedTriggerType.dropout &&
        !_timeMatches(actual.time1Seconds, requested.time1Seconds)) {
      return false;
    }
    return true;
  }

  /// Compares a time with the instrument's hold-off grid (one percent).
  static bool _timeMatches(double actual, double requested) {
    final tolerance = (requested.abs() * 0.01).clamp(1e-9, 1e9);
    return (actual - requested).abs() <= tolerance;
  }

  Future<AdvancedTriggerSnapshot?> _tryRead(
    AdvancedTriggerSettings fallback,
    List<String> warnings,
  ) async {
    try {
      return await read(fallback);
    } on Object catch (error) {
      warnings.add('Could not read the trigger back: $error');
      return null;
    }
  }

  Future<TriggerMode?> _readMode(List<String> warnings) async {
    final raw = await _querySafe('TRMD?', warnings, maxLen: _shortReplyLength);
    if (raw == null) return null;
    final mode = TriggerResponseParser.parseMode(raw);
    if (mode == null && raw.toUpperCase().contains('STOP')) {
      warnings.add('The acquisition is stopped; the mode was not read.');
    }
    return mode;
  }

  Future<double?> _readVolts(
    String command,
    List<String> warnings,
    String label,
  ) async {
    final raw = await _querySafe(command, warnings, maxLen: _shortReplyLength);
    if (raw == null) return null;
    final value = TriggerResponseParser.parseLevel(raw);
    if (value == null) warnings.add('Could not read the $label.');
    return value;
  }

  Future<TriggerSlope?> _readSlope(
    TriggerSource source,
    List<String> warnings,
  ) async {
    final raw = await _querySafe(
      '${source.scpiToken}:TRSL?',
      warnings,
      maxLen: _shortReplyLength,
    );
    if (raw == null) return null;
    return TriggerResponseParser.parseSlope(raw);
  }

  Future<TriggerCoupling?> _readCoupling(
    TriggerSource source,
    List<String> warnings,
  ) async {
    final raw = await _querySafe(
      '${source.scpiToken}:TRCP?',
      warnings,
      maxLen: _shortReplyLength,
    );
    if (raw == null) return null;
    return TriggerResponseParser.parseCoupling(raw);
  }

  Future<String?> _querySafe(
    String command,
    List<String> warnings, {
    int maxLen = _shortReplyLength,
  }) async {
    try {
      return await _query(command, maxLen: maxLen);
    } on Object catch (error) {
      warnings.add('$command failed: $error');
      return null;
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
}

/// Raised when the trigger state cannot be read at all.
class AdvancedTriggerReadException implements Exception {
  const AdvancedTriggerReadException(this.message);

  final String message;

  @override
  String toString() => message;
}
