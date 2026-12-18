import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../macro/macro_measurement_runner.dart';
import '../cancellation.dart';
import '../tools/calculator_tool.dart';
import '../tools/date_time_tool.dart';
import '../tools/device_command_reference_tool.dart';
import '../tools/lab_note_tool.dart';
import '../tools/macro_measurement_tools.dart';
import '../tools/macro_tools.dart';
import '../tools/math_tool.dart';
import 'history_window.dart';
import 'systemprompts.dart';

/// A Macro Agent with two modes.
///
/// The default constructor is the user-facing assistant of the Macro Editor. It
/// reads and writes the currently open macro and inspects run output. Its tools
/// work directly on the editor state:
/// - `read_macro` — returns the complete editor content.
/// - `write_macro` — replaces the complete editor content.
/// - `validate_macro` — lints the editor content or a candidate version.
/// - `read_oscilloscope_status` — returns the oscilloscope connection/model.
/// - `read_macro_variables` — returns the variables of the current run.
/// - `read_print_output` — returns the `print()` output of the current run.
/// - `read_error_log` — returns recent warning and error log lines.
/// - `read_profiles` — returns the profile directory and files.
/// - `math_tool` — deterministic arithmetic and unit conversion.
/// - `calculator_tool` — unit-aware engineering calculator.
/// - `current_date_time` — local time, timezone and UTC.
///
/// The [MacroAgent.measurementRunner] constructor is the headless mode used by
/// the AudioAgent for multi-step measurement sequences. It never touches the
/// editor: it composes a script, lints it, executes it in a fresh evaluator and
/// returns the typed result arrays through [runMeasurementPlan].
///
/// Tool calls are limited per user input by [maxToolCalls] (default: 12 for the
/// editor, 20 for the measurement runner), enforced by the underlying [Agent].
///
/// The measurement runner needs the larger budget because it loads the
/// measurement-runner, macro-language-reference and scpi-command-reference
/// skills and verifies the required device commands before it can call
/// `run_measurement_macro`. A limit of 8 was exhausted by those lookups before
/// the macro could execute.
class MacroAgent {
  /// Default maximum number of tool calls per user input in editor mode.
  static const int defaultMaxToolCalls = 12;

  /// Default maximum number of tool calls in measurement-runner mode.
  static const int defaultRunnerMaxToolCalls = 20;

  /// Maximum number of history messages kept after the system prompt.
  ///
  /// Ten messages correspond to five user/assistant turns. Tool calls and
  /// their results are not stored in the history (the dartantic_ai Agent
  /// manages them internally for the duration of one request), so keeping
  /// more turns would only grow the token budget without giving the model
  /// access to older tool results. The current macro is always available
  /// through `read_macro` instead.
  static const int _maxHistoryMessages = 20;

  /// The underlying dartantic_ai Agent instance.
  late final Agent _agent;

  /// The tools registered with the underlying agent.
  late final List<Tool> _tools;

  /// The system prompt of the selected mode.
  final String _systemPrompt;

  /// Source label used in the measurement-plan prompt.
  ///
  /// The audio runner reports "Audio Agent"; the digital runner reports
  /// "Digital Agent". The editor mode never runs a measurement plan.
  final String _planSourceLabel;

  /// The chat history for multi-turn conversations in editor mode.
  List<ChatMessage> _history = [];

  /// Maximum number of tool calls allowed per user input.
  final int maxToolCalls;

  /// The plan of the active [runMeasurementPlan] call.
  MacroMeasurementRunSpec? _activeSpec;

  /// The most recent measurement run result.
  MacroMeasurementRunResult? _lastRun;

  /// Completes when a successful measurement run arrives.
  Completer<void>? _successfulRun;

  /// Cancellation source of the active measurement run.
  CancellationToken? _activeCancelToken;

  /// Number of executed scripts in the current measurement plan.
  int _executionCount = 0;

