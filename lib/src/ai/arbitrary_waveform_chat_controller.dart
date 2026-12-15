/// Transcript, streaming and structured design cards for the ARB assistant.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../signal_generator/arbitrary_waveform.dart';
import 'agents/answer_sanitizer.dart';
import 'ai_settings.dart';
import 'arbitrary_waveform_ai_service.dart';
import 'input_history.dart';
import 'tools/arbitrary_waveform_tools.dart';
import 'tools/lab_note_tool.dart';

/// One design card rendered below an assistant answer.
class ArbDesignChatResult {
  const ArbDesignChatResult({
    required this.request,
    this.summary = '',
    this.stats = const <String, dynamic>{},
    this.warnings = const <String>[],
    this.applied = false,
    this.message,
  });

  factory ArbDesignChatResult.fromToolResult(Map<String, dynamic> json) {
    final design = json['design'] is Map
        ? Map<String, dynamic>.from(json['design'] as Map)
        : json;
    final rawWarnings = json['warnings'];
    return ArbDesignChatResult(
      request: ArbDesignRequest.fromJson(design),
      summary: '${json['summary'] ?? design['summary'] ?? ''}',
      stats: json['stats'] is Map
          ? Map<String, dynamic>.from(json['stats'] as Map)
          : const <String, dynamic>{},
      warnings: rawWarnings is List
          ? rawWarnings.whereType<String>().toList(growable: false)
          : const <String>[],
      applied: json['applied'] == true,
      message: json['message'] as String? ?? json['error'] as String?,
    );
  }

  final ArbDesignRequest request;
  final String summary;
  final Map<String, dynamic> stats;
  final List<String> warnings;
  final bool applied;
  final String? message;

  String get signature => request.signature;

  ArbDesignChatResult merge(ArbDesignChatResult other) {
    return ArbDesignChatResult(
      request: other.request,
      summary: other.summary.isNotEmpty ? other.summary : summary,
      stats: other.stats.isNotEmpty ? other.stats : stats,
      warnings: other.warnings.isNotEmpty ? other.warnings : warnings,
      applied: applied || other.applied,
      message: other.message ?? message,
    );
  }
}

/// Whether the latest request explicitly asks to apply the waveform.
bool hasExplicitArbitraryApplyIntent(String text) {
  var normalized = text.toLowerCase().trim();
  normalized = normalized
      .replaceAll('ä', 'ae')
      .replaceAll('ö', 'oe')
      .replaceAll('ü', 'ue')
      .replaceAll('ß', 'ss')
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  const negative = [
    'do not apply',
    'dont apply',
    'not apply',
    'only design',
    'just design',
    'design only',
    'nur entwerfen',
    'nicht anwenden',
    'nicht hochladen',
    'nicht ausgeben',
  ];
  if (negative.any(normalized.contains)) return false;
  const positive = [
    'generate',
    'output',
    'apply',
    'upload',
    'send to generator',
    'erzeuge',
    'erzeugen',
    'ausgeben',
    'gib aus',
    'anwenden',
    'wende an',
    'hochladen',
    'lade hoch',
    'uebertragen',
  ];
  return positive.any(
    (word) => RegExp('\\b${RegExp.escape(word)}\\b').hasMatch(normalized),
  );
}

/// Owns the assistant transcript, agent lifecycle and design cards.
class ArbitraryWaveformChatController extends ChangeNotifier {
  ArbitraryWaveformChatController({
    ArbitraryWaveformAiService Function()? serviceFactory,
  }) : _serviceFactory = serviceFactory ?? ArbitraryWaveformAiService.new;

  final ArbitraryWaveformAiService Function() _serviceFactory;
  final List<Map<String, String>> _messages = [];
  final Map<int, List<ArbDesignChatResult>> _results = {};
  final InputHistory _inputHistory = InputHistory();

  ArbitraryWaveformAiService? _service;
  AiSettings? _settings;
  List<double>? _drawingSamples;
  int _drawingRevision = 0;
  bool _smoothDrawing = false;

  bool _isChatting = false;
  bool _disposed = false;
  int _generation = 0;
  int? _currentAiIndex;

  StreamSubscription<String>? _subscription;
  Completer<void>? _sendCompleter;
  bool _cancelRequested = false;

  List<Map<String, String>> get messages => _messages;
  bool get isChatting => _isChatting;
  bool get isInitialized => _service?.isInitialized ?? false;
  bool get isAvailable => _settings?.isConfigured == true && isInitialized;
  List<String> get inputHistory => _inputHistory.entries;

  /// Current hand-drawn waveform, normalized to -1..1.
  List<double>? get drawingSamples => _drawingSamples;

  bool get hasDrawing =>
      _drawingSamples != null && _drawingSamples!.length >= 2;

  /// Increments when the drawing is cleared so the pad can reset.
  int get drawingRevision => _drawingRevision;

  /// Whether the assistant should clean an attached drawing before applying it.
  bool get smoothDrawing => _smoothDrawing;

  void setSmoothDrawing(bool value) {
    if (_smoothDrawing == value) return;
    _smoothDrawing = value;
    notifyListeners();
  }

  void setDrawing(List<double>? samples) {
    if (samples != null && samples.length < 2) samples = null;
    _drawingSamples = samples == null ? null : List.unmodifiable(samples);
    notifyListeners();
  }

  void clearDrawing() {
    _drawingSamples = null;
    _drawingRevision++;
    notifyListeners();
  }

  String get statusLabel {
    if (!isAvailable) return 'AI not configured';
    if (_isChatting) return 'Working…';
    return 'Ready';
  }

  List<ArbDesignChatResult> resultsFor(int messageIndex) =>
      _results[messageIndex] ?? const <ArbDesignChatResult>[];

