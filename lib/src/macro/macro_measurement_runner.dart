/// Contracts for headless measurement runs of a macro script.
///
/// The Macro Agent composes a measurement script; the app runner executes it
/// in a fresh [MacroEvaluator] and returns the typed result described here.
/// Results are validated in Dart, never parsed from human-readable text.
library;

/// The measurement sequence represented by a macro script.
enum MacroMeasurementMode {
  frequencySweep('frequency_sweep'),
  amplitudeSweep('amplitude_sweep'),
  audioAnalysis('audio_analysis');

  const MacroMeasurementMode(this.wireName);

  /// Name used in tool arguments and plan envelopes.
  final String wireName;

  /// Parses a wire name, or returns null when it is unknown.
  static MacroMeasurementMode? fromWire(String value) {
    final normalized = value.trim().toLowerCase();
    for (final mode in values) {
      if (mode.wireName == normalized) return mode;
    }
    return null;
  }
}

/// The x-axis array name of [mode].
String macroMeasurementAxisName(MacroMeasurementMode mode) => switch (mode) {
  MacroMeasurementMode.frequencySweep => 'frequenciesHz',
  MacroMeasurementMode.amplitudeSweep => 'amplitudesVpp',
  MacroMeasurementMode.audioAnalysis => 'analysisResults',
};

/// Everything the host needs to verify a measurement macro run.
class MacroMeasurementRunSpec {
  const MacroMeasurementRunSpec({
    required this.mode,
    required this.xValues,
    required this.requiredArrays,
    this.optionalArrays = const <String>[],
    required this.outputChannel,
    this.inputChannel,
    this.generatorChannel,
    this.usesGenerator = true,
    this.autoSetup = false,
    this.restoreDeviceState = false,
    this.nonInvasive = false,
    this.requiredAnalyses = const <String>[],
    this.maxMeasurements = 300,
    this.maxStatements = 5000,
    this.maxDuration = const Duration(minutes: 10),
  });

  final MacroMeasurementMode mode;

  /// The exact axis values the macro must measure, in order.
  final List<double> xValues;

  /// Metric array names that must contain one finite value per x value.
  final List<String> requiredArrays;

  /// Arrays included when present but not required for a valid run.
  final List<String> optionalArrays;

  final int outputChannel;
  final int? inputChannel;
  final int? generatorChannel;
  final bool usesGenerator;

  /// Whether the runner runs Auto Setup (ASET) before the script.
  ///
  /// The prelude has already enabled the traces and switched the generator
  /// output on, so ASET scales the scope for the actual signal. The script's
  /// own `setTimebaseFor` and `fitVerticalScale` calls still refine the
  /// settings per point.
  final bool autoSetup;

  /// Whether the runner snapshots and restores the scope and generator state.
  ///
  /// The scope snapshot covers `TDIV` and the `VDIV`/`OFST` values of the
  /// trace channels. The generator snapshot covers waveform, frequency,
  /// amplitude and offset of the generator channel. Restoring runs in the
  /// cleanup path even when the script fails.
  final bool restoreDeviceState;

  /// Whether the run is read-only and must not change the scope or generator.
  ///
  /// The prelude then only connects the oscilloscope, and the script may not
  /// use SCPI commands or scope-changing builtins.
  final bool nonInvasive;

  /// Tool names that must appear in the recorded `analyze(...)` results.
  final List<String> requiredAnalyses;

  final int maxMeasurements;
  final int maxStatements;
  final Duration maxDuration;

  String get axisName => macroMeasurementAxisName(mode);

  int get expectedPoints => xValues.length;

  /// Channels whose traces must be enabled before the run.
  List<int> get traceChannels => <int>[
    outputChannel,
    if (inputChannel != null && inputChannel != outputChannel) inputChannel!,
  ];
}

/// One request to execute a measurement macro.
class MacroMeasurementRunRequest {
  const MacroMeasurementRunRequest({
    required this.script,
    required this.spec,
    this.isCancelled,
  });

  final String script;
  final MacroMeasurementRunSpec spec;
  final bool Function()? isCancelled;
}

/// Executes one measurement macro request.
typedef MacroMeasurementRunner =
    Future<MacroMeasurementRunResult> Function(
      MacroMeasurementRunRequest request,
    );

