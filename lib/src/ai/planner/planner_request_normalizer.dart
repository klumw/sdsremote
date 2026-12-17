/// Deterministic extraction of a stated -3 dB corner frequency and of a stated
/// frequency sweep range.
///
/// The PlannerAgent model is supposed to fill `knownParameters`, but the
/// small/fast models sometimes omit a clearly stated cutoff or select a
/// single-frequency recipe for a request that covers a range. This pass reads
/// the original request text and fills the sweep parameters, so the planner
/// measures the stated range instead of asking for a fixed frequency.
library;

import 'dart:math' as math;

import '../sweep_measurement_detection.dart';
import 'models/frequency_spec.dart';
import 'models/input_form.dart';
import 'models/measurement_request.dart';
import 'planner_config.dart';

/// Wording that marks a request as a cutoff/corner-frequency measurement.
final RegExp _cornerHint = RegExp(
  r'(-?\s*3\s*db|-?\s*db\s*(?:punkt|point)|eckfrequenz|grenzfrequenz|'
  r'cutoff|corner|tiefpass|low[- ]?pass)',
  caseSensitive: false,
);

/// "1 kHz to 2 kHz" / "1 kHz - 2 kHz".
final RegExp _rangeWithBothUnits = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)\s*(?:-|–|—|bis|to|and|und)\s*'
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

/// "1-2 kHz" / "1 bis 2 kHz" (shared unit).
final RegExp _rangeWithSharedUnit = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(?:-|–|—|bis|to|and|und)\s*'
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

