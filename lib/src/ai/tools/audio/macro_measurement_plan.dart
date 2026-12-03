/// Normalization and result rows for the Audio Agent's macro sequences.
///
/// The Audio Agent passes an explicit measurement plan to the Macro Agent. This
/// file validates that plan deterministically and converts the typed macro
/// arrays back into the point rows the Waveform Agent presents as
/// `sweepPoints`.
library;

import 'dart:math' as math;

import '../../../macro/macro_measurement_runner.dart';
import '../../../macro/macro_print_formatter.dart';

/// A per-point metric the Audio Agent can request from a macro sequence.
enum AudioMacroMetric {
  gain('gain', 'gainDb', requiresInputChannel: true),
  thd('thd', 'thdPercent'),
  thdN('thd_n', 'thdPlusNoisePercent'),
  sinad('sinad', 'sinadDb'),
  snr('snr', 'snrDb'),
  levelVpp('level_vpp', 'voutVpp'),
  levelRms('level_rms', 'voutRms');

  const AudioMacroMetric(
    this.wireName,
    this.arrayName, {
    this.requiresInputChannel = false,
  });

  /// Name used in the tool arguments and the plan envelope.
  final String wireName;

  /// Macro result array that holds this metric.
  final String arrayName;

  final bool requiresInputChannel;

  /// Parses a wire name, or returns null when it is unknown.
  static AudioMacroMetric? fromWire(String value) {
    final normalized = value.trim().toLowerCase();
    for (final metric in values) {
      if (metric.wireName == normalized) return metric;
    }
    return null;
  }
}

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

/// A validated measurement sequence plan.
class MacroMeasurementPlan {
  const MacroMeasurementPlan({
    required this.mode,
    required this.xValues,
    required this.metrics,
    required this.outputChannel,
    this.inputChannel,
    required this.generator,
    required this.settleSeconds,
    required this.includeLevels,
    this.fixedFrequencyHz,
  });

  final MacroMeasurementMode mode;

  /// The explicit frequency or amplitude values, in measurement order.
  final List<double> xValues;

  final List<AudioMacroMetric> metrics;
  final int outputChannel;
  final int? inputChannel;
  final MacroGeneratorSettings generator;
  final double settleSeconds;
  final bool includeLevels;

  /// Fixed generator frequency of an amplitude sweep.
  final double? fixedFrequencyHz;

  String get axisName => macroMeasurementAxisName(mode);

  /// The decimal literals the Macro Agent must copy into the script.
  ///
  /// The macro language has no exponent notation, so the literals are fixed
  /// decimals. Very large or very small values that would need an exponent are
  /// rejected during normalization.
  List<String> get xLiterals => <String>[
    for (final value in xValues) formatMacroScpiNumber(value),
  ];

  List<String> get requiredArrays {
    final names = <String>{};
    for (final metric in metrics) {
      names.add(metric.arrayName);
    }
    return names.toList();
  }

  List<String> get optionalArrays {
    final names = <String>[];
    if (metrics.contains(AudioMacroMetric.gain) || includeLevels) {
      names.addAll(<String>['vinVpp', 'vinRms', 'voutVpp', 'voutRms']);
    }
    names.addAll(<String>['valid', 'notes']);
    final required = requiredArrays;
    return <String>[
      for (final name in names)
        if (!required.contains(name)) name,
    ];
  }

  Map<String, Object?> toEnvelope() => <String, Object?>{
    'mode': mode.wireName,
    'axisName': axisName,
    'axisValues': xValues,
    'axisLiterals': xLiterals,
    if (fixedFrequencyHz != null) 'fixedFrequencyHz': fixedFrequencyHz,
    'pointCount': xValues.length,
    'metrics': <String>[for (final metric in metrics) metric.wireName],
    'resultArrays': requiredArrays,
    'optionalArrays': optionalArrays,
    'outputChannel': 'ch$outputChannel',
    'inputChannel': inputChannel == null ? null : 'ch$inputChannel',
    'includeLevels': includeLevels,
    'generator': generator.toJson(),
    'settleSeconds': settleSeconds,
  };

