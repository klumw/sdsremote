import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../devices/device_agent_context.dart';
import '../tools/acquire_waveform_tool.dart';
import '../tools/lab_note_tool.dart';
import '../tools/scpi_agent_tool.dart';
import '../tools/search_agent_tool.dart';
import '../tools/signal_generator_tool.dart';
import '../tools/vxi11_tool.dart';
import 'history_window.dart';
import 'instrument_agent.dart';
import 'search_agent.dart';
import 'systemprompts.dart';

/// A frontend AI agent that has the [InstrumentAgent] (with VXI-11 tool) and
/// [SearchAgent] (with knowledgebase search) as tools.
///
/// This creates a three-tier architecture:
/// - **FrontendAgent**: The user-facing agent that can answer general questions
///   or delegate to specialized sub-agents.
/// - **InstrumentAgent** (instrument agent): An internal agent equipped with the
///   VXI-11 tool for sending SCPI commands and queries to a remote instrument.
/// - **SearchAgent** (knowledgebase agent): An internal agent that searches a
///   Markdown knowledgebase for oscilloscope documentation.
///
/// The frontend agent has the following tools:
/// - `scpi_instrument_agent`: For sending SCPI commands to the instrument
/// - `search_agent`: For searching the oscilloscope knowledgebase
///
/// All agents limit the number of tool calls per user input to
/// [maxToolCalls] (default: 10). This prevents runaway tool loops.
///
/// Usage:
/// ```dart
/// final agent = FrontendAgent();
/// await for (final chunk in agent.sendStream('What is the device ID?')) {
///   print(chunk);
/// }
/// ```
class FrontendAgent {
  /// Default maximum number of tool calls per user input for the instrument
  /// (VXI-11) sub-agent.
  static const int defaultInstrumentToolCalls = 10;

  /// Default maximum number of tool calls per user input for the knowledgebase
  /// search sub-agent.
  static const int defaultSearchToolCalls = 8;

  /// Maximum number of conversation messages kept after the system prompt.
  static const int _maxHistoryMessages = 20;

  /// The underlying dartantic_ai Agent instance for the frontend.
  late final Agent _frontendAgent;

  /// The instrument sub-agent, kept so its device context can be updated when
  /// the connected instrument model becomes known.
  final InstrumentAgent? _instrumentAgent;

  /// Base device context used to derive the sub-agent's context per model.
  final DeviceAgentContext? _instrumentDeviceContext;

  /// The chat history for multi-turn conversations.
  List<ChatMessage> _history = [];

  /// Maximum number of tool calls allowed per user input for the instrument
  /// (VXI-11) sub-agent. Only applies to the sub-agent; the frontend agent
  /// itself does not enforce a tool call limit — the sub-agents' limits
  /// prevent runaway loops.
  final int instrumentToolCalls;

  /// Maximum number of tool calls allowed per user input for the knowledgebase
  /// search sub-agent.
  final int searchToolCalls;

  /// Optional limit of frontend tool calls per user input.
  final int? maxToolCalls;

