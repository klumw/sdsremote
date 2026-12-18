/// Normalization and result rows for the Audio Agent's macro sequences.
///
/// The Audio Agent passes an explicit measurement plan to the Macro Agent.
/// This file validates that plan deterministically, expands start/stop ranges
/// and converts the typed macro arrays back into the point rows the Waveform
/// Agent presents as `sweepPoints`. It also derives the host-side sweep
/// analysis (gain, phase, group delay, amplitude compression and level
/// statistics) from those rows.
library;

import 'dart:math' as math;

import '../../../bode/bode_math.dart' show wrapPhaseDeg;
import '../../../macro/macro_measurement_runner.dart';
import '../../../macro/macro_print_formatter.dart';
import '../macro_sequence_plan.dart';
import 'audio_analysis_context.dart';
import 'audio_sweep_analysis.dart';

export '../macro_sequence_plan.dart'
    show
        MacroGeneratorSettings,
        MacroMeasurementPlanException,
        expandMacroPlanRange,
        macroPlanGeneratorWaveforms;

/// A per-point metric the Audio Agent can request from a macro sequence.
enum AudioMacroMetric {
  gain('gain', 'gainDb', requiresInputChannel: true),
  phase('phase', 'phaseDeg', requiresInputChannel: true),
  delay('delay', 'delaySeconds', requiresInputChannel: true),
  thd('thd', 'thdPercent'),
  inputThd('input_thd', 'vinThdPercent', requiresInputChannel: true),
  thdN('thd_n', 'thdPlusNoisePercent'),
  sinad('sinad', 'sinadDb'),
  snr('snr', 'snrDb'),
  levelVpp('level_vpp', 'voutVpp'),
  levelRms('level_rms', 'voutRms'),
  crestFactor('crest_factor', 'crestFactor'),
  fundamental('fundamental', 'fundamentalHz'),
  outputDc('output_dc', 'voutDcV'),
  inputDc('input_dc', 'vinDcV', requiresInputChannel: true);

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
    final names = <String>{};
    if (metrics.any((metric) => metric.requiresInputChannel) || includeLevels) {
      names.addAll(<String>[
        'vinVpp',
        'vinRms',
        'voutVpp',
        'voutRms',
        'vinDcV',
        'voutDcV',
      ]);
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
    autoSetup: true,
    restoreDeviceState: true,
  );
}