  /// Creates the editor-mode [MacroAgent].
  ///
  /// [readMacro] must return the current editor content and [writeMacro] must
  /// replace it. Both callbacks are captured by the tools, so the agent always
  /// works on the live editor state rather than on a snapshot.
  ///
  /// [macroFileName] is optional and only used to report the loaded file name
  /// in the `read_macro` result.
  MacroAgent({
    String model = 'deepseek:deepseek-flash',
    required MacroReader readMacro,
    required MacroWriter writeMacro,
    String? Function()? macroFileName,
    DeviceCommandReferenceReader? readDeviceCommandReference,
    MacroOscilloscopeStatusReader? readOscilloscopeStatus,
    MacroVariablesReader? readVariables,
    MacroPrintOutputReader? readPrintOutput,
    MacroErrorLogReader? readErrorLog,
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
    this.maxToolCalls = defaultMaxToolCalls,
  }) : _systemPrompt = [
         macroAgentSystemPrompt,
         buildLabNoteToolPrompt(
           canRead: readLabNote != null,
           canAppend: appendLabNote != null,
         ),
       ].where((section) => section.isNotEmpty).join('\n\n'),
       _planSourceLabel = 'Audio Agent' {
    _tools = <Tool>[
      createReadMacroTool(
        readMacro: readMacro,
        macroFileName: macroFileName,
        agentName: 'MacroAgent',
      ),
      createWriteMacroTool(writeMacro: writeMacro, agentName: 'MacroAgent'),
      createValidateMacroTool(readMacro: readMacro, agentName: 'MacroAgent'),
      createDeviceCommandReferenceTool(
        readReference: readDeviceCommandReference,
        agentName: 'MacroAgent',
      ),
      createReadOscilloscopeStatusTool(
        readStatus: readOscilloscopeStatus,
        agentName: 'MacroAgent',
      ),
      createReadMacroVariablesTool(
        readVariables: readVariables ?? () => const <String, String>{},
        agentName: 'MacroAgent',
      ),
      createReadPrintOutputTool(
        readPrintOutput: readPrintOutput ?? () => const <String>[],
        agentName: 'MacroAgent',
      ),
      createReadErrorLogTool(
        readErrorLog: readErrorLog ?? () => AppLogger.recentErrors(),
        agentName: 'MacroAgent',
      ),
      createReadProfilesTool(agentName: 'MacroAgent'),
      createMathTool(agentName: 'MacroAgent'),
      createCalculatorTool(agentName: 'MacroAgent'),
      createDateTimeTool(agentName: 'MacroAgent'),
      if (readLabNote != null)
        createReadLabNoteTool(readNote: readLabNote, agentName: 'MacroAgent'),
      if (appendLabNote != null)
        createAppendLabNoteTool(
          appendNote: appendLabNote,
          agentName: 'MacroAgent',
        ),
    ];
    _agent = Agent(
      model,
      displayName: 'MacroAgent',
      agentKey: 'macro_agent',
      maxToolCalls: maxToolCalls,
      tools: _tools,
    );
    _history = [ChatMessage.system(_systemPrompt)];
  }

  /// Creates the headless measurement-runner mode used by the AudioAgent and
  /// DigitalAgent.
  ///
  /// The agent composes one complete measurement macro for the active plan,
  /// calls `run_measurement_macro`, and stops after the first successful run.
  /// It has no editor tools and never reads or writes the Macro Editor.
  ///
  /// [systemPrompt] selects the domain prompt (audio or digital metrics), and
  /// [planSourceLabel] names the calling agent in the plan prompt.
  MacroAgent.measurementRunner({
    String model = 'deepseek:deepseek-flash',
    required MacroMeasurementRunner runner,
    DeviceCommandReferenceReader? readDeviceCommandReference,
    MacroOscilloscopeStatusReader? readOscilloscopeStatus,
    String systemPrompt = macroMeasurementRunnerSystemPrompt,
    String planSourceLabel = 'Audio Agent',
    this.maxToolCalls = defaultRunnerMaxToolCalls,
  }) : _systemPrompt = systemPrompt,
       _planSourceLabel = planSourceLabel {
    _tools = <Tool>[
      createRunMeasurementMacroTool(
        run: runner,
        activeSpec: () => _activeSpec,
        onResult: _onRunResult,
        isCancelled: () => _activeCancelToken?.isCancelled == true,
        cancelToken: () => _activeCancelToken,
        executionCount: () => _executionCount,
        onExecution: () => _executionCount++,
        agentName: 'MacroAgent',
      ),
      createValidateMacroTool(agentName: 'MacroAgent'),
      createDeviceCommandReferenceTool(
        readReference: readDeviceCommandReference,
        agentName: 'MacroAgent',
      ),
      createReadOscilloscopeStatusTool(
        readStatus: readOscilloscopeStatus,
        agentName: 'MacroAgent',
      ),
      createMathTool(agentName: 'MacroAgent'),
      createCalculatorTool(agentName: 'MacroAgent'),
      createDateTimeTool(agentName: 'MacroAgent'),
    ];
    _agent = Agent(
      model,
      displayName: 'MacroAgent',
      agentKey: 'macro_agent',
      maxToolCalls: maxToolCalls,
      tools: _tools,
    );
    _history = [ChatMessage.system(_systemPrompt)];
  }

  /// The display name of the agent.
  String get displayName => _agent.displayName;

  /// The current model name being used.
  String get model => _agent.model;

  /// The tools registered with the underlying agent, for diagnostics and
  /// tests.
  List<Tool> get tools => List<Tool>.unmodifiable(_tools);

  /// Names of the registered tools.
  List<String> get toolNames => <String>[for (final tool in _tools) tool.name];

  void _onRunResult(MacroMeasurementRunResult result) {
    _lastRun = result;
    if (!result.ok) return;
    final completer = _successfulRun;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
  }

