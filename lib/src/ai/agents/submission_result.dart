/// Normalisation of structured sub-agent submissions.
///
/// The models often fill optional string fields with an empty string instead
/// of omitting them. An empty `error` field is not a failure, and an empty
/// `needsInput` or `requestedAction` is not a pending action. This helper
/// keeps the wrapper result (`ok`) and the relayed fields consistent.
library;

/// Whether [submission] reports a real error.
///
/// `null`, an empty string and an all-whitespace string mean success. Any
/// other value means the submission reports a failure.
bool submissionHasError(Map<String, dynamic> submission) {
  final error = submission['error'];
  if (error == null) return false;
  if (error is String) return error.trim().isNotEmpty;
  return true;
}

/// Copy of [submission] without empty optional string or map fields.
///
/// The returned map is safe to spread into a tool result: the orchestrator
/// does not see `error: ''`, `needsInput: ''` or `requestedAction: {}` and
/// therefore does not treat a completed measurement as a pending failure.
Map<String, dynamic> normalizedSubmission(Map<String, dynamic> submission) {
  final result = Map<String, dynamic>.from(submission);
  for (final key in const ['error', 'needsInput', 'requestedAction']) {
    final value = result[key];
    if (value is String && value.trim().isEmpty) {
      result.remove(key);
    } else if (value is Map && value.isEmpty) {
      result.remove(key);
    }
  }
  return result;
}