/// Validates tool arguments into a [MacroMeasurementPlan].
///
/// Missing input channels or generator settings throw a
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
  final referenceMetrics = metrics
      .where((metric) => metric.requiresInputChannel)
      .map((metric) => metric.wireName)
      .toList();
  if (referenceMetrics.isNotEmpty && inputChannel == null) {
    throw MacroMeasurementPlanException(
      'NEEDS_REFERENCE_CHANNEL',
      'The ${referenceMetrics.join(', ')} measurement needs the '
          'input/reference channel.',
      needsInput: 'Which channel carries the DUT input signal (ch1-ch4)?',
    );
  }

  final generator = _parseGenerator(args['generator']);
  final settleSeconds = _parseSettleSeconds(args['settleSeconds']);
  final includeLevels = args['includeLevels'] == true;

  final List<double> xValues;
  double? fixedFrequencyHz;
  if (mode == MacroMeasurementMode.frequencySweep) {
    xValues = _parseAxisValues(
      args,
      listKey: 'frequenciesHz',
      startKey: 'startFrequencyHz',
      stopKey: 'stopFrequencyHz',
      fieldName: 'frequenciesHz',
    );
  } else {
    fixedFrequencyHz = _positiveNumber(
      args['amplitudeSweepFrequencyHz'],
      fieldName: 'amplitudeSweepFrequencyHz',
    );
    xValues = _parseAxisValues(
      args,
      listKey: 'amplitudesVpp',
      startKey: 'startAmplitudeVpp',
      stopKey: 'stopAmplitudeVpp',
      fieldName: 'amplitudesVpp',
    );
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

List<double> _parseAxisValues(
  Map<String, dynamic> args, {
  required String listKey,
  required String startKey,
  required String stopKey,
  required String fieldName,
}) {
  if (args[listKey] != null) {
    return parseMacroPlanValues(
      args[listKey],
      fieldName: fieldName,
      minValues: 1,
      requireAscending: false,
    );
  }
  final startValue = args[startKey];
  final stopValue = args[stopKey];
  if (startValue == null && stopValue == null) {
    throw MacroMeasurementPlanException(
      'INVALID_VALUES',
      '$fieldName or $startKey/$stopKey with pointCount is required.',
    );
  }
  final start = _positiveNumber(startValue, fieldName: startKey);
  final stop = _positiveNumber(stopValue, fieldName: stopKey);
  final rawPointCount = args['pointCount'];
  final int? pointCount = switch (rawPointCount) {
    int value => value,
    num value when value.isFinite && value == value.roundToDouble() =>
      value.toInt(),
    _ => null,
  };
  if (pointCount == null) {
    throw const MacroMeasurementPlanException(
      'INVALID_VALUES',
      'pointCount must be an integer between 2 and 50.',
    );
  }
  final spacingText =
      (args['spacing'] as String?)?.trim().toLowerCase() ?? 'linear';
  if (spacingText != 'linear' && spacingText != 'logarithmic') {
    throw const MacroMeasurementPlanException(
      'INVALID_VALUES',
      'spacing must be linear or logarithmic.',
    );
  }
  return expandMacroPlanRange(
    start: start,
    stop: stop,
    pointCount: pointCount,
    logarithmic: spacingText == 'logarithmic',
    fieldName: fieldName,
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

int? _parseChannel(Object? value) => parseMacroPlanChannel(value);

double _positiveNumber(Object? value, {required String fieldName}) =>
    parseMacroPlanPositiveNumber(value, fieldName: fieldName);

MacroGeneratorSettings _parseGenerator(Object? value) =>
    parseMacroPlanGenerator(value);

double _parseSettleSeconds(Object? value) => parseMacroPlanSettleSeconds(value);

const List<String> _levelArrayNames = <String>[
  'vinVpp',
  'vinRms',
  'voutVpp',
  'voutRms',
  'vinDcV',
  'voutDcV',
];

/// Converts a macro run into point rows and host-side analysis for the Audio
/// Agent.
///
/// Every planned point produces one row. Points the macro did not reach stay
/// in the list with `valid: false` and a note; missing metric arrays are named
/// in `missingMetrics` and in the row note. Derived values (gain ratio,
/// delay, Vpp/RMS ratio) and the sweep analysis are added from the available
/// arrays.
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
    for (final name in _levelArrayNames) name: run.numericArray(name),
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
        row['gainLinear'] = ratio;
        measurements['gainRatio'] = ratio;
        measurements['gainLinear'] = ratio;
      }
    }
    for (final entry in optionalLevels.entries) {
      final array = entry.value;
      if (array == null || i >= array.length) continue;
      row[entry.key] = array[i];
      measurements[entry.key] = array[i];
    }
    _addDerivedRowValues(row, measurements);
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

  final analysis = _buildAnalysis(plan: plan, rows: rows);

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
    if (analysis.isNotEmpty) 'analysis': analysis,
  };
}

void _addDerivedRowValues(
  Map<String, dynamic> row,
  Map<String, double> measurements,
) {
  final frequency = (row['frequencyHz'] as num?)?.toDouble();
  final phase = (row['phaseDeg'] as num?)?.toDouble();
  final delay = (row['delaySeconds'] as num?)?.toDouble();
  if (phase != null && phase.isFinite) {
    measurements['phaseDeg'] = phase;
    if (delay == null && frequency != null && frequency > 0) {
      final derived = -phase / (360.0 * frequency);
      row['delaySeconds'] = derived;
      measurements['delaySeconds'] = derived;
    }
  } else if (delay != null && delay.isFinite) {
    measurements['delaySeconds'] = delay;
    if (frequency != null && frequency > 0) {
      final derivedPhase = wrapPhaseDeg(-360.0 * frequency * delay);
      row['phaseDeg'] = derivedPhase;
      measurements['phaseDeg'] = derivedPhase;
    }
  }
  final voutVpp = (row['voutVpp'] as num?)?.toDouble();
  final voutRms = (row['voutRms'] as num?)?.toDouble();
  if (voutVpp != null && voutRms != null && voutRms > 0) {
    final ratio = voutVpp / voutRms;
    row['voutVppRmsRatio'] = ratio;
    measurements['voutVppRmsRatio'] = ratio;
  }
}