/// "bei 1 kHz" / "at 1 kHz" / "around 1 kHz".
final RegExp _singleWithContext = RegExp(
  r'(?:bei|at|around|etwa|ca\.?|approximately|near)\s+'
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

/// Returns [request] with a stated sweep range or corner filled when missing.
///
/// A stated frequency range ("1000-2000 Hz", "1 kHz bis 2 kHz") is used
/// literally as the sweep start and stop. A single frequency with context
/// ("at about 1 kHz") becomes the expected corner, from which the planner
/// derives a decade-wide sweep. Explicit start/stop values always win.
MeasurementRequest enrichStatedCornerFrequency(
  MeasurementRequest request,
  String originalText,
) {
  if (!request.measurements.contains('audio.frequency_response')) {
    return request;
  }

  final known = Map<String, Object?>.of(request.knownParameters);
  var changed = false;

  // The gain recipe uses outputChannel; the frequency-response recipe uses
  // channel. Map the former when the model picked the wrong recipe keys.
  if (!known.containsKey(PlannerKeys.channel) &&
      known.containsKey('outputChannel')) {
    known[PlannerKeys.channel] = known['outputChannel'];
    changed = true;
  }

  if (known.containsKey(PlannerKeys.startFrequencyHz) ||
      known.containsKey(PlannerKeys.stopFrequencyHz) ||
      known.containsKey(PlannerKeys.expectedCornerFrequencyHz)) {
    return changed ? request.merged(knownParameters: known) : request;
  }

  final text = '$originalText ${request.goal}';
  final range = _parseRange(text);
  if (range != null) {
    known[PlannerKeys.startFrequencyHz] = range.start;
    known[PlannerKeys.stopFrequencyHz] = range.stop;
    return request.merged(knownParameters: known);
  }

  if (!_cornerHint.hasMatch(text)) {
    return changed ? request.merged(knownParameters: known) : request;
  }
  final single = _singleWithContext.firstMatch(text);
  if (single == null) {
    return changed ? request.merged(knownParameters: known) : request;
  }
  final corner = _parseValue(single.group(1)!) * _multiplier(single.group(2)!);
  if (!corner.isFinite || corner <= 0) {
    return changed ? request.merged(knownParameters: known) : request;
  }
  known[PlannerKeys.expectedCornerFrequencyHz] = corner;
  return request.merged(knownParameters: known);
}

/// Wording for a stated number of sweep points.
final RegExp _stepCountPattern = RegExp(
  r'(\d{1,2})\s*(?:stufen|stufe|schritten|schritte|schritt|'
  r'messpunkten|messpunkte|messpunkt|punkten|punkte|punkt|'
  r'steps|step|points|point)',
  caseSensitive: false,
);

/// Recipes that measure one level per explicit frequency.
const Set<String> _frequencySeriesRecipes = <String>{
  'audio.frequency_series',
  'audio.attenuation_series',
  'digital.frequency_series',
};

/// Recipes that still need a fixed frequency when another recipe sweeps.
const Set<String> _fixedFrequencyRecipes = <String>{'audio.crosstalk'};

/// Wording that asks for distortion alongside a sweep.
final RegExp _thdHint = RegExp(
  r'\b(thd(?:\s*\+\s*n)?|klirr(?:faktor)?|verzerrung|distortion|sinad|'
  r'oberwelle(?:n)?|harmonisch(?:e|en)?|harmonic(?:s)?)\b',
  caseSensitive: false,
);

/// Replaces a single-frequency gain recipe with the frequency sweep and fills
/// the sweep bounds when the original request states a frequency range.
///
/// A stated range ("100 Hz to 25 kHz", "over the range", "in 10 steps") is a
/// sweep. The gain recipe `audio.gain` is replaced by
/// `audio.frequency_response`; series recipes receive a frequency list that
/// merges explicit frequencies with the generated range points. A fixed
/// frequency that contradicts the range is removed, and the step count becomes
/// `pointCount` or the series length.
MeasurementRequest applyStatedFrequencyRange(
  MeasurementRequest request,
  String originalText,
) {
  final known = Map<String, Object?>.of(request.knownParameters);
  final measurements = List<String>.of(request.measurements);
  final text = '$originalText ${request.goal}';
  final textSeriesRange = _parseSeriesRange(text);
  final seriesRequested = measurements.any(_frequencySeriesRecipes.contains);
  final ({double start, double stop})? range;
  if (seriesRequested) {
    final knownRange = _knownFrequencyRange(known);
    range =
        knownRange ??
        (textSeriesRange == null
            ? null
            : (start: textSeriesRange.start, stop: textSeriesRange.stop));
  } else {
    range = _statedFrequencyRange(known, text);
  }
  final steps = _statedPointCount(known, text);
  final hasSweepRecipe =
      measurements.contains('audio.frequency_response') ||
      measurements.any(_frequencySeriesRecipes.contains);
  var changed = false;

  // The gain recipe uses outputChannel; the sweep recipe uses channel.
  if (!known.containsKey(PlannerKeys.channel) &&
      known.containsKey('outputChannel')) {
    known[PlannerKeys.channel] = known['outputChannel'];
    changed = true;
  }

  if (range != null) {
    final thdRequested = _thdHint.hasMatch(text);
    if (thdRequested && !measurements.contains('audio.frequency_response')) {
      measurements.add('audio.frequency_response');
      changed = true;
    }
    if (thdRequested) {
      if (!known.containsKey('measureThd')) {
        known['measureThd'] = true;
        changed = true;
      }
      final before = measurements.length;
      measurements.removeWhere(
        (id) =>
            id == 'audio.thdn_sinad' ||
            id == 'audio.thd' ||
            // A stated range is measured by the sweep recipe. Keeping the
            // per-frequency THD sequence would add one extra step per
            // frequency and repeat the whole sweep for every point.
            id == 'audio.thd_frequency_series',
      );
      if (measurements.length != before) changed = true;
    }
    if (measurements.contains('audio.gain')) {
      measurements.remove('audio.gain');
      if (!measurements.contains('audio.frequency_response')) {
        measurements.add('audio.frequency_response');
      }
      changed = true;
    }
    if (measurements.contains('audio.frequency_response')) {
      if (!known.containsKey(PlannerKeys.startFrequencyHz)) {
        known[PlannerKeys.startFrequencyHz] = range.start;
        changed = true;
      }
      if (!known.containsKey(PlannerKeys.stopFrequencyHz)) {
        known[PlannerKeys.stopFrequencyHz] = range.stop;
        changed = true;
      }
      if (steps != null && !known.containsKey(PlannerKeys.pointCount)) {
        known[PlannerKeys.pointCount] = steps;
        changed = true;
      }
      // A fixed frequency from the replaced gain recipe contradicts the sweep.
      if (!measurements.any(_fixedFrequencyRecipes.contains) &&
          known.remove(PlannerKeys.frequencyHz) != null) {
        changed = true;
      }
    }
  } else if (hasSweepRecipe &&
      steps != null &&
      !known.containsKey(PlannerKeys.pointCount)) {
    known[PlannerKeys.pointCount] = steps;
    changed = true;
  }

  if (measurements.any(_frequencySeriesRecipes.contains)) {
    final frequencies = _combinedSeriesFrequencies(
      known: known,
      text: text,
      range: range,
      steps: steps,
      textRange: textSeriesRange,
    );
    if (frequencies != null) {
      known[PlannerKeys.frequenciesHz] = frequencies;
      changed = true;
    }
  }

  if (hasSweepRecipe || measurements.contains('audio.frequency_response')) {
    for (final key in const <String>['steps', 'stepCount', 'stepSpacing']) {
      if (known.remove(key) != null) changed = true;
    }
  }

  // Carry every extra value named by the request into the approved plan, so
  // the AudioAgent measures the complete set at each sweep point.
  if (measurements.contains('audio.frequency_response')) {
    final requestedMetrics = detectSweepMeasurements(text);
    if (requestedMetrics.isNotEmpty) {
      known['sweepMeasurements'] = requestedMetrics.toList()..sort();
      changed = true;
    }
  }

  if (!changed) return request;
  return MeasurementRequest(
    goal: request.goal,
    measurements: List<String>.unmodifiable(measurements),
    knownParameters: known,
    safetyHints: request.safetyHints,
    classification: request.classification,
    stateRef: request.stateRef,
    answers: request.answers,
  );
}

/// "0.1 Vpp to 10 Vpp" / "100 mV bis 2 V".
final RegExp _voltageRangeBothUnits = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(mv|v)\s*(?:pp)?\s*(?:-|–|—|bis|to|and|und)\s*'
  r'(\d+(?:[.,]\d+)?)\s*(mv|v)\s*(?:pp)?',
  caseSensitive: false,
);

