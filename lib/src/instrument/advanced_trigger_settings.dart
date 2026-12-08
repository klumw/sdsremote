/// Native advanced trigger settings for the SDS1000X-E.
///
/// The instrument selects slope, pulse, interval, runt and dropout with
/// `TRSE <type>`. Video uses the `TRSE TV,...` form; window is an edge trigger
/// with `TRSL WINDOW` and the `TRWI` height. `TRSE` times must be written as
/// plain seconds: the firmware ignores ASCII SI prefixes in this command
/// (measured: `5NS` is read back as 5 s).
library;

import '../trigger/trigger_models.dart';
import '../trigger/trigger_parser.dart';
import '../trigger/trigger_scpi.dart';

/// Advanced trigger families supported by the panel.
enum AdvancedTriggerType {
  slope('SLEW', 'Slope'),
  pulse('GLIT', 'Pulse'),
  interval('INTV', 'Interval'),
  runt('RUNT', 'Runt'),
  dropout('DROP', 'Dropout'),
  video('TV', 'Video'),
  window('WINDOW', 'Window');

  const AdvancedTriggerType(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  bool get isVideo => this == AdvancedTriggerType.video;
  bool get isWindow => this == AdvancedTriggerType.window;
  bool get usesDualLevels =>
      this == AdvancedTriggerType.slope || this == AdvancedTriggerType.runt;
  bool get usesCondition =>
      this == slope || this == pulse || this == interval || this == runt;
  bool get usesTimes => this != video && !isWindow;

  static AdvancedTriggerType? fromToken(String token) {
    final normalized = token.trim().toUpperCase();
    for (final type in values) {
      if (type.scpiToken == normalized) return type;
    }
    return null;
  }
}

/// Time condition of a slope, pulse, interval or runt trigger.
enum AdvancedTriggerCondition {
  less('<'),
  greater('>'),
  within('Within'),
  outside('Outside');

  const AdvancedTriggerCondition(this.label);

  final String label;

  bool get usesTwoTimes => this == within || this == outside;
}

/// SCPI hold token for [type] and [condition].
String conditionTokenFor(
  AdvancedTriggerType type,
  AdvancedTriggerCondition condition,
) {
  if (type == AdvancedTriggerType.dropout) return 'TI';
  final prefix =
      type == AdvancedTriggerType.slope || type == AdvancedTriggerType.interval
      ? 'I'
      : 'P';
  return switch (condition) {
    AdvancedTriggerCondition.less => '${prefix}S',
    AdvancedTriggerCondition.greater => '${prefix}L',
    AdvancedTriggerCondition.within => '${prefix}2',
    AdvancedTriggerCondition.outside => '${prefix}1',
  };
}

/// Condition parsed from a hold token and the trigger type.
AdvancedTriggerCondition? conditionFromToken(
  AdvancedTriggerType type,
  String token,
) {
  final normalized = token.trim().toUpperCase();
  final prefix =
      type == AdvancedTriggerType.slope || type == AdvancedTriggerType.interval
      ? 'I'
      : 'P';
  return switch (normalized) {
    _ when normalized == '${prefix}S' => AdvancedTriggerCondition.less,
    _ when normalized == '${prefix}L' => AdvancedTriggerCondition.greater,
    _ when normalized == '${prefix}2' => AdvancedTriggerCondition.within,
    _ when normalized == '${prefix}1' => AdvancedTriggerCondition.outside,
    _ => null,
  };
}

/// Video standards accepted by `TRSE TV` on this firmware.
const List<String> videoStandards = <String>[
  'NTSC',
  'PAL',
  '720P/50',
  '720P/60',
  '1080I/50',
  '1080I/60',
  '1080P/50',
  '1080P/60',
  'CUST',
];

/// Video sync modes accepted by `TRSE TV`.
///
/// `SELECT` triggers on one line and field; the firmware reports the detailed
/// form as `SYNC,SELECT,LINE,<line>,FLD,<field>`.
const List<String> videoSyncModes = <String>['ANY', 'SELECT'];

/// Field values accepted with `SYNC,SELECT`.
const List<int> videoFields = <int>[0, 1, 2];

/// Parsed `TRSE?` reply for an advanced trigger.
class AdvancedTriggerSelect {
  const AdvancedTriggerSelect({
    this.typeToken,
    this.source,
    this.holdToken,
    this.time1Seconds,
    this.time2Seconds,
    this.videoStandard,
    this.videoSync,
    this.videoLine,
    this.videoField,
  });

