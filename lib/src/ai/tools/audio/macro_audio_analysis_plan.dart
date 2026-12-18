/// Validation, plan envelope and result builder for read-only audio analysis
/// macro plans.
///
/// The Audio Agent passes one or more single-acquisition audio tool requests
/// to the Macro Agent. The host runs them through the `analyze(...)` builtin
/// on one shared fresh acquisition snapshot and returns their structured
/// results.
library;

import '../../../macro/macro_measurement_runner.dart';
import '../macro_sequence_plan.dart';
import 'audio_tools.dart';

/// One read-only audio analysis request.
class AudioMacroAnalysisRequest {
  const AudioMacroAnalysisRequest({
    required this.tool,
    required this.arguments,
  });

  final String tool;
  final Map<String, Object?> arguments;

  Map<String, Object?> toJson() => <String, Object?>{
    'tool': tool,
    'arguments': arguments,
  };
}

/// A validated read-only audio analysis plan.
class AudioMacroAnalysisPlan {
  const AudioMacroAnalysisPlan({required this.analyses});

  final List<AudioMacroAnalysisRequest> analyses;

  bool get isReadOnly => true;

  Map<String, Object?> toEnvelope() => <String, Object?>{
    'mode': MacroMeasurementMode.audioAnalysis.wireName,
    'analyses': <Map<String, Object?>>[
      for (final analysis in analyses) analysis.toJson(),
    ],
  };

  MacroMeasurementRunSpec toRunSpec() => MacroMeasurementRunSpec(
    mode: MacroMeasurementMode.audioAnalysis,
    xValues: const <double>[],
    requiredArrays: const <String>[],
    outputChannel: 1,
    usesGenerator: false,
    autoSetup: false,
    restoreDeviceState: false,
    nonInvasive: true,
    requiredAnalyses: <String>[for (final analysis in analyses) analysis.tool],
  );
}

/// Validates tool arguments into an [AudioMacroAnalysisPlan].
///
/// Accepts either an `analyses` list of `{tool, arguments}` entries or a
/// single `tool` with optional `arguments`.
AudioMacroAnalysisPlan normalizeAudioMacroAnalysisPlan(
  Map<String, dynamic> args,
) {
  Object? raw = args['analyses'];
  if (raw == null && args['tool'] is String) {
    raw = <Map<String, dynamic>>[
      <String, dynamic>{
        'tool': args['tool'],
        if (args['arguments'] != null) 'arguments': args['arguments'],
      },
    ];
  }
  if (raw is! List || raw.isEmpty) {
    throw const MacroMeasurementPlanException(
      'INVALID_ANALYSES',
      'analyses must contain at least one audio analysis request.',
    );
  }
  if (raw.length > 50) {
    throw const MacroMeasurementPlanException(
      'INVALID_ANALYSES',
      'analyses may contain at most 50 requests.',
    );
  }
  final analyses = <AudioMacroAnalysisRequest>[];
  for (final element in raw) {
    if (element is! Map) {
      throw const MacroMeasurementPlanException(
        'INVALID_ANALYSES',
        'Every analysis must be an object with tool and arguments.',
      );
    }
    final map = Map<String, dynamic>.from(element);
    final toolValue = map['tool'];
    if (toolValue is! String || toolValue.trim().isEmpty) {
      throw const MacroMeasurementPlanException(
        'INVALID_ANALYSES',
        'Every analysis needs a tool name.',
      );
    }
    final tool = toolValue.trim();
    if (!macroAudioAnalysisToolNames.contains(tool)) {
      throw MacroMeasurementPlanException(
        'INVALID_ANALYSIS_TOOL',
        'Unsupported audio analysis tool "$tool".',
      );
    }
    final arguments = <String, Object?>{};
    final rawArguments = map['arguments'];
    if (rawArguments != null) {
      if (rawArguments is! Map) {
        throw MacroMeasurementPlanException(
          'INVALID_ANALYSIS_ARGUMENTS',
          'The arguments of "$tool" must be an object.',
        );
      }
      for (final entry in rawArguments.entries) {
        final key = entry.key.toString();
        final value = entry.value;
        if (value == null) continue;
        if (value is num && !value.isFinite) {
          throw MacroMeasurementPlanException(
            'INVALID_ANALYSIS_ARGUMENTS',
            'The argument "$key" of "$tool" must be finite.',
          );
        }
        if (value is! String && value is! num && value is! bool) {
          throw MacroMeasurementPlanException(
            'INVALID_ANALYSIS_ARGUMENTS',
            'The argument "$key" of "$tool" must be a string, number or '
                'boolean.',
          );
        }
        arguments[key] = value;
      }
    }
    analyses.add(AudioMacroAnalysisRequest(tool: tool, arguments: arguments));
  }
  return AudioMacroAnalysisPlan(analyses: analyses);
}

/// Converts a macro analysis run into the structured tool result.
Map<String, dynamic> buildAudioAnalysisToolResult({
  required AudioMacroAnalysisPlan plan,
  required MacroMeasurementRunResult run,
}) {
  final hasError = run.analyses.any((entry) {
    final result = entry['result'];
    return result is! Map ||
        macroAnalysisResultHasError(Map<String, dynamic>.from(result));
  });
  final ok = run.ok && !hasError;
  return <String, dynamic>{
    'ok': ok,
    'mode': MacroMeasurementMode.audioAnalysis.wireName,
    'analysisCount': plan.analyses.length,
    'executedCount': run.analyses.length,
    'analyses': run.analyses,
    'missingAnalyses': run.missingAnalyses,
    'failedAnalyses': run.failedAnalyses,
    'summary': ok
        ? 'Executed ${run.analyses.length} read-only audio analyses on one '
              'acquisition snapshot.'
        : 'The audio analyses did not all complete.',
    'warnings': run.warnings,
    'error': run.error,
    'verified': run.verified,
    'durationMs': run.durationMs,
  };
}
