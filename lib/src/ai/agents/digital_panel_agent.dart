import 'package:dartantic_ai/dartantic_ai.dart';

import '../../devices/device_agent_context.dart';
import '../measurement_form.dart';
import '../tools/analyzer_data_tool.dart';
import '../tools/analyzer_measure_tool.dart';
import '../tools/chat_choice_tool.dart';
import '../tools/date_time_tool.dart';
import '../tools/help_agent_tool.dart';
import '../tools/input_form_tool.dart';
import '../tools/lab_note_tool.dart';
import '../tools/macro_tools.dart';
import '../tools/scpi_agent_tool.dart';
import '../tools/search_agent_tool.dart';
import '../tools/trigger_settings_tool.dart';
import '../tools/vxi11_tool.dart';
import 'buffered_agent_chat.dart';
import 'help_agent.dart';
import 'instrument_agent.dart';
import 'search_agent.dart';
import 'systemprompts.dart';

/// User-facing agent for the Digital Panel's AI assistant.
///
/// The agent calls the [InstrumentAgent] and [SearchAgent] sub-agents directly;
/// it does not use the FrontendAgent. Its tools are:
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
/// - `scpi_instrument_agent` — delegated oscilloscope access. Every state
///   change requires a confirmation through `request_user_choice` first.
/// - `request_user_choice` — structured choice and confirmation for instrument
///   changes.
/// - `read_oscilloscope_status` — live connection and model state.
/// - `search_agent` — knowledgebase questions about the oscilloscope device.
/// - `current_date_time` — current local date and time.
/// - `read_lab_note` / `append_lab_note` — optional lab-note access.
///
/// The agent controls the oscilloscope only; it has no signal-generator tools.
class DigitalPanelAgent {
  /// Fallback model used when the caller does not pass one.
  static const String defaultModel = 'deepseek:deepseek-flash';

  /// Hard cap of frontend tool calls per user input.
  ///
  /// The prompt asks for at most two analyzer_data and two analyzer_measure
  /// calls, but the model can ignore that soft budget. The cap guarantees a
  /// final answer instead of an open-ended analyzer loop.
  static const int defaultMaxToolCalls = 12;

  /// Default knowledgebase used by the SearchAgent.
  static const String defaultKnowledgebasePath =
      'assets/devices/qa/siglent_sds1000xe_qa.md';

  /// Default tool-call limit of the InstrumentAgent sub-agent.
  static const int defaultInstrumentToolCalls = 10;

  /// Default tool-call limit of the SearchAgent sub-agent.
  static const int defaultSearchToolCalls = 8;

  /// Description of `scpi_instrument_agent` for the Digital Panel agent.
  ///
  /// The instrument agent used here has no signal-generator tools, and the
  /// Digital Panel reads trigger settings through `trigger_settings` first.
  static const String scpiToolDescription =
      'Queries and changes the connected oscilloscope through the instrument '
      'sub-agent, which validates each command against the active device '
      'profile. This agent has no signal-generator tools; it controls the '
      'oscilloscope only. Use it for live register or status values and '
      'settings that analyzer_data, analyzer_measure and trigger_settings do '
      'not provide. For trigger status, call trigger_settings action read '
      'first and query this tool only for values that read cannot include '
      '(digital pattern states D0-D15, SPI data pattern), with one targeted '
      'query. Read-only queries are allowed at any time. Every state change '
      'requires the user\'s confirmation with request_user_choice first. Do '
      'not use it for app-computed measurements from the acquisition; use '
      'analyzer_data and analyzer_measure for measured values.';

  final BufferedAgentChat _chat;
  final InstrumentAgent? _instrumentAgent;
  final SearchAgent _searchAgent;
  final List<Tool> _tools;

  /// The manual-based help sub-agent, when a manual was supplied.
  final HelpAgent? _helpAgent;

  DigitalPanelAgent._({
    required BufferedAgentChat chat,
    required InstrumentAgent? instrumentAgent,
    required SearchAgent searchAgent,
    required List<Tool> tools,
    HelpAgent? helpAgent,
  }) : _chat = chat,
       _instrumentAgent = instrumentAgent,
       _searchAgent = searchAgent,
       _tools = List.unmodifiable(tools),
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
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
    String knowledgebasePath = defaultKnowledgebasePath,
    int instrumentToolCalls = defaultInstrumentToolCalls,
    int searchToolCalls = defaultSearchToolCalls,
    int maxToolCalls = defaultMaxToolCalls,
  }) {
    final manual = helpManual?.trim();
    final helpAgent = manual == null || manual.isEmpty
        ? null
        : HelpAgent(model: model, manual: manual);
    final instrumentAgent = vxi11Host == null
        ? null
        : InstrumentAgent(
            model: model,
            vxi11Host: vxi11Host,
            maxToolCalls: instrumentToolCalls,
            onCommandSent: onCommandSent,
            deviceContext: instrumentDeviceContext,
            sharedInstrument: sharedInstrument,
          );
    final searchAgent = SearchAgent(
      model: model,
      knowledgebasePath: knowledgebasePath,
      maxToolCalls: searchToolCalls,
      systemPrompt: searchAgentSystemPrompt,
    );
    final tools = <Tool>[
      if (instrumentAgent != null)
        createScpiAgentTool(
          instrumentAgent,
          agentName: 'DigitalPanelAgent',
          description: scpiToolDescription,
        ),
      createSearchAgentTool(searchAgent, agentName: 'DigitalPanelAgent'),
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
          description: digitalPanelChatChoiceToolDescription,
        ),
      if (readLabNote != null)
        createReadLabNoteTool(
          readNote: readLabNote,
          agentName: 'DigitalPanelAgent',
        ),
      if (appendLabNote != null)
        createAppendLabNoteTool(
          appendNote: appendLabNote,
          agentName: 'DigitalPanelAgent',
        ),
    ];
    final systemPrompt = [
      digitalPanelAgentSystemPrompt,
      buildLabNoteToolPrompt(
        canRead: readLabNote != null,
        canAppend: appendLabNote != null,
      ),
    ].where((section) => section.isNotEmpty).join('\n\n');
    final agent = Agent(
      model,
      displayName: 'DigitalPanelAgent',
      agentKey: 'digital_panel_agent',
      maxToolCalls: maxToolCalls,
      tools: tools,
    );
    return DigitalPanelAgent._(
      chat: BufferedAgentChat(agent: agent, systemPrompt: systemPrompt),
      instrumentAgent: instrumentAgent,
      searchAgent: searchAgent,
      tools: tools,
      helpAgent: helpAgent,
    );
  }

  /// Names of the registered tools, exposed for diagnostics and tests.
  List<String> get toolNames => <String>[for (final tool in _tools) tool.name];

  /// Registered tools, exposed for diagnostics and tests.
  List<Tool> get tools => _tools;

  /// The instrument sub-agent, exposed for diagnostics and tests.
  InstrumentAgent? get instrumentAgent => _instrumentAgent;

  /// The knowledgebase sub-agent, exposed for diagnostics and tests.
  SearchAgent get searchAgent => _searchAgent;

  /// The display name of the agent.
  String get displayName => _chat.agent.displayName;

  /// The current model name being used.
  String get model => _chat.agent.model;

  /// Sends a [prompt] and streams the response chunks.
  Stream<String> sendStream(String prompt) => _chat.sendStream(prompt);

  /// Clears the conversation history so the next request starts a fresh
  /// session without the previous turns.
  ///
  /// The help sub-agent's history is cleared too, so an old manual answer does
  /// not influence a new session.
  void clearHistory() {
    _chat.clearHistory();
    _helpAgent?.clearHistory();
  }
}
