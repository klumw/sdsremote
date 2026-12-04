/// Deterministic monitoring and result merging for approved action plans.
///
/// The monitor validates a plan before execution, checks every step result
/// for the metrics the recipe promised, and merges the individual results into
/// one structured list and a formatted Markdown answer. The Waveform Agent
/// presents that answer; it never has to merge step results itself.
library;

import 'models/action_plan.dart';

/// State of one monitored step.
enum StepExecutionState {
  performed('performed'),
  incomplete('incomplete'),
  failed('failed');

  const StepExecutionState(this.wireName);

  /// Wire value used in the `execute_plan` result.
  final String wireName;
}

/// One extracted measurement value with its step context.
typedef MergedMeasurement = Map<String, dynamic>;

/// Monitoring result of one plan step.
class StepExecutionCheck {
  const StepExecutionCheck({
    required this.stepId,
    required this.state,
    this.summary,
    this.measurements = const <MergedMeasurement>[],
    this.missingMetrics = const <String>[],
    this.note,
  });

  /// Id of the checked step.
  final String stepId;

  /// Monitoring state.
  final StepExecutionState state;

  /// Short result summary returned by the executing sub-agent.
  final String? summary;

  /// Measurements extracted from the step result.
  final List<MergedMeasurement> measurements;

  /// Expected metrics that the result did not contain.
  final List<String> missingMetrics;

  /// Short diagnostic note.
  final String? note;

  /// Whether the step produced its expected values.
  bool get isPerformed => state == StepExecutionState.performed;

  /// Whether the step ran but some expected values are missing.
  bool get isIncomplete => state == StepExecutionState.incomplete;

  /// Whether the step failed.
  bool get isFailed => state == StepExecutionState.failed;

  Map<String, dynamic> toJson() => <String, dynamic>{
    'stepId': stepId,
    'status': state.wireName,
    if (summary != null) 'summary': summary,
    'measurementCount': measurements.length,
    if (missingMetrics.isNotEmpty) 'missingMetrics': missingMetrics,
    if (note != null) 'note': note,
  };
}

/// Complete monitoring report of one plan execution.
class PlanExecutionReport {
  const PlanExecutionReport({
    required this.steps,
    required this.mergedMeasurements,
    required this.formattedAnswer,
    required this.warnings,
  });

  /// Per-step monitoring results in plan order.
  final List<StepExecutionCheck> steps;

  /// Every extracted measurement, including its sequence context.
  final List<MergedMeasurement> mergedMeasurements;

  /// Markdown answer built from the individual measurements.
  final String formattedAnswer;

  /// Concrete missing or failed values.
  final List<String> warnings;

  /// Number of monitored steps.
  int get monitoredSteps => steps.length;

  /// Number of fully performed steps.
  int get performedSteps => steps.where((step) => step.isPerformed).length;

  /// Number of steps with missing expected values.
  int get incompleteSteps => steps.where((step) => step.isIncomplete).length;

  /// Number of failed steps.
  int get failedSteps => steps.where((step) => step.isFailed).length;

  /// Whether every monitored step produced its expected values.
  bool get isComplete =>
      steps.isNotEmpty && steps.every((step) => step.isPerformed);

  Map<String, dynamic> toJson() => <String, dynamic>{
    'status': isComplete ? 'complete' : 'incomplete',
    'monitoredSteps': monitoredSteps,
    'performedSteps': performedSteps,
    'incompleteSteps': incompleteSteps,
    'failedSteps': failedSteps,
    'steps': [for (final step in steps) step.toJson()],
    'mergedMeasurements': mergedMeasurements,
    'formattedAnswer': formattedAnswer,
    if (warnings.isNotEmpty) 'warnings': warnings,
  };
}

/// Validates plans and monitors their execution.
class PlanExecutionMonitor {
  const PlanExecutionMonitor();