/// "1-10 Vpp" / "1 bis 10 V" (shared unit).
final RegExp _voltageRangeSharedUnit = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(?:-|–|—|bis|to|and|und)\s*'
  r'(\d+(?:[.,]\d+)?)\s*(mv|v)\s*(?:pp)?',
  caseSensitive: false,
);

/// Fills the stated amplitude range and fixed frequency of an amplitude sweep.
///
/// The PlannerAgent model is supposed to fill `knownParameters`, but a small
/// model can omit a clearly stated Vpp range. This pass reads the original
/// request text so the sweep keeps the requested start and stop amplitude
/// instead of asking for a single amplitude.
MeasurementRequest applyStatedAmplitudeRange(
  MeasurementRequest request,
  String originalText,
) {
  if (!request.measurements.contains('audio.amplitude_sweep')) {
    return request;
  }
  final known = Map<String, Object?>.of(request.knownParameters);
  final text = '$originalText ${request.goal}';
  var changed = false;

  final range = _parseVoltageRange(text);
  if (range != null) {
    if (!known.containsKey(PlannerKeys.startAmplitudeVpp)) {
      known[PlannerKeys.startAmplitudeVpp] = range.start;
      changed = true;
    }
    if (!known.containsKey(PlannerKeys.stopAmplitudeVpp)) {
      known[PlannerKeys.stopAmplitudeVpp] = range.stop;
      changed = true;
    }
  }

  final steps = _statedPointCount(known, text);
  if (steps != null && !known.containsKey(PlannerKeys.pointCount)) {
    known[PlannerKeys.pointCount] = steps;
    changed = true;
  }

  if (_thdHint.hasMatch(text)) {
    if (!known.containsKey('measureThd')) {
      known['measureThd'] = true;
      changed = true;
    }
    final metrics = detectSweepMeasurements(text);
    if (metrics.isNotEmpty && !known.containsKey('sweepMeasurements')) {
      known['sweepMeasurements'] = metrics.toList()..sort();
      changed = true;
    }
  }

  if (!known.containsKey(PlannerKeys.frequencyHz)) {
    final single = _singleWithContext.firstMatch(text);
    if (single != null) {
      final frequency =
          _parseValue(single.group(1)!) * _multiplier(single.group(2)!);
      if (frequency.isFinite && frequency > 0) {
        known[PlannerKeys.frequencyHz] = frequency;
        changed = true;
      }
    }
  }

  if (!changed) return request;
  return MeasurementRequest(
    goal: request.goal,
    measurements: request.measurements,
    knownParameters: known,
    safetyHints: request.safetyHints,
    classification: request.classification,
    stateRef: request.stateRef,
    answers: request.answers,
  );
}

({double start, double stop})? _parseVoltageRange(String text) {
  final bothUnits = _voltageRangeBothUnits.firstMatch(text);
  if (bothUnits != null) {
    final first =
        _parseValue(bothUnits.group(1)!) *
        _voltageMultiplier(bothUnits.group(2)!);
    final second =
        _parseValue(bothUnits.group(3)!) *
        _voltageMultiplier(bothUnits.group(4)!);
    return (start: math.min(first, second), stop: math.max(first, second));
  }
  final sharedUnit = _voltageRangeSharedUnit.firstMatch(text);
  if (sharedUnit != null) {
    final unit = _voltageMultiplier(sharedUnit.group(3)!);
    final first = _parseValue(sharedUnit.group(1)!) * unit;
    final second = _parseValue(sharedUnit.group(2)!) * unit;
    return (start: math.min(first, second), stop: math.max(first, second));
  }
  return null;
}

double _voltageMultiplier(String unit) => unit.toLowerCase() == 'mv' ? 1e-3 : 1;

