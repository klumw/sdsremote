/// Detects explicit multi-metric measurement sequences that must use the
/// Macro Agent instead of the level series or manual audio tools.
library;

import 'sweep_measurement_detection.dart';

/// Metrics the AudioAgent macro plan can measure per point.
const Set<String> macroSequenceSupportedMetrics = <String>{
  'gainDb',
  'gainLinear',
  'thdPercent',
  'thdPlusNoisePercent',
  'sinadDb',
  'snrDb',
  'vinVpp',
  'voutVpp',
  'vinVrms',
  'voutVrms',
  'fundamentalHz',
};

/// Metrics that are only handled by the Bode sweep or a dedicated tool.
///
/// A request that also names one of these is not forced onto the macro path.
const Set<String> macroSequenceUnsupportedMetrics = <String>{
  'phaseDeg',
  'delaySeconds',
  'crestFactor',
  'vinDcV',
  'voutDcV',
  'vinThdPercent',
  'voutVppRmsRatio',
};

/// Whether [text] asks for at least two macro-capable metrics at every point
/// of an explicit frequency or amplitude sequence.
///
/// The check is deliberately deterministic: it does not replace the model's
/// routing, but it lets the AudioAgent block the level series and the manual
/// SCPI fallback when the request clearly needs the macro path.
bool shouldForceMacroSequence(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;

  final detected = detectSweepMeasurements(trimmed);
  final supported = detected
      .where(macroSequenceSupportedMetrics.contains)
      .toSet();
  if (supported.length < 2) return false;
  if (detected.any(macroSequenceUnsupportedMetrics.contains)) return false;

  final lower = trimmed.toLowerCase();
  final frequencies = _distinctValues(
    lower,
    RegExp(r'\b\d+(?:[.,]\d+)?\s*(?:hz|khz|mhz)\b'),
  );
  final amplitudes = _distinctValues(
    lower,
    RegExp(r'\b\d+(?:[.,]\d+)?\s*(?:vpp|vrms)\b'),
  );
  return frequencies.length >= 2 || amplitudes.length >= 2;
}

Set<String> _distinctValues(String text, RegExp pattern) => <String>{
  for (final match in pattern.allMatches(text))
    match.group(0)!.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.'),
};
