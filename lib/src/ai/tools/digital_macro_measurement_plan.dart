/// Normalization and result rows for the Digital Agent's macro sequences.
///
/// The Digital Agent passes an explicit digital measurement plan to the Macro
/// Agent. This file validates that plan deterministically and converts the
/// typed macro arrays back into the point rows the Waveform Agent presents as
/// `sweepPoints`. Every metric maps to a native `PAVA` quantity of the
/// SDS1000X-E, so the composed macro needs no app-side waveform analysis.
library;

import 'dart:math' as math;

import '../../macro/macro_measurement_runner.dart';
import '../../macro/macro_print_formatter.dart';
import 'macro_sequence_plan.dart';

export 'macro_sequence_plan.dart'
    show MacroGeneratorSettings, MacroMeasurementPlanException;

/// A per-point digital metric the Digital Agent can request.
enum DigitalMacroMetric {
  pkpk('pkpk', 'pkpkV', 'PKPK', 'V', 'Peak-to-peak voltage'),
  top('top', 'topV', 'TOP', 'V', 'Top level'),
  base('base', 'baseV', 'BASE', 'V', 'Base level'),
  max('max', 'maxV', 'MAX', 'V', 'Maximum voltage'),
  min('min', 'minV', 'MIN', 'V', 'Minimum voltage'),
  rise('rise', 'riseSeconds', 'RISE', 's', 'Rise time'),
  fall('fall', 'fallSeconds', 'FALL', 's', 'Fall time'),
  freq('freq', 'freqHz', 'FREQ', 'Hz', 'Frequency'),
  duty('duty', 'dutyPercent', 'DUTY', '%', 'Duty cycle');

  const DigitalMacroMetric(
    this.wireName,
    this.arrayName,
    this.pavaKind,
    this.unit,
    this.label,
  );

  /// Name used in the tool arguments, the plan envelope and the result rows.
  final String wireName;

  /// Macro result array that holds this metric.
  final String arrayName;

  /// Native PAVA measurement parameter the macro queries.
  final String pavaKind;

  /// Physical unit of the measured value.
  final String unit;

  /// Human-readable metric label for the plan envelope.
  final String label;

  /// Parses a wire name, or returns null when it is unknown.
  static DigitalMacroMetric? fromWire(String value) {
    final normalized = value.trim().toLowerCase();
    for (final metric in values) {
      if (metric.wireName == normalized) return metric;
    }
    return null;
  }
}

/// A validated digital measurement sequence plan.
class DigitalMacroMeasurementPlan {
  const DigitalMacroMeasurementPlan({
    required this.mode,
    required this.xValues,
    required this.metrics,
    required this.channel,
    required this.generator,
    required this.settleSeconds,
    this.fixedFrequencyHz,
  });

  final MacroMeasurementMode mode;

  /// The explicit frequency or amplitude values, in measurement order.
  final List<double> xValues;

  final List<DigitalMacroMetric> metrics;

  /// Scope channel that carries the digital signal.
  final int channel;

  final MacroGeneratorSettings generator;
  final double settleSeconds;

  /// Fixed generator frequency of an amplitude sweep.
  final double? fixedFrequencyHz;

  String get axisName => macroMeasurementAxisName(mode);

  /// The decimal literals the Macro Agent must copy into the script.
  ///
  /// The macro language has no exponent notation, so the literals are fixed
  /// decimals. Values that would need an exponent are rejected during
  /// normalization.
  List<String> get xLiterals => <String>[
    for (final value in xValues) formatMacroScpiNumber(value),
  ];

  List<String> get requiredArrays => <String>[
    for (final metric in metrics) metric.arrayName,
  ];

  List<String> get optionalArrays => const <String>['valid', 'notes'];

  Map<String, Object?> toEnvelope() => <String, Object?>{
    'mode': mode.wireName,
    'axisName': axisName,
    'axisValues': xValues,
    'axisLiterals': xLiterals,
    if (fixedFrequencyHz != null) 'fixedFrequencyHz': fixedFrequencyHz,
    'pointCount': xValues.length,
    'channel': 'ch$channel',
    'metrics': <String>[for (final metric in metrics) metric.wireName],
    'resultArrays': requiredArrays,
    'metricArrays': <Map<String, Object?>>[
      for (final metric in metrics)
        <String, Object?>{
          'metric': metric.wireName,
          'array': metric.arrayName,
          'scpi': metric.pavaKind,
          'unit': metric.unit,
          'label': metric.label,
        },
    ],
    'optionalArrays': optionalArrays,
    'generator': generator.toJson(),
    'settleSeconds': settleSeconds,
  };