  /// Creates a [FrontendAgent] with instrument and knowledgebase search sub-agents.
  ///
  /// The [model] parameter specifies the model to use in `provider:model`
  /// format.
  ///
  /// The [systemPrompt] parameter sets an optional system message for the
  /// frontend agent. If null, a prompt is generated from
  /// [buildFrontendAgentSystemPrompt] so that [instrumentModel] can be named in
  /// it.
  ///
  /// The [vxi11Host] parameter sets the default VXI-11 instrument IP.
  /// If null, no VXI-11 tool is added. Defaults to `192.168.178.95`.
  ///
  /// The [knowledgebasePath] parameter sets the path to the knowledgebase
  /// Markdown file. Defaults to
  /// `assets/devices/qa/siglent_sds1000xe_qa.md`.
  ///
  /// The [instrumentModel] parameter is the model designation of the
  /// instrument the agent is working with, taken from the second field of the
  /// device's `*IDN?` response (e.g. `SDS1202X-E`) — not the vendor-prefixed
  /// window title. Pass null while no instrument is connected — the agent
  /// works either way. Ignored when [systemPrompt] is supplied, because that
  /// prompt replaces the generated one entirely.
  ///
  /// The [tools] parameter allows adding additional custom tools to the
  /// frontend agent.
  ///
  /// The optional [maxToolCalls] parameter limits the number of frontend tool
  /// calls per user input. When null (default), only the sub-agent limits
  /// apply and the frontend agent has no overall tool-call limit.
  ///
  /// The [instrumentToolCalls] parameter limits the number of tool calls per
  /// user input for the instrument (VXI-11) sub-agent.
  /// Defaults to [defaultInstrumentToolCalls] (10).
  ///
  /// The [searchToolCalls] parameter limits the number of tool calls per
  /// user input for the knowledgebase search sub-agent.
  /// Defaults to [defaultSearchToolCalls] (10).
  ///
  /// [sharedInstrument] supplies the application's already-open instrument
  /// connection to the instrument sub-agent, so its SCPI queries do not open
  /// a second VXI-11 link (which the SDS1000X-E answers with I/O timeouts).
  ///
  /// Note: without [maxToolCalls] the frontend agent has no tool-call limit;
  /// the sub-agents' limits then prevent runaway sub-agent loops. Agents with
  /// direct analyzer tools (the Digital Panel) should pass a frontend limit.
  factory FrontendAgent({
    String model = 'deepseek:deepseek-flash',
    String? systemPrompt,
    String agentKey = 'frontend_agent',
    String? vxi11Host,
    String knowledgebasePath = 'assets/devices/qa/siglent_sds1000xe_qa.md',
    String? instrumentModel,
    List<Tool>? tools,
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
    ScpiCommandCallback? onCommandSent,
    WaveformAcquisitionProvider? acquireWaveform,
    SignalGeneratorStatusProvider? readSignalGeneratorStatus,
    SignalGeneratorApplyProvider? applySignalGenerator,
    SignalGeneratorActionProvider? controlSignalGenerator,
    DeviceAgentContext? instrumentDeviceContext,
    SharedInstrumentProvider? sharedInstrument,
    int instrumentToolCalls = defaultInstrumentToolCalls,
    int searchToolCalls = defaultSearchToolCalls,
    int? maxToolCalls,
  }) {
    final instrumentAgent = vxi11Host == null
        ? null
        : InstrumentAgent(
            model: model,
            vxi11Host: vxi11Host,
            maxToolCalls: instrumentToolCalls,
            onCommandSent: onCommandSent,
            acquireWaveform: acquireWaveform,
            deviceContext: instrumentDeviceContext,
            readSignalGeneratorStatus: readSignalGeneratorStatus,
            applySignalGenerator: applySignalGenerator,
            controlSignalGenerator: controlSignalGenerator,
            sharedInstrument: sharedInstrument,
          );
    return FrontendAgent._(
      model: model,
      systemPrompt: systemPrompt,
      agentKey: agentKey,
      instrumentModel: instrumentModel,
      knowledgebasePath: knowledgebasePath,
      instrumentAgent: instrumentAgent,
      instrumentDeviceContext: instrumentDeviceContext,
      instrumentToolCalls: instrumentToolCalls,
      searchToolCalls: searchToolCalls,
      maxToolCalls: maxToolCalls,
      tools: tools,
      readLabNote: readLabNote,
      appendLabNote: appendLabNote,
    );
  }

  FrontendAgent._({
    required String model,
    required String? systemPrompt,
    required String agentKey,
    required String? instrumentModel,
    required String knowledgebasePath,
    required InstrumentAgent? instrumentAgent,
    required DeviceAgentContext? instrumentDeviceContext,
    required this.instrumentToolCalls,
    required this.searchToolCalls,
    required this.maxToolCalls,
    required List<Tool>? tools,
    required LabNoteReader? readLabNote,
    required LabNoteAppendProvider? appendLabNote,
  }) : _instrumentAgent = instrumentAgent,
       _instrumentDeviceContext = instrumentDeviceContext,
       _ownsSystemPrompt = systemPrompt == null {
    _labNotesPrompt = buildLabNoteToolPrompt(
      canRead: readLabNote != null,
      canAppend: appendLabNote != null,
    );
    _frontendAgent = Agent(
      model,
      displayName: 'FrontendAgent',
      agentKey: agentKey,
      maxToolCalls: maxToolCalls,
      tools: [
        if (instrumentAgent != null)
          createScpiAgentTool(instrumentAgent, agentName: 'FrontendAgent'),
        createSearchAgentTool(
          _createSearchSubAgent(
            model: model,
            knowledgebasePath: knowledgebasePath,
            maxToolCalls: searchToolCalls,
          ),
          agentName: 'FrontendAgent',
        ),
        ...?tools,
        if (readLabNote != null)
          createReadLabNoteTool(
            readNote: readLabNote,
            agentName: 'FrontendAgent',
          ),
        if (appendLabNote != null)
          createAppendLabNoteTool(
            appendNote: appendLabNote,
            agentName: 'FrontendAgent',
          ),
      ],
    );
    if (systemPrompt != null) {
      _history.add(ChatMessage.system(systemPrompt));
    }
    _instrumentModel = _normalize(instrumentModel);
    _applySystemPrompt();
  }