/// The verified outcome of a measurement macro run.
class MacroMeasurementRunResult {
  const MacroMeasurementRunResult({
    required this.ok,
    required this.verified,
    required this.complete,
    required this.cancelled,
    required this.timedOut,
    required this.error,
    required this.lintErrors,
    required this.warnings,
    required this.expectedPoints,
    required this.measuredPoints,
    required this.missingArrays,
    required this.lengthMismatches,
    required this.xValuesMatch,
    required this.values,
    required this.printOutput,
    required this.durationMs,
    required this.script,
    this.analyses = const <Map<String, dynamic>>[],
    this.missingAnalyses = const <String>[],
    this.failedAnalyses = const <String>[],
  });

  /// A failed run that never produced a result.
  factory MacroMeasurementRunResult.failure({
    required String error,
    List<String> lintErrors = const <String>[],
    List<String> warnings = const <String>[],
    List<String> printOutput = const <String>[],
    Map<String, Object> values = const <String, Object>{},
    int expectedPoints = 0,
    int durationMs = 0,
    String script = '',
    bool cancelled = false,
    bool timedOut = false,
  }) {
    return MacroMeasurementRunResult(
      ok: false,
      verified: false,
      complete: false,
      cancelled: cancelled,
      timedOut: timedOut,
      error: error,
      lintErrors: lintErrors,
      warnings: warnings,
      expectedPoints: expectedPoints,
      measuredPoints: 0,
      missingArrays: const <String>[],
      lengthMismatches: const <String, int>{},
      xValuesMatch: false,
      values: values,
      printOutput: printOutput,
      durationMs: durationMs,
      script: script,
    );
  }

  /// Whether the run completed, verified and was neither cancelled nor timed
  /// out.
  final bool ok;

  /// Whether the result arrays match the plan.
  final bool verified;

  /// Whether the evaluator ran the script to the end.
  final bool complete;
  final bool cancelled;
  final bool timedOut;

  /// Runtime error, if any.
  final String? error;

  /// Lint errors found before execution.
  final List<String> lintErrors;

  /// Non-fatal verification warnings.
  final List<String> warnings;

  final int expectedPoints;
  final int measuredPoints;

  /// Required arrays that were absent or not numeric.
  final List<String> missingArrays;

  /// Required arrays whose length differs from the planned point count.
  final Map<String, int> lengthMismatches;

  /// Whether the measured x values equal the planned values.
  final bool xValuesMatch;

  /// Typed variables and arrays of the run.
  final Map<String, Object> values;

  final List<String> printOutput;
  final int durationMs;

  /// The script that was executed (including the host prelude).
  final String script;

  /// Structured results of the `analyze(...)` statements in script order.
  final List<Map<String, dynamic>> analyses;

  /// Required analysis tool names that were not executed.
  final List<String> missingAnalyses;

  /// Required analysis tool names whose result reported an error.
  final List<String> failedAnalyses;

  /// Returns a numeric array, or null when the name is absent or any element
  /// is not a finite number.
  List<double>? numericArray(String name) {
    final value = values[name];
    if (value is! List || value.isEmpty) return null;
    final result = <double>[];
    for (final element in value) {
      if (element is num && element.isFinite) {
        result.add(element.toDouble());
        continue;
      }
      // A macro often appends a raw SCPI query response. The evaluator
      // returns it as a string (echo and unit stripped), so accept numeric
      // strings here instead of forcing arithmetic in the script.
      if (element is String) {
        final parsed = double.tryParse(element.trim());
        if (parsed != null && parsed.isFinite) {
          result.add(parsed);
          continue;
        }
      }
      return null;
    }
    return result;
  }

  /// Returns a boolean array. Numeric 0/1 values are accepted.
  List<bool>? boolArray(String name) {
    final value = values[name];
    if (value is! List || value.isEmpty) return null;
    final result = <bool>[];
    for (final element in value) {
      if (element is bool) {
        result.add(element);
      } else if (element is num && element.isFinite) {
        if (element == 0) {
          result.add(false);
        } else if (element == 1) {
          result.add(true);
        } else {
          return null;
        }
      } else {
        return null;
      }
    }
    return result;
  }

  /// Returns a string array, or null when the name is absent or contains
  /// non-string elements.
  List<String>? stringArray(String name) {
    final value = values[name];
    if (value is! List) return null;
    final result = <String>[];
    for (final element in value) {
      if (element is! String) return null;
      result.add(element);
    }
    return result;
  }

