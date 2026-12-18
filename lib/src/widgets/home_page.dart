import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;

import 'dart:ui' as ui show Image, ImageByteFormat;

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:image/image.dart' as img;
import 'package:intl/intl.dart';

import '../app/app_config.dart';
import '../app/app_theme.dart';
import '../app/app_preferences.dart';
import '../app/secret_store.dart';
import '../app/screen_settings.dart';
import '../app/window_state.dart';
import '../ai/skills/skills_controller.dart';
import '../ai/token_usage_tracker.dart';
import '../instrument/advanced_trigger_settings.dart';
import '../instrument/vertical_scale.dart';
import '../waveform/cursor_geometry.dart';
import '../trigger/decode_scpi.dart';
import '../trigger/trigger_driver.dart';
import '../trigger/trigger_models.dart';
import '../trigger/trigger_preferences.dart';
import 'animated_sync_icon.dart';
import 'chat_choice_prompt.dart';
import 'home_page_status_bar.dart';
import 'home_page_top_bar.dart';
import 'spectrum_view.dart';
import 'reference_file_picker_dialog.dart';
import 'acquisition_settings_dialog.dart';
import 'advanced_trigger_dialog.dart';
import 'analog_marker_dialog.dart';
import 'channel_settings_dialog.dart';
import 'filename_prefix_dialog.dart';
import 'lab_note_dialog.dart';
import 'marker_label_dialog.dart';
import 'scpi_console_dialog.dart';
import 'trigger_setup_panel.dart';
import 'unsaved_changes_dialog.dart';

import 'package:window_manager/window_manager.dart';

import '../instrument/dart_vxi11.dart';
import '../instrument/scope_run_state.dart';
import '../instrument/scope_worker_queue.dart';
import '../instrument/screen_report.dart';
import '../instrument/scpi_parser.dart';
import '../instrument/live_screen_controller.dart';
import '../spectrum/spectrum_controller.dart';
import '../spectrum/spectrum_models.dart';
import '../spectrum/spectrum_viewport.dart';
import '../waveform/acquisition_orchestrator.dart';
import '../waveform/waveform_acquisition_controller.dart';
import '../waveform/waveform_converter.dart';
import '../waveform/waveform_processing.dart';
import '../waveform/waveform_csv_parser.dart';
import '../waveform/waveform_csv_writer.dart';
import '../waveform/waveform_export.dart';
import '../waveform/measurement_gate.dart';
import '../waveform/waveform_relationship.dart';
import '../data_logger/data_logger_csv_writer.dart';
import '../waveform/waveform_marker.dart';
import '../waveform/waveform_models.dart';
import '../waveform/waveform_compare.dart';
import '../waveform/math_trace.dart';
import '../waveform/math_trace_controller.dart';
import '../waveform/histogram.dart';
import '../waveform/histogram_controller.dart';
import '../waveform/lab_note.dart';
import '../waveform/lab_note_bridge.dart';
import '../waveform/reference_waveform_controller.dart';
import '../waveform/reference_timing.dart';
import '../waveform/waveform_mask.dart';
import '../waveform/waveform_history.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_painter.dart';
import '../waveform/report_export_controller.dart';
import '../waveform/waveform_view_transform.dart';
import '../waveform/ripple_noise.dart';
import '../waveform/clock_detection.dart';
import '../digital/digital_acquisition.dart';
import '../digital/digital_acquisition_controller.dart';
import '../digital/digital_models.dart';
import '../digital/digital_report.dart';
import '../digital/digital_waveform_painter.dart';
import '../digital/protocols/protocol_models.dart';
import '../digital/protocols/can_fd_models.dart';
import '../digital/protocols/decode_export.dart';
import '../digital/protocols/decode_search.dart';
import '../digital/protocols/protocol_display.dart';
import '../waveform/analysis/waveform_analysis_models.dart';
import '../waveform/analysis/waveform_analysis_service.dart';
import '../waveform/analysis/digital_measurements.dart';
import '../waveform/analysis/waveform_fault_analyzer.dart';
import '../waveform/analysis/waveform_fault_models.dart';
import '../waveform/analysis/waveform_fault_profile_store.dart';
import 'waveform_export_dialog.dart';
import 'waveform_history_dialog.dart';
import 'waveform_history_playback_bar.dart';
import 'waveform_measurement_panel.dart';
import 'reference_timing_banner.dart';
import 'waveform_analysis_view.dart';
import 'ripple_noise_dialog.dart';
import 'timelapse_dialog.dart';
import '../timelapse/timelapse.dart';
import '../timelapse/timelapse_library.dart';
import '../timelapse/timelapse_playback_controller.dart';
import '../ai/ai_chat_service.dart';
import '../ai/ai_settings.dart';
import '../ai/control_panel_chat_controller.dart';
import '../ai/input_history.dart';
import '../ai/macro_chat_controller.dart';
import '../ai/tools/audio/audio_analysis_context.dart';
import '../audio/frequency_series_service.dart';
import '../audio/vxi11_frequency_series_scope.dart';
import '../ai/tools/digital_frequency_series_tool.dart';
import '../ai/tools/digital_measurement_tools.dart';
import '../ai/tools/math_trace_tool.dart';
import '../ai/tools/signal_generator_tool.dart';
import '../ai/waveform_ai_controller.dart';
import '../ai/waveform_chat_controller.dart';
import '../core/logger.dart';
import '../devices/device_agent_context.dart';
import '../devices/device_profile_models.dart';
import '../devices/device_profile_store.dart';
import '../devices/firmware_compatibility.dart';
import '../devices/profile_controller.dart';
import '../devices/flutter_device_asset_source.dart';
import 'ai_assistant_button.dart';
import 'ai_configuration_dialog.dart';
import 'mcp_configuration_dialog.dart';
import 'osci_physical_panel.dart';
import 'section_frame.dart';
import 'osci_chat_window.dart';
import 'osci_help_window.dart';
import 'osci_news_notification.dart';
import 'osci_device_params_panel.dart';
import 'math_trace_dialog.dart';
import 'histogram_painter.dart';
import 'digital_control_panel.dart';
import 'digital_chart.dart';
import 'display_adjust_panel.dart';
import 'keyboard_shortcut_dialog.dart';
import 'osci_settings_panel.dart';
import 'osci_profiles_panel.dart';
import 'waveform_ai_panel.dart';
import '../data_logger/data_logger_models.dart';
import 'data_logger_panel.dart';
import '../data_logger/data_logger_session_controller.dart';
import '../data_logger/data_logger_report.dart';
import '../calculator/calculator_window_launcher.dart';
import '../calculator/calculator_window_protocol.dart';
import '../screenshot/clipboard_image_service.dart';
import '../screenshot/screenshot_destination.dart';
import '../shortcuts/keyboard_shortcut.dart';
import '../shortcuts/shortcut_action.dart';
import '../bode/bode_csv_writer.dart';
import '../bode/bode_models.dart';
import '../bode/bode_plot_service.dart';
import '../bode/bode_session_controller.dart';
import '../bode/bode_report.dart';
import '../bode/vxi11_bode_scope.dart';
import '../signal_generator/fy6900_driver.dart';
import '../signal_generator/fy6900_serial_transport.dart';
import '../signal_generator/jds6600_driver.dart';
import '../signal_generator/jds6600_serial_transport.dart';
import '../signal_generator/models.dart';
import '../signal_generator/signal_generator_detector.dart';
import '../signal_generator/signal_generator_service.dart';
import '../signal_generator/siggen_window_coordinator.dart';
import '../signal_generator/siggen_window_launcher.dart';
import 'bode_plot_panel.dart';
import '../app/app_paths.dart';
import '../app/pdf_report_store.dart';
import '../app/scope_runtime.dart';
import '../mcp/mcp_server_manager.dart';
import '../macro/macro_recorder_models.dart';
import '../macro/macro_print_controller.dart';
import '../macro/macro_debug_controller.dart';
import '../macro/macro_measurement_app.dart';
import '../macro/macro_measurement_runner.dart';
import '../macro/macro_measurement_runner_app.dart';
import 'macro_recorder_panel.dart';
import 'macro_editor_panel.dart';
import '../macro/macro_evaluator.dart';
import '../macro/macro_oscope_status.dart';
import '../macro/macro_siggen.dart';
import '../macro/macro_siggen_app.dart';
import '../macro/macro_templates.dart';
import '../voice/voice_input_binding.dart';
import '../voice/voice_input_service.dart';
import '../ai/tools/vxi11_tool.dart' show onScpiCommandSent;
import '../ai/digital_panel_chat_controller.dart';
import '../ai/tools/analyzer_data_tool.dart';
import '../ai/tools/analyzer_measure_tool.dart';
import '../digital/digital_edge_analysis.dart';
import 'digital_panel_chat_overlay.dart';

