import 'dart:async';

import 'package:flutter/foundation.dart';

import '../devices/device_agent_context.dart';
import '../macro/macro_oscope_status.dart';
import 'ai_settings.dart';
import 'chat_choice.dart';
import 'digital_panel_ai_service.dart';
import 'input_history.dart';
import 'measurement_form.dart';
import 'tools/analyzer_data_tool.dart';
import 'tools/analyzer_measure_tool.dart';
import 'tools/lab_note_tool.dart';
import 'tools/macro_tools.dart';
import 'tools/trigger_settings_tool.dart';
import 'tools/vxi11_tool.dart';

/// Owns the Digital Panel's AI conversation.
///
/// The controller is created by the home page and passed to the digital view.
/// It keeps the transcript, the open/closed state and the agent alive across
/// panel rebuilds, so collapsing and reopening the chat does not lose the
/// conversation.
///
/// The agent is configured from the same [AiSettings] as the other AI features
/// and reads the current digital acquisition through the attached
/// [AnalyzerDataProvider] and [AnalyzerMeasureProvider]. Instrument changes
/// require a structured confirmation through [choicePrompt]. The bundled input
/// form and the confirmation prompt are rendered at the bottom of the chat.
class DigitalPanelChatController extends ChangeNotifier {
  /// Creates a controller.
  ///
  /// [serviceFactory] is primarily useful for tests; production code uses the
  /// default [DigitalPanelAiService] constructor.
  DigitalPanelChatController({DigitalPanelAiService Function()? serviceFactory})
    : _serviceFactory = serviceFactory ?? DigitalPanelAiService.new {
    _choicePrompt.addListener(notifyListeners);
    _measurementForm.addListener(notifyListeners);
  }

  final DigitalPanelAiService Function() _serviceFactory;

  /// Reusable yes/no confirmation prompt for instrument changes.
  final ChatChoicePromptController _choicePrompt = ChatChoicePromptController();

  /// The pending confirmation prompt, if any.
  ChatChoicePromptController get choicePrompt => _choicePrompt;

  /// Owns the pending bundled input form and its answers.
  final MeasurementFormController _measurementForm =
      MeasurementFormController();

  /// The pending bundled input form, if any.
  MeasurementFormController get measurementForm => _measurementForm;

  final List<Map<String, String>> _messages = <Map<String, String>>[];
  final InputHistory _inputHistory = InputHistory();

  DigitalPanelAiService? _service;
  AiSettings? _settings;
  String? _vxi11Host;
  DeviceAgentContext? _instrumentDeviceContext;
  MacroOscilloscopeStatusReader? _readOscilloscopeStatus;
  ScpiCommandCallback? _onCommandSent;
  AnalyzerDataProvider? _analyzerData;
  AnalyzerMeasureProvider? _analyzerMeasure;
  TriggerSettingsReader? _triggerRead;
  TriggerSettingsWriter? _triggerWrite;
  SharedInstrumentProvider? _sharedInstrument;
  LabNoteReader? _readLabNote;
  LabNoteAppendProvider? _appendLabNote;

  /// Markdown of `assets/manuals/sds_manual.md` for the `help_agent` tool.
  String? _helpManual;

  bool _isOpen = false;
  bool _isChatting = false;
  bool _disposed = false;

  StreamSubscription<String>? _subscription;
  Completer<void>? _sendCompleter;
  bool _cancelRequested = false;

  /// Invalidates chunks from a request that belonged to an older agent (for
  /// example after the AI settings changed mid-response).
  int _generation = 0;

  /// Whether the chat panel is open.
  bool get isOpen => _isOpen;

  /// Whether a response is currently being streamed.
  bool get isChatting => _isChatting;

  /// Whether the underlying agent is ready to receive messages.
  bool get isInitialized => _service?.isInitialized ?? false;

  /// Whether the chat can be opened: AI settings are configured and the agent
  /// was created successfully.
  bool get isAvailable => _settings?.isConfigured == true && isInitialized;

  /// The complete chat transcript. The list is owned by the controller and is
  /// only read by the chat window.
  List<Map<String, String>> get messages => _messages;

  /// Most recent user inputs, newest first.
  List<String> get inputHistory => _inputHistory.entries;

  /// Registers the reader for the current digital acquisition (`analyzer_data`).
  ///
  /// The callback is read dynamically, so it may be registered before or after
  /// [configure].
  void attachAnalyzerData(AnalyzerDataProvider provider) {
    _analyzerData = provider;
  }

  /// Registers the timing measurement reader (`analyzer_measure`).
  ///
  /// The callback is read dynamically, so it may be registered before or after
  /// [configure].
  void attachAnalyzerMeasure(AnalyzerMeasureProvider provider) {
    _analyzerMeasure = provider;
  }