  /// A compact JSON-safe summary for the Macro Agent model.
  ///
  /// The complete arrays stay in this result; only lengths and first/last
  /// values are exposed so the tool result does not grow with the point count.
  Map<String, dynamic> toToolSummary({int printTail = 20}) {
    final arrays = <String, dynamic>{};
    final scalars = <String, dynamic>{};
    for (final entry in values.entries) {
      final value = entry.value;
      if (value is List) {
        arrays[entry.key] = <String, dynamic>{
          'length': value.length,
          if (value.isNotEmpty) 'first': _jsonSafe(value.first),
          if (value.isNotEmpty) 'last': _jsonSafe(value.last),
        };
      } else {
        scalars[entry.key] = _jsonSafe(value);
      }
    }
    final tail = printOutput.length <= printTail
        ? printOutput
        : printOutput.sublist(printOutput.length - printTail);
    return <String, dynamic>{
      'ok': ok,
      'verified': verified,
      'complete': complete,
      'cancelled': cancelled,
      'timedOut': timedOut,
      'expectedPoints': expectedPoints,
      'measuredPoints': measuredPoints,
      'missingArrays': missingArrays,
      'lengthMismatches': lengthMismatches,
      'xValuesMatch': xValuesMatch,
      'error': error,
      'lintErrors': lintErrors,
      'warnings': warnings,
      'durationMs': durationMs,
      'arrays': arrays,
      'variables': scalars,
      'printTail': tail,
      if (analyses.isNotEmpty)
        'analyses': <Map<String, dynamic>>[
          for (final entry in analyses)
            <String, dynamic>{
              'tool': entry['tool'],
              if (entry['arguments'] is Map) 'arguments': entry['arguments'],
              if (entry['result'] is Map &&
                  macroAnalysisResultHasError(
                    Map<String, dynamic>.from(entry['result'] as Map),
                  ))
                'error': (entry['result'] as Map)['error'],
            },
        ],
      if (missingAnalyses.isNotEmpty) 'missingAnalyses': missingAnalyses,
      if (failedAnalyses.isNotEmpty) 'failedAnalyses': failedAnalyses,
      // Only a failed run needs the script for correction; a successful run
      // would only add tokens.
      if (!ok)
        'script': script.length <= 8000
            ? script
            : script.substring(script.length - 8000),
    };
  }

  static Object? _jsonSafe(Object value) {
    if (value is num && !value.isFinite) return null;
    return value;
  }
}

/// The outcome of verifying typed result arrays against a plan.
class MacroMeasurementVerification {
  const MacroMeasurementVerification({
    required this.verified,
    required this.xValuesMatch,
    required this.measuredPoints,
    required this.missingArrays,
    required this.lengthMismatches,
    required this.warnings,
  });

  final bool verified;
  final bool xValuesMatch;
  final int measuredPoints;
  final List<String> missingArrays;
  final Map<String, int> lengthMismatches;
  final List<String> warnings;
}

