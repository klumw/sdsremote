import 'dart:math' as math;

/// Similarity of two texts in the range 0..1. Higher means more similar.
typedef Similarity = double Function(String a, String b);

/// Default threshold for treating two suggestions as duplicates.
///
/// Calibrated with the 24 German/English pairs in
/// `test/fixtures/duplicate_pairs.json`: at 0.7 the lexical scorer reaches
/// precision 1.0 and recall 1.0. The calibration test enforces at least 0.9
/// precision and 0.8 recall so a future change that weakens the scorer fails.
/// Lexical similarity cannot detect semantic paraphrases such as "recalibrate
/// the sensor" vs. "repeat the sensor calibration"; the [Similarity] seam
/// allows an embedding-based scorer to be added later.
const double defaultDuplicateThreshold = 0.7;

/// Normalizes text for lexical comparison.
///
/// Lowercases, replaces punctuation with spaces, keeps letters (including
/// umlauts and ß) and digits, and collapses whitespace. The function
/// deliberately does not transliterate: `ä` and `ae`, `ö` and `oe`, `ü` and
/// `ue`, `ß` and `ss` stay distinct.
String normalizeSuggestionText(String text) {
  final lower = text.toLowerCase();
  final cleaned = lower.replaceAll(
    RegExp(r'[^\p{L}\p{N}\s]', unicode: true),
    ' ',
  );
  return cleaned.replaceAll(RegExp(r'\s+'), ' ').trim();
}

/// Levenshtein edit distance between two already normalized strings.
int levenshteinDistance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;

  var previous = List<int>.generate(b.length + 1, (index) => index);
  for (var i = 1; i <= a.length; i++) {
    final current = List<int>.filled(b.length + 1, 0);
    current[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
      current[j] = math.min(
        math.min(previous[j] + 1, current[j - 1] + 1),
        previous[j - 1] + cost,
      );
    }
    previous = current;
  }
  return previous[b.length];
}

/// Lexical similarity: the maximum of token-set Jaccard and normalized
/// Levenshtein similarity.
///
/// Both inputs are normalized first. The maximum favors either word overlap
/// (same action, different word order) or character-level similarity (near
/// identical phrasing).
double lexicalSimilarity(String a, String b) {
  final left = normalizeSuggestionText(a);
  final right = normalizeSuggestionText(b);
  if (left == right) return 1;
  if (left.isEmpty || right.isEmpty) return 0;

  final leftTokens = left.split(' ').where((t) => t.isNotEmpty).toSet();
  final rightTokens = right.split(' ').where((t) => t.isNotEmpty).toSet();
  final unionSize = leftTokens.union(rightTokens).length;
  final jaccard = unionSize == 0
      ? 0.0
      : leftTokens.intersection(rightTokens).length / unionSize;

  final maxLength = math.max(left.length, right.length);
  final levenshtein = 1 - levenshteinDistance(left, right) / maxLength;

  return math.max(jaccard, levenshtein);
}

/// Default lexical similarity used by [SuggestionMemory].
double defaultSimilarity(String a, String b) => lexicalSimilarity(a, b);
