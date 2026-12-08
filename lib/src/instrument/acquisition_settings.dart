/// Acquisition-mode, memory-depth and interpolation helpers for the SDS1000X-E.
///
/// The values mirror the instrument's `ACQW`, `AVGA`, `MSIZ` and `SXSA`
/// commands. The scope applies `ACQW` changes only while it is running; a
/// write in `TRMD STOP` is silently ignored, so the driver handles the run
/// state separately.
library;

/// Acquisition modes reported and accepted by the SDS1000X-E.
enum AcquisitionMode {
  sampling('SAMPLING', 'Normal'),
  peakDetect('PEAK_DETECT', 'Peak Detect'),
  average('AVERAGE', 'Average'),
  highResolution('HIGH_RES', 'High-Res (Eres)');

  const AcquisitionMode(this.scpiToken, this.label);

  /// Token used in the `ACQW` command.
  final String scpiToken;

  /// User-facing label.
  final String label;

  static AcquisitionMode? fromToken(String token) {
    final normalized = token.trim().toUpperCase();
    for (final mode in AcquisitionMode.values) {
      if (mode.scpiToken == normalized) return mode;
    }
    return null;
  }
}

/// Display interpolation of the oscilloscope.
enum AcquisitionInterpolation {
  linear('OFF', 'Linear'),
  sinusoidal('ON', 'Sin(x)/x');

  const AcquisitionInterpolation(this.scpiToken, this.label);

  /// Token used in the `SXSA` command.
  final String scpiToken;

  /// User-facing label.
  final String label;

  static AcquisitionInterpolation? fromToken(String token) {
    switch (token.trim().toUpperCase()) {
      case 'ON':
        return AcquisitionInterpolation.sinusoidal;
      case 'OFF':
        return AcquisitionInterpolation.linear;
    }
    return null;
  }
}

/// Average counts accepted by the SDS1000X-E (8 is rejected by the firmware).
const List<int> acquisitionAverageCounts = <int>[
  4,
  16,
  32,
  64,
  128,
  256,
  512,
  1024,
];

/// Memory-depth steps for one active channel per ADC pair.
const List<String> interleavedMemoryDepths = <String>[
  '14K',
  '140K',
  '1.4M',
  '14M',
];

/// Memory-depth steps for two active channels per ADC pair.
const List<String> nonInterleavedMemoryDepths = <String>[
  '7K',
  '70K',
  '700K',
  '7M',
];

/// One acquisition configuration.
class AcquisitionSettings {
  const AcquisitionSettings({
    required this.mode,
    required this.averageCount,
    required this.memoryDepth,
    required this.interpolation,
  });

  final AcquisitionMode mode;
  final int averageCount;

  /// Selected maximum memory depth, for example `14M`.
  final String memoryDepth;

  final AcquisitionInterpolation interpolation;
}

/// State read from the instrument.
class AcquisitionSnapshot {
  const AcquisitionSnapshot({
    required this.settings,
    required this.effectiveMemoryDepth,
    required this.memoryDepthOptions,
    required this.activeChannels,
    required this.running,
    this.recordPoints,
    this.warnings = const <String>[],
  });

  final AcquisitionSettings settings;

  /// Effective depth of the current acquisition (`MSIZ?`), which can be lower
  /// than the selected maximum because it follows sample rate × time window.
  final String effectiveMemoryDepth;

  /// Valid maximum-depth choices for the current channel configuration.
  final List<String> memoryDepthOptions;

  final Set<int> activeChannels;

  /// Whether the acquisition is running (`TRMD?` is not `STOP`).
  final bool running;

  /// Record length of the current acquisition (`SANU?`), when available.
  final int? recordPoints;

  final List<String> warnings;

  String get summary =>
      '${settings.mode.label} · $effectiveMemoryDepth · '
      '${settings.interpolation.label}';
}

/// Result of an apply operation.
class AcquisitionApplyResult {
  const AcquisitionApplyResult({
    required this.snapshot,
    this.errors = const <String>[],
    this.warnings = const <String>[],
  });

  final AcquisitionSnapshot snapshot;
  final List<String> errors;
  final List<String> warnings;
}

/// Parsed `ACQW?` response.
class ParsedAcquisitionMode {
  const ParsedAcquisitionMode(this.mode, this.averageCount);

  final AcquisitionMode mode;
  final int? averageCount;
}