/// Explicit amplitude list with one repeated unit:
/// "0.1 V, 0.2 V, 0.3 Vpp".
final RegExp _repeatedUnitAmplitudeList = RegExp(
  r'(\d+(?:[.,]\d+)?\s*(?:mv|v)\s*(?:pp)?(?:\s*(?:,|;|/|\bund\b|\band\b)\s*'
  r'\d+(?:[.,]\d+)?\s*(?:mv|v)\s*(?:pp)?)+)',
  caseSensitive: false,
);

/// Explicit amplitude list with one shared unit: "0.1, 0.2, 0.3 Vpp".
final RegExp _sharedUnitAmplitudeList = RegExp(
  r'(\d+(?:[.,]\d+)?(?:\s*(?:,|;|/|\bund\b|\band\b)\s*\d+(?:[.,]\d+)?)+)'
  r'\s*(mv|v)\s*(?:pp)?',
  caseSensitive: false,
);

final RegExp _frequencyToken = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

/// A frequency range ("1 kHz to 2 kHz") is a sweep, not a fixed point.
final RegExp _frequencyRangeHint = RegExp(
  r'\d+(?:[.,]\d+)?\s*(?:hz|khz|mhz)\s*(?:-|–|—|bis|to|and|und)\s*'
  r'\d+(?:[.,]\d+)?',
  caseSensitive: false,
);

/// Turns a stated THD measurement at several explicit amplitudes into one
/// sequence recipe.
///
/// The PlannerAgent model sometimes maps "THD at 22 kHz for 0.1, 0.2, 0.3 V"
/// to a single THD recipe and reports only the first amplitude. This pass
/// recognises the explicit amplitude list and selects
/// `audio.thd_amplitude_series`, so the plan contains one step per amplitude.
MeasurementRequest applyStatedThdAmplitudeSequence(
  MeasurementRequest request,
  String originalText,
) {
  final text = '$originalText ${request.goal}';
  if (!_thdHint.hasMatch(text)) return request;
  if (_frequencyRangeHint.hasMatch(text)) return request;
  if (request.measurements.contains('audio.thd_frequency_series')) {
    return request;
  }
  if (_parseFrequencyList(text) != null) return request;
  final amplitudes = _parseAmplitudeList(text);
  if (amplitudes == null) return request;
  final frequency = _statedFixedFrequency(text);
  if (frequency == null) return request;

  final measurements = <String>[
    for (final id in request.measurements)
      if (!_isSupersededThdMeasurement(id)) id,
  ];
  if (!measurements.contains('audio.thd_amplitude_series')) {
    measurements.add('audio.thd_amplitude_series');
  }
  final known = Map<String, Object?>.of(request.knownParameters)
    ..[PlannerKeys.frequencyHz] = frequency
    ..[PlannerKeys.amplitudesVpp] = amplitudes
    ..remove(PlannerKeys.amplitudeVpp)
    ..remove(PlannerKeys.startAmplitudeVpp)
    ..remove(PlannerKeys.stopAmplitudeVpp);
  return MeasurementRequest(
    goal: request.goal,
    measurements: List<String>.unmodifiable(measurements),
    knownParameters: known,
    safetyHints: request.safetyHints,
    classification: request.classification,
    stateRef: request.stateRef,
    answers: request.answers,
  );
}

/// Explicit frequency list with one repeated unit:
/// "10 kHz, 12 kHz, 15 kHz und 20 kHz".
final RegExp _repeatedUnitFrequencyList = RegExp(
  r'(\d+(?:[.,]\d+)?\s*(?:hz|khz|mhz)(?:\s*(?:,|;|/|\bund\b|\band\b)\s*'
  r'\d+(?:[.,]\d+)?\s*(?:hz|khz|mhz))+)',
  caseSensitive: false,
);

/// Explicit frequency list with one shared unit:
/// "10, 12, 15 and 20 kHz".
final RegExp _sharedUnitFrequencyList = RegExp(
  r'(\d+(?:[.,]\d+)?(?:\s*(?:,|;|/|\bund\b|\band\b)\s*\d+(?:[.,]\d+)?)+)'
  r'\s*(hz|khz|mhz)',
  caseSensitive: false,
);