  /// Composes and executes one measurement plan for the calling agent.
  ///
  /// Returns the first successful [MacroMeasurementRunResult], the last failed
  /// run when no attempt succeeded, or a synthesized failure. The model
  /// stream is stopped as soon as a successful run arrives; the host keeps the
  /// full typed result, so the model does not transcribe measurement tables.
  Future<MacroMeasurementRunResult> runMeasurementPlan({
    required Map<String, Object?> envelope,
    required MacroMeasurementRunSpec spec,
    bool autonomous = false,
    CancellationToken? cancelToken,
  }) async {
    if (!autonomous && !spec.nonInvasive) {
      return MacroMeasurementRunResult.failure(
        error:
            'The measurement macro runner requires autonomous permission. '
            'Ask the user before changing the scope or generator.',
        expectedPoints: spec.expectedPoints,
      );
    }
    if (cancelToken?.isCancelled == true) {
      return MacroMeasurementRunResult.failure(
        error: 'The measurement macro run was cancelled.',
        cancelled: true,
        expectedPoints: spec.expectedPoints,
      );
    }

    _activeSpec = spec;
    _lastRun = null;
    _executionCount = 0;
    _activeCancelToken = cancelToken;
    final successfulRun = Completer<void>();
    _successfulRun = successfulRun;

    final prompt = buildMacroMeasurementRunnerPrompt(
      envelope: envelope,
      autonomous: autonomous,
      sourceLabel: _planSourceLabel,
    );
    var summary = '';
    StreamSubscription<ChatResult<String>>? subscription;
    final done = Completer<void>();
    void stopModel() {
      if (!done.isCompleted) done.complete();
    }

    void cancelRun() {
      if (!done.isCompleted) done.complete();
    }

    try {
      subscription = _agent
          .sendStream(prompt, history: [ChatMessage.system(_systemPrompt)])
          .listen(
            (result) => summary += result.output,
            onError: (Object error, StackTrace stackTrace) {
              if (!done.isCompleted) done.completeError(error, stackTrace);
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );
      cancelToken?.addListener(cancelRun);
      unawaited(successfulRun.future.then((_) => stopModel()));
      await done.future;
    } on Object catch (error) {
      if (_lastRun?.ok != true) {
        AppLogger(
          agentName: 'MacroAgent',
          toolName: 'runMeasurementPlan',
        ).error('Measurement run failed: $error');
      }
    } finally {
      cancelToken?.removeListener(cancelRun);
      _activeSpec = null;
      // Keep _activeCancelToken until the next plan: the run tool may still be
      // executing inside the dartantic tool loop after this stream is
      // cancelled, and its evaluator must keep seeing the cancellation.
      _successfulRun = null;
      if (subscription != null) await subscription.cancel();
    }

    final run = _lastRun;
    if (run != null) return run;
    if (cancelToken?.isCancelled == true) {
      return MacroMeasurementRunResult.failure(
        error: 'The measurement macro run was cancelled.',
        cancelled: true,
        expectedPoints: spec.expectedPoints,
      );
    }
    final trimmed = summary.trim();
    return MacroMeasurementRunResult.failure(
      error: trimmed.isNotEmpty
          ? trimmed
          : 'The MacroAgent did not run a measurement macro.',
      expectedPoints: spec.expectedPoints,
    );
  }

  /// Sends a [prompt] and streams the response chunks.
  ///
  /// The conversation history is automatically maintained for multi-turn
  /// conversations.
  ///
  /// **Buffering behavior** mirrors [FrontendAgent]: text that the model
  /// streams before deciding to call a tool is discarded, so the user only
  /// sees the final answer after all tool calls have completed. Text that
  /// arrives without any preceding tool call is streamed normally.
  Stream<String> sendStream(String prompt) async* {
    // Buffer for text chunks that may be discarded if followed by tool calls.
    final textBuffer = <String>[];
    // Accumulator for the final output (used for history management).
    final allChunks = <String>[];
    // Complete message sequence of this turn (user, tool calls, results, answer).
    final collector = TurnMessageCollector();
    // Whether we've seen a tool call in the current response cycle.
    var hasSeenToolCall = false;
    // Whether we've already flushed the buffer after tool calls complete.
    var hasFlushedAfterTools = false;

    await for (final chunk in _agent.sendStream(prompt, history: _history)) {
      collector.add(chunk);
      final hasToolCalls = chunk.messages.any((msg) => msg.hasToolCalls);

      if (hasToolCalls) {
        // The model decided to call a tool. Discard buffered "thinking aloud"
        // text — it was intermediate reasoning before the tool call.
        textBuffer.clear();
        hasSeenToolCall = true;
        hasFlushedAfterTools = false;
      }

      final hasToolResults = chunk.messages.any((msg) => msg.hasToolResults);

      if (hasToolResults) {
        // Tool results are coming back. The next text chunks will be the
        // model's actual answer. Reset the flag so we flush the buffer.
        hasFlushedAfterTools = false;
      }

      if (chunk.output.isNotEmpty) {
        if (!hasSeenToolCall || !hasFlushedAfterTools) {
          textBuffer.add(chunk.output);
        } else {
          // Past the tool call cycle: stream the final answer directly.
          allChunks.add(chunk.output);
          yield chunk.output;
        }
      }

      // Detect the end of a tool-call cycle: after tool results have been
      // processed, the next chunk with text and no tool calls/results means
      // the model is producing its final answer. Flush the buffer.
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

    // If the stream ends with buffered text that was never flushed (e.g. no
    // tool calls occurred), yield it now.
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

  /// Clears the conversation history but keeps the system prompt.
  void clearHistory() {
    _history = [ChatMessage.system(_systemPrompt)];
  }
}