  MacroMeasurementRunSpec toRunSpec() => MacroMeasurementRunSpec(
    mode: mode,
    xValues: List<double>.unmodifiable(xValues),
    requiredArrays: requiredArrays,
    optionalArrays: optionalArrays,
    outputChannel: channel,
    generatorChannel: generator.channel,
    usesGenerator: true,
  );
}

/// Validates tool arguments into a [DigitalMacroMeasurementPlan].
///
/// A missing channel, metric or generator setting throws a
/// [MacroMeasurementPlanException] with a `needsInput` question where the user
/// can supply the missing value.
DigitalMacroMeasurementPlan normalizeDigitalMacroMeasurementPlan(
  Map<String, dynamic> args,
) {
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
      'metrics must name at least one digital metric.',
    );
  }

  final channel = parseMacroPlanChannel(args['channel']);
  if (channel == null) {
    throw const MacroMeasurementPlanException(
      'INVALID_CHANNEL',
      'channel must be ch1, ch2, ch3 or ch4.',
    );
  }

  final generator = parseMacroPlanGenerator(args['generator']);
  final settleSeconds = parseMacroPlanSettleSeconds(args['settleSeconds']);

  final List<double> xValues;
  double? fixedFrequencyHz;
  if (mode == MacroMeasurementMode.frequencySweep) {
    xValues = parseMacroPlanValues(
      args['frequenciesHz'],
      fieldName: 'frequenciesHz',
    );
  } else {
    fixedFrequencyHz = parseMacroPlanPositiveNumber(
      args['amplitudeSweepFrequencyHz'],
      fieldName: 'amplitudeSweepFrequencyHz',
    );
    xValues = parseMacroPlanValues(
      args['amplitudesVpp'],
      fieldName: 'amplitudesVpp',
    );
  }

  return DigitalMacroMeasurementPlan(
    mode: mode,
    xValues: xValues,
    metrics: metrics,
    channel: channel,
    generator: generator,
    settleSeconds: settleSeconds,
    fixedFrequencyHz: fixedFrequencyHz,
  );
}

List<DigitalMacroMetric> _parseMetrics(Object? value) {
  if (value is! List || value.isEmpty) return const <DigitalMacroMetric>[];
  final result = <DigitalMacroMetric>[];
  for (final element in value) {
    if (element is! String) {
      throw const MacroMeasurementPlanException(
        'INVALID_METRICS',
        'Every metric must be a string.',
      );
    }
    final metric = DigitalMacroMetric.fromWire(element);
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

/// Converts a macro run into point rows for the Digital Agent.
///
/// Every planned point produces one row. Points the macro did not reach stay
/// in the list with `valid: false` and a note; missing metric arrays are named
/// in `missingMetrics` and in the row note.
Map<String, dynamic> buildDigitalMacroMeasurementToolResult({
  required DigitalMacroMeasurementPlan plan,
  required MacroMeasurementRunResult run,
}) {
  final axis = run.numericArray(plan.axisName);
  final metricArrays = <DigitalMacroMetric, List<double>?>{};
  final missingMetrics = <String>[];
  for (final metric in plan.metrics) {
    final array = run.numericArray(metric.arrayName);
    metricArrays[metric] = array;
    if (array == null) missingMetrics.add(metric.arrayName);
  }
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
      row[metric.wireName] = value;
      measurements[metric.wireName] = value;
    }
    if (measurements.isNotEmpty) {
      row['measurements'] = measurements;
      row['values'] = Map<String, double>.of(measurements);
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
      for (final metric in plan.metrics) metric.wireName,
    ],
    'unitByQuantity': <String, String>{
      for (final metric in plan.metrics) metric.wireName: metric.unit,
    },
    'availableChannels': <String>['ch${plan.channel}'],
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