/// Turns a stated THD measurement at several explicit frequencies into one
/// sequence recipe.
///
/// The PlannerAgent model often maps "THD at 10, 12, 15 and 20 kHz" to the
/// level frequency series plus an uncatalogued "individual harmonics" id; the
/// pipeline then classifies the request and the AudioAgent measures only one
/// frequency. This pass recognises the explicit frequency list and selects
/// `audio.thd_frequency_series`, so the plan contains one step per frequency.
MeasurementRequest applyStatedThdFrequencySequence(
  MeasurementRequest request,
  String originalText,
) {
  final text = '$originalText ${request.goal}';
  if (!_thdHint.hasMatch(text)) return request;
  if (_parseAmplitudeList(text) != null) return request;
  final statedFrequencies = _parseFrequencyList(text);
  // A stated range is a sweep, not a sequence of single-frequency steps. Only
  // an explicit frequency list keeps the sequence recipe.
  if (statedFrequencies == null && _frequencyRangeHint.hasMatch(text)) {
    return request;
  }
  final frequencies =
      statedFrequencies ??
      _numberList(request.knownParameters[PlannerKeys.frequenciesHz]);
  if (frequencies == null || frequencies.length < 2) return request;

  final measurements = <String>[
    for (final id in request.measurements)
      if (!_isSupersededThdFrequencyMeasurement(id)) id,
  ];
  if (!measurements.contains('audio.thd_frequency_series')) {
    measurements.add('audio.thd_frequency_series');
  }
  final known = Map<String, Object?>.of(request.knownParameters)
    ..[PlannerKeys.frequenciesHz] = frequencies
    ..remove(PlannerKeys.frequencyHz)
    ..remove(PlannerKeys.startFrequencyHz)
    ..remove(PlannerKeys.stopFrequencyHz)
    ..remove(PlannerKeys.expectedCornerFrequencyHz)
    ..remove(PlannerKeys.pointCount);
  final knownAmplitude = _number(
    request.knownParameters[PlannerKeys.amplitudeVpp],
  );
  final amplitude =
      knownAmplitude ??
      _singleVoltage(originalText) ??
      _singleVoltage(request.goal);
  if (amplitude != null && amplitude.isFinite && amplitude > 0) {
    known[PlannerKeys.amplitudeVpp] = amplitude;
  }
  return MeasurementRequest(
    goal: request.goal,
    measurements: List<String>.unmodifiable(measurements),
    knownParameters: known,
    safetyHints: request.safetyHints,
    classification: request.classification,
    stateRef: request.stateRef,
    answers: request.answers,
  );
}

bool _isSupersededThdFrequencyMeasurement(String id) {
  if (id == 'audio.frequency_series' ||
      id == 'audio.frequency_response' ||
      id == 'audio.thdn_sinad' ||
      id == 'audio.thd' ||
      id == 'audio.gain' ||
      id == 'audio.amplitude_sweep' ||
      id == 'audio.thd_amplitude_series') {
    return true;
  }
  if (!id.startsWith('other:')) return false;
  final text = id.substring('other:'.length).toLowerCase();
  return text.contains('thd') ||
      text.contains('harmonic') ||
      text.contains('distortion') ||
      text.contains('klirr') ||
      text.contains('verzerr');
}

List<double>? _parseFrequencyList(String text) {
  final repeated = _repeatedUnitFrequencyList.firstMatch(text);
  if (repeated != null) {
    final values = _frequenciesFrom(repeated.group(1)!, sharedUnit: null);
    if (values != null && values.length >= 2) return values;
  }
  final shared = _sharedUnitFrequencyList.firstMatch(text);
  if (shared != null) {
    final values = _frequenciesFrom(
      shared.group(1)!,
      sharedUnit: shared.group(2)!,
    );
    if (values != null && values.length >= 2) return values;
  }
  return null;
}

List<double>? _frequenciesFrom(String text, {required String? sharedUnit}) {
  final tokens = text.split(
    RegExp(r'[,;/]|\bund\b|\band\b', caseSensitive: false),
  );
  final values = <double>[];
  for (final token in tokens) {
    final trimmed = token.trim();
    if (trimmed.isEmpty) continue;
    final match = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(hz|khz|mhz)?$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;
    final unit = match.group(2) ?? sharedUnit;
    if (unit == null) return null;
    final number = double.tryParse(match.group(1)!);
    if (number == null) return null;
    final value = number * _multiplier(unit);
    if (!value.isFinite || value <= 0) return null;
    values.add(value);
  }
  return values.isEmpty ? null : values;
}

double? _singleVoltage(String text) {
  final matches = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(mv|v)\s*(?:pp)?',
    caseSensitive: false,
  ).allMatches(text).toList();
  if (matches.length != 1) return null;
  final value =
      _parseValue(matches.single.group(1)!) *
      _voltageMultiplier(matches.single.group(2)!);
  return value.isFinite && value > 0 ? value : null;
}

double? _number(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim().replaceAll(',', '.'));
    return parsed != null && parsed.isFinite ? parsed : null;
  }
  return null;
}

List<double>? _numberList(Object? raw) {
  if (raw is! Iterable) return null;
  final values = <double>[];
  for (final entry in raw) {
    final value = _number(entry);
    if (value == null) return null;
    values.add(value);
  }
  return values.isEmpty ? null : values;
}

