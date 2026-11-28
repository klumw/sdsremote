import '../../devices/device_agent_context.dart';
import '../measurement_form.dart';
import '../tools/analyzer_data_tool.dart';
import '../tools/analyzer_measure_tool.dart';
import '../tools/chat_choice_tool.dart';
import '../tools/date_time_tool.dart';
import '../tools/help_agent_tool.dart';
import '../tools/input_form_tool.dart';
import '../tools/macro_tools.dart';
import '../tools/trigger_settings_tool.dart';
import '../tools/vxi11_tool.dart';
import 'frontend_agent.dart';
import 'help_agent.dart';
import 'systemprompts.dart';

/// User-facing agent for the Digital Panel's AI assistant.
///
/// The agent helps with the Digital Panel, protocol analysis and
/// troubleshooting on the data lines D0–D15. Its tools are:
/// - `analyzer_data` — acquisition metadata, line labels, transition times,
///   levels at another line's edges and the current protocol decode.
/// - `analyzer_measure` — edge times, cross-line edge delays, pulse widths
///   and periods.
/// - `trigger_settings` — reads and writes the trigger configuration the
///   Trigger Setup window edits. Writes merge partial changes, are verified
///   with a read-back and need a confirmation through `request_user_choice`.
/// - `present_input_form` — shows a bundled form with native chat input
///   widgets and returns the answers to the agent.
/// - `help_agent` — delegates application and Digital Panel operation
///   questions to the manual-based [HelpAgent].
/// - `scpi_instrument_agent` — delegated instrument access. Every state
///   change requires a confirmation through `request_user_choice` first.
/// - `request_user_choice` — structured yes/no confirmation for instrument
///   changes.
/// - `read_oscilloscope_status` — live connection and model state.
/// - `search_agent` — knowledgebase questions about the oscilloscope.
/// - `current_date_time` — current local date and time.
///
/// It is built on [FrontendAgent] for the same reason as the Control Panel
/// assistant: that class already composes the instrument and knowledgebase
/// sub-agents and implements buffered streaming history.
class DigitalPanelAgent {
  /// Fallback model used when the caller does not pass one.
  static const String defaultModel = 'deepseek:deepseek-flash';

  /// Hard cap of frontend tool calls per user input.
  ///
  /// The prompt asks for at most two analyzer_data and two analyzer_measure
  /// calls, but the model can ignore that soft budget. The cap guarantees a
  /// final answer instead of an open-ended analyzer loop.
  static const int defaultMaxToolCalls = 12;

  /// The underlying frontend agent with the Digital Panel system prompt.
  final FrontendAgent _agent;

  /// The manual-based help sub-agent, when a manual was supplied.
  final HelpAgent? _helpAgent;

  DigitalPanelAgent._({required FrontendAgent agent, HelpAgent? helpAgent})
    : _agent = agent,
      _helpAgent = helpAgent;

  /// Creates a [DigitalPanelAgent].
  ///
  /// [vxi11Host] is the instrument address. Pass null to create the agent
  /// without instrument access (for example while no address is configured).
  ///
  /// [analyzerData] and [analyzerMeasure] read the current digital
  /// acquisition. When they are null the corresponding tool is not
  /// registered.
  ///
  /// [triggerRead] and [triggerWrite] read and apply the trigger
  /// configuration that the Trigger Setup window edits. When both are null
  /// the `trigger_settings` tool is not registered.
  ///
  /// [requestInputForm] renders the bundled input form widget and returns the
  /// answers. Without it the `present_input_form` tool is not registered.
  ///
  /// [sharedInstrument] supplies the application's already-open connection to
  /// the instrument sub-agent, so its SCPI queries do not open a second
  /// VXI-11 link (which the SDS1000X-E answers with I/O timeouts).
  ///
  /// [requestUserChoice] shows the structured confirmation prompt in the
  /// chat. Without it the assistant can only ask in plain chat text.
  ///
  /// [helpManual] is the complete markdown of `assets/manuals/sds_manual.md`.
  /// When it is supplied, the agent gets the `help_agent` tool and can answer
  /// Digital Panel operation questions from the manual. While it is null or
  /// empty the tool is not registered.
  factory DigitalPanelAgent({
    String model = defaultModel,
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
    int instrumentToolCalls = FrontendAgent.defaultInstrumentToolCalls,
    int searchToolCalls = FrontendAgent.defaultSearchToolCalls,
    int maxToolCalls = defaultMaxToolCalls,
  }) {
    final manual = helpManual?.trim();
    final helpAgent = manual == null || manual.isEmpty
        ? null
        : HelpAgent(model: model, manual: manual);
    final agent = FrontendAgent(
      model: model,
      vxi11Host: vxi11Host,
      agentKey: 'digital_panel_agent',
      systemPrompt: digitalPanelAgentSystemPrompt,
      instrumentDeviceContext: instrumentDeviceContext,
      sharedInstrument: sharedInstrument,
      onCommandSent: onCommandSent,
      instrumentToolCalls: instrumentToolCalls,
      searchToolCalls: searchToolCalls,
      maxToolCalls: maxToolCalls,
      tools: [
        if (helpAgent != null)
          createHelpAgentTool(helpAgent, agentName: 'DigitalPanelAgent'),
        createReadOscilloscopeStatusTool(
          readStatus: readOscilloscopeStatus,
          agentName: 'DigitalPanelAgent',
        ),
        createDateTimeTool(agentName: 'DigitalPanelAgent'),
        if (analyzerData != null)
          createAnalyzerDataTool(
            provider: analyzerData,
            agentName: 'DigitalPanelAgent',
          ),
        if (analyzerMeasure != null)
          createAnalyzerMeasureTool(
            provider: analyzerMeasure,
            agentName: 'DigitalPanelAgent',
          ),
        if (triggerRead != null || triggerWrite != null)
          createTriggerSettingsTool(
            read: triggerRead,
            write: triggerWrite,
            agentName: 'DigitalPanelAgent',
          ),
        if (requestInputForm != null)
          createInputFormTool(
            requestForm: requestInputForm,
            agentName: 'DigitalPanelAgent',
          ),
        if (requestUserChoice != null)
          createChatChoiceTool(
            requestChoice: requestUserChoice,
            agentName: 'DigitalPanelAgent',
          ),
      ],
    );
    return DigitalPanelAgent._(agent: agent, helpAgent: helpAgent);
  }

  /// The display name of the agent.
  String get displayName => _agent.displayName;

  /// The current model name being used.
  String get model => _agent.model;

  /// Sends a [prompt] and streams the response chunks.
  Stream<String> sendStream(String prompt) => _agent.sendStream(prompt);

  /// Clears the conversation history so the next request starts a fresh
  /// session without the previous turns.
  ///
  /// The help sub-agent's history is cleared too, so an old manual answer does
  /// not influence a new session.
  void clearHistory() {
    _agent.clearHistory();
    _helpAgent?.clearHistory();
  }
}
