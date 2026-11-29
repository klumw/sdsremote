import 'suggestion_memory.dart';

/// Builds the prompt for one suggestion-generation attempt.
///
/// [n] is the number of suggestions still missing; [feedback] is empty on the
/// first attempt and contains the discarded duplicate titles or a parse error
/// on a retry.
String buildSuggestionPrompt({
  required String problem,
  required SuggestionMemory memory,
  required int n,
  String feedback = '',
}) {
  final feedbackBlock = feedback.trim().isEmpty ? '' : '${feedback.trim()}\n';
  return '''You are a troubleshooting assistant for wave measurements.

PROBLEM
$problem

PREVIOUSLY SUGGESTED
${memory.asPromptBlock()}

$feedbackBlock
TASK
Propose exactly $n NEW solution suggestions.

RULES
1. Never repeat a suggestion listed under PREVIOUSLY SUGGESTED. Rewording the same action, or applying the same action to a differently named component, counts as a repeat.
2. Respect the status of each earlier suggestion:
   - tried_failed: treat the cause as ruled out or less likely and use that as evidence to narrow down the real cause. Do not propose it again.
   - rejected: never propose it again.
   - tried_ok: do not propose it again; you may suggest a step that validates or builds on it.
   - proposed: still open. Do not repeat it; you may refer to it.
3. The suggestions must differ substantively. Cover different categories (for example calibration, sampling rate, filtering, interference and noise sources, sensor placement and mounting, cabling and grounding, data processing) and, where possible, different root causes.
4. Prefer suggestions that are cheap to test first. In "details", state what result would confirm or rule out the suggestion.
5. If you cannot produce a genuinely new suggestion, return fewer, down to an empty array. Never pad the answer with repeats.
6. Output JSON only. No prose, no markdown fences. Schema:
   [{"title": "...", "category": "...", "details": "..."}]
''';
}

/// Builds the fallback prompt that asks for setup questions instead of more
/// suggestions.
String buildClarifyingQuestionsPrompt({
  required String problem,
  required SuggestionMemory memory,
}) {
  return '''The following suggestions have already been made for this wave-measurement problem:
${memory.asPromptBlock()}

Problem:
$problem

Ask the user at most 3 specific clarifying questions about the measurement setup that would reveal new possible causes (for example sensor type, sampling rate, mounting, cabling and grounding, environment, raw data samples). Do not propose solutions.
''';
}