bool _isSupersededThdMeasurement(String id) {
  if (id == 'audio.thdn_sinad' ||
      id == 'audio.thd' ||
      id == 'audio.gain' ||
      id == 'audio.amplitude_sweep') {
    return true;
  }
  if (!id.startsWith('other:')) return false;
  final text = id.substring('other:'.length).toLowerCase();
  return text.contains('thd') ||
      text.contains('harmonic') ||
      text.contains('distortion') ||
      text.contains('klirr') ||
      text.contains('verzerr');
}

List<double>? _parseAmplitudeList(String text) {
  final repeated = _repeatedUnitAmplitudeList.firstMatch(text);
  if (repeated != null) {
    final values = _amplitudesFrom(repeated.group(1)!, sharedUnit: null);
    if (values != null && values.length >= 2) return values;
  }
  final shared = _sharedUnitAmplitudeList.firstMatch(text);
  if (shared != null) {
    final values = _amplitudesFrom(
      shared.group(1)!,
      sharedUnit: shared.group(2)!,
    );
    if (values != null && values.length >= 2) return values;
  }
  return null;
}

List<double>? _amplitudesFrom(String text, {required String? sharedUnit}) {
  final values = <double>[];
  final pattern = RegExp(
    r'(\d+(?:[.,]\d+)?)\s*(mv|v)?\s*(?:pp)?',
    caseSensitive: false,
  );
  for (final match in pattern.allMatches(text)) {
    final unit = match.group(2) ?? sharedUnit;
    if (unit == null) return null;
    final value = _parseValue(match.group(1)!) * _voltageMultiplier(unit);
    if (!value.isFinite || value <= 0) return null;
    values.add(value);
  }
  return values.isEmpty ? null : values;
}

double? _statedFixedFrequency(String text) {
  final single = _singleWithContext.firstMatch(text);
  if (single != null) {
    final value = _parseValue(single.group(1)!) * _multiplier(single.group(2)!);
    if (value.isFinite && value > 0) return value;
  }
  final matches = _frequencyToken.allMatches(text).toList();
  final values = <double>[];
  for (final match in matches) {
    final value = _parseValue(match.group(1)!) * _multiplier(match.group(2)!);
    if (value.isFinite && value > 0) values.add(value);
  }
  return values.length == 1 ? values.single : null;
}

({double start, double stop})? _statedFrequencyRange(
  Map<String, Object?> known,
  String text,
) {
  final start = _asDouble(known[PlannerKeys.startFrequencyHz]);
  final stop = _asDouble(known[PlannerKeys.stopFrequencyHz]);
  if (start != null &&
      stop != null &&
      start.isFinite &&
      stop.isFinite &&
      start > 0 &&
      stop > start) {
    return (start: start, stop: stop);
  }
  return _parseRange(text);
}

int? _statedPointCount(Map<String, Object?> known, String text) {
  final fromKnown =
      _asInt(known[PlannerKeys.pointCount]) ??
      _asInt(known['steps']) ??
      _asInt(known['stepCount']);
  if (fromKnown != null) return fromKnown.clamp(2, 50).toInt();
  final match = _stepCountPattern.firstMatch(text);
  if (match == null) return null;
  final value = int.tryParse(match.group(1)!);
  if (value == null) return null;
  return value.clamp(2, 50).toInt();
}

({double start, double stop})? _knownFrequencyRange(
  Map<String, Object?> known,
) {
  final start = _asDouble(known[PlannerKeys.startFrequencyHz]);
  final stop = _asDouble(known[PlannerKeys.stopFrequencyHz]);
  if (start != null &&
      stop != null &&
      start.isFinite &&
      stop.isFinite &&
      start > 0 &&
      stop > start) {
    return (start: start, stop: stop);
  }
  return null;
}

/// Frequency range patterns used for series requests.
///
/// A plain "und"/"and" between two frequencies is an explicit list, not a
/// range, unless it is part of "between ... and ..." or "zwischen ... und ...".
final RegExp _seriesRangeBothUnits = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)\s*'
  r'(?:-|–|—|bis(?:\s+zu)?|to|\.\.)\s*'
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

