import 'package:flutter/material.dart';

import '../ai/suggestions/suggestion.dart';

/// Feedback actions shown below an assistant message that proposed
/// troubleshooting suggestions.
///
/// One row per suggestion; the actions record `tried_ok`, `tried_failed` or
/// `rejected` in the session memory. The card is a content-level element, not
/// a section group, so it keeps its own compact styling.
class SuggestionFeedbackCard extends StatelessWidget {
  const SuggestionFeedbackCard({
    super.key,
    required this.suggestions,
    required this.onMark,
  });

  final List<Suggestion> suggestions;

  /// Called with the stable suggestion id and the selected status.
  final Future<void> Function(String id, SuggestionStatus status) onMark;

  static const Color _surface = Color(0xFF0E1E35);
  static const Color _line = Color(0xFF475569);

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    return Container(
      key: const ValueKey('suggestion-feedback-card'),
      margin: const EdgeInsets.only(top: 6),
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: _line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Suggestions',
            style: TextStyle(
              color: Colors.blueAccent,
              fontSize: 10,
              fontWeight: FontWeight.bold,
            ),
          ),
          for (var index = 0; index < suggestions.length; index++) ...[
            if (index > 0) const SizedBox(height: 6),
            _buildSuggestion(suggestions[index]),
          ],
        ],
      ),
    );
  }

  Widget _buildSuggestion(Suggestion suggestion) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Text(
                suggestion.title,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              _statusLabel(suggestion.status),
              style: TextStyle(
                color: suggestion.status == SuggestionStatus.proposed
                    ? Colors.white54
                    : Colors.cyanAccent,
                fontSize: 10,
              ),
            ),
          ],
        ),
        Text(
          suggestion.category,
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
        if (suggestion.details.isNotEmpty) ...[
          const SizedBox(height: 2),
          Text(
            suggestion.details,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
          ),
        ],
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            _buildAction('Helped', SuggestionStatus.triedOk, suggestion),
            _buildAction('No help', SuggestionStatus.triedFailed, suggestion),
            _buildAction('Reject', SuggestionStatus.rejected, suggestion),
          ],
        ),
      ],
    );
  }

  Widget _buildAction(
    String label,
    SuggestionStatus status,
    Suggestion suggestion,
  ) {
    final enabled = suggestion.status == SuggestionStatus.proposed;
    return OutlinedButton(
      onPressed: enabled ? () => onMark(suggestion.id, status) : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.cyanAccent,
        disabledForegroundColor: Colors.white38,
        backgroundColor: const Color(0xFF172A45),
        side: const BorderSide(color: _line),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        minimumSize: const Size(0, 28),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
      ),
    );
  }

  String _statusLabel(SuggestionStatus status) => switch (status) {
    SuggestionStatus.proposed => '',
    SuggestionStatus.triedOk => 'Helped',
    SuggestionStatus.triedFailed => 'No help',
    SuggestionStatus.rejected => 'Rejected',
  };
}