  /// Checks a plan before execution.
  ///
  /// Rejects a sequence item without its sequence metadata and a plan whose
  /// sequence items are not numbered consistently. Structural plan errors are
  /// checked separately by [ActionPlan.validate].
  List<String> validatePlan(ActionPlan plan) {
    final errors = <String>[];
    final groups = <String, List<ActionStep>>{};
    for (final step in plan.steps) {
      if (!step.isSequenceItem) {
        if (step.sequenceValue != null) {
          errors.add(
            'Step "${step.id}" has a sequence value but no sequence group.',
          );
        }
        continue;
      }
      final key = step.sequenceKey;
      if (key == null || key.isEmpty) {
        errors.add('Step "${step.id}" has no sequence key.');
      }
      if (step.sequenceValue == null) {
        errors.add('Step "${step.id}" has no sequence value.');
      }
      groups.putIfAbsent(step.sequenceGroupId!, () => <ActionStep>[]).add(step);
    }
    for (final entry in groups.entries) {
      final steps = entry.value;
      final expectedCount = steps.first.sequenceCount;
      if (expectedCount != null && expectedCount != steps.length) {
        errors.add(
          'Sequence group "${entry.key}" declares $expectedCount steps but '
          'contains ${steps.length}.',
        );
      }
      final indexes = <int>{};
      for (final step in steps) {
        final index = step.sequenceIndex;
        if (index == null) {
          errors.add('Step "${step.id}" has no sequence index.');
          continue;
        }
        if (!indexes.add(index)) {
          errors.add('Sequence group "${entry.key}" repeats index $index.');
        }
      }
    }
    return errors;
  }

  /// Inspects one dispatched step result.
  StepExecutionCheck inspectStep(ActionStep step, Map<String, dynamic> result) {
    final measurements = _extractMeasurements(step, result);
    if (result['cancelled'] == true) {
      return StepExecutionCheck(
        stepId: step.id,
        state: StepExecutionState.failed,
        measurements: measurements,
        missingMetrics: step.expectedMetrics,
        note: 'cancelled',
      );
    }
    final error = result['error'];
    if (error != null) {
      return StepExecutionCheck(
        stepId: step.id,
        state: StepExecutionState.failed,
        measurements: measurements,
        missingMetrics: step.expectedMetrics,
        note: '$error',
      );
    }
    final missing = <String>[
      for (final metric in step.expectedMetrics)
        if (!_containsMetric(result, measurements, metric)) metric,
    ];
    final summary = _text(result['summary']) ?? _text(result['text']);
    return StepExecutionCheck(
      stepId: step.id,
      state: missing.isEmpty
          ? StepExecutionState.performed
          : StepExecutionState.incomplete,
      summary: summary,
      measurements: measurements,
      missingMetrics: missing,
      note: missing.isEmpty
          ? null
          : 'missing expected value(s): ${missing.join(', ')}',
    );
  }

