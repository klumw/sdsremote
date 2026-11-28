import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../core/logger.dart';
import '../devices/device_agent_context.dart';
import 'agents/frontend_agent.dart';
import 'token_usage_tracker.dart';
import 'tools/acquire_waveform_tool.dart';
import 'tools/signal_generator_tool.dart';

/// Service that wraps a [FrontendAgent] instance and provides a streaming
/// chat interface for the UI.
class AiChatService {
  FrontendAgent? _agent;
  bool _isDisposed = false;

  /// Whether the current user message contains the signal-generator keyword.
  bool _signalGeneratorIntent = false;

  /// Whether the previous user message contained the generator keyword.
  ///
  /// Generator changes are proposed first and applied only after confirmation.
  /// The confirmation reply usually repeats no keyword, so the intent of the
  /// immediately preceding message remains active for one follow-up.
  bool _previousSignalGeneratorKeyword = false;

  /// The underlying [FrontendAgent] instance, if created.
  FrontendAgent? get agent => _agent;

  /// Whether the service has been initialized with an agent.
  bool get isInitialized => _agent != null;

  /// Creates or recreates the [FrontendAgent] with the given configuration.
  ///
  /// Call this method when the user changes API keys, model, or device IP.
  /// The previous agent (if any) is discarded.
  ///
  /// The [apiKey] is the environment variable name for the API key
  /// (e.g., "DEEPSEEK_API_KEY", "OPENAI_API_KEY"). The [apiToken] is the
  /// actual API token value (e.g., "sk-...").
  ///
  /// The frontend agent's own tool call limit was removed in favor of
  /// sub-agent limits ([instrumentToolCalls], [searchToolCalls]).
  /// The [instrumentModel] is the model designation from the second field of
  /// the connected oscilloscope's `*IDN?` response, e.g. `SDS1202X-E`. It is
  /// NOT the vendor-prefixed display name shown in the window title
  /// ("Siglent Technologies SDS1202X-E"): only the bare designation appears in
  /// the knowledge base text, so only the designation can be searched for.
  /// Pass null when no instrument is connected — the agent works either way.
  /// Use [updateInstrumentModel] to refresh it when the instrument is
  /// (dis)connected later.
  void configure({
    required String apiKey,
    required String apiToken,
    String model = 'deepseek:deepseek-flash',
    String? vxi11Host,
    String? instrumentModel,
    DeviceAgentContext? instrumentDeviceContext,
    int? instrumentToolCalls,
    int? searchToolCalls,
    WaveformAcquisitionProvider? acquireWaveform,
    SignalGeneratorStatusProvider? readSignalGeneratorStatus,
    SignalGeneratorApplyProvider? applySignalGenerator,
    SignalGeneratorActionProvider? controlSignalGenerator,
  }) {
    if (_isDisposed) return;

    // Discard the old agent; it will be garbage-collected.
    _agent = null;
    _signalGeneratorIntent = false;
    _previousSignalGeneratorKeyword = false;

    final logger = AppLogger(agentName: 'AiChatService', toolName: 'configure');
    logger.debug(
      'Configuring FrontendAgent: model=$model, vxi11Host=$vxi11Host, '
      'instrumentToolCalls=$instrumentToolCalls, '
      'searchToolCalls=$searchToolCalls',
    );

    // The dartantic_ai Agent reads API keys from Agent.environment (a static
    // mutable map that takes priority over Platform.environment).
    // The [apiKey] parameter is the env var NAME (e.g. "DEEPSEEK_API_KEY"),
    // and [apiToken] is the actual token VALUE.
    Agent.environment[apiKey] = apiToken;

    try {
      _agent = FrontendAgent(
        model: model,
        vxi11Host: vxi11Host,
        instrumentModel: instrumentModel,
        instrumentDeviceContext: instrumentDeviceContext,
        instrumentToolCalls:
            instrumentToolCalls ?? FrontendAgent.defaultInstrumentToolCalls,
        searchToolCalls:
            searchToolCalls ?? FrontendAgent.defaultSearchToolCalls,
        acquireWaveform: acquireWaveform,
        readSignalGeneratorStatus: readSignalGeneratorStatus,
        applySignalGenerator: applySignalGenerator,
        controlSignalGenerator: controlSignalGenerator,
        isSignalGeneratorIntentEnabled: () => _signalGeneratorIntent,
      );
      logger.debug('SUCCESS: FrontendAgent created, agent=${_agent != null}');
    } catch (e) {
      logger.error('FAILURE: FrontendAgent constructor threw: $e');
      // _agent remains null — caller should handle this.
    }
  }

  /// Sends a message to the AI agent and returns a stream of response chunks.
  ///
  /// The [text] is the user's message. The response is streamed as chunks
  /// arrive from the agent.
  ///
  /// Throws if the service has not been configured or is disposed.
  Stream<String> sendMessageStream({
    required String text,
    String agentName = 'sds',
  }) async* {
    AppLogger(agentName: 'AiChatService', toolName: 'sendMessageStream').debug(
      'sendMessageStream called: isInitialized=$isInitialized, text="$text"',
    );
    if (_isDisposed) throw Exception('Service is disposed');

    // The signal-generator tools only act when the user included the
    // keyword in this message or confirms a previously proposed generator
    // change in the immediately following message.
    final hasSignalGeneratorKeywordInMessage = hasSignalGeneratorKeyword(
      text,
      includeGenericGenerator: true,
    );
    _signalGeneratorIntent =
        hasSignalGeneratorKeywordInMessage || _previousSignalGeneratorKeyword;
    _previousSignalGeneratorKeyword = hasSignalGeneratorKeywordInMessage;

    if (_agent == null) {
      AppLogger(
        agentName: 'AiChatService',
        toolName: 'sendMessageStream',
      ).error('AI agent not configured; API keys missing');
      yield 'Error: AI agent not configured. Please configure API keys in Settings.';
      return;
    }

    try {
      await for (final chunk in _agent!.sendStream(text)) {
        yield chunk;
      }
    } catch (e) {
      AppLogger(
        agentName: 'AiChatService',
        toolName: 'sendMessageStream',
      ).error('Error during AI streaming: $e');
      yield 'Error: AI request failed ($e)';
    }
  }

  /// Tells the current agent which instrument is connected, or clears it when
  /// [instrumentModel] is null.
  ///
  /// Safe to call at any time: it does nothing when the service is not
  /// configured (no instrument is connected yet, or the AI is turned off).
  void updateInstrumentModel(String? instrumentModel) {
    _agent?.updateInstrumentModel(instrumentModel);
  }

  /// Clears the agent conversation history so the next request starts a fresh
  /// session without the previous turns.
  void clearSession() {
    _agent?.clearHistory();
    TokenUsageTracker.instance.reset();
  }

  /// Deactivates the service by clearing the agent without permanently
  /// disposing the service. The service can be re-activated later with
  /// [configure].
  void deactivate() {
    AppLogger(
      agentName: 'AiChatService',
      toolName: 'deactivate',
    ).debug('Service deactivated');
    _agent = null;
    _signalGeneratorIntent = false;
    _previousSignalGeneratorKeyword = false;
  }

  /// Disposes the service and releases the agent.
  void dispose() {
    _isDisposed = true;
    _agent = null;
    _signalGeneratorIntent = false;
    _previousSignalGeneratorKeyword = false;
  }
}
