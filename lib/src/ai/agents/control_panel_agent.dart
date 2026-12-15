import 'package:dartantic_ai/dartantic_ai.dart';

import '../../devices/device_agent_context.dart';
import '../tools/date_time_tool.dart';
import '../tools/lab_note_tool.dart';
import '../tools/macro_tools.dart';
import '../tools/scpi_agent_tool.dart';
import '../tools/search_agent_tool.dart';
import '../tools/vxi11_tool.dart';
import 'buffered_agent_chat.dart';
import 'instrument_agent.dart';
import 'search_agent.dart';
import 'systemprompts.dart';

/// User-facing agent for the Control Panel's AI assistant.
///
/// The agent calls the [InstrumentAgent] and [SearchAgent] sub-agents directly;
/// it does not use the FrontendAgent. Its tools are:
/// - `scpi_instrument_agent` — delegates every setup action and measurement
///   to the instrument agent, which owns the authorized SCPI command list.
/// - `read_oscilloscope_status` — reports whether the oscilloscope is
///   connected and, while it is, the detected model, display name and channel
///   count.
/// - `search_agent` — answers knowledgebase questions about the oscilloscope.
/// - `current_date_time` — returns the current local date and time in the
///   application log format, plus the timezone and UTC.
class ControlPanelAgent {
  /// Fallback model used when the caller does not pass one.
  static const String defaultModel = 'deepseek:deepseek-flash';

  /// Default knowledgebase used by the SearchAgent.
  static const String defaultKnowledgebasePath =
      'assets/devices/qa/siglent_sds1000xe_qa.md';

  /// Default tool-call limit of the InstrumentAgent sub-agent.
  static const int defaultInstrumentToolCalls = 10;

  /// Default tool-call limit of the SearchAgent sub-agent.
  static const int defaultSearchToolCalls = 8;

  final BufferedAgentChat _chat;
  final InstrumentAgent? _instrumentAgent;
  final SearchAgent _searchAgent;
  final List<Tool> _tools;

  /// Creates a [ControlPanelAgent].
  ///
  /// [vxi11Host] is the instrument address. Pass null to create the agent
  /// without instrument access (for example while no address is configured).
  ///
  /// [readOscilloscopeStatus] supplies the live connection and model state for
  /// the `read_oscilloscope_status` tool.
  ///
  /// [knowledgebasePath] is the Markdown file searched by the SearchAgent.
  factory ControlPanelAgent({
    String model = defaultModel,
    String? vxi11Host,
    DeviceAgentContext? instrumentDeviceContext,
    MacroOscilloscopeStatusReader? readOscilloscopeStatus,
    ScpiCommandCallback? onCommandSent,
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
    String knowledgebasePath = defaultKnowledgebasePath,
    int instrumentToolCalls = defaultInstrumentToolCalls,
    int searchToolCalls = defaultSearchToolCalls,
  }) {
    final instrumentAgent = vxi11Host == null
        ? null
        : InstrumentAgent(
            model: model,
            vxi11Host: vxi11Host,
            maxToolCalls: instrumentToolCalls,
            onCommandSent: onCommandSent,
            deviceContext: instrumentDeviceContext,
          );
    final searchAgent = SearchAgent(
      model: model,
      knowledgebasePath: knowledgebasePath,
      maxToolCalls: searchToolCalls,
      systemPrompt: searchAgentSystemPrompt,
    );
    final tools = <Tool>[
      if (instrumentAgent != null)
        createScpiAgentTool(instrumentAgent, agentName: 'ControlPanelAgent'),
      createSearchAgentTool(searchAgent, agentName: 'ControlPanelAgent'),
      createReadOscilloscopeStatusTool(
        readStatus: readOscilloscopeStatus,
        agentName: 'ControlPanelAgent',
      ),
      createDateTimeTool(agentName: 'ControlPanelAgent'),
      if (readLabNote != null)
        createReadLabNoteTool(
          readNote: readLabNote,
          agentName: 'ControlPanelAgent',
        ),
      if (appendLabNote != null)
        createAppendLabNoteTool(
          appendNote: appendLabNote,
          agentName: 'ControlPanelAgent',
        ),
    ];
    final systemPrompt = [
      controlPanelAgentSystemPrompt,
      buildLabNoteToolPrompt(
        canRead: readLabNote != null,
        canAppend: appendLabNote != null,
      ),
    ].where((section) => section.isNotEmpty).join('\n\n');
    final agent = Agent(
      model,
      displayName: 'ControlPanelAgent',
      agentKey: 'control_panel_agent',
      tools: tools,
    );
    return ControlPanelAgent._(
      chat: BufferedAgentChat(agent: agent, systemPrompt: systemPrompt),
      instrumentAgent: instrumentAgent,
      searchAgent: searchAgent,
      tools: tools,
    );
  }

  ControlPanelAgent._({
    required BufferedAgentChat chat,
    required InstrumentAgent? instrumentAgent,
    required SearchAgent searchAgent,
    required List<Tool> tools,
  }) : _chat = chat,
       _instrumentAgent = instrumentAgent,
       _searchAgent = searchAgent,
       _tools = List.unmodifiable(tools);

  /// Names of the registered tools, exposed for diagnostics and tests.
  List<String> get toolNames => <String>[for (final tool in _tools) tool.name];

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

  /// Clears the conversation history so the next request starts fresh.
  void clearHistory() => _chat.clearHistory();
}