  /// Whether the system prompt is generated by this class — and may therefore
  /// be regenerated when the instrument changes — rather than supplied by the
  /// caller via [FrontendAgent.new]'s `systemPrompt`.
  final bool _ownsSystemPrompt;

  /// Lab-note tool instructions appended to the generated system prompt.
  late final String _labNotesPrompt;

  /// Model designation of the instrument the agent is working with (e.g.
  /// `SDS1202X-E`), or null when no instrument is connected.
  String? _instrumentModel;

  /// Builds the system prompt and puts it at the head of [_history].
  ///
  /// Does nothing when the caller supplied their own prompt.
  void _applySystemPrompt() {
    if (!_ownsSystemPrompt) return;
    final parts = buildFrontendAgentSystemPromptParts(
      instrumentModel: _instrumentModel,
    );
    final staticPrompt = _labNotesPrompt.isEmpty
        ? parts.staticPrompt
        : '${parts.staticPrompt}\n\n$_labNotesPrompt';
    final messages = <ChatMessage>[
      ChatMessage.system(staticPrompt),
      ChatMessage.system(parts.instrumentContext),
    ];
    if (_history.isEmpty) {
      _history.addAll(messages);
      return;
    }
    final leading = leadingSystemMessageCount(_history);
    if (leading == 0) {
      _history.insertAll(0, messages);
      return;
    }
    _history[0] = messages[0];
    if (leading >= 2) {
      _history[1] = messages[1];
    } else {
      _history.insert(1, messages[1]);
    }
  }

  /// Names the instrument the agent is working with, or clears it when null.
  ///
  /// Call this when the instrument is connected or disconnected while the app
  /// is running. The agent is normally configured before the first device
  /// response arrives, so the name is usually not known at construction time.
  ///
  /// Requires a system prompt generated by this class: when the caller passed
  /// their own `systemPrompt`, that prompt is left untouched.
  ///
  /// Cheap to call repeatedly — the device is polled periodically, so this
  /// returns immediately while the model is unchanged.
  void updateInstrumentModel(String? instrumentModel) {
    final name = _normalize(instrumentModel);
    if (name == _instrumentModel) return;
    _instrumentModel = name;
    _applySystemPrompt();
    _instrumentAgent?.updateDeviceContext(
      _instrumentDeviceContext?.withInstrumentModel(name),
    );
  }

