/// Streaming service for the signal-generator waveform designer.
library;

import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../core/logger.dart';
import 'agents/waveform_designer_agent.dart';
import 'token_usage_tracker.dart';
import 'tools/arbitrary_waveform_tools.dart';
import 'tools/lab_note_tool.dart';

class ArbitraryWaveformAiService {
  WaveformDesignerAgent? _agent;
  bool _isDisposed = false;

  static const Duration responseTimeout = Duration(seconds: 120);

  bool get isInitialized => _agent != null;
  WaveformDesignerAgent? get agent => _agent;

  void configure({
    required String apiKey,
    required String apiToken,
    required String model,
    required ArbContextProvider readContext,
    required ArbDrawingProvider readDrawing,
    required ArbPreviewProvider preview,
    required ArbApplyProvider apply,
    ArbToolResultCallback? onToolResult,
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
    int maxToolCalls = WaveformDesignerAgent.defaultMaxToolCalls,
  }) {
    if (_isDisposed) return;
    _agent = null;
    Agent.environment[apiKey] = apiToken;
    try {
      _agent = WaveformDesignerAgent(
        model: model,
        readContext: readContext,
        readDrawing: readDrawing,
        preview: preview,
        apply: apply,
        onToolResult: onToolResult,
        readLabNote: readLabNote,
        appendLabNote: appendLabNote,
        maxToolCalls: maxToolCalls,
      );
      AppLogger(
        agentName: 'ArbitraryWaveformAiService',
        toolName: 'configure',
      ).debug('WaveformDesignerAgent created: model=$model');
    } on Object catch (error) {
      AppLogger(
        agentName: 'ArbitraryWaveformAiService',
        toolName: 'configure',
      ).error('WaveformDesignerAgent creation failed: $error');
    }
  }

  Stream<String> sendMessageStream({
    required String text,
    required bool applyAllowed,
    required bool drawingAttached,
    required bool smoothDrawing,
  }) async* {
    if (_isDisposed) {
      throw StateError('Waveform designer AI service is disposed');
    }
    final agent = _agent;
    if (agent == null) {
      yield 'Error: AI assistant is not configured. Configure the AI provider, '
          'token and model in SDS-Remote Settings.';
      return;
    }
    try {
      yield* agent
          .sendStream(
            text,
            applyAllowed: applyAllowed,
            drawingAttached: drawingAttached,
            smoothDrawing: smoothDrawing,
          )
          .timeout(
            responseTimeout,
            onTimeout: (sink) {
              sink.addError(
                TimeoutException(
                  'AI request timed out after ${responseTimeout.inSeconds} s',
                ),
              );
              sink.close();
            },
          );
    } on Object catch (error) {
      AppLogger(
        agentName: 'ArbitraryWaveformAiService',
        toolName: 'sendMessageStream',
      ).error('Waveform designer request failed: $error');
      yield 'Error: AI request failed ($error)';
    }
  }

  void clearSession() {
    _agent?.clearHistory();
    TokenUsageTracker.instance.reset();
  }

  void dispose() {
    _isDisposed = true;
    _agent = null;
  }
}