/// Parses `ACQW SAMPLING`, `ACQW PEAK_DETECT`, `ACQW AVERAGE,16` and
/// `ACQW HIGH_RES`.
ParsedAcquisitionMode? parseAcquisitionModeResponse(String raw) {
  final match = RegExp(
    r'\b(SAMPLING|PEAK_DETECT|AVERAGE|HIGH_RES)\b(?:\s*,\s*(\d+))?',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  final mode = AcquisitionMode.fromToken(match.group(1)!);
  if (mode == null) return null;
  final count = match.group(2);
  return ParsedAcquisitionMode(
    mode,
    count == null ? null : int.tryParse(count),
  );
}

/// Parses the average count from an `AVGA?` response.
int? parseAverageCountResponse(String raw) {
  final prefixed = RegExp(
    r'AVGA\s+(\d+)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (prefixed != null) return int.tryParse(prefixed.group(1)!);
  final any = RegExp(r'\b(\d+)\b').firstMatch(raw);
  return any == null ? null : int.tryParse(any.group(1)!);
}

/// Parses an `MSIZ?` response such as `MSIZ 1.4M`, `MSIZ 14K` or a numeric
/// value and returns a canonical depth token.
String? parseMemoryDepthResponse(String raw) {
  final match = RegExp(
    r'MSIZ\s+([0-9]+(?:\.[0-9]+)?(?:[eE][-+]?\d+)?)\s*([KkMm]?)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  final suffix = (match.group(2) ?? '').toUpperCase();
  if (suffix.isNotEmpty) {
    return '${match.group(1)!.toUpperCase()}$suffix';
  }
  final value = double.tryParse(match.group(1)!);
  if (value == null) return null;
  return _memoryDepthFromValue(value);
}

/// Parses an `SXSA?` response (`ON` = sine, `OFF` = linear).
AcquisitionInterpolation? parseInterpolationResponse(String raw) {
  final match = RegExp(r'\b(ON|OFF)\b', caseSensitive: false).firstMatch(raw);
  if (match == null) return null;
  return AcquisitionInterpolation.fromToken(match.group(1)!);
}

/// Valid memory-depth choices for the current channel configuration.
///
/// One active channel per ADC pair allows the interleaved 14M set; two active
/// channels in a pair share the converter and use the 7M set.
List<String> memoryDepthOptionsFor({
  required int channelCount,
  required Set<int> activeChannels,
}) {
  final pair1Both = activeChannels.contains(1) && activeChannels.contains(2);
  final pair2Both =
      channelCount >= 4 &&
      activeChannels.contains(3) &&
      activeChannels.contains(4);
  return pair1Both || pair2Both
      ? nonInterleavedMemoryDepths
      : interleavedMemoryDepths;
}

/// Chooses a valid maximum depth for the current effective depth.
String initialMemoryDepth(String effective, List<String> options) {
  final normalized = effective.trim().toUpperCase();
  if (options.contains(normalized)) return normalized;
  final value = memoryDepthValue(normalized);
  for (final option in options) {
    if (memoryDepthValue(option) >= value) return option;
  }
  return options.isEmpty ? '1.4M' : options.last;
}

/// Numeric value of a depth token such as `1.4M`.
double memoryDepthValue(String depth) {
  final match = RegExp(
    r'^([0-9]+(?:\.[0-9]+)?)([KkMm]?)$',
  ).firstMatch(depth.trim());
  if (match == null) return 0;
  final number = double.tryParse(match.group(1)!) ?? 0;
  final multiplier = switch (match.group(2)?.toUpperCase()) {
    'K' => 1e3,
    'M' => 1e6,
    _ => 1.0,
  };
  return number * multiplier;
}

String? _memoryDepthFromValue(double value) {
  for (final token in <String>[
    ...interleavedMemoryDepths,
    ...nonInterleavedMemoryDepths,
  ]) {
    final expected = memoryDepthValue(token);
    if (expected > 0 && (expected - value).abs() <= expected * 0.01) {
      return token;
    }
  }
  return null;
}

/// SCPI commands for [settings], in apply order.
///
/// `MSIZ` reconfigures the acquisition and resets `ACQW` to the front-panel
/// mode, so the acquisition mode is always written last. `AVGA` also switches
/// the scope to Average mode and is only used for Average. The settle time
/// after `MSIZ` is handled by the driver.
List<String> buildAcquisitionCommands(AcquisitionSettings settings) {
  final commands = <String>[
    'MSIZ ${settings.memoryDepth}',
    'SXSA ${settings.interpolation.scpiToken}',
  ];
  if (settings.mode == AcquisitionMode.average) {
    commands.add('AVGA ${settings.averageCount}');
    commands.add('ACQW AVERAGE,${settings.averageCount}');
  } else {
    commands.add('ACQW ${settings.mode.scpiToken}');
  }
  return commands;
}
