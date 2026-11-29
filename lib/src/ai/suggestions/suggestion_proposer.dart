import 'dart:convert';

import '../../core/logger.dart';
import 'suggestion.dart';
import 'suggestion_memory.dart';
import 'suggestion_prompt.dart';

/// Adapter to the model call: prompt in, raw answer text out.
typedef LlmCall = Future<String> Function(String prompt);

/// Result of one proposal round.
class ProposalResult {
  const ProposalResult({
    required this.suggestions,
    required this.exhausted,
    this.rejectedTitles = const <String>[],
    this.clarifyingQuestions = const <String>[],
  });

  /// New suggestions accepted in this round.
  final List<Suggestion> suggestions;

  /// True when fewer than the requested count were found.
  final bool exhausted;

  /// Titles that were rejected as duplicates, for logging and feedback.
  final List<String> rejectedTitles;

  /// Questions returned by the fallback call when [exhausted] is true.
  final List<String> clarifyingQuestions;

  bool get incomplete => exhausted;

  ProposalResult withQuestions(List<String> questions) => ProposalResult(
    suggestions: suggestions,
    exhausted: exhausted,
    rejectedTitles: rejectedTitles,
    clarifyingQuestions: questions,
  );

  Map<String, dynamic> toJson() => <String, dynamic>{
    'suggestions': <Map<String, dynamic>>[
      for (final suggestion in suggestions) suggestion.toJson(),
    ],
    'exhausted': exhausted,
    'rejectedTitles': rejectedTitles,
    'clarifyingQuestions': clarifyingQuestions,
  };
}

/// Parses a model answer defensively.
///
/// Accepts a bare JSON array or an object with a `suggestions`/`items` array,
/// strips Markdown fences, and skips invalid entries. It never throws.
List<Suggestion> parseSuggestions(String raw, {DateTime? now}) {
  final cleaned = _stripFences(raw);
  if (cleaned.isEmpty) return const <Suggestion>[];

  Object? decoded;
  try {
    decoded = jsonDecode(cleaned);
  } catch (_) {
    return const <Suggestion>[];
  }

  final List<dynamic> entries;
  if (decoded is List) {
    entries = decoded;
  } else if (decoded is Map) {
    final candidates = decoded['suggestions'] ?? decoded['items'];
    if (candidates is! List) return const <Suggestion>[];
    entries = candidates;
  } else {
    return const <Suggestion>[];
  }

  final result = <Suggestion>[];
  for (final entry in entries) {
    if (entry is! Map) continue;
    try {
      result.add(
        Suggestion.fromJson(Map<String, dynamic>.from(entry), now: now),
      );
    } on FormatException {
      // Missing title/category: skip this entry, keep the rest.
    }
  }
  return result;
}

/// Parses the fallback answer into at most three questions.
List<String> parseClarifyingQuestions(String raw) {
  final cleaned = _stripFences(raw);
  if (cleaned.isNotEmpty) {
    try {
      final decoded = jsonDecode(cleaned);
      final List<dynamic>? entries = decoded is List
          ? decoded
          : decoded is Map && decoded['questions'] is List
          ? decoded['questions'] as List<dynamic>
          : null;
      if (entries != null) {
        return <String>[
          for (final entry in entries)
            if (entry.toString().trim().isNotEmpty) entry.toString().trim(),
        ].take(3).toList();
      }
    } catch (_) {
      // Fall through to line parsing.
    }
  }

  return <String>[
    for (final line in raw.split(RegExp(r'\r?\n')))
      if (_stripQuestionPrefix(line).isNotEmpty) _stripQuestionPrefix(line),
  ].take(3).toList();
}

