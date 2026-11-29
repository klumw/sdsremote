/// Data model for duplicate-free troubleshooting suggestions.
library;

/// Status of a suggestion in the per-session suggestion memory.
enum SuggestionStatus { proposed, triedFailed, triedOk, rejected }

/// Converts [status] to the stable snake_case value used in JSON and prompts.
String suggestionStatusToWire(SuggestionStatus status) => switch (status) {
  SuggestionStatus.proposed => 'proposed',
  SuggestionStatus.triedFailed => 'tried_failed',
  SuggestionStatus.triedOk => 'tried_ok',
  SuggestionStatus.rejected => 'rejected',
};

/// Parses a persisted or model-provided status value.
SuggestionStatus suggestionStatusFromWire(Object? value) => switch (value) {
  'tried_failed' => SuggestionStatus.triedFailed,
  'tried_ok' => SuggestionStatus.triedOk,
  'rejected' => SuggestionStatus.rejected,
  _ => SuggestionStatus.proposed,
};

/// A single troubleshooting suggestion.
///
/// [id] is stable across prompt rounds and persistence; user feedback is
/// recorded against it. [status] is mutable so a feedback action can update the
/// stored item in place.
class Suggestion {
  Suggestion({
    required this.id,
    required this.title,
    required this.category,
    this.details = '',
    this.status = SuggestionStatus.proposed,
    DateTime? createdAt,
  }) : createdAt = (createdAt ?? DateTime.now()).toUtc();

  /// Parses one suggestion from model or persisted JSON.
  ///
  /// A missing title is invalid and throws [FormatException]; a missing
  /// category falls back to `other`. A missing id is derived from category and
  /// title. Invalid timestamps fall back to [now].
  factory Suggestion.fromJson(Map<String, dynamic> json, {DateTime? now}) {
    final title = _nonEmpty(json['title']);
    if (title == null) {
      throw const FormatException('Suggestion title is required.');
    }
    final category = _nonEmpty(json['category']) ?? 'other';
    final created = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    return Suggestion(
      id: _nonEmpty(json['id']) ?? suggestionId(category, title),
      title: title,
      category: category,
      details: json['details']?.toString().trim() ?? '',
      status: suggestionStatusFromWire(json['status']),
      createdAt: created ?? now ?? DateTime.now(),
    );
  }

  final String id;
  final String title;
  final String category;
  final String details;

  /// Current feedback status; mutable so [SuggestionMemory.mark] can update it.
  SuggestionStatus status;

  final DateTime createdAt;

  Suggestion copyWith({SuggestionStatus? status}) => Suggestion(
    id: id,
    title: title,
    category: category,
    details: details,
    status: status ?? this.status,
    createdAt: createdAt,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'title': title,
    'category': category,
    'details': details,
    'status': suggestionStatusToWire(status),
    'createdAt': createdAt.toUtc().toIso8601String(),
  };

  @override
  String toString() => '$title ($category)';
}

/// Best matching earlier suggestion and its similarity score.
class SuggestionMatch {
  const SuggestionMatch(this.suggestion, this.score);

  final Suggestion suggestion;
  final double score;
}

/// Derives a stable kebab-case id from category and title.
String suggestionId(String category, String title) {
  final normalized = '$category $title'.toLowerCase();
  final cleaned = normalized.replaceAll(
    RegExp(r'[^\p{L}\p{N}]+', unicode: true),
    '-',
  );
  final trimmed = cleaned.replaceAll(RegExp(r'^-+|-+$'), '');
  return trimmed.isEmpty ? 'suggestion' : trimmed;
}

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}