  final String? typeToken;
  final TriggerSource? source;
  final String? holdToken;
  final double? time1Seconds;
  final double? time2Seconds;
  final String? videoStandard;
  final String? videoSync;
  final int? videoLine;
  final int? videoField;
}

/// Parses a `TRSE?` reply.
AdvancedTriggerSelect parseAdvancedTriggerSelect(String raw) {
  final parts = TriggerResponseParser.tokens(raw);
  if (parts.isEmpty) return const AdvancedTriggerSelect();
  String? valueAfter(String key) {
    final index = parts.indexWhere((part) => part.toUpperCase() == key);
    if (index < 0 || index + 1 >= parts.length) return null;
    return parts[index + 1];
  }

  final sourceToken = valueAfter('SR');
  return AdvancedTriggerSelect(
    typeToken: parts.first.toUpperCase(),
    source: sourceToken == null
        ? null
        : TriggerSource.fromScpiToken(sourceToken),
    holdToken: valueAfter('HT'),
    time1Seconds: _time(valueAfter('HV')),
    time2Seconds: _time(valueAfter('HV2')),
    videoStandard: valueAfter('STAN'),
    videoSync: valueAfter('SYNC'),
    videoLine: int.tryParse(valueAfter('LINE') ?? ''),
    videoField: int.tryParse(valueAfter('FLD') ?? ''),
  );
}

double? _time(String? raw) {
  if (raw == null) return null;
  return TriggerResponseParser.parseTimeSeconds(raw);
}

/// One advanced trigger configuration.
class AdvancedTriggerSettings {
  const AdvancedTriggerSettings({
    required this.type,
    required this.source,
    required this.mode,
    required this.coupling,
    required this.slope,
    required this.level1Volts,
    required this.level2Volts,
    required this.condition,
    required this.time1Seconds,
    required this.time2Seconds,
    required this.windowHeightVolts,
    required this.videoStandard,
    required this.videoSync,
    this.videoLine,
    this.videoField,
  });

  final AdvancedTriggerType type;
  final TriggerSource source;
  final TriggerMode mode;
  final TriggerCoupling coupling;
  final TriggerSlope slope;
  final double level1Volts;
  final double level2Volts;
  final AdvancedTriggerCondition condition;
  final double time1Seconds;
  final double time2Seconds;
  final double windowHeightVolts;
  final String videoStandard;
  final String videoSync;
  final int? videoLine;
  final int? videoField;

  String get summaryLabel {
    final sourceLabel = source.label;
    if (type.isVideo) {
      if (videoSync == 'SELECT') {
        return 'Video · $sourceLabel · $videoStandard · '
            'line $videoLine · field $videoField';
      }
      return 'Video · $sourceLabel · $videoStandard · any line';
    }
    if (type.isWindow) {
      return 'Window · $sourceLabel · center '
          '${TriggerScpiFormat.volts(level1Volts)} · height '
          '${TriggerScpiFormat.volts(windowHeightVolts)}';
    }
    return '${type.label} · $sourceLabel · ${condition.label} · '
        '${TriggerScpiFormat.seconds(time1Seconds)}';
  }