  /// Registers the trigger settings reader and writer (`trigger_settings`).
  ///
  /// They use the same TriggerDriver path and persistence as the Trigger
  /// Setup window. The callbacks are read dynamically, so they may be
  /// registered before or after [configure].
  void attachTriggerSettings({
    required TriggerSettingsReader read,
    required TriggerSettingsWriter write,
  }) {
    _triggerRead = read;
    _triggerWrite = write;
  }

  /// Registers the application's shared instrument connection for the
  /// instrument sub-agent.
  ///
  /// The SDS1000X-E answers SCPI queries on a second VXI-11 link with I/O
  /// timeouts, so the sub-agent must reuse the connection the application
  /// already holds. The provider returns null before the first connect.
  void attachSharedInstrument(SharedInstrumentProvider provider) {
    _sharedInstrument = provider;
  }

  /// Registers the live oscilloscope connection/model source used by the
  /// agent's `read_oscilloscope_status` tool.
  ///
  /// The callback is read dynamically, so it may be registered before or after
  /// [configure].
  void attachOscilloscopeStatus(MacroOscilloscopeStatusReader readStatus) {
    _readOscilloscopeStatus = readStatus;
  }

  /// Registers the listener for every SCPI command the assistant sends.
  ///
  /// The application uses it to refresh the digital acquisition after the
  /// assistant changed a setting. The callback is read dynamically, so it may
  /// be registered before or after [configure].
  void attachCommandListener(ScpiCommandCallback onCommandSent) {
    _onCommandSent = onCommandSent;
  }

  /// Registers the lab-note reader and append provider.
  ///
  /// The callbacks read the live Lab Notes editor state, so the agent's
  /// `read_lab_note` and `append_lab_note` tools always see the current note.
  /// Register them before [configure] so the tools are included in the agent.
  void attachLabNotes({
    required LabNoteReader read,
    required LabNoteAppendProvider append,
  }) {
    _readLabNote = read;
    _appendLabNote = append;
  }

  /// Supplies the manual markdown for the `help_agent` tool.
  ///
  /// The manual is loaded asynchronously at startup. When it arrives after the
  /// agent was configured, the service is recreated so the help tool becomes
  /// available. Until then the assistant works without application help.
  void attachHelpManual(String manual) {
    if (_disposed) return;
    final trimmed = manual.trim();
    if (trimmed.isEmpty || trimmed == _helpManual) return;
    _helpManual = trimmed;
    final settings = _settings;
    if (settings == null || !settings.isConfigured) return;
    // Recreate the service so the help tool is registered. The transcript is
    // kept; only the agent conversation history starts fresh.
    _cancelActiveRequest();
    _service?.dispose();
    _service = null;
    configure(
      settings,
      vxi11Host: _vxi11Host,
      instrumentDeviceContext: _instrumentDeviceContext,
    );
  }

  /// Cancels an in-flight response without changing the transcript.
  void _cancelActiveRequest() {
    _cancelRequested = true;
    final subscription = _subscription;
    _subscription = null;
    final completer = _sendCompleter;
    _sendCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
    if (subscription != null) unawaited(subscription.cancel());
    _choicePrompt.dismissPending();
    _measurementForm.dismissPending();
  }

  /// Creates or updates the agent for [settings] and the instrument address
  /// [vxi11Host].
  ///
  /// When neither the settings nor the address changed, the existing agent is
  /// kept, including its conversation history. Passing null or an unconfigured
  /// value closes the chat and disposes the agent; the transcript is retained
  /// so it is still there when the AI is configured again.
  void configure(
    AiSettings? settings, {
    String? vxi11Host,
    DeviceAgentContext? instrumentDeviceContext,
  }) {
    _instrumentDeviceContext = instrumentDeviceContext;
    if (_disposed) return;
    final configured = settings != null && settings.isConfigured;

    if (!configured) {
      final changed = _service != null || _isOpen || _settings != null;
      _cancelActiveRequest();
      _settings = null;
      _vxi11Host = null;
      _generation++;
      _isChatting = false;
      _isOpen = false;
      _service?.dispose();
      _service = null;
      if (changed) notifyListeners();
      return;
    }

    if (_settings == settings &&
        _vxi11Host == vxi11Host &&
        _instrumentDeviceContext == instrumentDeviceContext &&
        _service != null) {
      return;
    }

    _cancelActiveRequest();
    _settings = settings;
    _vxi11Host = vxi11Host;
    _generation++;
    _isChatting = false;
    _service?.dispose();

    final service = _serviceFactory();
    service.configure(
      apiKey: settings.apiKeyName,
      apiToken: settings.apiToken,
      model: settings.model,
      vxi11Host: vxi11Host,
      instrumentDeviceContext: _instrumentDeviceContext,
      readOscilloscopeStatus: () async {
        final reader = _readOscilloscopeStatus;
        return reader != null ? reader() : readUnavailableOscilloscopeStatus();
      },
      onCommandSent: (command, operation) {
        _onCommandSent?.call(command, operation);
      },
      analyzerData: _analyzerData,
      analyzerMeasure: _analyzerMeasure,
      triggerRead: _triggerRead,
      triggerWrite: _triggerWrite,
      requestInputForm: _measurementForm.requestForm,
      requestUserChoice: _choicePrompt.requestChoice,
      sharedInstrument: _sharedInstrument,
      helpManual: _helpManual,
      readLabNote: _readLabNote,
      appendLabNote: _appendLabNote,
    );
    _service = service;
    notifyListeners();
  }