part 'home_page_voice_news.dart';
part 'home_page_child_windows.dart';
part 'home_page_waveform_view.dart';
part 'home_page_measurement_gate.dart';
part 'home_page_analog_markers.dart';
part 'home_page_lab_notes.dart';
part 'home_page_digital_view.dart';
part 'home_page_digital_decode.dart';
part 'home_page_trigger.dart';
part 'home_page_scpi_console.dart';
part 'home_page_acquisition_settings.dart';
part 'home_page_channel_settings.dart';
part 'home_page_chrome.dart';
part 'home_page_chat.dart';
part 'home_page_profiles.dart';
part 'home_page_macro_recorder.dart';
part 'home_page_macro_measurement.dart';
part 'home_page_data_logger.dart';
part 'home_page_settings.dart';
part 'home_page_connection.dart';
part 'home_page_live_screen.dart';
part 'home_page_acquisition.dart';
part 'home_page_history.dart';
part 'home_page_worker_queue.dart';
part 'home_page_spectrum.dart';
part 'home_page_snapshots.dart';
part 'home_page_reference.dart';
part 'home_page_math.dart';
part 'home_page_histogram.dart';
part 'home_page_capture_tools.dart';
part 'home_page_save_export.dart';
part 'home_page_screenshots.dart';
part 'home_page_init_config.dart';
part 'home_page_ai_service.dart';
part 'home_page_ai_signal_generator.dart';
part 'home_page_ai_waveform_analysis.dart';
part 'home_page_ai_digital.dart';
part 'home_page_digital_ai.dart';
part 'home_page_ai_audio.dart';
part 'home_page_ai_vertical_scale.dart';
part 'home_page_ai_faults.dart';
part 'home_page_scpi_events.dart';
part 'home_page_cursors_zoom.dart';

class OsciHomePage extends StatefulWidget {
  const OsciHomePage({
    super.key,
    this.debugMode = false,
    this.runtime,
    this.mcpServerManager,
  });

  /// Whether the app was started with the explicit `--debug` flag.
  ///
  /// Debug-only features such as the waveform Analysis tab are hidden when
  /// this is false.
  final bool debugMode;

  /// Headless application runtime shared with the MCP server. Tests and
  /// standalone widget instances get a private runtime when omitted.
  final ScopeRuntime? runtime;

  /// MCP server lifecycle manager, present in the main engine.
  final McpServerManager? mcpServerManager;

  @override
  State<OsciHomePage> createState() => _OsciHomePageState();
}

/// Which analysis view the Acquire Waveform screen shows.
enum _WaveformViewMode { time, spectrum, analysis }

