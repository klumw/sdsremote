/// Shared plan types and validators for the macro measurement sequences.
///
/// Both the Audio Agent and the Digital Agent pass an explicit measurement
/// plan to a headless Macro Agent. The plan envelope, the generator settings
/// and the argument validation are domain-independent; each agent owns its
/// metric enum and result rows in its own plan file.
library;

import 'dart:math' as math;

import '../../macro/macro_print_formatter.dart';

/// Generator waveforms accepted by the macro measurement plans.
///
/// They match the waveforms the host sweep and series tools accept.
const List<String> macroPlanGeneratorWaveforms = <String>[
  'sine',
  'square',
  'triangle',
  'ramp',
  'pulse',
];

/// Generator settings for a macro sequence.
///
/// [useCurrentSettings] keeps the waveform, amplitude and offset and changes
/// only the frequency (or amplitude). Otherwise [waveform] and [amplitudeVpp]
/// are required and [offsetV] is written explicitly.
class MacroGeneratorSettings {
  const MacroGeneratorSettings({
    required this.useCurrentSettings,
    this.waveform,
    this.amplitudeVpp,
    this.offsetV = 0,
    this.channel = 1,
  });

  final bool useCurrentSettings;
  final String? waveform;
  final double? amplitudeVpp;
  final double offsetV;
  final int channel;

  Map<String, Object?> toJson() => <String, Object?>{
    'mode': useCurrentSettings ? 'current' : 'configure',
    if (waveform != null) 'waveform': waveform,
    if (amplitudeVpp != null) 'amplitudeVpp': amplitudeVpp,
    'offsetV': offsetV,
    'channel': 'ch$channel',
  };
}

/// A rejected plan.
class MacroMeasurementPlanException implements Exception {
  const MacroMeasurementPlanException(
    this.code,
    this.message, {
    this.needsInput,
  });

  final String code;
  final String message;

  /// A specific question for the user when input is missing.
  final String? needsInput;

  @override
  String toString() => message;
}

/// Parses an explicit list of strictly ascending positive axis values.
///
/// The macro language has no exponent notation, so values that cannot be
/// written as a plain decimal are rejected here instead of failing inside the
/// composed script.
List<double> parseMacroPlanValues(
  Object? value, {
  required String fieldName,
  int minValues = 2,
  int maxValues = 50,
  bool requireAscending = true,
}) {
  if (value is! List || value.length < minValues || value.length > maxValues) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      '$fieldName must contain between $minValues and $maxValues explicit '
          'values.',
    );
  }
  final result = <double>[];
  for (final element in value) {
    if (element is! num || !element.isFinite || element <= 0) {
      throw MacroMeasurementPlanException(
        'INVALID_VALUES',
        'Every value in $fieldName must be a finite positive number.',
      );
    }
    result.add(element.toDouble());
  }
  if (requireAscending) {
    for (var i = 1; i < result.length; i++) {
      if (result[i] <= result[i - 1]) {
        throw MacroMeasurementPlanException(
          'INVALID_VALUES',
          '$fieldName must be strictly ascending.',
        );
      }
    }
  }
  for (final value in result) {
    final literal = formatMacroScpiNumber(value);
    if (literal.contains('e') || literal.contains('E')) {
      throw MacroMeasurementPlanException(
        'INVALID_VALUES',
        'The value $value cannot be written without exponent notation.',
      );
    }
  }
  return result;
}

/// Expands a start/stop range with [pointCount] values into an explicit list.
///
/// Linear spacing is the default for measurement plans. Logarithmic spacing
/// keeps both endpoints exact and distributes the remaining points evenly on
/// a logarithmic axis.
List<double> expandMacroPlanRange({
  required double start,
  required double stop,
  required int pointCount,
  required bool logarithmic,
  required String fieldName,
}) {
  if (!start.isFinite || start <= 0 || !stop.isFinite || stop <= 0) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      'The start and stop values of $fieldName must be finite and positive.',
    );
  }
  if (stop <= start) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      'The stop value of $fieldName must be above the start value.',
    );
  }
  if (pointCount < 2 || pointCount > 50) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      '$fieldName pointCount must be between 2 and 50.',
    );
  }
  final values = <double>[];
  for (var index = 0; index < pointCount; index++) {
    if (index == 0) {
      values.add(start);
      continue;
    }
    if (index == pointCount - 1) {
      values.add(stop);
      continue;
    }
    final fraction = index / (pointCount - 1);
    values.add(
      logarithmic
          ? start * math.pow(stop / start, fraction).toDouble()
          : start + (stop - start) * fraction,
    );
  }
  for (final value in values) {
    final literal = formatMacroScpiNumber(value);
    if (literal.contains('e') || literal.contains('E')) {
      throw MacroMeasurementPlanException(
        'INVALID_VALUES',
        'The value $value cannot be written without exponent notation.',
      );
    }
  }
  return values;
}

/// Parses a positive finite number.
double parseMacroPlanPositiveNumber(
  Object? value, {
  required String fieldName,
}) {
  if (value is! num || !value.isFinite || value <= 0) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      '$fieldName must be a finite positive number.',
    );
  }
  return value.toDouble();
}

