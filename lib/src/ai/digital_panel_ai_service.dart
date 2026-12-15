import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:flutter/foundation.dart';

import '../core/logger.dart';
import '../devices/device_agent_context.dart';
import 'agents/digital_panel_agent.dart';
import 'chat_choice.dart';
import 'measurement_form.dart';
import 'planner/models/input_form.dart';
import 'token_usage_tracker.dart';
import 'tools/analyzer_data_tool.dart';
import 'tools/analyzer_measure_tool.dart';
import 'tools/chat_choice_tool.dart';
import 'tools/lab_note_tool.dart';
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

  /// Maximum time without a response chunk before the request is aborted.
  ///
  /// A stalled model stream or tool call would otherwise leave the chat
  /// waiting forever, which looks like a hung application. The Digital Panel
  /// tools are local and fast, so 60 s is long enough for a normal answer and
  /// short enough to recover from a stalled model stream quickly.
  static const Duration responseTimeout = Duration(seconds: 60);

  int _timeoutSuspendCount = 0;
  Timer? _responseTimer;
  void Function()? _armResponseTimer;
  StreamController<String>? _activeTimeoutController;

  /// Applies the response timeout to [source].
  ///
  /// The timer restarts with every chunk and is suspended while a tool waits
  /// for user input (see [suspendResponseTimeout]).
  @visibleForTesting
  Stream<String> withResponseTimeout(
    Stream<String> source, {
    Duration timeout = responseTimeout,
  }) {
    final controller = StreamController<String>();
    StreamSubscription<String>? subscription;
    var closed = false;

    void clearTimer() {
      _responseTimer?.cancel();
      _responseTimer = null;
      _armResponseTimer = null;
      _activeTimeoutController = null;
    }

    void closeController() {
      if (closed) return;
      closed = true;
      if (identical(_activeTimeoutController, controller)) clearTimer();
      if (!controller.isClosed) controller.close();
      unawaited(subscription?.cancel());
    }

    void armTimer() {
      _responseTimer?.cancel();
      if (closed || _timeoutSuspendCount > 0) {
        _responseTimer = null;
        return;
      }
      _responseTimer = Timer(timeout, () {
        if (closed || _timeoutSuspendCount > 0) return;
        AppLogger(
          agentName: 'DigitalPanelAiService',
          toolName: 'timeout',
        ).error(
          'Digital Panel AI request timed out after ${timeout.inSeconds} s',
        );
        controller.addError(
          TimeoutException('AI request timed out after ${timeout.inSeconds} s'),
        );
        closeController();
      });
    }

    controller.onListen = () {
      _activeTimeoutController = controller;
      _armResponseTimer = armTimer;
      armTimer();
      subscription = source.listen(
        (chunk) {
          if (closed) return;
          armTimer();
          controller.add(chunk);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (closed) return;
          controller.addError(error, stackTrace);
          closeController();
        },
        onDone: () {
          if (!closed) closeController();
        },
        cancelOnError: true,
      );
    };
    controller.onCancel = () async {
      closed = true;
      if (identical(_activeTimeoutController, controller)) clearTimer();
      await subscription?.cancel();
    };
    return controller.stream;
  }

  /// Stops the response timeout while a tool waits for user input.
  ///
  /// Suspensions nest: each call must be paired with [resumeResponseTimeout].
  void suspendResponseTimeout() {
    _timeoutSuspendCount++;
    _responseTimer?.cancel();
    _responseTimer = null;
  }

  /// Restarts the response timeout after the user input finished.
  void resumeResponseTimeout() {
    if (_timeoutSuspendCount == 0) return;
    _timeoutSuspendCount--;
    if (_timeoutSuspendCount > 0) return;
    _armResponseTimer?.call();
  }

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
    LabNoteReader? readLabNote,
    LabNoteAppendProvider? appendLabNote,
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

    // User answers can take longer than the response timeout. Suspend the
    // timer while a form or confirmation is waiting for the user.
    final inputFormProvider = requestInputForm;
    final wrappedInputForm = inputFormProvider == null
        ? null
        : (InputForm form) async {
            suspendResponseTimeout();
            try {
              return await inputFormProvider(form);
            } finally {
              resumeResponseTimeout();
            }
          };
    final choiceProvider = requestUserChoice;
    final wrappedUserChoice = choiceProvider == null
        ? null
        : (ChatChoiceRequest request) async {
            suspendResponseTimeout();
            try {
              return await choiceProvider(request);
            } finally {
              resumeResponseTimeout();
            }
          };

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
        requestInputForm: wrappedInputForm,
        requestUserChoice: wrappedUserChoice,
        sharedInstrument: sharedInstrument,
        helpManual: helpManual,
        readLabNote: readLabNote,
        appendLabNote: appendLabNote,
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
    final stopwatch = Stopwatch()..start();
    var chunkCount = 0;
    AppLogger(
      agentName: 'DigitalPanelAiService',
      toolName: 'sendMessageStream',
    ).log('Digital Panel AI request started: isInitialized=$isInitialized');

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
      await for (final chunk in withResponseTimeout(_agent!.sendStream(text))) {
        chunkCount++;
        yield chunk;
      }
      AppLogger(
        agentName: 'DigitalPanelAiService',
        toolName: 'sendMessageStream',
      ).log(
        'Digital Panel AI response completed: $chunkCount chunk(s) in '
        '${stopwatch.elapsedMilliseconds} ms',
      );
    } catch (e) {
      AppLogger(
        agentName: 'DigitalPanelAiService',
        toolName: 'sendMessageStream',
      ).error(
        'Error during digital panel AI streaming after '
        '${stopwatch.elapsedMilliseconds} ms ($chunkCount chunk(s)): $e',
      );
      yield 'Error: AI request failed ($e)';
    } finally {
      // A cancelled request can leave a tool suspension behind. The next
      // request must start with an armed response timeout.
      _timeoutSuspendCount = 0;
    }
  }

  /// Clears the agent conversation history so the next request starts a fresh
  /// session without the previous turns.
  void clearSession() {
    _agent?.clearHistory();
    TokenUsageTracker.instance.reset();
  }

  /// Disposes the service and releases the agent.
  void dispose() {
    _isDisposed = true;
    _agent = null;
    _timeoutSuspendCount = 0;
    _responseTimer?.cancel();
    _responseTimer = null;
    _armResponseTimer = null;
    final controller = _activeTimeoutController;
    _activeTimeoutController = null;
    if (controller != null && !controller.isClosed) controller.close();
  }
}