  /// Merges the monitored steps into one report.
  PlanExecutionReport buildReport(
    ActionPlan plan,
    Map<String, Map<String, dynamic>> results,
    Map<String, StepExecutionCheck> checks,
  ) {
    final ordered = <StepExecutionCheck>[];
    final merged = <MergedMeasurement>[];
    final warnings = <String>[];
    for (final step in plan.steps) {
      if (step.kind == ActionStepKind.manual ||
          step.kind == ActionStepKind.enableGenerator ||
          step.kind == ActionStepKind.configureGenerator ||
          step.kind == ActionStepKind.configureScope ||
          step.kind == ActionStepKind.teardown) {
        continue;
      }
      final check = checks[step.id];
      if (check == null) continue;
      ordered.add(check);
      for (final measurement in check.measurements) {
        merged.add(<String, dynamic>{
          ...measurement,
          'stepId': step.id,
          'kind': step.kind.wireName,
          if (step.sequenceKey != null) 'sequenceKey': step.sequenceKey,
          if (step.sequenceValue != null) 'sequenceValue': step.sequenceValue,
          if (step.sequenceIndex != null) 'sequenceIndex': step.sequenceIndex,
          if (step.sequenceCount != null) 'sequenceCount': step.sequenceCount,
          if (step.sequenceGroupId != null)
            'sequenceGroupId': step.sequenceGroupId,
          if (step.focus != null) 'focus': step.focus,
        });
      }
      if (check.isFailed) {
        warnings.add(
          'Step ${step.id} failed'
          '${check.note == null ? '' : ' (${check.note})'}.',
        );
      } else if (check.isIncomplete) {
        warnings.add(
          'Step ${step.id} did not return ${check.missingMetrics.join(', ')}.',
        );
      }
    }

    return PlanExecutionReport(
      steps: List<StepExecutionCheck>.unmodifiable(ordered),
      mergedMeasurements: List<MergedMeasurement>.unmodifiable(merged),
      formattedAnswer: _formatAnswer(plan, ordered),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  /// Extracts every measurement-like value from a step result.
  List<MergedMeasurement> _extractMeasurements(
    ActionStep step,
    Map<String, dynamic> result,
  ) {
    final measurements = <MergedMeasurement>[];
    final seen = <String>{};

    void add(Map<String, dynamic> measurement) {
      final identity = <String>[
        '${measurement['name'] ?? ''}',
        '${measurement['value'] ?? measurement['formattedValue'] ?? ''}',
        '${measurement['amplitudeVpp'] ?? ''}',
        '${measurement['frequencyHz'] ?? ''}',
        '${measurement['channel'] ?? ''}',
      ].join('|');
      if (!seen.add(identity)) return;
      measurements.add(<String, dynamic>{
        ...measurement,
        if (step.expectedMetrics.isNotEmpty &&
            !measurement.containsKey('expectedMetric'))
          'expectedMetric': step.expectedMetrics.first,
      });
    }

    final raw = result['measurements'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is Map) {
          add(<String, dynamic>{
            for (final item in entry.entries) '${item.key}': item.value,
          });
        }
      }
    }
    final single = result['measurement'];
    if (single is Map) {
      add(<String, dynamic>{
        for (final item in single.entries) '${item.key}': item.value,
      });
    }

    final points = result['sweepPoints'];
    if (points is List) {
      for (final entry in points) {
        if (entry is! Map) continue;
        final point = <String, dynamic>{
          for (final item in entry.entries) '${item.key}': item.value,
        };
        final pointMeasurements = point['measurements'];
        if (pointMeasurements is Map) {
          for (final item in pointMeasurements.entries) {
            final value = item.value;
            if (value is! num) continue;
            add(<String, dynamic>{
              'name': '${item.key}',
              'value': value,
              'unit': _unitFor('${item.key}'),
              if (point['frequencyHz'] != null)
                'frequencyHz': point['frequencyHz'],
              if (point['amplitudeVpp'] != null)
                'amplitudeVpp': point['amplitudeVpp'],
            });
          }
        }
        for (final key in const <String>[
          'gainDb',
          'thdPercent',
          'vinVpp',
          'voutVpp',
          'vinRms',
          'voutRms',
          'phaseDeg',
        ]) {
          final value = point[key];
          if (value is! num) continue;
          add(<String, dynamic>{
            'name': key,
            'value': value,
            'unit': _unitFor(key),
            if (point['frequencyHz'] != null)
              'frequencyHz': point['frequencyHz'],
            if (point['amplitudeVpp'] != null)
              'amplitudeVpp': point['amplitudeVpp'],
          });
        }
      }
    }
    return measurements;
  }

  bool _containsMetric(
    Map<String, dynamic> result,
    List<MergedMeasurement> measurements,
    String metric,
  ) {
    final target = _normalize(metric);
    for (final measurement in measurements) {
      final name = _normalize('${measurement['name'] ?? ''}');
      if (name == target || _metricAliases(target).contains(name)) return true;
    }
    for (final entry in result.entries) {
      if (_normalize(entry.key) == target && entry.value is num) return true;
    }
    return false;
  }

