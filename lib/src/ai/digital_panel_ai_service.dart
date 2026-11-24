import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../core/logger.dart';
import '../devices/device_agent_context.dart';
import 'agents/digital_panel_agent.dart';
import 'measurement_form.dart';
import 'tools/analyzer_data_tool.dart';
import 'tools/analyzer_measure_tool.dart';
import 'tools/chat_choice_tool.dart';
import 'tools/macro_tools.dart';
import 'tools/trigger_settings_tool.dart';
import 'tools/vxi11_tool.dart';

/// Service that wraps a [DigitalPanelAgent] and streams the Digital Panel AI
/// conversation into the chat overlay.
///
/// This is the Digital Panel counterpart of `ControlPanelAiService`. The
/// service owns a separate agent with the Digital Panel system prompt, the
/// AnalyzerData/AnalyzerMeasure tools and the instrument sub-agent.
class DigitalPanelAiService {
  DigitalPanelAgent? _agent;
  bool _isDisposed = false;

  /// The underlying [DigitalPanelAgent] instance, if created.
  DigitalPanelAgent? get agent => _agent;

  /// Whether the service has been initialized with an agent.
  bool get isInitialized => _agent != null;

  /// Creates or recreates the [DigitalPanelAgent] with the given configuration.
  ///
  /// Call this whenever the AI settings or the instrument address change. The
  /// previous agent (if any) is discarded.
  ///
  /// [vxi11Host] is the instrument address used by the instrument sub-agent.
  /// [readOscilloscopeStatus] supplies the live connection and model state for
  /// the `read_oscilloscope_status` tool.
  /// [analyzerData] and [analyzerMeasure] read the current digital
  /// acquisition. [triggerRead] and [triggerWrite] read and apply the trigger
  /// configuration the Trigger Setup window edits. [requestInputForm] renders
  /// the bundled input form widget. [requestUserChoice] renders the structured
  /// confirmation prompt for instrument changes. [helpManual] is the markdown
  /// of `assets/manuals/sds_manual.md`; when it is supplied the agent gets the
  /// `help_agent` tool for Digital Panel operation questions.
  void configure({
    required String apiKey,
    required String apiToken,
    required String model,
    String? vxi11Host,
    DeviceAgentContext? instrumentDeviceContext,
    MacroOscilloscopeStatusReader? readOscilloscopeStatus,
    ScpiCommandCallback? onCommandSent,
    AnalyzerDataProvider? analyzerData,
    AnalyzerMeasureProvider? analyzerMeasure,
    TriggerSettingsReader? triggerRead,
    TriggerSettingsWriter? triggerWrite,
    MeasurementFormProvider? requestInputForm,
    ChatChoiceProvider? requestUserChoice,
    SharedInstrumentProvider? sharedInstrument,
    String? helpManual,
  }) {
    if (_isDisposed) return;

    // Discard the old agent; it will be garbage-collected.
    _agent = null;

    final logger = AppLogger(
      agentName: 'DigitalPanelAiService',
      toolName: 'configure',
    );
    logger.debug(
      'Configuring DigitalPanelAgent: model=$model, vxi11Host=$vxi11Host, '
      'analyzerData=${analyzerData != null}, '
      'analyzerMeasure=${analyzerMeasure != null}, '
      'triggerRead=${triggerRead != null}, triggerWrite=${triggerWrite != null}, '
      'inputForm=${requestInputForm != null}, '
      'sharedInstrument=${sharedInstrument != null}, '
      'helpManual=${helpManual != null && helpManual.trim().isNotEmpty}',
    );

    // The dartantic_ai Agent reads API keys from Agent.environment (a static
    // mutable map that takes priority over Platform.environment).
    Agent.environment[apiKey] = apiToken;

    try {
      _agent = DigitalPanelAgent(
        model: model,
        vxi11Host: vxi11Host,
        instrumentDeviceContext: instrumentDeviceContext,
        readOscilloscopeStatus: readOscilloscopeStatus,
        onCommandSent: onCommandSent,
        analyzerData: analyzerData,
        analyzerMeasure: analyzerMeasure,
        triggerRead: triggerRead,
        triggerWrite: triggerWrite,
        requestInputForm: requestInputForm,
        requestUserChoice: requestUserChoice,
        sharedInstrument: sharedInstrument,
        helpManual: helpManual,
      );
      logger.debug(
        'SUCCESS: DigitalPanelAgent created, agent=${_agent != null}',
      );
    } catch (e) {
      logger.error('FAILURE: DigitalPanelAgent constructor threw: $e');
      // _agent remains null — the chat input stays disabled.
    }
  }

  /// Sends a message to the Digital Panel agent and returns a stream of
  /// response chunks.
  ///
  /// Throws if the service has not been configured or is disposed.
  Stream<String> sendMessageStream({required String text}) async* {
    AppLogger(
      agentName: 'DigitalPanelAiService',
      toolName: 'sendMessageStream',
    ).debug('sendMessageStream called: isInitialized=$isInitialized');

    if (_isDisposed) throw Exception('Service is disposed');
    if (_agent == null) {
      AppLogger(
        agentName: 'DigitalPanelAiService',
        toolName: 'sendMessageStream',
      ).error('Digital panel agent not configured; API keys missing');
      yield 'Error: AI agent not configured. Please configure API keys in Settings.';
      return;
    }

    try {
      await for (final chunk in _agent!.sendStream(text)) {
        yield chunk;
      }
    } catch (e) {
      AppLogger(
        agentName: 'DigitalPanelAiService',
        toolName: 'sendMessageStream',
      ).error('Error during digital panel AI streaming: $e');
      yield 'Error: AI request failed ($e)';
    }
  }

  /// Clears the agent conversation history so the next request starts a fresh
  /// session without the previous turns.
  void clearSession() {
    _agent?.clearHistory();
  }

  /// Disposes the service and releases the agent.
  void dispose() {
    _isDisposed = true;
    _agent = null;
  }
}
