/// Detection and catalog of additional sweep measurements.
///
/// The AudioAgent and the planner normalizer use the same wording rules, so a
/// request such as "gain and THD" always requests the same predefined values
/// regardless of whether the caller reads the original user text or an
/// approved plan step.
library;

/// Stable keys of the values a sweep can measure at every point.
///
/// They match the host Bode metric catalog and the audio tool schema.
const List<String> sweepMeasurementKeys = <String>[
  'vinVpp',
  'vinVrms',
  'vinDcV',
  'voutVpp',
  'voutVrms',
  'voutDcV',
  'gainDb',
  'gainLinear',
  'phaseDeg',
  'delaySeconds',
  'thdPercent',
  'vinThdPercent',
  'thdPlusNoisePercent',
  'snrDb',
  'sinadDb',
  'crestFactor',
  'fundamentalHz',
  'voutVppRmsRatio',
];

final RegExp _thdHint = RegExp(
  r'\b(thd(?:\s*\+\s*n)?|klirr(?:faktor)?|verzerrung|distortion|sinad|'
  r'oberwelle(?:n)?|harmonisch(?:e|en)?|harmonic(?:s)?)\b',
  caseSensitive: false,
);
final RegExp _thdPlusNoiseHint = RegExp(
  r'thd\s*\+\s*n|thd\+n',
  caseSensitive: false,
);
final RegExp _snrHint = RegExp(
  r'\b(snr|signal[- ]to[- ]noise)\b',
  caseSensitive: false,
);
final RegExp _sinadHint = RegExp(r'\b(sinad|sndr)\b', caseSensitive: false);
final RegExp _crestHint = RegExp(
  r'\b(crest|scheitelfaktor)\b',
  caseSensitive: false,
);
final RegExp _dcHint = RegExp(
  r'\b(dc|gleichspannung|offset)\b',
  caseSensitive: false,
);
final RegExp _vppHint = RegExp(
  r'\b(vpp|spitze[- ]?spitze)\b',
  caseSensitive: false,
);
final RegExp _rmsHint = RegExp(r'\b(rms|effektivwert)\b', caseSensitive: false);
final RegExp _phaseHint = RegExp(
  r'\b(phase|phasenverschiebung)\b',
  caseSensitive: false,
);
final RegExp _fundamentalHint = RegExp(
  r'(grundfrequenz|fundamental)',
  caseSensitive: false,
);
final RegExp _gainHint = RegExp(
  r'\b(gain|verst(?:ä|ae)rkung)\b',
  caseSensitive: false,
);

/// Returns the predefined measurement keys named by [text].
///
/// Explicit keys such as `thdPercent` or `snrDb` are recognized as well as
/// natural wording in English and German.
Set<String> detectSweepMeasurements(String text) {
  final result = <String>{};
  for (final key in sweepMeasurementKeys) {
    if (RegExp(
      r'\b' + RegExp.escape(key) + r'\b',
      caseSensitive: false,
    ).hasMatch(text)) {
      result.add(key);
    }
  }
  if (_thdHint.hasMatch(text)) result.add('thdPercent');
  if (_thdPlusNoiseHint.hasMatch(text)) {
    result.add('thdPlusNoisePercent');
  }
  if (_snrHint.hasMatch(text)) result.add('snrDb');
  if (_sinadHint.hasMatch(text)) result.add('sinadDb');
  if (_crestHint.hasMatch(text)) result.add('crestFactor');
  if (_dcHint.hasMatch(text)) {
    result.addAll(<String>['vinDcV', 'voutDcV']);
  }
  if (_vppHint.hasMatch(text)) {
    result.addAll(<String>['vinVpp', 'voutVpp']);
  }
  if (_rmsHint.hasMatch(text)) {
    result.addAll(<String>['vinVrms', 'voutVrms']);
  }
  if (_phaseHint.hasMatch(text)) result.add('phaseDeg');
  if (_fundamentalHint.hasMatch(text)) result.add('fundamentalHz');
  if (_gainHint.hasMatch(text)) {
    result.addAll(<String>['gainDb', 'gainLinear']);
  }
  return result;
}