  MacroMeasurementRunSpec toRunSpec() => MacroMeasurementRunSpec(
    mode: mode,
    xValues: List<double>.unmodifiable(xValues),
    requiredArrays: requiredArrays,
    optionalArrays: optionalArrays,
    outputChannel: outputChannel,
    inputChannel: inputChannel,
    generatorChannel: generator.channel,
    usesGenerator: true,
  );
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

/// Validates tool arguments into a [MacroMeasurementPlan].
///
/// Missing gain channels or generator settings throw a
/// [MacroMeasurementPlanException] with a `needsInput` question instead of
/// applying a silent default.
MacroMeasurementPlan normalizeMacroMeasurementPlan(Map<String, dynamic> args) {
  final mode = MacroMeasurementMode.fromWire((args['mode'] as String?) ?? '');
  if (mode == null) {
    throw const MacroMeasurementPlanException(
      'INVALID_MODE',
      'mode must be frequency_sweep or amplitude_sweep.',
    );
  }

  final metrics = _parseMetrics(args['metrics']);
  if (metrics.isEmpty) {
    throw const MacroMeasurementPlanException(
      'INVALID_METRICS',
      'metrics must name at least one metric.',
    );
  }

  final outputChannel = _parseChannel(args['outputChannel']);
  if (outputChannel == null) {
    throw const MacroMeasurementPlanException(
      'INVALID_CHANNEL',
      'outputChannel must be ch1, ch2, ch3 or ch4.',
    );
  }

  final inputChannel = _parseChannel(args['inputChannel']);
  if (inputChannel != null && inputChannel == outputChannel) {
    throw const MacroMeasurementPlanException(
      'INVALID_CHANNEL',
      'The gain output and input channels must differ.',
    );
  }
  if (metrics.contains(AudioMacroMetric.gain) && inputChannel == null) {
    throw const MacroMeasurementPlanException(
      'NEEDS_REFERENCE_CHANNEL',
      'The gain measurement needs the input/reference channel.',
      needsInput: 'Which channel carries the DUT input signal (ch1-ch4)?',
    );
  }

  final generator = _parseGenerator(args['generator']);
  final settleSeconds = _parseSettleSeconds(args['settleSeconds']);
  final includeLevels = args['includeLevels'] == true;

  final List<double> xValues;
  double? fixedFrequencyHz;
  if (mode == MacroMeasurementMode.frequencySweep) {
    xValues = _parseValues(args['frequenciesHz'], fieldName: 'frequenciesHz');
  } else {
    fixedFrequencyHz = _positiveNumber(
      args['amplitudeSweepFrequencyHz'],
      fieldName: 'amplitudeSweepFrequencyHz',
    );
    xValues = _parseValues(args['amplitudesVpp'], fieldName: 'amplitudesVpp');
  }

  return MacroMeasurementPlan(
    mode: mode,
    xValues: xValues,
    metrics: metrics,
    outputChannel: outputChannel,
    inputChannel: inputChannel,
    generator: generator,
    settleSeconds: settleSeconds,
    includeLevels: includeLevels,
    fixedFrequencyHz: fixedFrequencyHz,
  );
}

List<AudioMacroMetric> _parseMetrics(Object? value) {
  if (value is! List || value.isEmpty) return const <AudioMacroMetric>[];
  final result = <AudioMacroMetric>[];
  for (final element in value) {
    if (element is! String) {
      throw const MacroMeasurementPlanException(
        'INVALID_METRICS',
        'Every metric must be a string.',
      );
    }
    final metric = AudioMacroMetric.fromWire(element);
    if (metric == null) {
      throw MacroMeasurementPlanException(
        'INVALID_METRICS',
        'Unsupported metric "$element".',
      );
    }
    if (!result.contains(metric)) result.add(metric);
  }
  return result;
}

int? _parseChannel(Object? value) {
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

List<double> _parseValues(Object? value, {required String fieldName}) {
  if (value is! List || value.length < 2 || value.length > 50) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      '$fieldName must contain between 2 and 50 explicit values.',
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
  for (var i = 1; i < result.length; i++) {
    if (result[i] <= result[i - 1]) {
      throw MacroMeasurementPlanException(
        'INVALID_VALUES',
        '$fieldName must be strictly ascending.',
      );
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

double _positiveNumber(Object? value, {required String fieldName}) {
  if (value is! num || !value.isFinite || value <= 0) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      '$fieldName must be a finite positive number.',
    );
  }
  return value.toDouble();
}

MacroGeneratorSettings _parseGenerator(Object? value) {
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

  final channel = _parseGeneratorChannel(map['channel']);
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

int? _parseGeneratorChannel(Object? value) {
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

double _parseSettleSeconds(Object? value) {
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

/// Converts a macro run into point rows for the Audio Agent.
///
/// Every planned point produces one row. Points the macro did not reach stay
/// in the list with `valid: false` and a note; missing metric arrays are named
/// in `missingMetrics` and in the row note.
Map<String, dynamic> buildMacroMeasurementToolResult({
  required MacroMeasurementPlan plan,
  required MacroMeasurementRunResult run,
}) {
  final axis = run.numericArray(plan.axisName);
  final metricArrays = <AudioMacroMetric, List<double>?>{};
  final missingMetrics = <String>[];
  for (final metric in plan.metrics) {
    final array = run.numericArray(metric.arrayName);
    metricArrays[metric] = array;
    if (array == null) missingMetrics.add(metric.arrayName);
  }
  final optionalLevels = <String, List<double>?>{
    for (final name in <String>['vinVpp', 'vinRms', 'voutVpp', 'voutRms'])
      name: run.numericArray(name),
  };
  final validArray = run.boolArray('valid');
  final notes = run.stringArray('notes');

  final rows = <Map<String, dynamic>>[];
  final measuredPoints = axis == null
      ? 0
      : math.min(axis.length, plan.xValues.length);
  for (var i = 0; i < plan.xValues.length; i++) {
    final measured = axis != null && i < axis.length;
    final row = <String, dynamic>{};
    if (plan.mode == MacroMeasurementMode.frequencySweep) {
      row['frequencyHz'] = plan.xValues[i];
    } else {
      row['frequencyHz'] = plan.fixedFrequencyHz;
      row['amplitudeVpp'] = plan.xValues[i];
    }

    var valid = measured;
    final missing = <String>[];
    final measurements = <String, double>{};
    for (final metric in plan.metrics) {
      final array = metricArrays[metric];
      if (array == null || i >= array.length) {
        missing.add(metric.arrayName);
        valid = false;
        continue;
      }
      final value = array[i];
      row[metric.arrayName] = value;
      measurements[metric.arrayName] = value;
      if (metric == AudioMacroMetric.gain) {
        final ratio = math.pow(10, value / 20).toDouble();
        row['gainRatio'] = ratio;
        measurements['gainRatio'] = ratio;
      }
    }
    for (final entry in optionalLevels.entries) {
      final array = entry.value;
      if (array == null || i >= array.length) continue;
      row[entry.key] = array[i];
      measurements[entry.key] = array[i];
    }
    if (validArray != null && i < validArray.length) {
      valid = valid && validArray[i];
    }
    if (notes != null && i < notes.length) {
      row['note'] = notes[i];
    } else if (!measured) {
      row['note'] = 'not measured (the macro stopped at point $measuredPoints)';
    } else if (missing.isNotEmpty) {
      row['note'] = 'missing ${missing.join(', ')}';
    }
    if (measurements.isNotEmpty) {
      row['measurements'] = measurements;
    }
    if (!valid) row['valid'] = false;
    rows.add(row);
  }

  final ok =
      run.ok &&
      axis != null &&
      axis.length == plan.xValues.length &&
      missingMetrics.isEmpty;
  final metricNames = <String>[
    for (final metric in plan.metrics) metric.wireName,
  ].join(', ');
  final summary = ok
      ? 'Measured $measuredPoints of ${plan.xValues.length} planned points '
            '($metricNames) with a macro sequence.'
      : 'The macro sequence measured $measuredPoints of '
            '${plan.xValues.length} planned points ($metricNames).';

  return <String, dynamic>{
    'ok': ok,
    'mode': plan.mode.wireName,
    'pointCount': plan.xValues.length,
    'measuredPoints': measuredPoints,
    'requestedMetrics': <String>[
      for (final metric in plan.metrics) metric.arrayName,
    ],
    'availableChannels': <String>[
      'ch${plan.outputChannel}',
      if (plan.inputChannel != null) 'ch${plan.inputChannel}',
    ],
    'missingMetrics': missingMetrics,
    'points': rows,
    'summary': summary,
    'printOutput': run.printOutput.length <= 20
        ? run.printOutput
        : run.printOutput.sublist(run.printOutput.length - 20),
    'durationMs': run.durationMs,
    'warnings': run.warnings,
    'error': run.error,
    'verified': run.verified,
    'xValuesMatch': run.xValuesMatch,
    'missingArrays': run.missingArrays,
    'lengthMismatches': run.lengthMismatches,
  };
}
