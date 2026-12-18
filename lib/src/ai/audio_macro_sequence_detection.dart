/// Detects explicit multi-metric measurement sequences that must use the
/// Macro Agent instead of the level series or manual audio tools.
library;

import 'sweep_measurement_detection.dart';

/// Metrics the AudioAgent macro plan can measure per point.
const Set<String> macroSequenceSupportedMetrics = <String>{
  'gainDb',
  'gainLinear',
  'phaseDeg',
  'delaySeconds',
  'thdPercent',
  'vinThdPercent',
  'thdPlusNoisePercent',
  'sinadDb',
  'snrDb',
  'vinVpp',
  'voutVpp',
  'vinVrms',
  'voutVrms',
  'vinDcV',
  'voutDcV',
  'crestFactor',
  'fundamentalHz',
};

/// Metrics that are only handled by the Bode sweep or a dedicated tool.
///
/// A request that also names one of these is not forced onto the macro path.
const Set<String> macroSequenceUnsupportedMetrics = <String>{'voutVppRmsRatio'};

/// Wording that identifies a host-managed sweep or a focused Bode question.
///
/// Those requests belong to `analyze_frequency_sweep`,
/// `measure_amplitude_sweep` or the focused sweep tools, even when they name
/// several frequencies or metrics. The macro path owns explicit point lists,
/// not continuous responses or compression sweeps.
final RegExp _managedSweepHint = RegExp(
  r'(?:'
  r'\bfrequency[-\s]+(?:response|sweep)s?\b|'
  r'\bfrequenzgang\b|'
  r'\bfrequenzantwort\b|'
  r'\bfrequenz[-\s]?(?:gang|antwort)\b|'
  r'\bfrequenz[-\s]?sweep\b|'
  r'\bbode\b|'
  r'\bamplitude[- ]?sweep\b|'
  r'\bamplituden[- ]?sweep\b|'
  r'\blevel[- ]?sweep\b|'
  r'\bpegel[- ]?sweep\b|'
  r'\bcompression(?:\s+point)?\b|'
  r'\bkompression\b|'
  r'\bgain\s+variation\b|'
  r'\bverst(?:ä|ae)rkungsvariation\b|'
  r'\b(?:gain|thd|level)\s+(?:versus|vs\.?|over)\s+level\b|'
  r'\b(?:gain|thd|pegel)\s+(?:über|ueber)\s+pegel\b|'
  r'\bq\b|'
  r'\bgüte\b|'
  r'\bguete\b|'
  r'\bbandwidth\b|'
  r'\bbandbreite\b|'
  r'\bgroup\s+delay\b|'
  r'\bgruppenlaufzeit\b|'
  r'\bphase\s+response\b|'
  r'\bphasengang\b|'
  r'\bunity\s+crossover\b'
  r')',
  caseSensitive: false,
);

/// Plain THD wording, excluding THD+N which is counted as its own metric.
final RegExp _plainThdHint = RegExp(
  r'(?:'
  r'\bthd\b(?!\s*\+)|'
  r'\bthdpercent\b|'
  r'\bklirr(?:faktor)?\b|'
  r'\bverzerrung\b|'
  r'\bdistortion\b|'
  r'\boberwelle(?:n)?\b|'
  r'\bharmonisch(?:e|en)?\b|'
  r'\bharmonic(?:s)?\b'
  r')',
  caseSensitive: false,
);

/// Whether [text] asks for at least two distinct logical metrics at every
/// point of an explicit frequency or amplitude sequence.
///
/// The check is deliberately deterministic and counts user-level metrics, not
/// schema aliases. For example, `gain` maps to both `gainDb` and `gainLinear`,
/// and `THD+N` maps to both `thdPercent` and `thdPlusNoisePercent`; neither is
/// two requested metrics. Level-only frequency lists stay with
/// `measure_frequency_series`, and continuous Bode or compression sweeps stay
/// with their host-managed sweep tools.
bool shouldForceMacroSequence(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return false;
  if (_managedSweepHint.hasMatch(trimmed)) return false;

  final detected = detectSweepMeasurements(trimmed);
  if (detected.any(macroSequenceUnsupportedMetrics.contains)) return false;

  final metrics = _logicalMetrics(trimmed, detected);
  if (metrics.length < 2) return false;

  final lower = trimmed.toLowerCase();
  final frequencies = _distinctValues(
    lower,
    RegExp(r'\b\d+(?:[.,]\d+)?\s*(?:hz|khz|mhz)\b'),
  );
  final amplitudes = _distinctValues(
    lower,
    RegExp(r'\b\d+(?:[.,]\d+)?\s*(?:vpp|vrms)\b'),
  );
  if (frequencies.length < 2 && amplitudes.length < 2) return false;

  final levelOnly = metrics.every(_levelMetrics.contains);
  if (frequencies.length >= 2 && amplitudes.length < 2 && levelOnly) {
    return false;
  }
  return true;
}

const Set<String> _levelMetrics = <String>{'level_vpp', 'level_rms'};

Set<String> _logicalMetrics(String text, Set<String> detected) {
  final metrics = <String>{};
  if (detected.contains('gainDb') || detected.contains('gainLinear')) {
    metrics.add('gain');
  }
  if (detected.contains('phaseDeg')) metrics.add('phase');
  if (detected.contains('delaySeconds')) metrics.add('delay');
  if (detected.contains('thdPlusNoisePercent')) {
    metrics.add('thd_n');
  }
  if (detected.contains('vinThdPercent')) metrics.add('input_thd');
  if (_plainThdHint.hasMatch(text)) {
    metrics.add('thd');
  }
  if (detected.contains('sinadDb')) metrics.add('sinad');
  if (detected.contains('snrDb')) metrics.add('snr');
  if (detected.contains('vinVpp') || detected.contains('voutVpp')) {
    metrics.add('level_vpp');
  }
  if (detected.contains('vinVrms') || detected.contains('voutVrms')) {
    metrics.add('level_rms');
  }
  if (detected.contains('crestFactor')) metrics.add('crest');
  if (detected.contains('vinDcV') || detected.contains('voutDcV')) {
    metrics.add('dc');
  }
  if (detected.contains('fundamentalHz')) metrics.add('fundamental');
  return metrics;
}

Set<String> _distinctValues(String text, RegExp pattern) => <String>{
  for (final match in pattern.allMatches(text))
    match.group(0)!.replaceAll(RegExp(r'\s+'), '').replaceAll(',', '.'),
};
