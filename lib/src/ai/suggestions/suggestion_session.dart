import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import 'similarity.dart';
import 'suggestion.dart';
import 'suggestion_memory.dart';
import 'suggestion_proposer.dart';
import 'suggestion_store.dart';

/// Plain dartantic adapter used by the suggestion proposer.
///
/// The API key is installed globally by `WaveformAiService.configure`; the
/// adapter is lazy, so it is created after configuration has happened.
class AgentSuggestionLlm {
  AgentSuggestionLlm({required this.model});

  final String model;
  Agent? _agent;

  Future<String> call(String prompt) async {
    final agent = _agent ??= Agent(
      model,
      displayName: 'SuggestionAgent',
      agentKey: 'suggestion_agent',
      maxToolCalls: 0,
    );
    final result = await agent.send(prompt);
    return result.output;
  }
}

/// Owns the suggestion memory of one Waveform AI chat session.
///
/// The memory is loaded lazily before the first proposal, saved after accepted
/// suggestions and feedback, and deleted when the chat session is cleared.
class SuggestionSession {
  SuggestionSession({
    required this.store,
    required LlmCall llm,
    Similarity? similarity,
    double threshold = defaultDuplicateThreshold,
    int maxRetries = 3,
  }) : _llm = llm,
       _similarity = similarity,
       _threshold = threshold,
       _maxRetries = maxRetries,
       _memory = SuggestionMemory(similarity: similarity, threshold: threshold);

  final SuggestionStore store;
  final LlmCall _llm;
  final Similarity? _similarity;
  final double _threshold;
  final int _maxRetries;

  SuggestionMemory _memory;
  bool _loaded = false;
  Future<void>? _loadFuture;
  int _generation = 0;
  Future<void> _writeQueue = Future<void>.value();

  /// Current memory items in insertion order.
  List<Suggestion> get items => _memory.items;

  /// Current memory, exposed for diagnostics and tests.
  SuggestionMemory get memory => _memory;

  /// Whether the persisted memory has been loaded.
  bool get isLoaded => _loaded;

  /// Loads the memory once. Concurrent callers share the same future.
  ///
  /// After [clear] the session is marked loaded with empty memory, so a late
  /// call cannot reload the deleted document.
  Future<void> ensureLoaded() {
    if (_loaded) return Future<void>.value();
    return _loadFuture ??= _load();
  }

  Future<void> _load() async {
    final generation = _generation;
    final loaded = await store.load();
    if (generation != _generation) return;
    _memory = loaded;
    _loaded = true;
  }

  /// Runs one proposal round and persists accepted suggestions.
  ///
  /// When the round is exhausted, asks the fallback question prompt exactly
  /// once and attaches the questions to the result.
  Future<ProposalResult> propose({
    required String problem,
    int count = 3,
  }) async {
    await ensureLoaded();
    final generation = _generation;
    final result = await proposeSuggestions(
      llm: _llm,
      problem: problem,
      memory: _memory,
      n: count,
      maxRetries: _maxRetries,
    );
    if (generation != _generation) return result;
    if (result.suggestions.isNotEmpty) await _save();
    if (!result.exhausted) return result;

    final questions = await askClarifyingQuestions(
      llm: _llm,
      problem: problem,
      memory: _memory,
    );
    return result.withQuestions(questions);
  }

  /// Records user feedback for one suggestion id and persists the memory.
  Future<bool> mark(String id, SuggestionStatus status) async {
    await ensureLoaded();
    final changed = _memory.mark(id, status);
    if (changed) await _save();
    return changed;
  }

  /// Clears the memory and deletes the persisted file.
  ///
  /// In-flight loads and queued saves are invalidated so they cannot
  /// resurrect old data after the clear.
  Future<void> clear() async {
    _generation++;
    _loadFuture = null;
    _loaded = true;
    _memory = SuggestionMemory(similarity: _similarity, threshold: _threshold);
    try {
      await _writeQueue;
    } catch (_) {
      // A failed earlier save must not block the delete.
    }
    await store.delete();
  }

  Future<void> _save() async {
    final snapshot = _memory;
    final generation = _generation;
    final previous = _writeQueue;
    _writeQueue = () async {
      try {
        await previous;
      } catch (_) {
        // Keep the queue usable after a failed write.
      }
      if (generation != _generation) return;
      await store.save(snapshot);
    }();
    try {
      await _writeQueue;
    } on Object catch (error) {
      await AppLogger(
        agentName: 'SuggestionSession',
        toolName: 'save',
      ).warning('Suggestion memory could not be saved: $error');
    }
  }
}
