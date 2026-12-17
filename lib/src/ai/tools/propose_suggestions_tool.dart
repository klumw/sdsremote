import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';

/// Generates duplicate-free suggestions for a problem.
///
/// [count] is the number of suggestions still needed in the current round.
typedef ProposeSuggestionsProvider =
    Future<Map<String, dynamic>> Function({required String problem, int count});

/// Registers `propose_suggestions` for the Waveform Agent.
///
/// The provider owns the suggestion memory and the model call. The tool only
/// validates the arguments, suspends the outer response timeout while the
/// inner model call runs, and turns failures into a tool error.
Tool<Map<String, dynamic>> createProposeSuggestionsTool({
  required ProposeSuggestionsProvider? propose,
  String agentName = 'unknown',
  void Function()? onLongRunningStart,
  void Function()? onLongRunningEnd,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'propose_suggestions',
    description:
        'Generate NEW, substantively different troubleshooting suggestions '
        'for a wave-measurement problem. Call this before writing any '
        'solution idea, possible cause or next step. Pass a concise problem '
        'summary in `problem`; pass count 1 for the normal single next action, '
        'or up to 3 only when the user explicitly asks for alternatives. The '
        'tool filters suggestions that were already proposed, tried, rejected '
        'or failed, so never invent additional suggestions outside its '
        'result. Present the returned titles, categories and details '
        'faithfully. If the result contains `clarifyingQuestions`, ask those '
        'questions instead of proposing solutions, one decisive question per '
        'turn; a small-option clarifying question may use '
        'request_user_choice. Call it at most twice per user request and do '
        'not repeat an identical call.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'problem': {
          'type': 'string',
          'description':
              'Concise summary of the wave-measurement problem, including '
              'the measurement setup and what the user has already tried.',
        },
        'count': {
          'type': 'integer',
          'minimum': 1,
          'maximum': 3,
          'description':
              'Number of new suggestions needed (1-3). Default 1; use 1 for a '
              'normal single next action and up to 3 only when the user '
              'explicitly asks for alternatives.',
        },
      },
      'required': ['problem'],
    }),
    onCall: (args) async {
      final problem = args['problem']?.toString().trim() ?? '';
      if (problem.isEmpty) {
        return <String, dynamic>{
          'error': '"problem" is required.',
          'suggestions': <dynamic>[],
        };
      }
      final rawCount = args['count'];
      final count = rawCount is num ? rawCount.toInt().clamp(1, 3) : 1;
      final provider = propose;
      if (provider == null) {
        return <String, dynamic>{
          'error': 'Suggestion generation is not available in this context.',
          'suggestions': <dynamic>[],
        };
      }

      onLongRunningStart?.call();
      try {
        return await provider(problem: problem, count: count);
      } on Object catch (error) {
        await AppLogger(
          agentName: agentName,
          toolName: 'propose_suggestions',
        ).error('Suggestion generation failed: $error');
        return <String, dynamic>{
          'error': 'Suggestion generation failed.',
          'suggestions': <dynamic>[],
        };
      } finally {
        onLongRunningEnd?.call();
      }
    },
  );
}