/// Parses `ch1`..`ch4`, `c1`..`c4` or the integer 1..4 into 1..4.
int? parseMacroPlanChannel(Object? value) {
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    final channel = value.toInt();
    return channel >= 1 && channel <= 4 ? channel : null;
  }
  if (value is! String) return null;
  final match = RegExp(
    r'^c(?:h)?([1-4])$',
    caseSensitive: false,
  ).firstMatch(value.trim());
  return match == null ? null : int.parse(match.group(1)!);
}

/// Parses `ch1`/`ch2` or the integer 1/2 into 1 or 2.
int? parseMacroPlanGeneratorChannel(Object? value) {
  if (value is num && value.isFinite && value == value.roundToDouble()) {
    final channel = value.toInt();
    return channel == 1 || channel == 2 ? channel : null;
  }
  if (value is! String) return null;
  final match = RegExp(
    r'^c(?:h)?([12])$',
    caseSensitive: false,
  ).firstMatch(value.trim());
  return match == null ? null : int.parse(match.group(1)!);
}

/// Validates the `generator` argument of a macro plan.
///
/// An absent or incomplete generator object throws a
/// [MacroMeasurementPlanException] with a `needsInput` question instead of
/// applying a silent default.
MacroGeneratorSettings parseMacroPlanGenerator(Object? value) {
  if (value is! Map) {
    throw const MacroMeasurementPlanException(
      'NEEDS_GENERATOR_SETTINGS',
      'The sequence needs explicit generator settings.',
      needsInput:
          'Which generator settings should the sequence use: keep the current '
          'waveform and amplitude, or configure a waveform and amplitude?',
    );
  }
  final map = Map<String, dynamic>.from(value);
  final modeText = (map['mode'] as String?)?.trim().toLowerCase();
  final hasMode = modeText != null && modeText.isNotEmpty;
  final useCurrent = map['useCurrentSettings'] == true || modeText == 'current';
  if (!hasMode && map['useCurrentSettings'] == null) {
    throw const MacroMeasurementPlanException(
      'NEEDS_GENERATOR_SETTINGS',
      'The sequence needs an explicit generator settings mode.',
      needsInput:
          'Should the sequence keep the current generator waveform, amplitude '
          'and offset, or should it configure a waveform and amplitude?',
    );
  }
  if (hasMode && modeText != 'current' && modeText != 'configure') {
    throw const MacroMeasurementPlanException(
      'INVALID_GENERATOR',
      'The generator mode must be current or configure.',
    );
  }

  final channel = parseMacroPlanGeneratorChannel(map['channel']);
  if (channel == null) {
    throw const MacroMeasurementPlanException(
      'INVALID_GENERATOR',
      'The generator channel must be ch1 or ch2.',
    );
  }

  if (useCurrent) {
    return MacroGeneratorSettings(useCurrentSettings: true, channel: channel);
  }

  final waveform = (map['waveform'] as String?)?.trim().toLowerCase();
  if (waveform == null || waveform.isEmpty) {
    throw const MacroMeasurementPlanException(
      'INVALID_GENERATOR',
      'Configuring the generator needs a waveform.',
    );
  }
  if (!macroPlanGeneratorWaveforms.contains(waveform)) {
    throw MacroMeasurementPlanException(
      'INVALID_GENERATOR',
      'The generator waveform must be one of '
          '${macroPlanGeneratorWaveforms.join(', ')}.',
    );
  }
  final amplitudeVpp = map['amplitudeVpp'];
  if (amplitudeVpp is! num || !amplitudeVpp.isFinite || amplitudeVpp <= 0) {
    throw const MacroMeasurementPlanException(
      'INVALID_GENERATOR',
      'Configuring the generator needs a positive amplitudeVpp.',
    );
  }
  final offset = map['offsetV'];
  final double offsetV;
  if (offset == null) {
    offsetV = 0;
  } else if (offset is num && offset.isFinite) {
    offsetV = offset.toDouble();
  } else {
    throw const MacroMeasurementPlanException(
      'INVALID_GENERATOR',
      'offsetV must be a finite number.',
    );
  }
  return MacroGeneratorSettings(
    useCurrentSettings: false,
    waveform: waveform,
    amplitudeVpp: amplitudeVpp.toDouble(),
    offsetV: offsetV,
    channel: channel,
  );
}

/// Parses the settle time of a macro plan; defaults to one second.
double parseMacroPlanSettleSeconds(Object? value) {
  if (value == null) return 1.0;
  if (value is! num || !value.isFinite) {
    throw const MacroMeasurementPlanException(
      'INVALID_SETTLE',
      'settleSeconds must be a finite number.',
    );
  }
  final seconds = value.toDouble();
  if (seconds < 0.2 || seconds > 10) {
    throw const MacroMeasurementPlanException(
      'INVALID_SETTLE',
      'settleSeconds must be between 0.2 and 10 seconds.',
    );
  }
  return seconds;
}