final RegExp _seriesRangeBothUnitsBetween = RegExp(
  r'(?:between|zwischen)\s+(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)\s+'
  r'(?:and|und)\s+(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

final RegExp _seriesRangeSharedUnit = RegExp(
  r'(\d+(?:[.,]\d+)?)\s*(?:-|–|—|bis(?:\s+zu)?|to|\.\.)\s*'
  r'(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

final RegExp _seriesRangeSharedUnitBetween = RegExp(
  r'(?:between|zwischen)\s+(\d+(?:[.,]\d+)?)\s+'
  r'(?:and|und)\s+(\d+(?:[.,]\d+)?)\s*(hz|khz|mhz)',
  caseSensitive: false,
);

({double start, double stop, int startIndex, int endIndex})? _parseSeriesRange(
  String text,
) {
  double? first;
  double? second;
  Match? matched;
  final both = _seriesRangeBothUnits.firstMatch(text);
  if (both != null) {
    first = _parseValue(both.group(1)!) * _multiplier(both.group(2)!);
    second = _parseValue(both.group(3)!) * _multiplier(both.group(4)!);
    matched = both;
  } else {
    final betweenBoth = _seriesRangeBothUnitsBetween.firstMatch(text);
    if (betweenBoth != null) {
      first =
          _parseValue(betweenBoth.group(1)!) *
          _multiplier(betweenBoth.group(2)!);
      second =
          _parseValue(betweenBoth.group(3)!) *
          _multiplier(betweenBoth.group(4)!);
      matched = betweenBoth;
    } else {
      final shared = _seriesRangeSharedUnit.firstMatch(text);
      if (shared != null) {
        final unit = _multiplier(shared.group(3)!);
        first = _parseValue(shared.group(1)!) * unit;
        second = _parseValue(shared.group(2)!) * unit;
        matched = shared;
      } else {
        final betweenShared = _seriesRangeSharedUnitBetween.firstMatch(text);
        if (betweenShared != null) {
          final unit = _multiplier(betweenShared.group(3)!);
          first = _parseValue(betweenShared.group(1)!) * unit;
          second = _parseValue(betweenShared.group(2)!) * unit;
          matched = betweenShared;
        }
      }
    }
  }
  if (matched == null || first == null || second == null) return null;
  if (!first.isFinite || !second.isFinite || first <= 0 || second <= 0) {
    return null;
  }
  final start = math.min(first, second);
  final stop = math.max(first, second);
  if (stop <= start) return null;
  return (
    start: start,
    stop: stop,
    startIndex: matched.start,
    endIndex: matched.end,
  );
}

List<double>? _combinedSeriesFrequencies({
  required Map<String, Object?> known,
  required String text,
  required ({double start, double stop})? range,
  required int? steps,
  required ({double start, double stop, int startIndex, int endIndex})?
  textRange,
}) {
  final knownList = _numberList(known[PlannerKeys.frequenciesHz]);
  final textExplicit = _explicitFrequenciesFromText(
    text,
    maskedSpans: <({int start, int end})>[
      if (textRange != null)
        (start: textRange.startIndex, end: textRange.endIndex),
      ..._stepCountSpans(text),
    ],
  );
  final explicit = <double>[];
  FrequencyRange? frequencyRange;
  if (range != null) {
    final count = (steps ?? 10).clamp(2, 50).toInt();
    final linear = _isLinearSpacing(known);
    frequencyRange = FrequencyRange(
      start: range.start,
      stop: range.stop,
      pointCount: count,
      linear: linear,
    );
    final generated = generateFrequencyRange(
      start: range.start,
      stop: range.stop,
      pointCount: count,
      linear: linear,
    );
    if (knownList != null && !_matchesRangePoints(knownList, generated)) {
      explicit.addAll(knownList);
    }
    explicit.addAll(textExplicit);
  } else {
    if (knownList != null) explicit.addAll(knownList);
    explicit.addAll(textExplicit);
  }
  if (explicit.isEmpty && frequencyRange == null) return null;
  final combined = combineFrequencyPoints(
    explicit,
    range: frequencyRange,
    defaultPointCount: 10,
  );
  return combined.isEmpty ? null : combined;
}

/// Whether [values] is the model's approximate copy of the generated range.
///
/// A model that expanded a declared range itself must not add rounded copies
/// as extra measurement points next to the deterministic range grid.
bool _matchesRangePoints(List<double> values, List<double> generated) {
  if (values.length != generated.length) return false;
  for (var index = 0; index < values.length; index++) {
    final expected = generated[index];
    final scale = math.max(1.0, expected.abs());
    if ((values[index] - expected).abs() > 1e-3 * scale) return false;
  }
  return true;
}

/// Extracts explicitly named frequencies outside already masked spans.
///
/// Range phrases and step-count phrases are masked by the caller before this
/// parser runs, so their endpoints and numbers cannot leak into the explicit
/// list.
List<double> _explicitFrequenciesFromText(
  String text, {
  required List<({int start, int end})> maskedSpans,
}) {
  if (text.trim().isEmpty) return const <double>[];
  final characters = text.split('');
  for (final span in maskedSpans) {
    final from = math.max(0, span.start);
    final to = math.min(characters.length, span.end);
    for (var index = from; index < to; index++) {
      characters[index] = ' ';
    }
  }
  final masked = characters.join();
  final values = <double>[];
  void add(double value) {
    if (!value.isFinite || value <= 0) return;
    if (values.any((existing) => frequenciesAreClose(existing, value))) return;
    values.add(value);
  }

  final parsedList = _parseFrequencyList(masked);
  if (parsedList != null) {
    for (final value in parsedList) {
      add(value);
    }
  }
  for (final match in _frequencyToken.allMatches(masked)) {
    add(_parseValue(match.group(1)!) * _multiplier(match.group(2)!));
  }
  return values;
}

Iterable<({int start, int end})> _stepCountSpans(String text) sync* {
  for (final match in _stepCountPattern.allMatches(text)) {
    yield (start: match.start, end: match.end);
  }
}

bool _isLinearSpacing(Map<String, Object?> known) {
  final spacing = known['stepSpacing'];
  if (spacing is! String) return false;
  final value = spacing.toLowerCase();
  return value.contains('lin');
}

double? _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) {
    return double.tryParse(value.trim().replaceAll(',', '.'));
  }
  return null;
}

