/// WaveformAgent tool that advances an approved action plan.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../cancellation.dart';
import '../planner/plan_executor.dart';

/// Registers `execute_plan` for the Waveform Agent.
Tool<Map<String, dynamic>> createExecutePlanTool({
  PlanExecutor? executor,
  CancellationToken? Function()? cancelToken,
  String agentName = 'unknown',
  void Function()? onLongRunningStart,
  void Function()? onLongRunningEnd,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'execute_plan',
    description:
        'Advances an approved measurement plan. Call it after the user '
        'approved the plan from planner_agent; pass the planRef and approve '
        'true on the first call when the user already approved it through '
        'request_user_choice. If the result has status awaiting_approval or '
        'awaiting_confirmation, relay the question to the user with '
        'request_user_choice and call again with approve true only after an '
        'explicit yes. Manual setup steps are informational and already '
        'covered by the plan approval; the executor completes them without a '
        'separate prompt. A measurement sequence is executed step by step and '
        'supervised by the execution monitor. When steps ran, the result also '
        'contains `execution` (monitor status and per-step checks), '
        '`mergedMeasurements` (every extracted value) and `formattedAnswer` '
        '(a deterministic Markdown table). Present `formattedAnswer` '
        'faithfully and name missing values from `execution.incompleteSteps` '
        'or `warnings`; never merge, recalculate or drop a value yourself. On '
        'failed present the error, the remaining steps and any partial '
        'formattedAnswer. Never claim a step result the tool did not return.',
    inputSchema: Schema.fromMap(<String, dynamic>{
      'type': 'object',
      'additionalProperties': false,
      'properties': <String, dynamic>{
        'planRef': <String, dynamic>{
          'type': 'string',
          'description':
              'The planRef returned by planner_agent. Optional when only one '
              'plan is pending.',
        },
        'approve': <String, dynamic>{
          'type': 'boolean',
          'description':
              'True when the user approved the plan or the pending step. Pass '
              'it on the first call after a request_user_choice approval and '
              'on every resume after awaiting_approval or awaiting_confirmation.',
        },
        'additionalInstructions': <String, dynamic>{
          'type': 'string',
          'description':
              'Optional extra information for the next pending step during '
              'execution, for example a corrected channel. For a correction '
              'before the plan starts, use request_user_choice with plan_ref '
              'and allow_text instead.',
        },
        'cancel': <String, dynamic>{
          'type': 'boolean',
          'description':
              'True to cancel the plan and switch the generator off.',
        },
      },
    }),
    onCall: (args) async {
      final logger = AppLogger(agentName: agentName, toolName: 'execute_plan');
      if (executor == null) {
        const result = <String, dynamic>{
          'error': 'Plan execution is not available in this context.',
        };
        await logger.logToolCall(input: args, output: result);
        return result;
      }
      onLongRunningStart?.call();
      try {
        final outcome = await executor.run(
          planRef: _stringArg(args, 'planRef'),
          approve: args['approve'] == true,
          additionalInstructions: _stringArg(args, 'additionalInstructions'),
          cancel: args['cancel'] == true,
          cancelToken: cancelToken?.call(),
        );
        await logger.logToolCall(
          input: <String, dynamic>{
            'planRef': outcome.planRef,
            'approve': args['approve'] == true,
            'cancel': args['cancel'] == true,
          },
          output: <String, dynamic>{
            'status': outcome.status.wireName,
            if (outcome.stepId != null) 'stepId': outcome.stepId,
            if (outcome.error != null) 'error': outcome.error,
          },
        );
        return outcome.toJson();
      } finally {
        onLongRunningEnd?.call();
      }
    },
  );
}

String? _stringArg(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}
