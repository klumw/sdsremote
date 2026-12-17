/// Tool that lints and executes a complete measurement macro.
///
/// The Macro Agent's measurement-runner mode uses this tool. The script is
/// an in-memory string; the tool never reads or writes the Macro Editor.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../macro/macro_linter.dart';
import '../../macro/macro_measurement_runner.dart';
import '../cancellation.dart';

/// Creates the `run_measurement_macro` tool.
///
/// [activeSpec] returns the plan of the current [runMeasurementPlan] call.
/// [onResult] receives every full result so the agent wrapper can return the
/// typed arrays without asking the model to transcribe them.
Tool<Map<String, dynamic>> createRunMeasurementMacroTool({
  required MacroMeasurementRunner run,
  required MacroMeasurementRunSpec? Function() activeSpec,
  required void Function(MacroMeasurementRunResult result) onResult,
  bool Function()? isCancelled,
  CancellationToken? Function()? cancelToken,
  int Function()? executionCount,
  void Function()? onExecution,
  int maxExecutions = 2,
  String agentName = 'unknown',
}) {
  var localExecutions = 0;
  return Tool<Map<String, dynamic>>(
    name: 'run_measurement_macro',
    description:
        'Lint and execute one COMPLETE measurement macro. Pass the whole script '
        'as "content", one statement per line. The tool lints the script '
        'before the single execution; validate_macro is only an optional '
        'preflight. Do not add any baseline setup: '
        'the host injects the configured scope transport, the channel trace '
        'commands, the trigger source, TRMD AUTO (scope running), the '
        'signal-generator connect and OUTP<n> ON. The script must append '
        'exactly one value per measured point to '
        'the result arrays named by the measurement plan. Returns a compact '
        'summary with array lengths, missing arrays, lint/runtime errors and a '
        'short print tail; the host keeps the complete arrays. If the run '
        'fails, fix the reported problem and call the tool once more. Do not '
        'call it more than twice.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'content': {
          'type': 'string',
          'description':
              'The complete measurement macro source. Use the result array '
              'names from the measurement plan and copy the planned decimal '
              'literals verbatim (the macro language has no exponent '
              'notation).',
        },
      },
      'required': <String>['content'],
    }),
    onCall: (args) async {
      final content = args['content'] as String? ?? '';
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'run_measurement_macro',
      );
      final spec = activeSpec();
      if (spec == null) {
        return <String, dynamic>{
          'ok': false,
          'error': 'No measurement plan is active for this run.',
        };
      }
      // Capture the token for this execution. The agent may start another
      // plan while this script is still finishing, so reading a mutable field
      // later could lose the cancellation.
      final runToken = cancelToken?.call();
      bool runCancelled() =>
          isCancelled?.call() == true || runToken?.isCancelled == true;

      final lintErrors = <String>[
        for (final error in lintMacro(content))
          'Line ${error.line}: ${error.message}',
      ];
      if (lintErrors.isNotEmpty) {
        final result = MacroMeasurementRunResult.failure(
          error: 'The measurement macro has lint errors.',
          lintErrors: lintErrors,
          expectedPoints: spec.expectedPoints,
          script: content,
        );
        onResult(result);
        logger.logToolCall(
          input: {'content_length': content.length},
          output: {'ok': false, 'lint_error_count': lintErrors.length},
        );
        return result.toToolSummary();
      }

      if (runCancelled()) {
        final result = MacroMeasurementRunResult.failure(
          error: 'The measurement macro was cancelled.',
          expectedPoints: spec.expectedPoints,
          cancelled: true,
          script: content,
        );
        onResult(result);
        return result.toToolSummary();
      }

      final usedExecutions = executionCount?.call() ?? localExecutions;
      if (usedExecutions >= maxExecutions) {
        final result = MacroMeasurementRunResult.failure(
          error:
              'The measurement macro execution limit of $maxExecutions was '
              'reached.',
          expectedPoints: spec.expectedPoints,
          script: content,
        );
        onResult(result);
        return result.toToolSummary();
      }
      if (onExecution != null) {
        onExecution();
      } else {
        localExecutions++;
      }

      final MacroMeasurementRunResult result;
      try {
        result = await run(
          MacroMeasurementRunRequest(
            script: content,
            spec: spec,
            isCancelled: runCancelled,
          ),
        );
      } on Object catch (e) {
        final failure = MacroMeasurementRunResult.failure(
          error: 'The measurement macro failed to run: $e',
          expectedPoints: spec.expectedPoints,
          script: content,
        );
        onResult(failure);
        logger.error('Measurement macro failed to run: $e');
        return failure.toToolSummary();
      }
      onResult(result);
      logger.logToolCall(
        input: {
          'content_length': content.length,
          'execution': usedExecutions + 1,
        },
        output: {
          'ok': result.ok,
          'measured_points': result.measuredPoints,
          'missing_arrays': result.missingArrays.length,
        },
      );
      return result.toToolSummary();
    },
  );
}