  Set<String> _metricAliases(String normalized) {
    return switch (normalized) {
      'thdpercent' => <String>{'thdpercent', 'thd'},
      'thdplusnoisepercent' => <String>{'thdplusnoisepercent', 'thdplusnoise'},
      'gaindb' => <String>{'gaindb', 'gain'},
      _ => <String>{normalized},
    };
  }

  String _formatAnswer(ActionPlan plan, List<StepExecutionCheck> checks) {
    if (checks.isEmpty) return '';
    final buffer = StringBuffer('## Measurement results\n');
    final grouped = <String, List<ActionStep>>{};
    for (final step in plan.steps) {
      final group = step.sequenceGroupId;
      if (group == null) continue;
      grouped.putIfAbsent(group, () => <ActionStep>[]).add(step);
    }

    for (final step in plan.steps) {
      if (step.kind == ActionStepKind.manual ||
          step.kind == ActionStepKind.enableGenerator ||
          step.kind == ActionStepKind.configureGenerator ||
          step.kind == ActionStepKind.configureScope ||
          step.kind == ActionStepKind.teardown) {
        continue;
      }
      final group = step.sequenceGroupId;
      if (group != null) {
        if (grouped[group]?.first.id != step.id) continue;
        _writeSequence(buffer, grouped[group]!, checks);
        continue;
      }
      final check = _checkFor(checks, step.id);
      if (check == null) continue;
      _writeSingleStep(buffer, step, check);
    }
    return buffer.toString().trimRight();
  }

  void _writeSequence(
    StringBuffer buffer,
    List<ActionStep> steps,
    List<StepExecutionCheck> checks,
  ) {
    final first = steps.first;
    final metrics = <String>{
      for (final step in steps) ...step.expectedMetrics,
    }.toList();
    final key = first.sequenceKey ?? 'value';
    final frequency = _parameterNumber(first, 'frequencyHz');
    final frequencyText = frequency == null
        ? ''
        : ' at ${_formatNumber(frequency)} Hz';
    buffer
      ..writeln()
      ..writeln('**${_labelForKey(key)}$frequencyText**')
      ..writeln();
    final columns = <String>[
      '${_labelForKey(key)} (${_unitFor(key)})',
      for (final metric in metrics) _labelForMetric(metric),
    ];
    buffer
      ..writeln('| ${columns.join(' | ')} |')
      ..writeln('| ${[for (final _ in columns) '---'].join(' | ')} |');
    final missing = <String>[];
    for (final step in steps) {
      final check = _checkFor(checks, step.id);
      final cells = <String>[_formatSequenceValue(step.sequenceValue)];
      for (final metric in metrics) {
        final measurement = _measurementFor(check, metric);
        if (measurement == null) {
          cells.add('—');
          missing.add(
            '${_formatSequenceValue(step.sequenceValue)} '
            '${_labelForMetric(metric)}',
          );
        } else {
          cells.add(_formatMeasurement(measurement));
        }
      }
      buffer.writeln('| ${cells.join(' | ')} |');
    }
    if (missing.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln('Missing values: ${missing.join('; ')}.');
    }
  }

  void _writeSingleStep(
    StringBuffer buffer,
    ActionStep step,
    StepExecutionCheck check,
  ) {
    buffer
      ..writeln()
      ..writeln(
        '### ${step.expectedOutput.isEmpty ? step.id : step.expectedOutput}',
      );
    final summary = check.summary?.trim();
    if (summary != null && summary.isNotEmpty) {
      buffer
        ..writeln()
        ..writeln(summary);
    }
    if (check.measurements.isEmpty) {
      buffer
        ..writeln()
        ..writeln(
          check.isFailed
              ? 'No result was returned.'
              : 'No measured value was returned.',
        );
      return;
    }
    buffer.writeln();
    for (final measurement in check.measurements) {
      final name = '${measurement['name'] ?? measurement['metric'] ?? 'value'}';
      buffer.writeln(
        '- ${_labelForMetric(name)}: ${_formatMeasurement(measurement)}',
      );
    }
  }