  /// Validation message, or null when the settings are valid.
  String? validate() {
    if (type.isVideo && !source.isAnalogChannel) {
      return 'The video trigger needs an analog channel source.';
    }
    if (!type.isVideo &&
        !source.isAnalogChannel &&
        source != TriggerSource.external &&
        source != TriggerSource.external5) {
      return 'Choose an analog channel, EX or EX5 as the trigger source.';
    }
    if (type.usesTimes) {
      if (!time1Seconds.isFinite || time1Seconds < 2e-9 || time1Seconds > 4.2) {
        return 'The trigger time must be between 2 ns and 4.2 s.';
      }
      if (type.usesCondition &&
          condition.usesTwoTimes &&
          (!time2Seconds.isFinite ||
              time2Seconds < 2e-9 ||
              time2Seconds > 4.2)) {
        return 'The second trigger time must be between 2 ns and 4.2 s.';
      }
      if (type.usesCondition &&
          condition.usesTwoTimes &&
          time2Seconds <= time1Seconds) {
        return 'The upper time must be greater than the lower time.';
      }
    }
    if (type.usesDualLevels) {
      if (!level1Volts.isFinite || !level2Volts.isFinite) {
        return 'Enter finite trigger levels.';
      }
      if (level1Volts <= level2Volts) {
        return 'The high level must be greater than the low level.';
      }
    }
    if (type.isWindow &&
        (!level1Volts.isFinite || !windowHeightVolts.isFinite)) {
      return 'Enter a finite window level and height.';
    }
    if (type.isVideo) {
      if (!videoStandards.contains(videoStandard)) {
        return 'Choose a supported video standard.';
      }
      if (!videoSyncModes.contains(videoSync)) {
        return 'Choose a supported video sync mode.';
      }
      if (videoSync == 'SELECT') {
        final line = videoLine;
        if (line == null || line < 1 || line > 4000) {
          return 'The video line must be between 1 and 4000.';
        }
        final field = videoField;
        if (field == null || !videoFields.contains(field)) {
          return 'The video field must be 0, 1 or 2.';
        }
      }
    }
    return null;
  }
}

/// SCPI commands for [settings] in apply order.
List<String> buildAdvancedTriggerCommands(AdvancedTriggerSettings settings) {
  final source = settings.source.scpiToken;
  final commands = <String>[];
  if (settings.type.isVideo) {
    final sync = settings.videoSync == 'SELECT'
        ? 'SYNC,SELECT,LINE,${settings.videoLine ?? 1},'
              'FLD,${settings.videoField ?? 0}'
        : 'SYNC,ANY';
    commands.add('TRSE TV,SR,$source,STAN,${settings.videoStandard},$sync');
  } else if (settings.type.isWindow) {
    // A window trigger has one centre level and a height; TRLV2 mirrors the
    // centre on this firmware and is not written.
    commands
      ..add('TRSE EDGE,SR,$source,HT,OFF')
      ..add('$source:TRSL WINDOW')
      ..add('$source:TRLV ${TriggerScpiFormat.volts(settings.level1Volts)}')
      ..add('TRWI ${TriggerScpiFormat.volts(settings.windowHeightVolts)}');
  } else {
    final holdToken = conditionTokenFor(settings.type, settings.condition);
    final two = settings.type.usesCondition && settings.condition.usesTwoTimes;
    final holdPart = two
        ? ',HV,${TriggerScpiFormat.seconds(settings.time1Seconds)},'
              'HV2,${TriggerScpiFormat.seconds(settings.time2Seconds)}'
        : ',HV,${TriggerScpiFormat.seconds(settings.time1Seconds)}';
    commands.add(
      'TRSE ${settings.type.scpiToken},SR,$source,HT,$holdToken$holdPart',
    );
    commands.add(
      '$source:TRLV ${TriggerScpiFormat.volts(settings.level1Volts)}',
    );
    if (settings.type.usesDualLevels) {
      commands.add(
        '$source:TRLV2 ${TriggerScpiFormat.volts(settings.level2Volts)}',
      );
    }
    commands.add('$source:TRSL ${settings.slope.scpiToken}');
  }
  if (!settings.type.isVideo) {
    commands.add('$source:TRCP ${settings.coupling.scpiToken}');
  }
  commands.add(TriggerScpi.renderMode(settings.mode));
  return commands;
}
