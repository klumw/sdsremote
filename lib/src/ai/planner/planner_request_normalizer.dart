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
  r'\b(thd(?:\s*\+\s*n)?|klirr(?:faktor)?|verzerrung|distortion|sinad)\b',
  caseSensitive: false,
);

/// Replaces a single-frequency gain recipe with the frequency sweep and fills
/// the sweep bounds when the original request states a frequency range.
///
/// A stated range ("100 Hz to 25 kHz", "over the range", "in 10 steps") is a
/// sweep. The gain recipe `audio.gain` is replaced by
/// `audio.frequency_response`; series recipes receive a generated frequency
/// list. A fixed frequency that contradicts the range is removed, and the
/// step count becomes `pointCount` or the series length.
MeasurementRequest applyStatedFrequencyRange(
  MeasurementRequest request,
  String originalText,
) {
  final known = Map<String, Object?>.of(request.knownParameters);
  final measurements = List<String>.of(request.measurements);
  final text = '$originalText ${request.goal}';
  final range = _statedFrequencyRange(known, text);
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
        (id) => id == 'audio.thdn_sinad' || id == 'audio.thd',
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
    if (measurements.any(_frequencySeriesRecipes.contains) &&
        !known.containsKey(PlannerKeys.frequenciesHz)) {
      known[PlannerKeys.frequenciesHz] = _statedFrequencyList(
        range.start,
        range.stop,
        steps ?? 10,
        _isLinearSpacing(known),
      );
      changed = true;
    }
  } else if (hasSweepRecipe &&
      steps != null &&
      !known.containsKey(PlannerKeys.pointCount)) {
    known[PlannerKeys.pointCount] = steps;
    changed = true;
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

List<double> _statedFrequencyList(
  double start,
  double stop,
  int count,
  bool linear,
) {
  final points = <double>[start];
  if (count <= 1) return points;
  final ratio = stop / start;
  final step = (stop - start) / (count - 1);
  for (var index = 1; index < count - 1; index++) {
    points.add(
      linear
          ? start + step * index
          : start * math.pow(ratio, index / (count - 1)),
    );
  }
  points.add(stop);
  return points;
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
    'configure' => _configureSettingsHint.hasMatch(text),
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