  StepExecutionCheck? _checkFor(
    List<StepExecutionCheck> checks,
    String stepId,
  ) {
    for (final check in checks) {
      if (check.stepId == stepId) return check;
    }
    return null;
  }

  MergedMeasurement? _measurementFor(StepExecutionCheck? check, String metric) {
    if (check == null) return null;
    final target = _normalize(metric);
    for (final measurement in check.measurements) {
      final name = _normalize('${measurement['name'] ?? ''}');
      if (name == target || _metricAliases(target).contains(name)) {
        return measurement;
      }
    }
    return null;
  }

  double? _parameterNumber(ActionStep step, String key) {
    final parameter = step.parameters[key];
    if (parameter is LiteralParameter) {
      final value = parameter.value;
      if (value is num) return value.toDouble();
    }
    return null;
  }

  String _formatSequenceValue(Object? value) {
    if (value is num) return _formatNumber(value);
    return '${value ?? '—'}';
  }

  String _formatMeasurement(MergedMeasurement measurement) {
    final formatted = measurement['formattedValue'];
    if (formatted is String && formatted.trim().isNotEmpty) {
      return formatted.trim();
    }
    final value = measurement['value'];
    final unit = measurement['unit'];
    if (value is num) {
      final text = _formatNumber(value);
      return unit is String && unit.isNotEmpty ? '$text $unit' : text;
    }
    return '—';
  }

  String _formatNumber(num value) {
    if (!value.isFinite) return '—';
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.toInt().toString();
    }
    var text = value.toStringAsPrecision(6);
    if (text.contains('e') || text.contains('E')) return text;
    while (text.endsWith('0')) {
      text = text.substring(0, text.length - 1);
    }
    if (text.endsWith('.')) {
      text = text.substring(0, text.length - 1);
    }
    return text;
  }

  String _labelForKey(String key) {
    return switch (key) {
      'amplitudesVpp' => 'Generator amplitude',
      'startAmplitudeVpp' => 'Start amplitude',
      'stopAmplitudeVpp' => 'Stop amplitude',
      'frequencyHz' => 'Frequency',
      'frequenciesHz' => 'Frequency',
      _ => key,
    };
  }

  String _labelForMetric(String metric) {
    return switch (_normalize(metric)) {
      'thdpercent' => 'THD (%)',
      'thdplusnoisepercent' => 'THD+N (%)',
      'snrdb' => 'SNR (dB)',
      'sinaddb' => 'SINAD (dB)',
      'gaindb' => 'Gain (dB)',
      'voutpp' || 'vinvpp' => 'PKPK (V)',
      'voutvrms' || 'vinvrms' => 'RMS (V)',
      'frequencyhz' => 'Frequency (Hz)',
      _ => metric,
    };
  }

  String _unitFor(String metric) {
    return switch (_normalize(metric)) {
      'amplitudesvpp' => 'Vpp',
      'frequencyhz' || 'frequencieshz' => 'Hz',
      'thdpercent' || 'thdplusnoisepercent' || 'sinaddb' || 'snrdb' => '%',
      'gaindb' => 'dB',
      'pkpk' ||
      'pkpkv' ||
      'top' ||
      'topv' ||
      'base' ||
      'basev' ||
      'max' ||
      'maxv' ||
      'min' ||
      'minv' => 'V',
      'rise' || 'fall' || 'riseseconds' || 'fallseconds' => 's',
      'freq' || 'freqhz' => 'Hz',
      'duty' || 'dutypercent' => '%',
      _ => '',
    };
  }

  String _normalize(String value) {
    return value.toLowerCase().replaceAll(RegExp('[^a-z0-9]'), '');
  }

  String? _text(Object? value) {
    if (value is! String) return null;
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
}