  /// Treats null, an empty string and whitespace as "no instrument connected".
  static String? _normalize(String? instrumentModel) {
    if (instrumentModel == null) return null;
    final trimmed = instrumentModel.trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// The instrument sub-agent, exposed for diagnostics and tests.
  InstrumentAgent? get instrumentAgent => _instrumentAgent;

  /// The display name of the agent.
  String get displayName => _frontendAgent.displayName;

  /// The current model name being used.
  String get model => _frontendAgent.model;

  /// Sends a [prompt] and returns the full response as a single string.
  ///
  /// The conversation history is automatically maintained for multi-turn
  /// conversations.
  Future<String> send(String prompt) async {
    final logger = AppLogger(agentName: 'FrontendAgent', toolName: 'send');
    logger.debug(
      '[DEBUG FrontendAgent.send] _history has ${_history.length} messages:',
    );
    for (var i = 0; i < _history.length; i++) {
      final msg = _history[i];
      logger.debug(
        '[DEBUG FrontendAgent.send]   [$i] role=${msg.role} '
        'text="${msg.text.substring(0, msg.text.length > 80 ? 80 : msg.text.length)}"'
        '${msg.hasToolCalls ? ' hasToolCalls' : ''}'
        '${msg.hasToolResults ? ' hasToolResults' : ''}',
      );
    }
    logger.logToolCall(input: {'prompt': prompt}, output: {});
    final result = await _frontendAgent.send(prompt, history: _history);
    _history.addAll(result.messages);
    _history = trimHistoryWindow(_history, maxMessages: _maxHistoryMessages);
    final output = result.output.trim();
    logger.logToolCall(input: {'prompt': prompt}, output: {'response': output});
    return output;
  }

  /// Sends a [prompt] and streams the response chunks.
  ///
  /// The conversation history is automatically maintained for multi-turn
  /// conversations.
  ///
  /// Tool call limits are enforced by the sub-agents ([SearchAgent],
  /// [InstrumentAgent]). The frontend agent itself does not impose a limit.
  ///
  /// **Buffering behavior**: When the frontend agent's underlying LLM decides
  /// to call a tool (e.g. `search_agent` or `scpi_instrument_agent`), it often
  /// first streams intermediate "thinking aloud" text like "Let me search for
  /// that information..." before making the tool call. This text is buffered
  /// and discarded if a tool call follows, so the user only sees the final
  /// answer after all tool calls complete. Text that arrives without any
  /// preceding tool call in the same response is streamed immediately.
  Stream<String> sendStream(String prompt) async* {
    // Buffer for text chunks that may be discarded if followed by tool calls.
    final textBuffer = <String>[];
    // Accumulator for the final output (used for history management).
    final allChunks = <String>[];
    // Complete message sequence of this turn (user, tool calls, results, answer).
    final collector = TurnMessageCollector();
    // Whether we've seen a tool call in the current response cycle.
    var hasSeenToolCall = false;
    // Whether we've already flushed the buffer (after tool calls complete).
    var hasFlushedAfterTools = false;

    await for (final chunk in _frontendAgent.sendStream(
      prompt,
      history: _history,
    )) {
      collector.add(chunk);
      // Check if this chunk contains tool call messages.
      final hasToolCalls = chunk.messages.any((msg) => msg.hasToolCalls);

      if (hasToolCalls) {
        // The model decided to call a tool. Discard any buffered "thinking
        // aloud" text — it was just the model's intermediate reasoning before
        // deciding to use a tool.
        textBuffer.clear();
        hasSeenToolCall = true;
        hasFlushedAfterTools = false;
      }

      // Check if this chunk contains tool result messages (responses from
      // tool execution). After tool results, the model will produce its final
      // answer in subsequent chunks.
      final hasToolResults = chunk.messages.any((msg) => msg.hasToolResults);

      if (hasToolResults) {
        // Tool results are coming back. The next text chunks will be the
        // model's actual answer. Reset the flag so we flush the buffer.
        hasFlushedAfterTools = false;
      }

      // If this chunk has text output, decide whether to buffer or yield.
      if (chunk.output.isNotEmpty) {
        if (hasSeenToolCall && !hasFlushedAfterTools) {
          // We're in a post-tool-call phase. Buffer text until we see the
          // first non-empty text after tool results — that's the real answer.
          textBuffer.add(chunk.output);
        } else if (!hasSeenToolCall) {
          // No tool calls seen yet — this could be a direct answer or
          // pre-tool-call thinking. Buffer it in case a tool call follows.
          textBuffer.add(chunk.output);
        } else {
          // hasSeenToolCall && hasFlushedAfterTools: we're past the tool
          // call cycle, streaming the final answer directly.
          allChunks.add(chunk.output);
          yield chunk.output;
        }
      }

      // Detect the end of a tool-call cycle: after tool results have been
      // processed, the next chunk with text AND no tool calls/results means
      // the model is producing its final answer. Flush the buffer.
      if (hasSeenToolCall &&
          !hasFlushedAfterTools &&
          chunk.output.isNotEmpty &&
          !hasToolCalls &&
          !hasToolResults) {
        // This is the model's final answer after tools completed.
        // Flush the buffered text.
        hasFlushedAfterTools = true;
        for (final buffered in textBuffer) {
          allChunks.add(buffered);
          yield buffered;
        }
        textBuffer.clear();
      }
    }

    // After the stream ends, if there's still buffered text that was never
    // flushed (e.g. no tool calls occurred, or the stream ended before a
    // flush), yield it now.
    if (textBuffer.isNotEmpty) {
      for (final buffered in textBuffer) {
        allChunks.add(buffered);
        yield buffered;
      }
      textBuffer.clear();
    }

    // Keep the complete turn in the history so tool results (for example
    // loaded skill instructions) stay available and the conversation prefix
    // remains cacheable for the next turn.
    final fullOutput = allChunks.join();
    if (fullOutput.isNotEmpty) {
      final collected = collector.messages;
      _history.addAll(
        collected.isNotEmpty
            ? collected
            : <ChatMessage>[
                ChatMessage.user(prompt),
                ChatMessage.model(fullOutput),
              ],
      );
      _history = trimHistoryWindow(_history, maxMessages: _maxHistoryMessages);
    }
  }

  /// Clears the conversation history but keeps the system prompts.
  void clearHistory() {
    final leading = leadingSystemMessageCount(_history);
    if (_history.length > leading) {
      _history.removeRange(leading, _history.length);
    }
  }

  /// Creates the internal search agent.
  static SearchAgent _createSearchSubAgent({
    required String model,
    required String knowledgebasePath,
    required int maxToolCalls,
  }) {
    return SearchAgent(
      model: model,
      knowledgebasePath: knowledgebasePath,
      maxToolCalls: maxToolCalls,
      systemPrompt: searchAgentSystemPrompt,
    );
  }
}