  /// Opens or closes the chat overlay.
  void toggleOpen() {
    if (!isAvailable) return;
    _isOpen = !_isOpen;
    notifyListeners();
  }

  /// Sends [text] to the Digital Panel agent and streams the answer into the
  /// transcript.
  Future<void> send(String text) async {
    final service = _service;
    final trimmed = text.trim();
    if (_disposed || service == null || !service.isInitialized) return;
    if (trimmed.isEmpty || _isChatting) return;

    _inputHistory.record(trimmed);

    final generation = _generation;
    final aiMessage = <String, String>{'role': 'ai', 'content': ''};
    _messages.add(<String, String>{'role': 'user', 'content': trimmed});
    _messages.add(aiMessage);
    _isChatting = true;
    _cancelRequested = false;
    final completer = Completer<void>();
    _sendCompleter = completer;

    var hasReceivedChunk = false;
    var hasError = false;
    final subscription = service
        .sendMessageStream(text: trimmed)
        .listen(
          (chunk) {
            if (_disposed || generation != _generation || _cancelRequested) {
              return;
            }
            hasReceivedChunk = true;
            aiMessage['content'] = (aiMessage['content'] ?? '') + chunk;
            notifyListeners();
          },
          onError: (Object e) {
            if (_disposed || generation != _generation || _cancelRequested) {
              if (!completer.isCompleted) completer.complete();
              return;
            }
            hasError = true;
            aiMessage['content'] = 'Error: Failed to connect to AI server ($e)';
            if (!completer.isCompleted) completer.complete();
          },
          onDone: () {
            if (!completer.isCompleted) completer.complete();
          },
          cancelOnError: true,
        );
    _subscription = subscription;
    notifyListeners();

    await completer.future;

    if (_subscription == subscription) _subscription = null;
    if (_sendCompleter == completer) _sendCompleter = null;

    if (_disposed || generation != _generation || _cancelRequested) return;

    if (!hasReceivedChunk && !hasError) {
      aiMessage['content'] = 'No response from AI-Server';
    }
    _isChatting = false;
    notifyListeners();
  }

  /// Stops the active response immediately and reports the termination in the
  /// transcript.
  ///
  /// The stream subscription is cancelled so no further chunks (and no further
  /// agent tool calls driven by the stream) are processed. A pending
  /// confirmation prompt is dismissed as cancelled.
  Future<void> cancel() async {
    if (_disposed || !_isChatting) return;

    _cancelRequested = true;
    final subscription = _subscription;
    _subscription = null;

    final aiMessage = _messages.isNotEmpty && _messages.last['role'] == 'ai'
        ? _messages.last
        : null;
    aiMessage?['content'] = 'terminated by user';

    _isChatting = false;
    final completer = _sendCompleter;
    _sendCompleter = null;
    if (completer != null && !completer.isCompleted) completer.complete();
    _choicePrompt.dismissPending();
    _measurementForm.dismissPending();
    notifyListeners();

    await subscription?.cancel();
  }

  /// Clears the transcript and the agent conversation history.
  ///
  /// Forgotten session answers of the confirmation prompt are discarded too.
  /// The next request starts a fresh session without the previous turns.
  void clearSession() {
    if (_disposed) return;
    if (_isChatting) {
      _isChatting = false;
      _generation++;
      _cancelActiveRequest();
    }
    _messages.clear();
    _choicePrompt.clearSession();
    _measurementForm.dismissPending();
    _measurementForm.clearSession();
    _service?.clearSession();
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _cancelActiveRequest();
    _choicePrompt.removeListener(notifyListeners);
    _choicePrompt.dispose();
    _measurementForm.removeListener(notifyListeners);
    _measurementForm.dispose();
    _service?.dispose();
    _service = null;
    super.dispose();
  }
}