class _OsciHomePageState extends State<OsciHomePage>
    with WindowListener, SingleTickerProviderStateMixin {
  // =========================================================================
  // State Fields
  // =========================================================================

  // Application runtime shared with the MCP server.
  late final ScopeRuntime _runtime;
  late final bool _ownsRuntime;
  McpServerManager? _mcpManager;

  // Connection state owned by DeviceService. The UI accesses it through the
  // historical field names so existing code and tests stay unchanged.
  String get _ipAddress => _runtime.device.host;
  set _ipAddress(String value) => _runtime.device.host = value;

  bool get _isUsb => _runtime.device.usbMode;
  set _isUsb(bool value) => _runtime.device.usbMode = value;

  bool get _isOnline => _runtime.device.isOnline;
  set _isOnline(bool value) => _runtime.device.setOnline(value);

  String? get _deviceName => _runtime.device.deviceName;
  set _deviceName(String? value) => _runtime.device.deviceName = value;

  /// Model designation reported by the device (e.g. `SDS1202X-E`), without the
  /// vendor prefix of [_deviceName]. This is what the AI searches for and what
  /// the knowledge base uses.
  String? get _deviceModel => _runtime.device.deviceModel;
  set _deviceModel(String? value) => _runtime.device.deviceModel = value;

  /// Firmware compatibility of the connected instrument.
  ///
  /// Null while the identity is unknown, for an unsupported model or when the
  /// reported firmware version cannot be parsed.
  FirmwareCompatibility? get _firmwareCompatibility =>
      _runtime.device.firmwareCompatibility;
  set _firmwareCompatibility(FirmwareCompatibility? value) =>
      _runtime.device.firmwareCompatibility = value;

  /// Analog channel count of the detected instrument (2 or 4).
  int get _numChannels => _runtime.device.numChannels;
  set _numChannels(int value) => _runtime.device.numChannels = value;

  /// Channel the shared vertical knobs act on (four-channel layout).
  int _selectedChannel = 1;
  Vxi11Instrument? get _instrument => _runtime.device.instrument;

  // Bode Plot / JDS6600
  SignalGeneratorService? _sigGenService;
  SignalGeneratorDetector? _sigGenDetector;
  bool _sigGenDetected = false;
  String? _sigGenPort;

  /// Owns the Bode sweep session state and saved plot data.
  late final BodeSessionController _bodeSessionController;

  // Signal generator selection (Settings → Signal Generator).
  String _signalGenerator = 'none';

  /// Guards the close handler against re-entry. `windowManager.close()` emits
  /// another native close event after the interceptor is disabled.
  bool _closing = false;

  /// Device profiles loaded from `assets/devices` at application start.
  DeviceProfileStore? _deviceProfileStore;

  /// De-duplicates concurrent profile-load attempts.
  Future<void>? _deviceProfileLoad;

  /// Context for the oscilloscope instrument agent.
  DeviceAgentContext? _sdsDeviceContext;

  /// Device family the current [_sigGenService] was built for.
  String? _sigGenDeviceType;

  // Signal generator OS window (configurable, default Ctrl+Shift+J).
  KeyboardShortcut _signalGeneratorShortcut =
      ShortcutAction.signalGenerator.defaultShortcut;

  /// Owns the signal generator's OS child window and command bridge.
  late final SigGenWindowCoordinator _sigGenWindowCoordinator;

  // Engineering calculator OS window (configurable, default Ctrl+R).
  CalculatorWindowLauncher? _calculatorWindowLauncher;
  KeyboardShortcut _calculatorShortcut =
      ShortcutAction.calculator.defaultShortcut;

  // Screenshot hotkey (configurable, default Ctrl+Shift+S) and its target.
  KeyboardShortcut _screenshotShortcut =
      ShortcutAction.screenshot.defaultShortcut;
  ScreenshotDestination _screenshotDestination =
      ScreenshotDestination.defaultDestination;

  /// Prevents overlapping captures from racing on the same file name.
  bool _screenshotCaptureInProgress = false;

  // AI
  String _aiProvider = '';
  String _aiApiToken = '';
  String _llmModel = '';

  // Acquisition
  /// Owns the acquisition state, derived measurements, and history.
  late final WaveformAcquisitionController _acquisitionController;

  /// Serialises all acquisition work and coordinates it with macros, the
  /// Data Logger, Bode sweeps and timelapse captures.
  late final ScopeWorkerQueue _scopeWorkerQueue;

  /// Exclusive instrument lease of a running Data Logger recording.
  ScopeWorkSession? _dataLoggerWorkLease;

  /// Exclusive instrument lease of a running Bode sweep.
  ScopeWorkSession? _bodeWorkLease;

  /// Whether a Bode sweep is waiting for or holding the instrument lease.
  ///
  /// The Bode controller only reports `isRunning` after the sweep loop owns
  /// the instrument, so the lease acquisition uses this flag instead.
  bool _bodeWorkRequested = false;

  /// Exclusive instrument lease of macro playback or a macro debug session.
  ScopeWorkSession? _macroWorkLease;

  /// Exclusive instrument lease of a running timelapse capture.
  ScopeWorkSession? _timelapseWorkLease;

  /// Guards against parallel debug actions while a macro work session is
  /// being acquired.
  bool _macroDebugActionPending = false;

  /// Drives the screenshot and waveform acquisition flows.
  late final AcquisitionOrchestrator _acquisitionOrchestrator;

  /// Bounded in-memory history of completed waveform captures.
  late final WaveformHistoryController _waveformHistory;

  /// Capture currently shown in playback mode, or null for the live data.
  _HistoryPlayback? _historyPlayback;

  /// Live waveform state saved when playback starts and restored on exit.
  _HistoryLiveSnapshot? _historyLiveSnapshot;

  /// Advances the history automatically while playback is playing.
  Timer? _historyPlaybackTimer;

  /// Newest history add id already seen by the listener.
  int? _lastObservedHistoryAddId;

  SdsNotification? _latestNews;
  bool _hasUnreadUpdate = false;

  /// Brightness and contrast applied to the displayed screenshot and live
  /// frame. Persisted in `preferences/screen.json`.
  ScreenSettings _screenSettings = ScreenSettings.defaults;

  /// Whether the floating display adjustment panel is open.
  bool _showDisplayAdjust = false;

  /// Top-left position of the display adjustment panel.
  Offset _displayAdjustOffset = Offset.zero;

  /// Settings active when the panel was opened; Cancel restores them.
  ScreenSettings? _displayAdjustOriginal;

  /// Whether the floating Math Setup panel is open over the waveform panel.
  bool _showMathPanel = false;

  /// Last top-left position of the floating Math panel; null centers it.
  Offset? _mathPanelOffset;

  // Live screen (VNC) — four-channel instruments connected over IP only.
  //
  /// Owns the live session, its availability probe, and the last frame.
  late final LiveScreenController _liveScreenController;

  /// Spectrum view state.
  _WaveformViewMode _waveformViewMode = _WaveformViewMode.time;

  /// Owns the spectrum settings, result, and view state.
  late final SpectrumController _spectrumController;

  /// Zoom and pan window of the spectrum chart. The shared Zoom controls in
  /// the Wave Tools panel drive it while the spectrum view is active.
  SpectrumViewport _spectrumViewport = const SpectrumViewport();

  /// Spectrum result the viewport was last reset for.
  SpectrumResult? _spectrumViewportResult;

  final GlobalKey _spectrumKey = GlobalKey();

  /// Boundary around the digital chart, captured for the PDF report.
  final GlobalKey _digitalChartKey = GlobalKey();

  /// Performs waveform report/export file operations.
  final ReportExportController _reportExportController =
      ReportExportController();

  /// Owns the loaded reference waveform and the difference/mask analysis.
  late final ReferenceWaveformController _referenceController;

  /// Channel used as the oscilloscope trigger source (`'ch1'`…`'ch4'`), or
  /// null when the trigger source is not an analog channel.
  String? _triggerSourceChannel;

  /// Last trigger configuration read from or applied to the instrument.
  TriggerConfig? _triggerConfig;

  /// Trigger type token the instrument reported, which may be one the panel
  /// cannot edit (`SLEW`, `GLIT`, …).
  String _triggerActiveTypeToken = '';

  /// Serial bus the panel edits; the instrument cannot report which is active.
  SerialBus _triggerSerialBus = SerialBus.i2c;

  /// Last digital pattern states written by the panel.
  ///
  /// `TRPA?` reports only the analog pairs, so the app keeps the digital
  /// states itself and restores them when the panel is opened again.
  final Map<PatternChannel, PatternState> _triggerDigitalPattern =
      <PatternChannel, PatternState>{};

  /// Cached trigger driver; keeps the pattern-selection probe result.

  DeviceParams? _deviceParams;
  bool _waveformAcquired = false;

  /// Compact summary of the last read acquisition settings, shown in the
  /// Wave Tools panel.
  String? _acquisitionSummary;

  /// Horizontal measurement gate of the waveform analysis.
  MeasurementGate _measurementGate = const MeasurementGate();

  /// Named time markers of the analog waveform plot.
  final List<WaveformMarker> _analogMarkers = <WaveformMarker>[];

  /// Markdown lab note attached to the current waveform measurement.
  String _labNoteText = '';

  /// Text of the lab note as last saved to or loaded from a file.
  String _labNoteSavedText = '';

  /// File name (without `.md`) of the last saved or loaded lab note.
  String _labNoteName = '';

  /// Start time of the running lab-note dictation; null while the microphone
  /// does not collect text for the lab note.
  DateTime? _labNoteDictationStartedAt;

  /// Spoken text collected by the running lab-note dictation. It is inserted
  /// into the note after the microphone is switched off.
  final StringBuffer _labNoteDictationBuffer = StringBuffer();

  /// Serves the lab-note tools of the AI assistants in the child windows.
  LabNoteBridgeHost? _labNoteBridgeHost;

  /// Phase and delay of each enabled channel relative to the reference
  /// channel, computed from the current acquisition.
  Map<String, PhaseDelayResult> _phaseDelays =
      const <String, PhaseDelayResult>{};

  /// Owns the Math traces M1–M4.
  late final MathTraceController _mathTraceController;

  /// Owns the amplitude histogram overlay.
  late final HistogramController _histogramController;

  /// Whether the main content shows the digital (MSO) view.
  bool _digitalAcquired = false;

  /// null = not probed, false = the instrument has no digital option.
  bool? _digitalSupported;

  /// Owns the digital acquisition state and the last decoded traces.
  late final DigitalAcquisitionController _digitalController;

  /// The reference may be moved by at most half of the visible graticule —
  /// seven divisions horizontally, four vertically — so it can never be
  /// dragged completely out of view.
  static const double _refMaxDivX = 7.0;
  static const double _refMaxDivY = 4.0;

  /// Snap step with Shift held: one minor grid division (a fifth of a major
  /// one), as the visible grid shows it at the current zoom.
  static const double _refMinorDiv = 0.2;

  // Zoom
  ZoomState _zoomState = const ZoomState();

  /// User-placed digital time markers in seconds (max. 4), in chart order.
  final List<double> _digitalMarkers = <double>[];

  /// Optional labels shown next to the markers, parallel to [_digitalMarkers].
  final List<String?> _digitalMarkerLabels = <String?>[];

  /// Optional custom names shown next to the D0–D15 lane labels.
  final List<String?> _digitalChannelLabels = List<String?>.filled(16, null);

  /// Vertical position of the marker distance row as a fraction of the lane
  /// area height (0 = top, 1 = bottom).
  double _digitalMarkerDistanceFraction = 0.5;

  /// Free-text search over the decoded protocol elements.
  String _digitalDecodeSearchQuery = '';

  /// Matches of the current search in the active decode result.
  DecodeSearchResult? _digitalDecodeSearch;

  /// Match indices of [_digitalDecodeSearch] as a set, rebuilt once per
  /// search and reused by the painter across page rebuilds.
  Set<int> _digitalDecodeHighlightIndices = const <int>{};

  // Cursors
  CursorState _cursorState = const CursorState();

  /// Frequency/level cursors of the spectrum view, kept separate so the
  /// Wave Tools switches can follow the active view.
  CursorState _spectrumCursorState = const CursorState();
  int? _draggingCursorIndex; // 0=cursorX1, 1=cursorX2, 2=cursorY1, 3=cursorY2
  bool _draggingCursorInfo = false;

  /// Grabbing the zoomed time-domain chart pans the visible window.
  bool _draggingPan = false;

  /// Measurement-gate edge being dragged in the chart: 0 = start, 1 = end,
  /// null = no gate drag.
  int? _gateDragEdge;

  /// Analog marker being dragged: index into [_analogMarkers].
  int? _draggingMarkerIndex;

  /// null = not hovering, 'x' = hovering over X-axis cursor, 'y' = hovering over Y-axis cursor, 'info' = hovering over cursor info panel, 'marker' = hovering over a time marker line
  String? _hoveredCursorType;

  bool _ch1Enabled = true;
  bool _ch2Enabled = true;
  bool _ch3Enabled = true;
  bool _ch4Enabled = true;
  bool _saveWithParams = false;
  bool _askForFilenamePrefix = false;

  // Event processing lock: prevents overlapping button/knob events
  // Lock is held across the full sequence: SCPI send → wait → screenshot → 500ms cooldown
  bool _isProcessingEvent = false;

  // Knob handling (generic)
  final Map<KnobId, double> _knobPreviousValues = {
    for (final knob in KnobId.values) knob: 0.5,
  };

  // Timers
  Timer? _pingTimer;

  // Profiles
  /// Owns the device setup profile files and their upload state.
  late final ProfileController _profileController;

  // Macro Recorder
  List<MacroInfo> _macroFiles = [];
  bool _isMacroRecording = false;
  bool _isMacroPlaying = false;
  bool _macroPlaybackCancelled = false;
  String _currentMacroContent = '';
  String? _loadedMacroFileName;
  bool _isMacroModified = false;

  // Macro playback status: null = none, 0 = error, 1 = success, 2 = cancelled
  int? _macroStatus;
  String? _macroStatusMessage;
  bool _macroHadPlaybackError = false;

  /// Output of `print()` statements from the most recent playback. The Macro
  /// Recorder panel listens to this and shows its print panel as soon as a
  /// message arrives.
  final MacroPrintController _macroPrintController = MacroPrintController();

  /// Owns the Macro Editor's AI conversation. It lives as long as the home
  /// page, so closing and reopening the editor keeps the chat open with its
  /// complete history.
  final MacroChatController _macroChatController = MacroChatController();

  /// Side-panel layout of the Macro Editor. It lives as long as the home page,
  /// so panel boundaries dragged by the user survive closing and reopening
  /// the editor.
  final MacroEditorLayout _macroEditorLayout = MacroEditorLayout();
  final ControlPanelChatController _controlPanelChatController =
      ControlPanelChatController();

  /// Owns the Digital Panel's AI conversation. It lives as long as the home
  /// page, so closing and reopening the digital chat keeps its history.
  final DigitalPanelChatController _digitalPanelChatController =
      DigitalPanelChatController();

  /// Debounces a fresh digital acquisition after the Digital Panel assistant
  /// changed an instrument setting.
  Timer? _digitalAiRefreshTimer;

  /// Owns the Macro Editor's step-by-step debug session and breakpoints.
  late final MacroDebugController _macroDebugController;

  // Macro playback
  Vxi11Instrument? _playbackInstrument;

  Timer? _refreshTimer;
  bool _refreshPending = false;
  static const int _refreshDelayMs = 1758;

  /// Width of the gutter left of the waveform chart that hosts the
  /// per-channel vertical-offset markers.
  static const double _waveformMarkerGutterWidth = 78;

  /// Width of the gutter right of the waveform chart that hosts the original
  /// zero-point marker.
  static const double _waveformZeroMarkerGutterWidth = 24;

  /// Extra settling time after Auto Setup before the screen is captured.
  /// The instrument runs a complete acquisition setup; a live measurement
  /// showed it stays busy for about 6.3 seconds before it serves the updated
  /// display.
  static const Duration _autoSetupExtraDelay = Duration(seconds: 5);

  /// Extra settling time for screen captures triggered by the Control Panel
  /// AI assistant. The instrument needs longer to render settings that were
  /// applied through the separate AI connection.
  static const Duration _controlPanelAiRefreshDelay = Duration(seconds: 2);

  Timer? _autoCaptureTimer;
  bool _autoCaptureEnabled = false;
  static const Duration _autoCaptureInterval = Duration(seconds: 4);

  /// Timelapse capture state. The session tracks the planned frames; the
  /// completer wakes the delay early when the user presses Stop.
  bool _timelapseRunning = false;
  TimelapseSession? _timelapseSession;
  Completer<void>? _timelapseStop;
  ScaffoldFeatureController<SnackBar, SnackBarClosedReason>? _timelapseSnackBar;

  /// Playback state for saved timelapse runs shown in the Control Panel.
  final TimelapsePlaybackController _timelapsePlayback =
      TimelapsePlaybackController();

  /// Width of the Waveform AI panel; twice the 300 px Device Parameters panel.
  static const double _waveformAiPanelWidth = 600;

  // UI State
  bool _showSettings = false;

  /// Whether the central keyboard shortcut dialog is open. The global
  /// shortcut handler is muted while it is, so recorded keys are not also
  /// executed by the application.
  bool _keyboardShortcutDialogOpen = false;
  ActivePanel _activePanel = ActivePanel.none;
  ActivePanel _previousPanel = ActivePanel.none;
  Offset _settingsOffset = const Offset(
    0,
    0,
  ); // Will be calculated when dialog opens

  // Chat
  final AiChatService _aiChatService = AiChatService();
  final List<Map<String, String>> _chatMessages = [];
  final InputHistory _chatInputHistory = InputHistory();
  bool _isChatting = false;
  StreamSubscription<String>? _chatSubscription;
  Completer<void>? _chatSendCompleter;
  bool _chatCancelRequested = false;

  /// Rebuilds the status bar when the debug AI token counter changes.
  late final VoidCallback _tokenUsageListener;

  // Waveform AI assistant
  final WaveformChatController _waveformChatController =
      WaveformChatController();

  /// Classification and reference-comparison engine shared by the Analysis
  /// view and the Waveform AI tools.
  final WaveformAnalysisService _waveformAnalysisService =
      WaveformAnalysisService();
  final WaveformFaultProfileStore _waveformFaultProfileStore =
      const WaveformFaultProfileStore();

  /// Owns the Waveform AI assistant's open state and provider wiring.
  late final WaveformAiController _waveformAiController;

  /// Whether the Waveform AI assistant panel is open.
  bool get _showWaveformAi => _waveformAiController.isOpen;

  // Assistant voice input
  /// Owns the microphone and the whisper transcriber shared by the AI
  /// assistants. The microphone always starts switched off when an assistant
  /// opens.
  late final VoiceInputService _voiceInputService;

  /// Microphone binding of the main AI Chat panel.
  late final VoiceInputBinding _aiChatVoice;
  int _lastVoiceErrorCount = 0;

  // Data Logger
  /// Owns the Data Logger session state and saved plot data.
  late final DataLoggerSessionController _dataLoggerSession;

  // Keys

  final GlobalKey _waveformKey = GlobalKey();
  final GlobalKey _dlPlotKey = GlobalKey();
  final GlobalKey _bodePlotKey = GlobalKey();

  // Fields declared later in the original file; order preserved.

  // =========================================================================
  // Macro Recorder
  // =========================================================================

  bool _showMacroEditor = false;

  /// Whether the Macro Editor (rather than the recorder file list) was the
  /// view shown when the macro panel was last left. Reopening the panel
  /// restores exactly that view.
  bool _lastMacroPanelWasEditor = false;

  bool _isPinging = false;

  /// Threshold for cursor proximity detection (in relative coordinates 0.0-1.0)
  static const double _cursorHitThreshold = 0.02;

  // =========================================================================
  // Helpers
  // =========================================================================

  /// Runs [fn] inside [setState].
  ///
  /// The extension-based parts cannot call the protected [State.setState]
  /// directly; routing through this wrapper keeps `flutter analyze` clean.
  void _setState(VoidCallback fn) => setState(fn);

  void _onMacroDebugChanged() {
    _syncMacroDebugWorkSession();
    if (mounted) _setState(() {});
  }

  // =========================================================================
  // Lifecycle
  // =========================================================================

  @override
  void initState() {
    super.initState();
    _runtime = widget.runtime ?? ScopeRuntime();
    _ownsRuntime = widget.runtime == null;
    _mcpManager = widget.mcpServerManager;
    _labNoteBridgeHost = LabNoteBridgeHost(
      readNote: _labNoteForAi,
      appendNote: _appendLabNoteForAi,
    );
    unawaited(
      _labNoteBridgeHost!.register().catchError((Object error) {
        AppLogger(
          agentName: 'LabNote',
          toolName: 'bridge',
        ).error('Lab note bridge registration failed: $error');
      }),
    );
    _scopeWorkerQueue = _runtime.operations.queue;
    _scopeWorkerQueue.addListener(_onWorkerQueueChanged);
    _runtime.configuration.onCommandWritten = _recordMacroCommand;
    _waveformHistory = WaveformHistoryController();
    _waveformHistory.addListener(_onWaveformHistoryChanged);
    _tokenUsageListener = () => _setState(() {});
    TokenUsageTracker.instance.totalTokens.addListener(_tokenUsageListener);
    TokenUsageTracker.instance.promptTokens.addListener(_tokenUsageListener);
    TokenUsageTracker.instance.cachedPromptTokens.addListener(
      _tokenUsageListener,
    );
    TokenUsageTracker.instance.cacheWritePromptTokens.addListener(
      _tokenUsageListener,
    );
    _aiChatService.choicePrompt.addListener(_onAiChatChoicePromptChanged);
    _macroDebugController = MacroDebugController(
      readSource: () => _currentMacroContent,
      beforeStart: () {
        _macroHadPlaybackError = false;
        _macroStatus = null;
        _macroStatusMessage = null;
        _macroPrintController.clear();
      },
      markPlaybackError: () {
        _macroHadPlaybackError = true;
        _macroStatus = 0;
      },
      hasPlaybackError: () => _macroHadPlaybackError,
      onError: _showMacroError,
      onPrint: _macroPrintController.add,
      connectSignalGenerator: _connectMacroSignalGenerator,
      measureWaveform: measureMacroWaveform,
      isMacroPlaying: () => _isMacroPlaying,
      audioAnalysisConnector: measureMacroAudioAnalysis,
    );
    _macroDebugController.addListener(_onMacroDebugChanged);
    _sigGenWindowCoordinator = SigGenWindowCoordinator(
      readService: () => _sigGenService,
      readFamily: () => _signalGenerator == 'fy6900'
          ? SiggenFamily.fy6900
          : SiggenFamily.jds6600,
      canMutate: () => !_bodeIsRunning && !_isMacroPlaying,
      canOpen: () =>
          (_signalGenerator == 'jds6600' || _signalGenerator == 'fy6900') &&
          _sigGenDetected &&
          !_isMacroPlaying,
      isBodeRunning: () => _bodeIsRunning,
      onOpenChanged: (open) {
        if (mounted) _setState(() {});
      },
    );
    _liveScreenController = LiveScreenController(
      readHost: () => _ipAddress,
      couldUseVnc: () => !_isUsb && _isOnline && _numChannels >= 4,
      isControlPanelVisible: () =>
          _activePanel == ActivePanel.none &&
          !_waveformAcquired &&
          _screenshot != null,
      isOnline: () => _isOnline,
      isAcquiring: () => _isAcquiring,
      isAcquiringWaveform: () => _isAcquiringWaveform,
      isAcquiringDigital: () => _digitalController.isAcquiringDigital,
      isProcessingEvent: () => _isProcessingEvent,
      isAutoCaptureEnabled: () => _autoCaptureEnabled,
      stopAutoCapture: _stopAutoCapture,
      setAutoCaptureEnabled: _setAutoCaptureEnabled,
      clearRefreshTimer: () {
        _refreshTimer?.cancel();
        _refreshPending = false;
      },
      acquireScreenshot: ({bool keepPanels = false}) =>
          _acquireScreenshot(keepPanels: keepPanels),
      showInfo: _showInfoSnackBar,
      onChanged: () {
        if (mounted) _setState(() {});
      },
    );
    _spectrumController = SpectrumController(
      spectrumService: _runtime.spectrum,
      readRawData: () => _lastRawData,
      readMeasurements: _acquiredMeasurements,
      isChannelEnabled: (channel) => switch (channel) {
        1 => _ch1Enabled,
        2 => _ch2Enabled,
        3 => _ch3Enabled,
        _ => _ch4Enabled,
      },
      channelCount: () => _numChannels,
      onShowError: _showErrorSnackBar,
      onChanged: () {
        if (!mounted) return;
        _setState(() {
          // A new spectrum invalidates the previous zoom/pan window.
          if (!identical(_spectrumViewportResult, _spectrumController.result)) {
            _spectrumViewportResult = _spectrumController.result;
            _spectrumViewport = const SpectrumViewport();
          }
        });
      },
    );
    _acquisitionController = WaveformAcquisitionController(
      isChannelEnabled: (channel) => switch (channel) {
        1 => _ch1Enabled,
        2 => _ch2Enabled,
        3 => _ch3Enabled,
        _ => _ch4Enabled,
      },
      channelCount: () => _numChannels,
    );
    _digitalController = DigitalAcquisitionController();
    _referenceController = ReferenceWaveformController(
      liveWaveformForChannel: (channel) => switch (channel) {
        'ch1' => _waveformCh1,
        'ch2' => _waveformCh2,
        'ch3' => _waveformCh3,
        'ch4' => _waveformCh4,
        _ => null,
      },
      deviceParams: () => _deviceParams,
      acquiredMeasurements: _acquiredMeasurements,
      triggerSourceChannel: () => _triggerSourceChannel,
    );
    _mathTraceController = MathTraceController(
      operandFor: (source) => _mathOperand(source),
      onChanged: () {
        if (mounted) _setState(() {});
      },
    );
    _histogramController = HistogramController(
      readChannel: (source) => switch (source) {
        HistogramSource.ch1 => _waveformCh1,
        HistogramSource.ch2 => _waveformCh2,
        HistogramSource.ch3 => _waveformCh3,
        HistogramSource.ch4 => _waveformCh4,
      },
      readParams: () => _deviceParams,
      readZoom: () => _zoomState,
      onChanged: () {
        if (mounted) _setState(() {});
      },
    );
    _waveformAiController = WaveformAiController(
      chatController: _waveformChatController,
      readSettings: () => _aiSettings,
      stopVoiceInput: () => unawaited(_voiceInputService.stop()),
      onChanged: () {
        if (mounted) _setState(() {});
      },
      readVxi11Host: () => _ipAddress,
      instrumentDeviceContext: () => _sdsDeviceContext,
      readWaveformSummary: _waveformSummaryForAi,
      readSpectrumSummary: _spectrumSummaryForAi,
      acquireWaveform: _acquireWaveformForAi,
      mathTrace: _mathTraceAccess(),
      readLabNote: _labNoteForAi,
      appendLabNote: _appendLabNoteForAi,
      readWaveformHistory: _waveformHistoryForAi,
      classifyWaveform: _classifyWaveformForAi,
      compareWaveformToReferences: _compareWaveformToReferencesForAi,
      readWaveformFeatures: _waveformFeaturesForAi,
      compareWaveforms: _compareWaveformsForAi,
      generateReferenceWaveform: _generateWaveformReferenceForAi,
      analyzeWaveformFaults: _analyzeWaveformFaultsForAi,
      manageFaultProfile: _manageFaultAnalysisProfileForAi,
      createWaveformReport: _createWaveformReportForAi,
      readSignalGeneratorStatus: _readSignalGeneratorStatusForAi,
      applySignalGenerator: _applySignalGeneratorForAi,
      controlSignalGenerator: _controlSignalGeneratorForAi,
      audioAnalysisContext: _audioAnalysisContextForAi,
      audioSweep: _audioSweepForAi,
      audioFrequencySeries: _audioFrequencySeriesForAi,
      macroMeasurementRunner: _runMacroMeasurement,
      readDeviceCommandReference: _readDeviceCommandReferenceForAi,
      macroOscilloscopeStatus: _readOscilloscopeStatus,
      ensureScopeRunning: _ensureScopeRunningForAi,
      digitalMeasurement: _digitalMeasurementForAi,
      digitalFrequencySeries: _digitalFrequencySeriesForAi,
      fitVerticalScale: _fitVerticalScaleForAi,
    );
    _bodeSessionController = BodeSessionController(
      readSignalGenerator: () => _sigGenService,
      readDetector: () => _sigGenDetector,
      isGeneratorDetected: () => _sigGenDetected,
      isPanelOpen: () => _sigGenWindowCoordinator.isOpen,
      onChanged: () {
        if (mounted) _setState(() {});
      },
    );
    _dataLoggerSession = DataLoggerSessionController(
      onChanged: () {
        if (mounted) _setState(() {});
      },
    );
    _profileController = ProfileController(
      getInstrument: _getInstrument,
      isUsb: () => _isUsb,
      isMacroRecording: () => _isMacroRecording,
      appendMacroLine: (line) => _currentMacroContent += line,
      onScheduleRefresh: _scheduleRefresh,
      showInfo: _showInfoSnackBar,
      showError: _showErrorSnackBar,
      onChanged: () {
        if (mounted) _setState(() {});
      },
    );
    _acquisitionOrchestrator = AcquisitionOrchestrator(
      queue: _scopeWorkerQueue,
      acquisitionService: _runtime.acquisition,
      digitalService: _runtime.digital,
      history: _waveformHistory,
      readCursorState: () => _cursorState,
      acquisition: _acquisitionController,
      spectrum: _spectrumController,
      reference: _referenceController,
      digital: _digitalController,
      getInstrument: _getInstrument,
      closeInstrument: _closeInstrument,
      host: () => _ipAddress,
      channelCount: () => _numChannels,
      isChannelEnabled: (channel) => switch (channel) {
        1 => _ch1Enabled,
        2 => _ch2Enabled,
        3 => _ch3Enabled,
        _ => _ch4Enabled,
      },
      measurementGate: () => _measurementGate,
      isTimelapseRunning: () => _timelapseRunning,
      isMounted: () => mounted,
      resetPanels: () {
        _activePanel = ActivePanel.none;
        _previousPanel = ActivePanel.none;
      },
      stopAutoCapture: _stopAutoCapture,
      stopLive: () {
        _restoreLiveOnPanelReturn = false;
        _stopVncLive(fetchScreen: false, restoreAutoCapture: false);
        _clearVncAvailability();
      },
      refreshLive: _refreshVncAndRestoreLive,
      setOnline: (online) => _isOnline = online,
      setDeviceParams: (params) => _deviceParams = params,
      setWaveformAcquired: (acquired) => _waveformAcquired = acquired,
      setDigitalAcquired: (acquired) => _digitalAcquired = acquired,
      setDigitalSupported: (supported) => _digitalSupported = supported,
      setTriggerSourceChannel: (channel) => _triggerSourceChannel = channel,
      isSpectrumView: () =>
          _effectiveWaveformViewMode == _WaveformViewMode.spectrum,
      hasEnoughSpectrumData: () => _spectrumController.hasEnoughData,
      resetViewMode: () => _waveformViewMode = _WaveformViewMode.time,
      resetZoom: () => _zoomState = const ZoomState(),
      recomputeReferenceAnalysis: _recomputeReferenceAnalysis,
      clearMathResults: () => _clearMathResults(),
      recomputeMathTraces: () => _recomputeMathTraces(),
      showError: _showErrorSnackBar,
      showInfo: _showInfoSnackBar,
      notify: () => _setState(() {}),
    );
    _voiceInputService = VoiceInputService();
    _aiChatVoice = VoiceInputBinding(
      ownerId: 'ai_chat',
      service: _voiceInputService,
      onTranscript: _onChatSendMessage,
    );
    _macroChatController.attachDeviceCommandReference(
      _readDeviceCommandReferenceForAi,
    );
    _macroChatController.attachOscilloscopeStatus(_readOscilloscopeStatus);
    // The macro agent can inspect the same runtime output the editor shows:
    // the debug variables and the print() output of the current run.
    _macroChatController.attachMacroOutput(
      readVariables: () => _macroDebugController.variables,
      readPrintOutput: () => _macroPrintController.messages,
    );
    _macroChatController.attachLabNotes(
      read: _labNoteForAi,
      append: _appendLabNoteForAi,
    );
    _controlPanelChatController.attachOscilloscopeStatus(
      _readOscilloscopeStatus,
    );
    _controlPanelChatController.attachCommandListener(_onControlPanelAiCommand);
    _controlPanelChatController.attachScreenshotRefresh(
      _refreshScreenshotForAi,
    );
    _controlPanelChatController.attachLabNotes(
      read: _labNoteForAi,
      append: _appendLabNoteForAi,
    );
    _digitalPanelChatController.attachOscilloscopeStatus(
      _readOscilloscopeStatus,
    );
    _digitalPanelChatController.attachCommandListener(_onDigitalPanelAiCommand);
    _digitalPanelChatController.attachAnalyzerData(_analyzerDataForAi);
    _digitalPanelChatController.attachAnalyzerMeasure(_analyzerMeasureForAi);
    _digitalPanelChatController.attachTriggerSettings(
      read: _readTriggerConfigForAi,
      write: _applyTriggerConfigForAi,
    );
    _digitalPanelChatController.attachSharedInstrument(_getInstrument);
    _digitalPanelChatController.attachLabNotes(
      read: _labNoteForAi,
      append: _appendLabNoteForAi,
    );
    unawaited(_loadDigitalPanelHelpManual());
    _voiceInputService.status.addListener(_onVoiceStatusChanged);
    windowManager.addListener(this);
    windowManager.setPreventClose(true);
    HardwareKeyboard.instance.addHandler(_onGlobalKeyEvent);
    unawaited(_loadCalculatorShortcut());
    unawaited(_loadSignalGeneratorShortcut());
    unawaited(_loadScreenshotSettings());
    // Drop the cached instrument when a fatal USB error invalidates the
    // shared connection, so a replug can reconnect without an app restart.
    Vxi11Instrument.onUsbConnectionLost = _onUsbConnectionLost;
    _initialize();
  }

  void _onVoiceStatusChanged() {
    final current = _voiceInputService.status.value;
    // A lab-note dictation that lost the microphone keeps the text it already
    // collected, so insert it as soon as the session ends.
    if (!current.isActiveFor(HomePageTopBar.labNotesVoiceOwner)) {
      _flushLabNoteDictation();
    }
    if (current.errorCount <= _lastVoiceErrorCount) return;
    _lastVoiceErrorCount = current.errorCount;
    _showErrorSnackBar(current.errorMessage ?? 'Voice input failed.');
  }

  @override
  void dispose() {
    Vxi11Instrument.onUsbConnectionLost = null;
    HardwareKeyboard.instance.removeHandler(_onGlobalKeyEvent);
    TokenUsageTracker.instance.totalTokens.removeListener(_tokenUsageListener);
    TokenUsageTracker.instance.promptTokens.removeListener(_tokenUsageListener);
    TokenUsageTracker.instance.cachedPromptTokens.removeListener(
      _tokenUsageListener,
    );
    TokenUsageTracker.instance.cacheWritePromptTokens.removeListener(
      _tokenUsageListener,
    );
    // Cancel a paused/running debug session without calling setState during
    // dispose. Its run future closes the instrument and ignores the cleared
    // session.
    _macroDebugController.removeListener(_onMacroDebugChanged);
    _macroDebugController.dispose();
    _sigGenWindowCoordinator.disposeSupport();
    _calculatorWindowLauncher?.dispose();
    _calculatorWindowLauncher = null;
    _sigGenWindowCoordinator.disposeServer();
    final labNoteBridge = _labNoteBridgeHost;
    _labNoteBridgeHost = null;
    if (labNoteBridge != null) unawaited(labNoteBridge.dispose());
    _pingTimer?.cancel();
    _refreshTimer?.cancel();
    _autoCaptureTimer?.cancel();
    _timelapsePlayback.dispose();
    _liveScreenController.dispose();
    _spectrumController.dispose();
    _historyPlaybackTimer?.cancel();
    _historyPlaybackTimer = null;
    _waveformHistory.removeListener(_onWaveformHistoryChanged);
    _waveformHistory.dispose();
    _scopeWorkerQueue.removeListener(_onWorkerQueueChanged);
    _runtime.configuration.onCommandWritten = null;
    if (_ownsRuntime) {
      _runtime.dispose();
    } else {
      unawaited(_closeInstrument());
    }
    _sigGenDetector?.dispose();
    _sigGenDetector = null;
    final sigGen = _sigGenService;
    _sigGenService = null;
    if (sigGen != null) {
      sigGen.removeListener(_onSigGenServiceChanged);
      unawaited(sigGen.disconnect());
      sigGen.dispose();
    }
    unawaited(_bodeService?.stop());
    _chatCancelRequested = true;
    final chatSubscription = _chatSubscription;
    _chatSubscription = null;
    if (chatSubscription != null) unawaited(chatSubscription.cancel());
    final chatCompleter = _chatSendCompleter;
    _chatSendCompleter = null;
    if (chatCompleter != null && !chatCompleter.isCompleted) {
      chatCompleter.complete();
    }
    _aiChatService.choicePrompt.removeListener(_onAiChatChoicePromptChanged);
    _aiChatService.dispose();
    _macroChatController.dispose();
    _controlPanelChatController.dispose();
    _digitalAiRefreshTimer?.cancel();
    _digitalAiRefreshTimer = null;
    _digitalPanelChatController.dispose();
    _waveformChatController.dispose();
    _mathTraceController.dispose();
    _histogramController.dispose();
    _macroPrintController.dispose();
    _voiceInputService.status.removeListener(_onVoiceStatusChanged);
    unawaited(_voiceInputService.dispose());
    super.dispose();
  }

  @override
  void onWindowClose() async {
    // window_manager emits a close event for every native close request. This
    // handler calls windowManager.close() after disabling the interceptor,
    // which emits a second close event. Without this guard the teardown runs
    // twice and repeats dialogs and serial cleanup while the window is
    // already being destroyed.
    if (_closing) return;
    _closing = true;

    // Timing diagnostics: a close that stalls here leaves the window visible
    // for seconds. The elapsed values are logged at DEBUG level.
    final closeWatch = Stopwatch()..start();
    final closeLog = AppLogger(agentName: 'Shutdown', toolName: 'close');
    closeLog.debug('Close requested');

    // Unsaved macro edits and an unsaved lab note would be lost when the app
    // closes. Ask once, covering both.
    if (mounted && (_isMacroModified || _hasUnsavedLabNote)) {
      final macroModified = _isMacroModified;
      final labNoteUnsaved = _hasUnsavedLabNote;
      final action = await showDialog<UnsavedChangesAction>(
        context: context,
        barrierDismissible: false,
        builder: (_) => UnsavedChangesDialog(
          macroModified: macroModified,
          labNoteUnsaved: labNoteUnsaved,
        ),
      );

      switch (action) {
        case UnsavedChangesAction.save:
          if (macroModified) {
            await _saveMacro();
            // If the save was cancelled (e.g. filename dialog dismissed),
            // abort the close.
            if (_isMacroModified) {
              _closing = false;
              return;
            }
          }
          if (labNoteUnsaved && !await _saveLabNoteForClose()) {
            _closing = false;
            return;
          }
          break;
        case UnsavedChangesAction.discard:
          break;
        case null:
          // User cancelled — keep the app open.
          _closing = false;
          return;
      }
    }

    // Close the signal-generator child window first; otherwise its engine can
    // keep the process alive after the main window is gone.
    await _sigGenWindowCoordinator.closeWindow();
    closeLog.debug(
      'Child windows closed after ${closeWatch.elapsedMilliseconds} ms',
    );
    try {
      await _mcpManager?.stop();
    } catch (error) {
      closeLog.warning('Stopping the MCP server failed: $error');
    }

    // Fire-and-forget the final log entry. On Windows, awaiting this
    // log call would block until the entire sequential _writeQueue
    // (see logger.dart) drains, which can take 4-5 seconds due to
    // expensive flush-on-every-write semantics.  The OS will flush the
    // file buffer on process exit anyway.
    unawaited(AppLogger().log('SDS-Remote: application stopping'));

    // IMPORTANT: Do NOT call windowManager.destroy() — the window_manager
    // plugin's Destroy() simply calls PostQuitMessage(0), which immediately
    // exits the Win32 message loop WITHOUT triggering the proper
    // WM_DESTROY → OnDestroy() → Flutter engine shutdown sequence.
    // The engine then gets destroyed much later during C++ static/global
    // cleanup (outside the message loop), which is very slow.
    //
    // Instead, first disable the close interceptor, then close normally.
    // This sends WM_SYSCOMMAND SC_CLOSE → WM_CLOSE → DefWindowProc →
    // DestroyWindow → WM_DESTROY → FlutterWindow::OnDestroy() →
    // flutter_controller_ = nullptr (engine shutdown) → PostQuitMessage(0)
    // — the proper, fast shutdown path.
    _stopBodeIfRunning();
    closeLog.debug('Stopping the generator detector');
    // Stop the generator detector and close its serial port before the window
    // is destroyed. The detector probes the port every few seconds and the
    // connected service polls it every second; if the process exits while a
    // write is still queued in the USB-serial adapter, the kernel blocks
    // closing the tty (tty_wait_until_sent) and the process stays alive for
    // tens of seconds after the window is gone.
    await _sigGenDetector?.stopAndWait();
    closeLog.debug(
      'Generator detector stopped after ${closeWatch.elapsedMilliseconds} ms',
    );
    final sigGen = _sigGenService;
    if (sigGen != null) {
      closeLog.debug('Disconnecting the generator');
      try {
        await sigGen.disconnect().timeout(const Duration(seconds: 2));
      } catch (_) {
        // Never block the close on a misbehaving serial port.
      }
    }
    closeLog.debug(
      'Generator disconnected after ${closeWatch.elapsedMilliseconds} ms',
    );
    // Remember the window geometry and the digital annotations for the next
    // launch.
    closeLog.debug('Saving the window state');
    await WindowStateStore.save();
    closeLog.debug(
      'Window state saved after ${closeWatch.elapsedMilliseconds} ms',
    );
    try {
      await _persistDigitalAnnotations();
    } catch (_) {
      // Never block the close on a persistence failure.
    }
    closeLog.debug(
      'Annotations saved after ${closeWatch.elapsedMilliseconds} ms',
    );
    // Remember the trigger setup panel state for the next launch.
    try {
      await _persistTriggerSettings();
    } catch (_) {
      // Never block the close on a persistence failure.
    }
    closeLog.debug(
      'Trigger settings saved after ${closeWatch.elapsedMilliseconds} ms',
    );
    // The generator outputs are deliberately left in their current state:
    // shutting them off here would also switch the channels off on the next
    // application start.
    closeLog.debug(
      'Closing the main window after ${closeWatch.elapsedMilliseconds} ms',
    );
    await windowManager.setPreventClose(false);
    await windowManager.close();
  }

  // =========================================================================
  // Build Method
  // =========================================================================

  @override
  Widget build(BuildContext context) {
    _scheduleVoiceInputVisibilityCheck();
    return Scaffold(
      body: Stack(
        children: [
          Column(
            children: [
              _buildTopBar(),
              Expanded(
                child: Stack(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Container(
                            margin: const EdgeInsets.all(24),
                            decoration: BoxDecoration(
                              color: AppColors.panelBackground,
                              border: Border.all(
                                color: AppColors.border,
                                width: 1.5,
                              ),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Stack(
                              children: [
                                Positioned.fill(
                                  child: Center(child: _buildMainContent()),
                                ),
                                // The floating Math Setup panel stays inside
                                // the waveform panel and can be dragged there.
                                if (_showMathPanel &&
                                    _waveformAcquired &&
                                    !_digitalAcquired &&
                                    _activePanel == ActivePanel.none &&
                                    _deviceParams != null)
                                  Positioned.fill(
                                    child: MathTraceFloatingPanel(
                                      controller: _mathTraceController,
                                      onSettingsChanged:
                                          _mathTraceController.updateSlot,
                                      initialOffset: _mathPanelOffset,
                                      onMoved: (offset) =>
                                          _mathPanelOffset = offset,
                                      onClose: () => _setState(
                                        () => _showMathPanel = false,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                        if (_digitalAcquired &&
                            _activePanel == ActivePanel.none)
                          DigitalControlPanel(
                            isOnline: _isOnline,
                            isAcquiring: _digitalController.isAcquiringDigital,
                            digitalEnabled: _digitalController.digitalEnabled,
                            channelVisible: _digitalController.channelVisible,
                            channelHasData: [
                              for (final trace in _digitalController.traces)
                                trace != null,
                            ],
                            lowThreshold: _digitalController.lowThreshold,
                            highThreshold: _digitalController.highThreshold,
                            lastError: _digitalController.lastError,
                            display: _digitalController.display,
                            timebase: _digitalController.tdDiv,
                            onTimebaseStepUp: () =>
                                unawaited(_stepDigitalTimebase(1)),
                            onTimebaseStepDown: () =>
                                unawaited(_stepDigitalTimebase(-1)),
                            onDigitalEnabledChanged: _setDigitalEnabled,
                            onChannelChanged: _setDigitalChannelVisible,
                            onChannelGroupChanged:
                                _setDigitalChannelGroupVisible,
                            analogChannelCount:
                                _digitalController.analogChannelCount,
                            analogChannelVisible:
                                _digitalController.analogChannelVisible,
                            analogChannelHasData: [
                              for (final trace
                                  in _digitalController.analogTraces)
                                trace != null,
                            ],
                            digitalChannelsAvailable:
                                _digitalController.digitalChannelsAvailable,
                            onAnalogChannelChanged: _setAnalogChannelVisible,
                            onAnalogChannelGroupChanged:
                                _setAnalogChannelGroupVisible,
                            onLogicFamilyChanged: _setDigitalLogicFamily,
                            onCustomThresholdChanged:
                                _setDigitalCustomThreshold,
                            onBusEnabledChanged: _setDigitalBusEnabled,
                            onBusFormatChanged: _setDigitalBusFormat,
                            decodeSettings: _digitalController.decodeSettings,
                            protocolDetection:
                                _digitalController.protocolDetection,
                            decodeResult: _digitalController.protocolDecode,
                            decodeSearchQuery: _digitalDecodeSearchQuery,
                            decodeSearchHitCount:
                                _digitalDecodeSearch?.count ?? 0,
                            onDecodeSearchChanged:
                                _onDigitalDecodeSearchChanged,
                            onExportDecode: _exportDigitalDecode,
                            onDecodeSettingsChanged:
                                _onDigitalDecodeSettingsChanged,
                            onDetectNow: _detectDigitalProtocolNow,
                            onUseDetectedAssignment:
                                _useDetectedDigitalAssignment,
                            onOpenTriggerSetup: () =>
                                unawaited(_openTriggerSetup()),
                            canAddMarker:
                                _digitalMarkers.length < _maxDigitalMarkers,
                            onAddMarker: _addDigitalMarker,
                            onResetView: _hasDigitalResetTarget
                                ? _resetDigitalView
                                : null,
                            headerAction: _buildDigitalAiButton(),
                            zoomFactor: _zoomState.zoomFactor,
                            maxZoom: DigitalChart.maxZoom,
                            onZoomOut: _digitalZoomOut,
                            onZoomIn: _digitalZoomIn,
                            onZoomReset: _digitalZoomReset,
                          )
                        else if (_waveformAcquired &&
                            _activePanel == ActivePanel.none &&
                            _deviceParams != null)
                          DeviceParametersPanel(
                            params: _deviceParams!,
                            acquisitionSummary: _acquisitionSummary,
                            onOpenAcquisitionSettings: _openAcquisitionSettings,
                            onOpenChannelSettings: _openChannelSettings,
                            historyCount: _waveformHistory.count,
                            historyBytes: _waveformHistory.totalBytes,
                            historyPlaybackLabel: _historyPlaybackLabel,
                            onOpenHistory: _openWaveformHistory,
                            onOpenTriggerSetup: () =>
                                unawaited(_openTriggerSetup()),
                            markers: _analogMarkers,
                            onAddMarker: _addAnalogMarker,
                            onEditMarker: (index) =>
                                unawaited(_editAnalogMarker(index)),
                            onDeleteMarker: _deleteAnalogMarker,
                            onClearMarkers: _clearAnalogMarkers,
                            ch1Enabled: _ch1Enabled,
                            ch2Enabled: _ch2Enabled,
                            ch3Enabled: _ch3Enabled,
                            ch4Enabled: _ch4Enabled,
                            channelCount: _numChannels,
                            isOnline: _isOnline,
                            cursorsXEnabled: _activeCursorState.cursorsXEnabled,
                            cursorsYEnabled: _activeCursorState.cursorsYEnabled,
                            zoomFactor: _activeZoomFactor,
                            maxZoom: _activeMaxZoom,
                            onZoomOut: _activeZoomOut,
                            onZoomIn: _activeZoomIn,
                            onZoomReset: _activeZoomReset,
                            onChannelToggle: _onDeviceParamChannelToggle,
                            onCursorXToggled: _onActiveCursorXToggled,
                            onCursorYToggled: _onActiveCursorYToggled,
                            refVisible: _refVisible,
                            refLabel: _refFileName != null ? 'REF' : null,
                            referenceTimingNote: _referenceTimingNote,
                            onLoadReference: _loadReferenceWaveform,
                            onRefToggled: _onRefToggled,
                            refMoving: _refMoving,
                            onRefMovingToggled: _onRefMovingToggled,
                            refOffset: _refOffset,
                            onRefReset: _onRefReset,
                            diffAvailable: _refWaveform != null,
                            diffVisible: _diffVisible,
                            onDiffToggled: _onDiffToggled,
                            comparison: _comparison,
                            onUseCurrentAsReference: _hasCurrentWaveform()
                                ? _useCurrentWaveformAsReference
                                : null,
                            mathTraces: _mathStatuses(),
                            onOpenMath: _toggleMathPanel,
                            onMathTraceToggled: _onMathTraceToggled,
                            histogram: _histogramSettings,
                            histogramResult: _histogramResult,
                            onHistogramSettingsChanged:
                                _onHistogramSettingsChanged,
                            onOpenAi: _toggleWaveformAi,
                            timeDomainSelected:
                                _effectiveWaveformViewMode ==
                                _WaveformViewMode.time,
                            spectrumSelected:
                                _effectiveWaveformViewMode ==
                                _WaveformViewMode.spectrum,
                            spectrumAvailable: _hasEnoughSpectrumData,
                            onTimeDomainPressed: () =>
                                _setWaveformViewMode(_WaveformViewMode.time),
                            onSpectrumPressed: () => _setWaveformViewMode(
                              _WaveformViewMode.spectrum,
                            ),
                          ),
                      ],
                    ),
                    if (_waveformAcquired && _activePanel == ActivePanel.none)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 280),
                        curve: Curves.easeInOutCubic,
                        top: 24,
                        bottom: 24,
                        width: _waveformAiPanelWidth,
                        right: _showWaveformAi
                            ? 24
                            : -_waveformAiPanelWidth - 24,
                        child: IgnorePointer(
                          ignoring: !_showWaveformAi,
                          child: WaveformAiPanel(
                            controller: _waveformChatController,
                            onClose: _closeWaveformAi,
                            voiceInput: _voiceInputService,
                          ),
                        ),
                      ),
                    if (_digitalAcquired && _activePanel == ActivePanel.none)
                      Positioned.fill(
                        child: DigitalPanelChatOverlay(
                          controller: _digitalPanelChatController,
                          aiSettings: _aiSettings,
                          vxi11Host: _ipAddress,
                          instrumentDeviceContext: _sdsDeviceContext,
                          voiceInput: _voiceInputService,
                        ),
                      ),
                  ],
                ),
              ),
              _buildStatusBar(),
            ],
          ),
          if (_showSettings) _buildSettingsPanel(),
          if (_showDisplayAdjust) ...[
            // Clicking outside the floating panel cancels the adjustment.
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _cancelDisplayAdjust,
                onSecondaryTap: _cancelDisplayAdjust,
              ),
            ),
            _buildDisplayAdjustPanel(),
          ],
        ],
      ),
    );
  }

  // =========================================================================
  // Listener-Identity Helpers
  // =========================================================================

  // Registered and removed by identity (HardwareKeyboard / ChangeNotifier).
  // These stay real instance methods: extension tear-offs are not equal
  // across expressions, so removeListener/removeHandler would not match.

  /// Reacts to the driver dropping the connection (generator switched off or
  /// unplugged) and resumes discovery so the UI can recover.
  void _onSigGenServiceChanged() {
    final service = _sigGenService;
    if (service == null || !mounted) return;
    if (service.isConnected) return;
    if (!_sigGenDetected || _bodeIsRunning) return;
    setState(() => _sigGenDetected = false);
    _sigGenDetector?.start();
  }

  /// Global shortcut: the configured combination opens or focuses the signal
  /// generator window, and the screenshot shortcut captures the visible
  /// diagram panel.
  ///
  /// The shortcut is intentionally not exposed as a toolbar button.
  bool _onGlobalKeyEvent(KeyEvent event) {
    if (_keyboardShortcutDialogOpen) return false;
    if (_handleCalculatorShortcut(event)) return true;
    if (_handleSignalGeneratorShortcut(event)) return true;
    return _handleScreenshotShortcut(event);
  }
}
