/// Waveform-designer AI agent for the signal-generator window.
///
/// The agent runs inside the signal-generator child engine. It designs a
/// formula, previews it through deterministic local code and may upload it
/// only when the latest user request explicitly asks to apply it.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../signal_generator/arbitrary_waveform.dart';
import '../tools/arbitrary_waveform_tools.dart';
import 'history_window.dart';
import 'systemprompts.dart';

class WaveformDesignerAgent {
  static const int defaultMaxToolCalls = 8;
  static const int _maxHistoryMessages = 12;

  WaveformDesignerAgent({
    String model = 'deepseek:deepseek-flash',
    required ArbContextProvider readContext,
    required ArbDrawingProvider readDrawing,
    required ArbPreviewProvider preview,
    required ArbApplyProvider apply,
    int maxToolCalls = defaultMaxToolCalls,
    ArbToolResultCallback? onToolResult,
  }) : _previewProvider = preview,
       _applyProvider = apply {
    final tools = <Tool<Map<String, dynamic>>>[
      createArbWaveformContextTool(
        readContext: readContext,
        agentName: 'WaveformDesignerAgent',
      ),
      createArbWaveformPreviewTool(
        preview: _preview,
        readDrawing: readDrawing,
        isDrawingAttached: () => _drawingAttached,
        smoothDrawingRequested: () => _smoothDrawingRequested,
        agentName: 'WaveformDesignerAgent',
        onToolResult: onToolResult,
      ),
      createArbWaveformApplyTool(
        apply: _apply,
        readDrawing: readDrawing,
        isDrawingAttached: () => _drawingAttached,
        smoothDrawingRequested: () => _smoothDrawingRequested,
        isApplyAllowed: () => _applyAllowed,
        hasPreview: (signature) => _previewedSignatures.contains(signature),
        agentName: 'WaveformDesignerAgent',
        onToolResult: onToolResult,
      ),
      createSubmitArbWaveformDesignTool(
        onSubmission: (submission) => _lastSubmission = submission,
        readDrawing: readDrawing,
        isDrawingAttached: () => _drawingAttached,
        smoothDrawingRequested: () => _smoothDrawingRequested,
        agentName: 'WaveformDesignerAgent',
        onToolResult: onToolResult,
      ),
    ];
    _systemPrompt = waveformDesignerAgentSystemPrompt;
    _tools = tools;
    _agent = Agent(
      model,
      displayName: 'WaveformDesignerAgent',
      agentKey: 'waveform_designer_agent',
      maxToolCalls: maxToolCalls,
      tools: tools,
    );
    _history = [ChatMessage.system(_systemPrompt)];
  }

  final ArbPreviewProvider _previewProvider;
  final ArbApplyProvider _applyProvider;

  late final List<Tool<Map<String, dynamic>>> _tools;
  late final Agent _agent;
  late final String _systemPrompt;
  late List<ChatMessage> _history;

  final Set<String> _previewedSignatures = <String>{};
  bool _applyAllowed = false;
  bool _drawingAttached = false;
  bool _smoothDrawingRequested = false;
  Map<String, dynamic>? _lastSubmission;

  String get displayName => _agent.displayName;
  String get model => _agent.model;
  List<String> get toolNames =>
      _tools.map((tool) => tool.name).toList(growable: false);
  Map<String, dynamic>? get lastSubmission => _lastSubmission;

  Map<String, dynamic> _preview(ArbDesignRequest request) {
    final result = _previewProvider(request);
    if (result['ok'] == true) {
      _previewedSignatures.add(request.signature);
    }
    return result;
  }

  Future<Map<String, dynamic>> _apply(ArbDesignRequest request) {
    return _applyProvider(request);
  }

  /// Streams the final answer, suppressing "thinking aloud" text before tools.
  Stream<String> sendStream(
    String prompt, {
    required bool applyAllowed,
    required bool drawingAttached,
    required bool smoothDrawing,
  }) async* {
    _applyAllowed = applyAllowed;
    _drawingAttached = drawingAttached;
    _smoothDrawingRequested = smoothDrawing;
    _previewedSignatures.clear();
    _lastSubmission = null;

    final textBuffer = <String>[];
    final allChunks = <String>[];
    final collector = TurnMessageCollector();
    var hasSeenToolCall = false;
    var hasFlushedAfterTools = false;

    await for (final chunk in _agent.sendStream(prompt, history: _history)) {
      collector.add(chunk);
      final hasToolCalls = chunk.messages.any(
        (message) => message.hasToolCalls,
      );
      if (hasToolCalls) {
        textBuffer.clear();
        hasSeenToolCall = true;
        hasFlushedAfterTools = false;
      }
      final hasToolResults = chunk.messages.any(
        (message) => message.hasToolResults,
      );
      if (hasToolResults) hasFlushedAfterTools = false;

      if (chunk.output.isNotEmpty) {
        if (!hasSeenToolCall || !hasFlushedAfterTools) {
          textBuffer.add(chunk.output);
        } else {
          allChunks.add(chunk.output);
          yield chunk.output;
        }
      }

      if (hasSeenToolCall &&
          !hasFlushedAfterTools &&
          chunk.output.isNotEmpty &&
          !hasToolCalls &&
          !hasToolResults) {
        hasFlushedAfterTools = true;
        for (final buffered in textBuffer) {
          allChunks.add(buffered);
          yield buffered;
        }
        textBuffer.clear();
      }
    }

    if (textBuffer.isNotEmpty) {
      for (final buffered in textBuffer) {
        allChunks.add(buffered);
        yield buffered;
      }
    }

    final output = allChunks.join();
    if (output.isNotEmpty) {
      final collected = collector.messages;
      _history.addAll(
        collected.isNotEmpty
            ? collected
            : <ChatMessage>[
                ChatMessage.user(prompt),
                ChatMessage.model(output),
              ],
      );
      _history = trimHistoryWindow(_history, maxMessages: _maxHistoryMessages);
    }
  }

  void clearHistory() {
    _history = [ChatMessage.system(_systemPrompt)];
    _previewedSignatures.clear();
    _lastSubmission = null;
    _applyAllowed = false;
    _drawingAttached = false;
    _smoothDrawingRequested = false;
  }
}
