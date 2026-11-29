import 'similarity.dart';
import 'suggestion.dart';

/// Ordered memory of every suggestion made in one session.
///
/// The memory is the source of truth for duplicate checks and for the
/// PREVIOUSLY SUGGESTED block in the suggestion prompt. It is passed to
/// [proposeSuggestions] explicitly; there is no global state.
class SuggestionMemory {
  SuggestionMemory({
    Iterable<Suggestion> suggestions = const <Suggestion>[],
    Similarity? similarity,
    this.threshold = defaultDuplicateThreshold,
  }) : _items = List<Suggestion>.of(suggestions),
       similarity = similarity ?? defaultSimilarity;

  final List<Suggestion> _items;
  final Similarity similarity;
  final double threshold;

  /// All suggestions in insertion order.
  List<Suggestion> get items => List<Suggestion>.unmodifiable(_items);

  /// Adds [suggestion]; accepted candidates are added immediately, so a
  /// duplicate inside the same model output is caught as well.
  void add(Suggestion suggestion) => _items.add(suggestion);

  /// Finds the most similar earlier suggestion above the threshold.
  ///
  /// The comparison key is `normalize(category + " " + title)`. The returned
  /// score lets callers log why a candidate was rejected.
  SuggestionMatch? findDuplicate(Suggestion candidate, {double? threshold}) {
    final limit = threshold ?? this.threshold;
    final key = _key(candidate);
    SuggestionMatch? best;
    for (final earlier in _items) {
      final score = similarity(key, _key(earlier));
      if (score >= limit && (best == null || score > best.score)) {
        best = SuggestionMatch(earlier, score);
      }
    }
    return best;
  }

  /// Records user feedback for the suggestion with [id].
  bool mark(String id, SuggestionStatus status) {
    for (final suggestion in _items) {
      if (suggestion.id == id) {
        suggestion.status = status;
        return true;
      }
    }
    return false;
  }

  /// Compact history block for the suggestion prompt.
  ///
  /// Lists titles only, grouped by category. `tried_failed` and `rejected`
  /// items are never dropped in favor of `proposed`/`tried_ok` items; the
  /// newest remaining items fill the cap. Older items are summarized by a
  /// count so the prompt stays bounded.
  String asPromptBlock({int maxEntries = 50}) {
    if (_items.isEmpty) return 'No suggestions have been made yet.';

    final protected = <Suggestion>[
      for (final item in _items)
        if (item.status == SuggestionStatus.triedFailed ||
            item.status == SuggestionStatus.rejected)
          item,
    ];
    final remaining = <Suggestion>[
      for (final item in _items)
        if (item.status != SuggestionStatus.triedFailed &&
            item.status != SuggestionStatus.rejected)
          item,
    ];
    final selected = <Suggestion>[...protected];
    for (final item in remaining.reversed) {
      if (selected.length >= maxEntries) break;
      selected.add(item);
    }
    final omitted = _items.length - selected.length;

    final grouped = <String, List<Suggestion>>{};
    for (final item in selected) {
      grouped.putIfAbsent(item.category, () => <Suggestion>[]).add(item);
    }

    final buffer = StringBuffer();
    for (final entry in grouped.entries) {
      buffer.writeln('Category: ${entry.key}');
      for (final suggestion in entry.value) {
        final title = suggestion.title.replaceAll(RegExp(r'\s+'), ' ');
        buffer.writeln(
          '- [${suggestionStatusToWire(suggestion.status)}] $title',
        );
      }
    }
    if (omitted > 0) {
      buffer.writeln(
        '($omitted older suggestion${omitted == 1 ? '' : 's'} omitted.)',
      );
    }
    return buffer.toString().trim();
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'items': <Map<String, dynamic>>[
      for (final suggestion in _items) suggestion.toJson(),
    ],
    'updatedAt': DateTime.now().toUtc().toIso8601String(),
  };

  /// Tolerant parser: missing or malformed entries are skipped.
  factory SuggestionMemory.fromJson(
    Map<String, dynamic> json, {
    Similarity? similarity,
    double threshold = defaultDuplicateThreshold,
  }) {
    final items = <Suggestion>[];
    final raw = json['items'];
    if (raw is List) {
      for (final entry in raw) {
        if (entry is! Map) continue;
        try {
          items.add(Suggestion.fromJson(Map<String, dynamic>.from(entry)));
        } catch (_) {
          // A persisted entry with an invalid shape is ignored.
        }
      }
    }
    return SuggestionMemory(
      suggestions: items,
      similarity: similarity,
      threshold: threshold,
    );
  }

  String _key(Suggestion suggestion) =>
      normalizeSuggestionText('${suggestion.category} ${suggestion.title}');
}