/// Verifies the typed arrays of a measurement run against [expectedX].
///
/// The axis array is always checked. Required metric arrays must be numeric,
/// finite and the same length as the planned points. Optional arrays only add
/// warnings. A shorter axis array is a partial run; a longer one is a failure.
MacroMeasurementVerification verifyMacroMeasurementValues({
  required Map<String, Object> values,
  required MacroMeasurementMode mode,
  required List<double> expectedX,
  required List<String> requiredArrays,
  List<String> optionalArrays = const <String>[],
}) {
  final axisName = macroMeasurementAxisName(mode);
  final warnings = <String>[];
  final missingArrays = <String>[];
  final lengthMismatches = <String, int>{};
  final expectedLength = expectedX.length;

  final rawAxis = values[axisName];
  final axis = _asNumericArray(rawAxis);
  if (axis == null) {
    missingArrays.add(axisName);
    return MacroMeasurementVerification(
      verified: false,
      xValuesMatch: false,
      measuredPoints: 0,
      missingArrays: missingArrays,
      lengthMismatches: lengthMismatches,
      warnings: warnings,
    );
  }

  final measuredPoints = axis.length < expectedLength
      ? axis.length
      : expectedLength;
  var xValuesMatch = axis.length == expectedLength;
  if (axis.length < expectedLength) {
    warnings.add(
      'The macro stopped after $measuredPoints of $expectedLength planned '
      'points.',
    );
  } else if (axis.length > expectedLength) {
    warnings.add(
      'The macro produced ${axis.length} points but $expectedLength were '
      'planned.',
    );
  }
  for (var i = 0; i < measuredPoints; i++) {
    final expected = expectedX[i];
    final actual = axis[i];
    final tolerance = expected.abs() * 1e-6;
    if ((actual - expected).abs() > (tolerance < 1e-9 ? 1e-9 : tolerance)) {
      xValuesMatch = false;
      warnings.add(
        'Measured point ${i + 1} is $actual instead of the planned $expected.',
      );
      break;
    }
  }

  for (final name in requiredArrays) {
    final array = _asNumericArray(values[name]);
    if (array == null) {
      missingArrays.add(name);
      continue;
    }
    if (array.length != expectedLength) {
      lengthMismatches[name] = array.length;
    }
  }

  for (final name in optionalArrays) {
    if (name == axisName || requiredArrays.contains(name)) continue;
    final raw = values[name];
    if (raw == null) continue;
    if (raw is List && raw.isNotEmpty && raw.first is String) {
      if (raw.length != expectedLength) {
        warnings.add('Optional array $name has ${raw.length} entries.');
      }
      continue;
    }
    if (raw is List && raw.isNotEmpty && raw.every((value) => value is bool)) {
      if (raw.length != expectedLength) {
        warnings.add('Optional array $name has ${raw.length} entries.');
      }
      continue;
    }
    final array = _asNumericArray(raw);
    if (array == null) {
      warnings.add('Optional array $name is not numeric.');
      continue;
    }
    if (array.length != expectedLength) {
      warnings.add('Optional array $name has ${array.length} entries.');
    }
  }

  final verified =
      xValuesMatch &&
      missingArrays.isEmpty &&
      lengthMismatches.isEmpty &&
      axis.length == expectedLength;
  return MacroMeasurementVerification(
    verified: verified,
    xValuesMatch: xValuesMatch,
    measuredPoints: measuredPoints,
    missingArrays: missingArrays,
    lengthMismatches: lengthMismatches,
    warnings: warnings,
  );
}

/// Whether a structured analysis result reports an error.
bool macroAnalysisResultHasError(Map<String, dynamic> result) {
  final error = result['error'];
  if (error == null) return false;
  if (error is String) return error.trim().isNotEmpty;
  return true;
}

/// Outcome of verifying the recorded `analyze(...)` results against a plan.
class MacroAnalysisVerification {
  const MacroAnalysisVerification({
    required this.verified,
    required this.missingAnalyses,
    required this.failedAnalyses,
    required this.warnings,
  });

  final bool verified;
  final List<String> missingAnalyses;
  final List<String> failedAnalyses;
  final List<String> warnings;
}

/// Verifies that every required analysis tool ran successfully.
MacroAnalysisVerification verifyMacroAnalysisResults({
  required List<Map<String, dynamic>> analyses,
  required List<String> requiredTools,
}) {
  final remaining = List<Map<String, dynamic>>.of(analyses);
  final missing = <String>[];
  final failed = <String>[];
  final warnings = <String>[];
  for (final tool in requiredTools) {
    final index = remaining.indexWhere((entry) => entry['tool'] == tool);
    if (index < 0) {
      missing.add(tool);
      continue;
    }
    final entry = remaining.removeAt(index);
    final result = entry['result'];
    if (result is! Map ||
        macroAnalysisResultHasError(Map<String, dynamic>.from(result))) {
      failed.add(tool);
    }
  }
  if (remaining.isNotEmpty) {
    warnings.add(
      'The script ran ${remaining.length} additional analysis tool(s) not '
      'required by the plan.',
    );
  }
  for (final tool in failed) {
    warnings.add('The analysis "$tool" reported an error.');
  }
  if (missing.isNotEmpty) {
    warnings.add('Missing required analyses: ${missing.join(', ')}.');
  }
  if (requiredTools.isEmpty) {
    warnings.add('No analyses were required by the plan.');
  }
  return MacroAnalysisVerification(
    verified: requiredTools.isNotEmpty && missing.isEmpty && failed.isEmpty,
    missingAnalyses: missing,
    failedAnalyses: failed,
    warnings: warnings,
  );
}

List<double>? _asNumericArray(Object? value) {
  if (value is! List || value.isEmpty) return null;
  final result = <double>[];
  for (final element in value) {
    if (element is num && element.isFinite) {
      result.add(element.toDouble());
      continue;
    }
    // Appended SCPI query responses arrive as numeric strings; accept them so
    // the verification matches the typed result mapping.
    if (element is String) {
      final parsed = double.tryParse(element.trim());
      if (parsed != null && parsed.isFinite) {
        result.add(parsed);
        continue;
      }
    }
    return null;
  }
  return result;
}