/// Runs the bounded proposal loop.
///
/// Every accepted candidate is added to [memory] immediately, so duplicates in
/// the same model answer and across retries are filtered. Duplicates trigger a
/// retry whose prompt lists the discarded titles. Malformed or failed model
/// answers also trigger a retry with a parse error as feedback. The loop always
/// terminates and never throws for model/JSON errors.
Future<ProposalResult> proposeSuggestions({
  required LlmCall llm,
  required String problem,
  required SuggestionMemory memory,
  int n = 3,
  int maxRetries = 3,
  DateTime Function()? now,
}) async {
  if (n <= 0) {
    return const ProposalResult(suggestions: <Suggestion>[], exhausted: false);
  }

  final accepted = <Suggestion>[];
  final rejectedTitles = <String>[];
  var feedback = '';

  for (
    var attempt = 0;
    attempt < maxRetries && accepted.length < n;
    attempt++
  ) {
    final prompt = buildSuggestionPrompt(
      problem: problem,
      memory: memory,
      n: n - accepted.length,
      feedback: feedback,
    );

    String raw;
    try {
      raw = await llm(prompt);
    } on Object catch (error) {
      await AppLogger(
        agentName: 'SuggestionProposer',
        toolName: 'propose',
      ).warning('Suggestion attempt ${attempt + 1} failed: $error');
      feedback =
          'The previous attempt failed. Return JSON only, in the required '
          'schema, with new suggestions.';
      continue;
    }

    final candidates = parseSuggestions(raw, now: now?.call());
    if (candidates.isEmpty) {
      feedback =
          'The previous output was not valid JSON in the required schema. '
          'Return JSON only: [{"title": "...", "category": "...", '
          '"details": "..."}]';
      continue;
    }

    final duplicates = <String>[];
    for (final candidate in candidates) {
      if (accepted.length >= n) break;
      final duplicate = memory.findDuplicate(candidate);
      if (duplicate != null) {
        duplicates.add(candidate.title);
        rejectedTitles.add(candidate.title);
        await AppLogger(
          agentName: 'SuggestionProposer',
          toolName: 'propose',
        ).debug(
          'Rejected duplicate suggestion "${candidate.title}" '
          '(matched "${duplicate.suggestion.title}", '
          'score ${duplicate.score.toStringAsFixed(2)}).',
        );
        continue;
      }

      final unique = _withUniqueId(candidate, memory);
      memory.add(unique);
      accepted.add(unique);
    }

    feedback = duplicates.isEmpty
        ? ''
        : 'These suggestions were duplicates and were discarded: '
              '${duplicates.join('; ')}. Provide substantively different '
              'approaches.';
  }

  return ProposalResult(
    suggestions: accepted,
    exhausted: accepted.length < n,
    rejectedTitles: rejectedTitles,
  );
}

/// Fallback call that asks for setup questions instead of repeated
/// suggestions. Falls back to a static list when the call or parse fails.
Future<List<String>> askClarifyingQuestions({
  required LlmCall llm,
  required String problem,
  required SuggestionMemory memory,
}) async {
  const staticQuestions = <String>[
    'What sensor or probe type and model are you using?',
    'What are the sampling rate and record length of the acquisition?',
    'How are the sensor and cabling mounted and grounded?',
  ];
  try {
    final raw = await llm(
      buildClarifyingQuestionsPrompt(problem: problem, memory: memory),
    );
    final parsed = parseClarifyingQuestions(raw);
    return parsed.isEmpty ? staticQuestions : parsed.take(3).toList();
  } on Object catch (error) {
    await AppLogger(
      agentName: 'SuggestionProposer',
      toolName: 'clarifyingQuestions',
    ).warning('Clarifying-question call failed: $error');
    return staticQuestions;
  }
}

Suggestion _withUniqueId(Suggestion candidate, SuggestionMemory memory) {
  final existing = <String>{for (final item in memory.items) item.id};
  if (!existing.contains(candidate.id)) return candidate;
  var suffix = 2;
  var id = '${candidate.id}-$suffix';
  while (existing.contains(id)) {
    suffix++;
    id = '${candidate.id}-$suffix';
  }
  return Suggestion(
    id: id,
    title: candidate.title,
    category: candidate.category,
    details: candidate.details,
    status: candidate.status,
    createdAt: candidate.createdAt,
  );
}

String _stripFences(String raw) {
  var cleaned = raw.trim();
  cleaned = cleaned.replaceAll(
    RegExp(r'```(?:json)?', caseSensitive: false),
    '',
  );
  cleaned = cleaned.replaceAll('```', '').trim();
  return cleaned;
}

String _stripQuestionPrefix(String line) {
  var text = line.trim();
  text = text.replaceFirst(RegExp(r'^[-*]\s+'), '');
  text = text.replaceFirst(RegExp(r'^\d+[.)]\s+'), '');
  return text.trim();
}