  void configure(
    AiSettings? settings, {
    required ArbContextProvider readContext,
    required ArbPreviewProvider preview,
    required ArbApplyProvider apply,
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
  }) {
    if (_disposed) return;
    final configured = settings != null && settings.isConfigured;
    if (!configured) {
      _cancelActiveRequest();
      _settings = null;
      _generation++;
      _isChatting = false;
      _service?.dispose();
      _service = null;
      notifyListeners();
      return;
    }
    if (_settings == settings && _service != null) return;

    _cancelActiveRequest();
    _settings = settings;
    _generation++;
    _isChatting = false;
    _service?.dispose();

    final service = _serviceFactory();
    service.configure(
      apiKey: settings.apiKeyName,
      apiToken: settings.apiToken,
      model: settings.model,
      readContext: readContext,
      readDrawing: () => drawingSamples,
      preview: preview,
      apply: apply,
      onToolResult: _handleToolResult,
      readLabNote: readLabNote,
      appendLabNote: appendLabNote,
    );
    _service = service;
    notifyListeners();
  }

  Future<void> send(String text) async {
    final service = _service;
    final trimmed = text.trim();
    if (_disposed ||
        service == null ||
        !service.isInitialized ||
        trimmed.isEmpty ||
        _isChatting) {
      return;
    }

    _inputHistory.record(trimmed);
    final applyAllowed = hasExplicitArbitraryApplyIntent(trimmed);
    final drawingAttached = hasDrawing;
    final smoothDrawing = drawingAttached && _smoothDrawing;
    final prompt = drawingAttached
        ? '$trimmed\n\n[A hand-drawn waveform is attached. Set '
              'useDrawing=true${smoothDrawing ? ' and smoothDrawing=true' : ''} '
              'in preview_arbitrary_waveform, apply_arbitrary_waveform and '
              'submit_waveform_design.'
              '${smoothDrawing ? ' Return the drawing as a clean, continuous '
                        'waveform with connected lines.' : ''} Use the technical '
              'values from this message.]'
        : trimmed;
    final generation = _generation;
    final aiMessage = <String, String>{'role': 'ai', 'content': ''};
    _messages.add({'role': 'user', 'content': trimmed});
    _messages.add(aiMessage);
    final aiIndex = _messages.length - 1;
    _currentAiIndex = aiIndex;
    _results[aiIndex] = [];
    _isChatting = true;
    _cancelRequested = false;
    final completer = Completer<void>();
    _sendCompleter = completer;

    var receivedChunk = false;
    var hadError = false;
    final subscription = service
        .sendMessageStream(
          text: prompt,
          applyAllowed: applyAllowed,
          drawingAttached: drawingAttached,
          smoothDrawing: smoothDrawing,
        )
        .listen(
          (chunk) {
            if (_disposed || generation != _generation || _cancelRequested) {
              return;
            }
            receivedChunk = true;
            aiMessage['content'] =
                (aiMessage['content'] ?? '') +
                sanitizeInternalAgentNames(chunk, trim: false);
            notifyListeners();
          },
          onError: (Object error) {
            hadError = true;
            if (!_disposed && generation == _generation && !_cancelRequested) {
              aiMessage['content'] = 'Error: $error';
              notifyListeners();
            }
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            if (!_disposed && generation == _generation && !_cancelRequested) {
              // Normalize the complete answer once: chunks keep their boundary
              // spaces while streaming, and this pass cleans up identifiers
              // that were split across two chunks.
              aiMessage['content'] = sanitizeInternalAgentNames(
                aiMessage['content'] ?? '',
              );
            }
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );
    _subscription = subscription;
    notifyListeners();

    await completer.future;
    if (_subscription == subscription) _subscription = null;
    if (_sendCompleter == completer) _sendCompleter = null;
    if (_disposed || generation != _generation || _cancelRequested) return;
    if (!receivedChunk && !hadError) {
      aiMessage['content'] = 'No response from the AI provider.';
    }
    _isChatting = false;
    _currentAiIndex = null;
    notifyListeners();
  }

  Future<void> cancel() async {
    if (_disposed || !_isChatting) return;
    _cancelRequested = true;
    final subscription = _subscription;
    _subscription = null;
    final aiMessage = _messages.isNotEmpty && _messages.last['role'] == 'ai'
        ? _messages.last
        : null;
    aiMessage?['content'] = 'terminated by user';
    _isChatting = false;
    _currentAiIndex = null;
    final completer = _sendCompleter;
    _sendCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
    notifyListeners();
    await subscription?.cancel();
  }

  void clearSession() {
    if (_disposed) return;
    if (_isChatting) {
      _isChatting = false;
      _generation++;
      _cancelActiveRequest();
    }
    _messages.clear();
    _results.clear();
    _currentAiIndex = null;
    _drawingSamples = null;
    _drawingRevision++;
    _service?.clearSession();
    notifyListeners();
  }

  void _handleToolResult(Map<String, dynamic> result) {
    if (_disposed || result['ok'] != true) return;
    final index = _currentAiIndex;
    if (index == null) return;
    final parsed = ArbDesignChatResult.fromToolResult(result);
    final existing = _results.putIfAbsent(index, () => []);
    final position = existing.indexWhere(
      (entry) => entry.signature == parsed.signature,
    );
    if (position >= 0) {
      existing[position] = existing[position].merge(parsed);
    } else {
      existing.add(parsed);
    }
    notifyListeners();
  }

  void _cancelActiveRequest() {
    _cancelRequested = true;
    final subscription = _subscription;
    _subscription = null;
    final completer = _sendCompleter;
    _sendCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
    if (subscription != null) unawaited(subscription.cancel());
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancelActiveRequest();
    _service?.dispose();
    _service = null;
    super.dispose();
  }
}