int? _asInt(Object? value) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim());
  return null;
}

/// Wording that explicitly asks to keep the current generator settings.
final RegExp _currentSettingsHint = RegExp(
  r'(1\s*:\s*1|aktuell|unverändert|unveraendert|beibehalten|'
  r'current settings|keep the|unchanged|as is|wie eingestellt)',
  caseSensitive: false,
);

/// Wording that explicitly asks to configure new generator settings.
final RegExp _configureSettingsHint = RegExp(
  r'(neu(e|en)?\s+(einstellung|parameter)|konfigurier|einstellen|'
  r'configure|set new|new settings|waveform|amplitude|'
  r'ausgangsspannung|vpp)',
  caseSensitive: false,
);

/// Drops a model-supplied generator settings mode without text evidence.
///
/// The mode must be asked for every generator measurement. A small model
/// sometimes fills `current` or `configure` without the user saying so; in
/// that case the value is removed so the planner form asks the question.
MeasurementRequest enforceStatedGeneratorSettingsMode(
  MeasurementRequest request,
  String originalText,
) {
  final mode = request.knownParameters[PlannerKeys.generatorSettingsMode];
  if (mode is! String) return request;
  // Only the user's own words count as evidence. The model-generated goal is
  // not evidence: a model that wants to keep a mode it invented could
  // otherwise write the matching words into the goal and legitimize itself.
  final text = originalText;
  final hasEvidence = switch (mode) {
    'current' => _currentSettingsHint.hasMatch(text),
    'configure' =>
      _configureSettingsHint.hasMatch(text) ||
          _hasProvidedGeneratorSettings(request.knownParameters),
    _ => false,
  };
  if (hasEvidence) return request;
  final known = Map<String, Object?>.of(request.knownParameters)
    ..remove(PlannerKeys.generatorSettingsMode);
  return MeasurementRequest(
    goal: request.goal,
    measurements: request.measurements,
    knownParameters: known,
    safetyHints: request.safetyHints,
    classification: request.classification,
    stateRef: request.stateRef,
    answers: request.answers,
  );
}

bool _hasProvidedGeneratorSettings(Map<String, Object?> known) {
  for (final key in const <String>[
    PlannerKeys.generatorWaveform,
    PlannerKeys.amplitudeVpp,
    PlannerKeys.offsetV,
  ]) {
    final value = known[key];
    if (value == null ||
        value == unknownAnswerValue ||
        value == cancelledAnswerKey) {
      continue;
    }
    if (value is String && value.trim().isEmpty) continue;
    return true;
  }
  return false;
}

({double start, double stop})? _parseRange(String text) {
  final bothUnits = _rangeWithBothUnits.firstMatch(text);
  if (bothUnits != null) {
    final first =
        _parseValue(bothUnits.group(1)!) * _multiplier(bothUnits.group(2)!);
    final second =
        _parseValue(bothUnits.group(3)!) * _multiplier(bothUnits.group(4)!);
    return (start: math.min(first, second), stop: math.max(first, second));
  }
  final sharedUnit = _rangeWithSharedUnit.firstMatch(text);
  if (sharedUnit != null) {
    final unit = _multiplier(sharedUnit.group(3)!);
    final first = _parseValue(sharedUnit.group(1)!) * unit;
    final second = _parseValue(sharedUnit.group(2)!) * unit;
    return (start: math.min(first, second), stop: math.max(first, second));
  }
  return null;
}

double _parseValue(String text) => double.parse(text.replaceAll(',', '.'));

double _multiplier(String unit) {
  return switch (unit.toLowerCase()) {
    'khz' => 1e3,
    'mhz' => 1e6,
    _ => 1,
  };
}