Map<String, dynamic> _buildAnalysis({
  required MacroMeasurementPlan plan,
  required List<Map<String, dynamic>> rows,
}) {
  final analysis = <String, dynamic>{};
  final levels = _buildLevelAnalysis(rows);
  if (levels.isNotEmpty) analysis['levels'] = levels;

  final sweepData = AudioSweepData(
    mode: plan.mode == MacroMeasurementMode.amplitudeSweep
        ? AudioSweepMode.amplitude
        : AudioSweepMode.frequency,
    points: [for (final row in rows) _audioSweepPointFromRow(row)],
  );

  if (plan.mode == MacroMeasurementMode.frequencySweep) {
    if (_hasNumericColumn(rows, 'gainDb')) {
      final gain = analyzeAudioSweepGain(sweepData);
      analysis['gain'] = <String, dynamic>{
        'peakGainDb': gain.peakGainDb,
        'peakFrequencyHz': gain.peakFrequencyHz,
        'minus3DbFrequencyHz': gain.minus3DbFrequencyHz,
        'lowerMinus3DbFrequencyHz': gain.lowerMinus3DbFrequencyHz,
        'bandwidthHz': audioSweepBandwidth(sweepData),
        'qFactor': gain.qFactor,
        'unityCrossoverHz': gain.unityCrossoverHz,
        'notes': gain.notes,
      };
    }
    if (_hasNumericColumn(rows, 'phaseDeg')) {
      final phase = measureAudioPhaseResponse(sweepData);
      final groupDelay = measureAudioGroupDelay(sweepData);
      analysis['phase'] = <String, dynamic>{
        'startPhaseDeg': phase.startPhaseDeg,
        'stopPhaseDeg': phase.stopPhaseDeg,
        'phaseRangeDeg': phase.phaseRangeDeg,
        'notes': phase.notes,
      };
      analysis['groupDelay'] = <String, dynamic>{
        'meanDelaySeconds': groupDelay.meanDelaySeconds,
        'minDelaySeconds': groupDelay.minDelaySeconds,
        'maxDelaySeconds': groupDelay.maxDelaySeconds,
        'notes': groupDelay.notes,
      };
    }
  } else if (_hasNumericColumn(rows, 'gainDb') ||
      _hasNumericColumn(rows, 'thdPercent')) {
    final amplitude = analyzeAudioAmplitudeSweep(sweepData);
    analysis['amplitude'] = <String, dynamic>{
      'gainAtStartDb': amplitude.gainAtStartDb,
      'gainAtStopDb': amplitude.gainAtStopDb,
      'maxGainDb': amplitude.maxGainDb,
      'minGainDb': amplitude.minGainDb,
      'gainVariationDb': amplitude.gainVariationDb,
      'minus1DbCompressionAmplitudeVpp': amplitude.compressionAmplitudeVpp,
      'thdPercentAtStart': amplitude.thdAtStart,
      'thdPercentAtStop': amplitude.thdAtStop,
      'maxThdPercent': amplitude.maxThd,
      'notes': amplitude.notes,
    };
  }
  return analysis;
}

bool _hasNumericColumn(List<Map<String, dynamic>> rows, String name) {
  for (final row in rows) {
    if (row['valid'] == false) continue;
    final value = row[name];
    if (value is num && value.isFinite) return true;
  }
  return false;
}

Map<String, dynamic> _buildLevelAnalysis(List<Map<String, dynamic>> rows) {
  final result = <String, dynamic>{};
  for (final name in _levelArrayNames) {
    final values = <double>[];
    for (final row in rows) {
      if (row['valid'] == false) continue;
      final value = row[name];
      if (value is num && value.isFinite) values.add(value.toDouble());
    }
    if (values.isEmpty) continue;
    final min = values.reduce(math.min);
    final max = values.reduce(math.max);
    final mean = values.reduce((a, b) => a + b) / values.length;
    result[name] = <String, dynamic>{
      'min': min,
      'max': max,
      'mean': mean,
      'count': values.length,
    };
  }
  return result;
}

AudioSweepPoint _audioSweepPointFromRow(Map<String, dynamic> row) {
  final rawMeasurements =
      (row['measurements'] as Map?) ?? const <String, dynamic>{};
  final measurements = <String, double?>{
    for (final entry in rawMeasurements.entries)
      if (entry.value is num)
        entry.key.toString(): (entry.value as num).toDouble(),
  };
  return AudioSweepPoint(
    frequencyHz: (row['frequencyHz'] as num?)?.toDouble() ?? 0,
    amplitudeVpp: (row['amplitudeVpp'] as num?)?.toDouble(),
    gainDb: (row['gainDb'] as num?)?.toDouble(),
    phaseDeg: (row['phaseDeg'] as num?)?.toDouble(),
    thdPercent: (row['thdPercent'] as num?)?.toDouble(),
    vinRms: (row['vinRms'] as num?)?.toDouble(),
    voutRms: (row['voutRms'] as num?)?.toDouble(),
    vinVpp: (row['vinVpp'] as num?)?.toDouble(),
    voutVpp: (row['voutVpp'] as num?)?.toDouble(),
    measurements: measurements,
    valid: row['valid'] != false,
    note: row['note'] as String?,
  );
}
