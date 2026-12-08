/// Native per-channel settings for the SDS1000X-E.
///
/// Covers coupling, probe attenuation, the 20 MHz bandwidth limit, invert,
/// V/A unit, channel skew and a fine V/div value. Every setter has a matching
/// query; the response formats are documented in the instrument QA reference.
library;

import 'vertical_scale.dart';

/// Input coupling of an analog channel.
enum ChannelCoupling {
  dc('D1M', 'DC'),
  ac('A1M', 'AC'),
  ground('GND', 'GND');

  const ChannelCoupling(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static ChannelCoupling? fromToken(String token) {
    final normalized = token.trim().toUpperCase();
    for (final coupling in ChannelCoupling.values) {
      if (coupling.scpiToken == normalized) return coupling;
    }
    return null;
  }
}

/// Amplitude unit of an analog channel.
enum ChannelUnit {
  volts('V', 'V'),
  amperes('A', 'A');

  const ChannelUnit(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static ChannelUnit? fromToken(String token) {
    switch (token.trim().toUpperCase()) {
      case 'V':
        return ChannelUnit.volts;
      case 'A':
        return ChannelUnit.amperes;
    }
    return null;
  }
}

/// Probe attenuation factors accepted by the firmware.
const List<double> probeAttenuations = <double>[
  0.1,
  0.2,
  0.5,
  1,
  2,
  5,
  10,
  20,
  50,
  100,
  200,
  500,
  1000,
  2000,
  5000,
  10000,
];

/// Largest channel skew in seconds (±100 ns).
const double channelSkewLimitSeconds = 100e-9;

/// One channel configuration.
class ChannelSettings {
  const ChannelSettings({
    required this.channel,
    required this.coupling,
    required this.probeAttenuation,
    required this.bandwidthLimit,
    required this.invert,
    required this.unit,
    required this.skewSeconds,
    required this.vdiv,
  });

  /// Analog channel number 1–4.
  final int channel;

  final ChannelCoupling coupling;
  final double probeAttenuation;

  /// 20 MHz bandwidth limit on.
  final bool bandwidthLimit;

  final bool invert;
  final ChannelUnit unit;

  /// Channel-to-channel deskew in seconds, ±100 ns.
  final double skewSeconds;

  /// Vertical sensitivity in V/div (fine values allowed).
  final double vdiv;
}

/// State read from one channel.
class ChannelSnapshot {
  const ChannelSnapshot({
    required this.settings,
    this.warnings = const <String>[],
  });

  final ChannelSettings settings;
  final List<String> warnings;
}

/// Result of an apply operation.
class ChannelApplyResult {
  const ChannelApplyResult({
    required this.snapshot,
    this.errors = const <String>[],
    this.warnings = const <String>[],
  });

  final ChannelSnapshot snapshot;
  final List<String> errors;
  final List<String> warnings;
}

/// Parses `C1:CPL D1M`, `C1:CPL A1M` and `C1:CPL GND`.
ChannelCoupling? parseCouplingResponse(String raw) {
  final match = RegExp(
    r'\b(A1M|D1M|GND)\b',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  return ChannelCoupling.fromToken(match.group(1)!);
}

/// Parses `C1:ATTN 10` (and any other numeric attenuation).
double? parseAttenuationResponse(String raw) => _lastNumber(raw);

/// Parses the channel mode from `BWL C1,ON,C2,ON,C3,OFF,C4,OFF`.
bool? parseBandwidthLimitResponse(String raw, int channel) {
  final match = RegExp(
    'C$channel\\s*,\\s*(ON|OFF)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  return match.group(1)!.toUpperCase() == 'ON';
}

/// Parses `C1:INVS ON` and `C1:INVS OFF`.
bool? parseInvertResponse(String raw) {
  final match = RegExp(r'\b(ON|OFF)\b', caseSensitive: false).firstMatch(raw);
  if (match == null) return null;
  return match.group(1)!.toUpperCase() == 'ON';
}

/// Parses `C1:UNIT V` and `C1:UNIT A`.
ChannelUnit? parseUnitResponse(String raw) {
  final match = RegExp(
    r'\bUNIT\s+(V|A)\b',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  return ChannelUnit.fromToken(match.group(1)!);
}

/// Parses `C1:SKEW 1.00E-07S` and returns seconds.
double? parseSkewResponse(String raw) => _lastNumber(raw);

/// Parses a V/div response such as `C1:VDIV 6.80E-01V`.
double? parseVdivResponse(String raw) => _lastNumber(raw);

/// Validation message for [settings], or null when they are valid.
String? validateChannelSettings(ChannelSettings settings) {
  if (settings.channel < 1 || settings.channel > 4) {
    return 'The channel must be between 1 and 4.';
  }
  final probeValid = probeAttenuations.any(
    (value) => (value - settings.probeAttenuation).abs() < 1e-9,
  );
  if (!probeValid) {
    return 'The probe attenuation must be one of '
        '${probeAttenuations.join(', ')}.';
  }
  if (!settings.vdiv.isFinite ||
      settings.vdiv < minimumVdiv ||
      settings.vdiv > maximumVdiv) {
    return 'The vertical scale must be between '
        '${minimumVdiv * 1000} mV/div and $maximumVdiv V/div.';
  }
  if (!settings.skewSeconds.isFinite ||
      settings.skewSeconds.abs() > channelSkewLimitSeconds) {
    return 'The channel skew must be between -100 ns and +100 ns.';
  }
  return null;
}

/// SCPI commands for [settings], in apply order.
///
/// Probe attenuation comes first because it changes the V/div reference; the
/// fine V/div follows the other channel settings.
List<String> buildChannelCommands(ChannelSettings settings) {
  final channel = settings.channel;
  final bandwidth = settings.bandwidthLimit ? 'ON' : 'OFF';
  final invert = settings.invert ? 'ON' : 'OFF';
  return <String>[
    'C$channel:ATTN ${_formatProbe(settings.probeAttenuation)}',
    'C$channel:CPL ${settings.coupling.scpiToken}',
    'BWL C$channel,$bandwidth',
    'C$channel:INVS $invert',
    'C$channel:UNIT ${settings.unit.scpiToken}',
    'C$channel:SKEW ${_formatExponential(settings.skewSeconds)}S',
    'C$channel:VDIV ${_formatExponential(settings.vdiv)}V',
  ];
}

String _formatProbe(double value) =>
    value == value.roundToDouble() ? value.toStringAsFixed(0) : '$value';

String _formatExponential(double value) =>
    value.toStringAsExponential(6).replaceAll('e', 'E');

double? _lastNumber(String raw) {
  final matches = RegExp(r'[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?').allMatches(raw);
  if (matches.isEmpty) return null;
  final value = double.tryParse(matches.last.group(0)!);
  return value == null || !value.isFinite ? null : value;
}
