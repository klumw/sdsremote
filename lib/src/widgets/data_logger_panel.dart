/// Main Data Logger panel widget.
///
/// Combines the XY plot, configuration dialog, and control buttons into
/// a single panel that fits into the center area of the main window
/// (replacing the waveform display while the Data Logger is active).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

import '../data_logger/data_logger_alarms.dart';
import '../data_logger/data_logger_models.dart';
import '../data_logger/data_logger_service.dart';
import '../data_logger/data_logger_statistics.dart';
import '../data_logger/data_logger_viewport.dart';
import 'animated_sync_icon.dart';
import 'data_logger_plot.dart';
import 'data_logger_dialog.dart';
import 'section_frame.dart';
import 'zoom_section.dart';
import 'report_viewer_button.dart';
import '../app/pdf_report_store.dart';
import '../instrument/dart_vxi11.dart';

/// Accent color for the Gain (dB) measurement, matching the plot line color.
const Color _gainColor = Color(0xFF00E5FF);

/// One clickable measurement chip in the Data Logger legend.
typedef _LegendChipSpec = ({String label, String id, Color color});

/// The main Data Logger panel widget.
///
/// Manages the logger lifecycle: idle → configuring → running → stopped.
/// Shows the XY plot during and after recording, and manages the
/// configuration dialog and control buttons.
class DataLoggerPanel extends StatefulWidget {
  /// Async function to obtain a connected instrument for SCPI queries.
  final Future<Vxi11Instrument?> Function() getInstrument;

  /// Whether the device is currently online.
  final bool isOnline;

  /// Analog channel count of the connected instrument (2 or 4).
  final int channelCount;

  /// Device name written into the live recording CSV header.
  final String deviceName;

  /// Called when the panel should be closed.
  final VoidCallback onClose;

  /// Called when the running status changes (true = recording, false = not).
  final ValueChanged<bool>? onRunningChanged;

  /// Called when the panel is being closed, with the current state
  /// so it can be preserved and restored on reopen.
  final void Function(
    List<DataLoggerPoint> points,
    DataLoggerConfig? config,
    DataLoggerStatus status,
    Set<String> hiddenLines,
  )?
  onSaveState;

  /// Called when the service is created so the parent can stop it
  /// when switching panels.
  final ValueChanged<DataLoggerService>? onServiceCreated;

  /// Called when recording finishes with the final points and config.
  /// Fires both on manual stop and when the configured duration elapses.
  final void Function(List<DataLoggerPoint> points, DataLoggerConfig? config)?
  onRecordingFinished;

  /// Saved state to restore after panel is reopened.
  final List<DataLoggerPoint>? savedPoints;
  final DataLoggerConfig? savedConfig;
  final DataLoggerStatus? savedStatus;
  final Set<String>? savedHiddenLines;

  /// GlobalKey for the plot area's RepaintBoundary, used to capture
  /// the chart as an image for PDF report generation.
  final GlobalKey? plotKey;

  /// Awaited before the periodic sampling starts.
  ///
  /// The home page uses it to grant the Data Logger exclusive access to the
  /// instrument through the acquisition worker queue, so no waveform or
  /// digital acquisition interleaves with the measurement queries.
  final Future<void> Function()? beforeStart;

  const DataLoggerPanel({
    super.key,
    required this.getInstrument,
    required this.isOnline,
    this.channelCount = 2,
    this.deviceName = 'Oscilloscope',
    required this.onClose,
    this.plotKey,
    this.onRunningChanged,
    this.onSaveState,
    this.onServiceCreated,
    this.onRecordingFinished,
    this.beforeStart,
    this.savedPoints,
    this.savedConfig,
    this.savedStatus,
    this.savedHiddenLines,
  });

  @override
  State<DataLoggerPanel> createState() => _DataLoggerPanelState();
}

class _DataLoggerPanelState extends State<DataLoggerPanel>
    with SingleTickerProviderStateMixin {
  // ---------- State ----------
  DataLoggerStatus _status = DataLoggerStatus.idle;

  /// Incremented for every deferred start; an older deferred start whose
  /// generation no longer matches is dropped.
  int _startGeneration = 0;
  DataLoggerConfig? _config;
  List<DataLoggerPoint> _points = [];
  DataLoggerService? _service;
  StreamSubscription<DataLoggerPoint>? _subscription;
  StreamSubscription<DataLoggerAlarmEvent>? _alarmSubscription;
  List<DataLoggerAlarmEvent> _alarmEvents = [];
  int _elapsedSeconds = 0;
  Set<String> _hiddenLines = {};
  double? _hoveredTime;
  double _hoverX = 0;
  double _hoverY = 0;

  // Timing integrity shown in the status section. The values are maintained
  // from the emitted points so they survive after the service stops.
  int _jitterWarningSamples = 0;
  double _maxJitterSeconds = 0;
  String? _recordingFileName;
  String? _recordingWriteError;

  /// Horizontal zoom/pan window of the chart. Zooming is available for
  /// completed recordings with more than 50 samples.
  DataLoggerViewport _viewport = const DataLoggerViewport();

  // Collapsible detail sections; both start hidden and are toggled from
  // the action rows in the side panel.
  bool _showAlarmsPanel = false;
  bool _showDeltasPanel = false;

  /// Whether the recording produced an alarm worth showing in the panel.
  bool get _hasAlarms =>
      _alarmEvents.isNotEmpty ||
      (_points.isNotEmpty && _points.last.activeAlarms.isNotEmpty);

  void _toggleAlarmsPanel() {
    setState(() {
      _showAlarmsPanel = !_showAlarmsPanel;
    });
  }

  void _toggleDeltasPanel() {
    setState(() {
      _showDeltasPanel = !_showDeltasPanel;
    });
  }

  // ---------- Animation for running indicator ----------
  late final AnimationController _pulseController;

  @override
  void initState() {
    super.initState();
    _pulseController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    // Restore saved state if available (panel was reopened)
    if (widget.savedPoints != null) {
      _points = List<DataLoggerPoint>.of(widget.savedPoints!);
    }
    if (widget.savedConfig != null) {
      _config = widget.savedConfig;
    } else {
      _config = const DataLoggerConfig();
    }
    _config = _sanitizeConfig(_config!);
    // Restored recordings keep their timing information in the points, so a
    // jitter warning is still visible when the panel is reopened.
    _recomputeTimingWarning();
    // Restored recordings replay their alarm events from the stored samples
    // and rules; the live stream only feeds a running session.
    if (_points.isNotEmpty && _config!.hasActiveAlarms) {
      _alarmEvents = dataLoggerAlarmEvents(config: _config!, points: _points);
    }
    if (widget.savedStatus != null) {
      _status = widget.savedStatus!;
    } else {
      _status = DataLoggerStatus.configuring;
    }
    if (widget.savedHiddenLines != null) {
      _hiddenLines = Set<String>.of(widget.savedHiddenLines!);
    }

    // Query probe dividers early so the setup dialog shows real values.
    if (_status == DataLoggerStatus.configuring) {
      _queryProbeDividersEarly();
    }
  }

  @override
  void dispose() {
    // Stop recording but preserve data for when panel reopens.
    // Detect if we were stopped externally (e.g. panel switched away):
    // the service is no longer running but our status still says "running".
    final wasRunning = _service != null && _service!.isRunning;
    if (wasRunning) {
      _service?.stop();
    }
    _subscription?.cancel();
    _alarmSubscription?.cancel();
    _service?.dispose();
    _service = null;
    _pulseController.dispose();
    // If the status is "running" but the service wasn't actually running
    // (stopped externally via _stopDataLoggerIfRunning), correct it.
    if (_status == DataLoggerStatus.running && !wasRunning) {
      _status = DataLoggerStatus.stopped;
    }
    // Notify parent to save current state before panel is destroyed
    widget.onSaveState?.call(_points, _config, _status, _hiddenLines);
    super.dispose();
  }

  // ---------- Service Management ----------

  void _ensureService() {
    if (_service != null) return;
    _service = DataLoggerService(
      widget.getInstrument,
      deviceName: widget.deviceName,
    );
    _subscription = _service!.pointStream.listen(_onDataPoint);
    _alarmSubscription = _service!.alarmStream.listen(_onAlarmEvent);
    widget.onServiceCreated?.call(_service!);
    // Listen for probe divider updates from the service so we can
    // propagate them to _config and rebuild the dialog with real values.
    _service!.onProbeDividersUpdated = () {
      if (_service?.config != null && mounted) {
        setState(() {
          _config = _service!.config;
        });
      }
    };
  }

  /// Query probe divider values from the instrument while still in the
  /// configuring phase, so the setup dialog can display the actual probe
  /// attenuation factors before recording starts.
  Future<void> _queryProbeDividersEarly() async {
    if (_config == null) return;
    // Only query the channels that have any measurement enabled.
    final enabled = <int, bool>{
      1: _config!.ch1Enabled,
      2: _config!.ch2Enabled,
      3: _config!.ch3Enabled,
      4: _config!.ch4Enabled,
    };
    if (!enabled.values.any((value) => value)) return;

    try {
      final instr = await widget.getInstrument();
      if (instr == null) return;
      final dividers = <int, double>{};
      for (final entry in enabled.entries) {
        if (!entry.value) continue;
        final resp = (await instr.queryString('C${entry.key}:ATTN?')).trim();
        final m = RegExp(
          r'[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?',
        ).allMatches(resp).toList();
        if (m.isEmpty) continue;
        final value = double.tryParse(m.last.group(0)!);
        if (value != null && value > 0) dividers[entry.key] = value;
      }
      if (dividers.isNotEmpty) {
        setState(() {
          _config = _config!.copyWith(
            probeDividerCh1: dividers[1] ?? _config!.probeDividerCh1,
            probeDividerCh2: dividers[2] ?? _config!.probeDividerCh2,
            probeDividerCh3: dividers[3] ?? _config!.probeDividerCh3,
            probeDividerCh4: dividers[4] ?? _config!.probeDividerCh4,
          );
        });
      }
    } catch (_) {
      // Probe query is best-effort; silently ignore failures.
    }
  }

  /// Recomputes the timing-jitter counters from the stored [points].
  ///
  /// Used when a restored recording is loaded; live samples update the
  /// counters incrementally in [_recordTimingWarning].
  void _recomputeTimingWarning() {
    final threshold = dataLoggerJitterWarningThresholdSeconds(
      _config?.intervalSeconds ?? 10,
    );
    var samples = 0;
    var maxJitter = 0.0;
    for (final point in _points) {
      final jitter = point.jitterSeconds;
      if (jitter == null || jitter.abs() <= threshold) continue;
      samples++;
      if (jitter.abs() > maxJitter.abs()) maxJitter = jitter;
    }
    _jitterWarningSamples = samples;
    _maxJitterSeconds = maxJitter;
  }

  /// Adds one sample to the timing-jitter counters when it exceeded the
  /// warning threshold.
  void _recordTimingWarning(DataLoggerPoint point) {
    final jitter = point.jitterSeconds;
    if (jitter == null) return;
    final threshold = dataLoggerJitterWarningThresholdSeconds(
      _config?.intervalSeconds ?? 10,
    );
    if (jitter.abs() <= threshold) return;
    _jitterWarningSamples++;
    if (jitter.abs() > _maxJitterSeconds.abs()) {
      _maxJitterSeconds = jitter;
    }
  }

  void _onDataPoint(DataLoggerPoint point) {
    if (!mounted) return;
    setState(() {
      // Create a new list reference so CustomPainter's shouldRepaint
      // detects the change via != operator.
      _points = [..._points, point];
      _recordTimingWarning(point);
      _elapsedSeconds = point.elapsedSeconds.round();
      _recordingFileName = _service?.recordingFileName;
      _recordingWriteError = _service?.recordingWriteError;
      if (_service != null && !_service!.isRunning) {
        _status = DataLoggerStatus.stopped;
        _pulseController.stop();
        widget.onRunningChanged?.call(false);
        // Notify parent that recording finished with final data
        widget.onRecordingFinished?.call(_points, _config);
      }
    });
  }

  void _onAlarmEvent(DataLoggerAlarmEvent event) {
    if (!mounted) return;
    setState(() {
      _alarmEvents = [..._alarmEvents, event];
    });
  }

  // ---------- Callbacks ----------

  /// Clears CH3/CH4 selections when the connected instrument only has two
  /// channels, e.g. when a saved configuration from a four-channel scope is
  /// restored on a two-channel scope.
  DataLoggerConfig _sanitizeConfig(DataLoggerConfig config) {
    if (widget.channelCount >= 4) return config;
    return config.copyWith(
      ch3VppEnabled: false,
      ch3MeanEnabled: false,
      ch3RmsEnabled: false,
      ch3DutyEnabled: false,
      ch3FreqEnabled: false,
      ch4VppEnabled: false,
      ch4MeanEnabled: false,
      ch4RmsEnabled: false,
      ch4DutyEnabled: false,
      ch4FreqEnabled: false,
    );
  }

  void _onConfigChanged(DataLoggerConfig config) {
    setState(() {
      _config = _sanitizeConfig(config);
    });
  }

  void _onStart() {
    if (_config == null) return;
    _ensureService();
    // First update the UI to show "Running" state immediately,
    // then start the SCPI work on the next frame so the button
    // doesn't feel unresponsive.
    setState(() {
      _points.clear();
      _alarmEvents.clear();
      _elapsedSeconds = 0;
      _jitterWarningSamples = 0;
      _maxJitterSeconds = 0;
      _recordingFileName = null;
      _recordingWriteError = null;
      _showAlarmsPanel = false;
      _showDeltasPanel = false;
      _viewport = const DataLoggerViewport();
      _status = DataLoggerStatus.running;
    });
    _pulseController.repeat();
    widget.onRunningChanged?.call(true);
    // Defer SCPI start to after the current frame has been painted, so the
    // button reacts immediately while the worker queue grants the
    // instrument.
    _startServiceWhenReady();
  }

  void _onStop() {
    _startGeneration++;
    _service?.stop();
    _pulseController.stop();
    widget.onRunningChanged?.call(false);
    setState(() {
      _status = DataLoggerStatus.stopped;
    });
  }

  void _onNew() {
    _startGeneration++;
    _service?.stop();
    _service?.dispose();
    _service = null;
    _subscription?.cancel();
    _subscription = null;
    _pulseController.stop();
    widget.onRunningChanged?.call(false);
    setState(() {
      _points.clear();
      _alarmEvents.clear();
      _elapsedSeconds = 0;
      _jitterWarningSamples = 0;
      _maxJitterSeconds = 0;
      _recordingFileName = null;
      _recordingWriteError = null;
      _showAlarmsPanel = false;
      _showDeltasPanel = false;
      _viewport = const DataLoggerViewport();
      _status = DataLoggerStatus.configuring;
      // Keep _config as-is so the form shows previously entered values
    });
    // Re-query probe dividers for the new configuration session.
    _queryProbeDividersEarly();
  }

  void _onRestart() {
    if (_config == null) return;
    _ensureService();
    setState(() {
      _points.clear();
      _alarmEvents.clear();
      _elapsedSeconds = 0;
      _jitterWarningSamples = 0;
      _maxJitterSeconds = 0;
      _recordingFileName = null;
      _recordingWriteError = null;
      _showAlarmsPanel = false;
      _showDeltasPanel = false;
      _viewport = const DataLoggerViewport();
      _status = DataLoggerStatus.running;
    });
    _pulseController.repeat();
    widget.onRunningChanged?.call(true);
    _startServiceWhenReady();
  }

  /// Starts the periodic sampling after the worker queue granted exclusive
  /// instrument access.
  ///
  /// A generation counter invalidates a deferred start when the user stops or
  /// restarts the recorder before the queue granted the session.
  void _startServiceWhenReady() {
    final generation = ++_startGeneration;
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      if (!mounted ||
          _status != DataLoggerStatus.running ||
          generation != _startGeneration) {
        return;
      }
      try {
        await widget.beforeStart?.call();
      } catch (e) {
        widget.onRunningChanged?.call(false);
        if (!mounted) return;
        setState(() {
          _status = DataLoggerStatus.stopped;
        });
        return;
      }
      if (!mounted ||
          _status != DataLoggerStatus.running ||
          generation != _startGeneration) {
        return;
      }
      final service = _service;
      final config = _config;
      if (service == null || config == null) return;
      service.start(config);
    });
  }

  // ---------- Build ----------

  @override
  Widget build(BuildContext context) {
    final showChart = _status != DataLoggerStatus.configuring;
    return Container(
      width: showChart ? double.infinity : 700,
      height: showChart ? double.infinity : null,
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        // When configuring (plot hidden), shrink-wrap to fit the header +
        // config dialog. Otherwise the chart fills the available space.
        mainAxisSize: showChart ? MainAxisSize.max : MainAxisSize.min,
        children: [
          // ---- Header ----
          _buildHeader(),

          // ---- Chart window: plot on the left, tools on the right ----
          if (showChart)
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _buildChartArea()),
                  _buildSidePanel(),
                ],
              ),
            )
          // ---- Configuration window (unchanged) ----
          else
            Flexible(
              child: SingleChildScrollView(child: _buildConfigSection()),
            ),
        ],
      ),
    );
  }

  /// The chart with the optional description banner above it.
  ///
  /// The RepaintBoundary wraps only the chart, so report captures stay free
  /// of the side panel.
  Widget _buildChartArea() {
    final hasDescription = _config?.description.isNotEmpty ?? false;
    return Column(
      children: [
        // Description banner (outside RepaintBoundary, not captured)
        if (hasDescription)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(
              _config!.description,
              style: const TextStyle(
                color: Colors.cyanAccent,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        // The plot alone is captured for the PDF report.
        Expanded(
          child: RepaintBoundary(
            key: widget.plotKey,
            child: Padding(
              padding: EdgeInsets.fromLTRB(16, hasDescription ? 8 : 16, 16, 16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    children: [
                      DataLoggerPlot(
                        points: _points,
                        ch1VppEnabled: _config?.ch1VppEnabled ?? true,
                        ch1MeanEnabled: _config?.ch1MeanEnabled ?? false,
                        ch1RmsEnabled: _config?.ch1RmsEnabled ?? false,
                        ch1DutyEnabled: _config?.ch1DutyEnabled ?? false,
                        ch1FreqEnabled: _config?.ch1FreqEnabled ?? true,
                        ch2VppEnabled: _config?.ch2VppEnabled ?? false,
                        ch2MeanEnabled: _config?.ch2MeanEnabled ?? false,
                        ch2RmsEnabled: _config?.ch2RmsEnabled ?? false,
                        ch2DutyEnabled: _config?.ch2DutyEnabled ?? false,
                        ch2FreqEnabled: _config?.ch2FreqEnabled ?? false,
                        ch3VppEnabled: _config?.ch3VppEnabled ?? false,
                        ch3MeanEnabled: _config?.ch3MeanEnabled ?? false,
                        ch3RmsEnabled: _config?.ch3RmsEnabled ?? false,
                        ch3DutyEnabled: _config?.ch3DutyEnabled ?? false,
                        ch3FreqEnabled: _config?.ch3FreqEnabled ?? false,
                        ch4VppEnabled: _config?.ch4VppEnabled ?? false,
                        ch4MeanEnabled: _config?.ch4MeanEnabled ?? false,
                        ch4RmsEnabled: _config?.ch4RmsEnabled ?? false,
                        ch4DutyEnabled: _config?.ch4DutyEnabled ?? false,
                        ch4FreqEnabled: _config?.ch4FreqEnabled ?? false,
                        gainDbEnabled: _config?.gainDbEnabled ?? false,
                        status: _status,
                        totalDurationSeconds:
                            (_config?.durationMinutes ?? 1) * 60.0,
                        hiddenLines: _hiddenLines,
                        alarmRules: _config?.alarmRules ?? const {},
                        alarmEvents: _alarmEvents,
                        onToggleLine: (id) {
                          setState(() {
                            if (_hiddenLines.contains(id)) {
                              _hiddenLines.remove(id);
                            } else {
                              _hiddenLines.add(id);
                            }
                          });
                        },
                        onHover: (time, localX, localY) {
                          setState(() {
                            _hoveredTime = time < 0 ? null : time;
                            _hoverX = localX;
                            _hoverY = localY;
                          });
                        },
                        viewport: _viewport,
                        maxZoom: _chartMaxZoom,
                        onViewportChanged: _showChartZoom
                            ? (next) => setState(() => _viewport = next)
                            : null,
                      ),
                      if (_hoveredTime != null && _points.isNotEmpty)
                        _buildHoverTooltip(
                          tooltipAreaWidth: constraints.maxWidth,
                          tooltipAreaHeight: constraints.maxHeight,
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Whether the recorded points reached the configured duration.
  ///
  /// A manual stop before the duration leaves a partial recording; it must
  /// not be presented as complete.
  bool get _isRecordingComplete {
    if (_points.isEmpty) return false;
    final configuredSeconds = (_config?.durationMinutes ?? 0) * 60.0;
    return _points.last.elapsedSeconds + 1e-9 >= configuredSeconds;
  }

  /// Whether the Zoom group is available: a completed recording with more
  /// than 50 samples, so there is enough data to zoom into individual points.
  bool get _showChartZoom =>
      _status == DataLoggerStatus.stopped && _points.length > 50;

  /// Zoom limit derived from the number of recorded samples.
  double get _chartMaxZoom =>
      DataLoggerViewport.maxZoomForPointCount(_points.length);

  void _chartZoomIn() {
    final maxZoom = _chartMaxZoom;
    setState(() {
      _viewport = _viewport.zoomBy(2, maxZoom);
    });
  }

  void _chartZoomOut() {
    final maxZoom = _chartMaxZoom;
    setState(() {
      _viewport = _viewport.zoomBy(0.5, maxZoom);
    });
  }

  void _chartZoomReset() {
    if (!_viewport.isZoomed) return;
    setState(() {
      _viewport = const DataLoggerViewport();
    });
  }

  /// Right-hand side panel of the chart window.
  ///
  /// The panel has no title of its own and follows the Wave Tools panel's
  /// container style; its groups use [SectionFrame].
  Widget _buildSidePanel() {
    return Container(
      width: 300,
      margin: const EdgeInsets.fromLTRB(0, 16, 16, 16),
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildStatusSection(),
            const SizedBox(height: 16),
            _buildLegendSection(),
            const SizedBox(height: 16),
            _buildActionsSection(),
            if (_showAlarmsPanel) ...[
              const SizedBox(height: 16),
              _buildAlarmsSection(),
            ],
            if (_showDeltasPanel && _status == DataLoggerStatus.stopped) ...[
              const SizedBox(height: 16),
              _buildDeltasSection(),
            ],
            if (_showChartZoom) ...[
              const SizedBox(height: 16),
              ZoomSection(
                zoomFactor: _viewport.zoom,
                maxZoom: _chartMaxZoom,
                onZoomOut: _chartZoomOut,
                onZoomIn: _chartZoomIn,
                onZoomReset: _chartZoomReset,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// Recording progress and point counts in the side panel.
  Widget _buildStatusSection() {
    final running = _status == DataLoggerStatus.running;
    final complete = !running && _isRecordingComplete;
    final statusColor = running || complete
        ? Colors.greenAccent
        : Colors.orangeAccent;
    final totalPoints = _config?.totalPoints ?? 0;
    final interval = _config?.intervalSeconds ?? 0;
    final remaining = totalPoints > 0
        ? (totalPoints - _points.length) * interval
        : 0;
    return SectionFrame(
      title: 'Status',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Vertical distance from the frame's top line to the first row.
          const SizedBox(height: 10),
          Row(
            children: [
              if (running)
                const AnimatedSyncIcon(size: 16, color: Colors.greenAccent)
              else
                Icon(
                  complete ? Icons.check_circle : Icons.stop_circle,
                  size: 16,
                  color: statusColor,
                ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  running
                      ? 'Recording...'
                      : complete
                      ? 'Recording Complete'
                      : 'Recording Stopped',
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildParamRow(
            'Data Points',
            running ? '${_points.length} / $totalPoints' : '${_points.length}',
          ),
          _buildParamRow('Elapsed', _fmtDuration(_elapsedSeconds)),
          if (running && remaining > 0)
            _buildParamRow('Remaining', _fmtDuration(remaining)),
          if (_recordingFileName != null) ...[
            const SizedBox(height: 4),
            _buildParamRow('File', _recordingFileName!),
          ],
          if (_recordingWriteError != null) ...[
            const SizedBox(height: 8),
            _buildStatusWarning(
              Icons.error_outline,
              'Disk write failed. Samples remain in memory only.',
              Colors.redAccent,
            ),
          ] else if (_jitterWarningSamples > 0) ...[
            const SizedBox(height: 8),
            _buildStatusWarning(
              Icons.warning_amber_rounded,
              'Timing jitter: $_jitterWarningSamples '
              '${_jitterWarningSamples == 1 ? 'sample' : 'samples'} outside '
              '±${dataLoggerJitterWarningThresholdSeconds(_config?.intervalSeconds ?? 10).toStringAsFixed(1)} s '
              '(max ${_maxJitterSeconds.abs().toStringAsFixed(1)} s).',
              Colors.orangeAccent,
            ),
          ],
        ],
      ),
    );
  }

  /// Legend section with the clickable measurement toggles.
  Widget _buildLegendSection() {
    return SectionFrame(
      title: 'Legend',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [const SizedBox(height: 10), _buildMeasurementChips()],
      ),
    );
  }

  /// Recording actions in a borderless button group.
  Widget _buildActionsSection() {
    final running = _status == DataLoggerStatus.running;
    final rows = <Widget>[
      if (running)
        _buildActionRow(
          icon: Icons.stop,
          label: 'Stop',
          accentColor: Colors.redAccent,
          onTap: _onStop,
        )
      else
        _buildActionRow(
          icon: Icons.add_circle_outline,
          label: 'New Recording',
          accentColor: Colors.cyanAccent,
          onTap: _onNew,
        ),
      if (!running) _buildDeltasRow(),
      if (_hasAlarms)
        _buildActionRow(
          icon: Icons.warning_amber_rounded,
          label: 'Alarms',
          accentColor: Colors.redAccent,
          highlighted: _showAlarmsPanel,
          onTap: _toggleAlarmsPanel,
        ),
    ];
    return SectionFrame(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            rows[i],
          ],
        ],
      ),
    );
  }

  /// The Deltas toggle, styled exactly like the Wave Tools panel's
  /// 'Math Setup' action row in `osci_device_params_panel.dart`.
  Widget _buildDeltasRow() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: _toggleDeltasPanel,
        borderRadius: BorderRadius.circular(8),
        child: const Padding(
          padding: EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.trending_up, size: 16, color: Color(0xB4FFFFFF)),
              SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Deltas',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A full-width action row styled after the Wave Tools panel's actions.
  ///
  /// [highlighted] marks a toggle whose section is currently open.
  Widget _buildActionRow({
    required IconData icon,
    required String label,
    required Color accentColor,
    required VoidCallback onTap,
    bool highlighted = false,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: highlighted
            ? accentColor.withValues(alpha: 0.15)
            : const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(
          color: highlighted
              ? accentColor.withValues(alpha: 0.8)
              : const Color(0xFF475569),
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: accentColor),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: highlighted ? Colors.white : accentColor,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// A label/value row in the side panel, matching the Wave Tools rows.
  Widget _buildParamRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// A compact warning line in the status section.
  Widget _buildStatusWarning(IconData icon, String text, Color color) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(
          child: Text(text, style: TextStyle(color: color, fontSize: 10)),
        ),
      ],
    );
  }

  /// Formats a duration in seconds as h/min/s, e.g. "1h 5min" or "2min 30s".
  String _fmtDuration(int totalSeconds) {
    final h = totalSeconds ~/ 3600;
    final m = (totalSeconds % 3600) ~/ 60;
    final s = totalSeconds % 60;
    if (h > 0) return '${h}h ${m}min';
    if (m > 0) return '${m}min ${s}s';
    return '${s}s';
  }

  /// Formats a sample time with second resolution for the cursor readout.
  ///
  /// Recording intervals are 10–60 s, so the readout must always show the
  /// seconds; rounding to minutes would collapse several samples into the
  /// same label.
  String _fmtSampleTime(double seconds) {
    final total = seconds.round();
    final h = total ~/ 3600;
    final m = (total % 3600) ~/ 60;
    final s = total % 60;
    if (h > 0) return '${h}h ${m}min ${s}s';
    if (m > 0) return '${m}min ${s}s';
    return '${s}s';
  }

  /// Tooltip overlay showing data values at the hovered time position.
  ///
  /// The readout snaps to the measurement point closest to the cursor, so
  /// every recorded sample can be inspected individually.
  Widget _buildHoverTooltip({
    required double tooltipAreaWidth,
    required double tooltipAreaHeight,
  }) {
    final time = _hoveredTime!;
    // Pick the sample nearest to the cursor.
    DataLoggerPoint? nearest;
    var nearestDistance = double.infinity;
    for (final p in _points) {
      final distance = (p.elapsedSeconds - time).abs();
      if (distance < nearestDistance) {
        nearestDistance = distance;
        nearest = p;
      }
    }
    if (nearest == null) return const SizedBox.shrink();
    final rows = <Widget>[
      Text(
        't = ${_fmtSampleTime(nearest.elapsedSeconds)}',
        style: const TextStyle(color: Colors.white70, fontSize: 10),
      ),
    ];
    if (_config?.ch1VppEnabled == true) {
      if (!_hiddenLines.contains('ch1_vpp') && nearest.ch1Vpp != null) {
        rows.add(
          Text(
            'CH1 Vpp: ${nearest.ch1Vpp!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFFFFFF00), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch1MeanEnabled == true) {
      if (!_hiddenLines.contains('ch1_mean') && nearest.ch1Mean != null) {
        rows.add(
          Text(
            'CH1 Mean: ${nearest.ch1Mean!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFF00E676), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch1RmsEnabled == true) {
      if (!_hiddenLines.contains('ch1_rms') && nearest.ch1Rms != null) {
        rows.add(
          Text(
            'CH1 Rms: ${nearest.ch1Rms!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFF00E676), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch1DutyEnabled == true) {
      if (!_hiddenLines.contains('ch1_duty') && nearest.ch1Duty != null) {
        rows.add(
          Text(
            'CH1 Duty: ${nearest.ch1Duty!.toStringAsFixed(1)}%',
            style: const TextStyle(color: Color(0xFFFFFF00), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch1FreqEnabled == true) {
      if (!_hiddenLines.contains('ch1_freq') && nearest.ch1Freq != null) {
        rows.add(
          Text(
            'CH1 Freq: ${_fmtSi(nearest.ch1Freq!)}Hz',
            style: const TextStyle(color: Color(0xFFFFFF00), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch2VppEnabled == true) {
      if (!_hiddenLines.contains('ch2_vpp') && nearest.ch2Vpp != null) {
        rows.add(
          Text(
            'CH2 Vpp: ${nearest.ch2Vpp!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFFFF20FF), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch2MeanEnabled == true) {
      if (!_hiddenLines.contains('ch2_mean') && nearest.ch2Mean != null) {
        rows.add(
          Text(
            'CH2 Mean: ${nearest.ch2Mean!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFFFF5252), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch2RmsEnabled == true) {
      if (!_hiddenLines.contains('ch2_rms') && nearest.ch2Rms != null) {
        rows.add(
          Text(
            'CH2 Rms: ${nearest.ch2Rms!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFFFF5252), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch2DutyEnabled == true) {
      if (!_hiddenLines.contains('ch2_duty') && nearest.ch2Duty != null) {
        rows.add(
          Text(
            'CH2 Duty: ${nearest.ch2Duty!.toStringAsFixed(1)}%',
            style: const TextStyle(color: Color(0xFFFF20FF), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch2FreqEnabled == true) {
      if (!_hiddenLines.contains('ch2_freq') && nearest.ch2Freq != null) {
        rows.add(
          Text(
            'CH2 Freq: ${_fmtSi(nearest.ch2Freq!)}Hz',
            style: const TextStyle(color: Color(0xFFFF20FF), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch3VppEnabled == true) {
      if (!_hiddenLines.contains('ch3_vpp') && nearest.ch3Vpp != null) {
        rows.add(
          Text(
            'CH3 Vpp: ${nearest.ch3Vpp!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFF4FC3F7), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch3MeanEnabled == true) {
      if (!_hiddenLines.contains('ch3_mean') && nearest.ch3Mean != null) {
        rows.add(
          Text(
            'CH3 Mean: ${nearest.ch3Mean!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFF00B0FF), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch3RmsEnabled == true) {
      if (!_hiddenLines.contains('ch3_rms') && nearest.ch3Rms != null) {
        rows.add(
          Text(
            'CH3 Rms: ${nearest.ch3Rms!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFF00B0FF), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch3DutyEnabled == true) {
      if (!_hiddenLines.contains('ch3_duty') && nearest.ch3Duty != null) {
        rows.add(
          Text(
            'CH3 Duty: ${nearest.ch3Duty!.toStringAsFixed(1)}%',
            style: const TextStyle(color: Color(0xFF4FC3F7), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch3FreqEnabled == true) {
      if (!_hiddenLines.contains('ch3_freq') && nearest.ch3Freq != null) {
        rows.add(
          Text(
            'CH3 Freq: ${_fmtSi(nearest.ch3Freq!)}Hz',
            style: const TextStyle(color: Color(0xFF4FC3F7), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch4VppEnabled == true) {
      if (!_hiddenLines.contains('ch4_vpp') && nearest.ch4Vpp != null) {
        rows.add(
          Text(
            'CH4 Vpp: ${nearest.ch4Vpp!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFF66BB6A), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch4MeanEnabled == true) {
      if (!_hiddenLines.contains('ch4_mean') && nearest.ch4Mean != null) {
        rows.add(
          Text(
            'CH4 Mean: ${nearest.ch4Mean!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFFFFA726), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch4RmsEnabled == true) {
      if (!_hiddenLines.contains('ch4_rms') && nearest.ch4Rms != null) {
        rows.add(
          Text(
            'CH4 Rms: ${nearest.ch4Rms!.toStringAsFixed(3)}V',
            style: const TextStyle(color: Color(0xFFFFA726), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch4DutyEnabled == true) {
      if (!_hiddenLines.contains('ch4_duty') && nearest.ch4Duty != null) {
        rows.add(
          Text(
            'CH4 Duty: ${nearest.ch4Duty!.toStringAsFixed(1)}%',
            style: const TextStyle(color: Color(0xFF66BB6A), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.ch4FreqEnabled == true) {
      if (!_hiddenLines.contains('ch4_freq') && nearest.ch4Freq != null) {
        rows.add(
          Text(
            'CH4 Freq: ${_fmtSi(nearest.ch4Freq!)}Hz',
            style: const TextStyle(color: Color(0xFF66BB6A), fontSize: 11),
          ),
        );
      }
    }
    if (_config?.gainDbEnabled == true) {
      if (!_hiddenLines.contains('gain_db')) {
        // A silently missing row would hide that gain stopped being
        // measurable, so the popup says so where the value would be.
        rows.add(
          Text(
            'Gain: ${formatGainValue(nearest.gainDb)}',
            style: const TextStyle(color: _gainColor, fontSize: 11),
          ),
        );
      }
    }
    // Position tooltip near the cursor, clamped within the actual available area.
    // When cursor is past 50% of chart width, show tooltip to the left of cursor
    // to avoid overflowing off-screen.
    const tooltipH = 80.0;
    const tooltipW = 180.0;
    const tooltipGap = 10.0;
    final midX = tooltipAreaWidth * 0.5;
    // The tooltip is inside a Stack that covers the entire plot area.
    // _hoverX is the local coordinate within the plot area (including margins).
    // We want the tooltip to be relative to the cursor position within the plot.
    // When on the left, we want it to be at _hoverX + tooltipGap.
    // When on the right, we want it to be at _hoverX - tooltipW - tooltipGap.
    final left = _hoverX >= midX
        ? (_hoverX - tooltipW - tooltipGap + 60.0).clamp(
            0.0,
            tooltipAreaWidth - tooltipW,
          )
        : (_hoverX + tooltipGap).clamp(0.0, tooltipAreaWidth - tooltipW);
    final top = (_hoverY - tooltipH - 8).clamp(
      0.0,
      tooltipAreaHeight - tooltipH - 8,
    );
    return Positioned(
      left: left,
      top: top,
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xDD0A192F),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF475569)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: rows,
        ),
      ),
    );
  }

  String _fmtSi(double v) {
    final abs = v.abs();
    if (abs >= 1e6) return '${(v / 1e6).toStringAsFixed(2)}M';
    if (abs >= 1e3) return '${(v / 1e3).toStringAsFixed(2)}k';
    return v.toStringAsFixed(1);
  }

  /// Stack of clickable measurement chips to toggle individual plot lines.
  ///
  /// Chips are grouped per channel; each channel's probe divider label sits
  /// directly underneath its chips. Gain has no channel of its own, so when
  /// CH1/CH2 have no chips of their own, their probe labels are shown under
  /// the Gain chip that reads them. The groups stack vertically, separated by
  /// a thin divider, so the legend fits the side panel width.
  Widget _buildMeasurementChips() {
    final config = _config;
    if (config == null) return const SizedBox.shrink();

    Widget probeLabel(int channel) {
      final divider = switch (channel) {
        1 => config.probeDividerCh1,
        2 => config.probeDividerCh2,
        3 => config.probeDividerCh3,
        _ => config.probeDividerCh4,
      };
      return Text(
        'CH$channel-Probe: ${_fmtProbe(divider)}',
        style: TextStyle(
          color: _parameterColor('ch$channel'),
          fontSize: 9,
          fontWeight: FontWeight.bold,
        ),
      );
    }

    final groups = <Widget>[];

    void addGroup(List<Widget> chips, List<Widget> probeLabels) {
      if (chips.isEmpty && probeLabels.isEmpty) return;
      if (groups.isNotEmpty) {
        // Thin separator between the chip groups of different channels; the
        // height leaves 8 px above and below the 1 px line.
        groups.add(
          const Divider(color: Color(0xFF475569), height: 17, thickness: 1),
        );
      }
      groups.add(
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (chips.isNotEmpty)
              Wrap(spacing: 4, runSpacing: 4, children: chips),
            for (final label in probeLabels)
              Padding(
                padding: const EdgeInsets.only(left: 4, top: 2),
                child: label,
              ),
          ],
        ),
      );
    }

    final ch1Specs = <_LegendChipSpec>[
      if (config.ch1VppEnabled)
        (label: 'CH1 Vpp', id: 'ch1_vpp', color: const Color(0xFFFFFF00)),
      if (config.ch1MeanEnabled)
        (label: 'CH1 Mean', id: 'ch1_mean', color: const Color(0xFF00E676)),
      if (config.ch1RmsEnabled)
        (label: 'CH1 Rms', id: 'ch1_rms', color: const Color(0xFF00E676)),
      if (config.ch1DutyEnabled)
        (label: 'CH1 Duty', id: 'ch1_duty', color: const Color(0xFFFFFF00)),
      if (config.ch1FreqEnabled)
        (label: 'CH1 Freq', id: 'ch1_freq', color: const Color(0xFFFFFF00)),
    ];
    final ch2Specs = <_LegendChipSpec>[
      if (config.ch2VppEnabled)
        (label: 'CH2 Vpp', id: 'ch2_vpp', color: const Color(0xFFFF20FF)),
      if (config.ch2MeanEnabled)
        (label: 'CH2 Mean', id: 'ch2_mean', color: const Color(0xFFFF5252)),
      if (config.ch2RmsEnabled)
        (label: 'CH2 Rms', id: 'ch2_rms', color: const Color(0xFFFF5252)),
      if (config.ch2DutyEnabled)
        (label: 'CH2 Duty', id: 'ch2_duty', color: const Color(0xFFFF20FF)),
      if (config.ch2FreqEnabled)
        (label: 'CH2 Freq', id: 'ch2_freq', color: const Color(0xFFFF20FF)),
    ];
    final ch3Specs = <_LegendChipSpec>[
      if (config.ch3VppEnabled)
        (label: 'CH3 Vpp', id: 'ch3_vpp', color: const Color(0xFF4FC3F7)),
      if (config.ch3MeanEnabled)
        (label: 'CH3 Mean', id: 'ch3_mean', color: const Color(0xFF00B0FF)),
      if (config.ch3RmsEnabled)
        (label: 'CH3 Rms', id: 'ch3_rms', color: const Color(0xFF00B0FF)),
      if (config.ch3DutyEnabled)
        (label: 'CH3 Duty', id: 'ch3_duty', color: const Color(0xFF4FC3F7)),
      if (config.ch3FreqEnabled)
        (label: 'CH3 Freq', id: 'ch3_freq', color: const Color(0xFF4FC3F7)),
    ];
    final ch4Specs = <_LegendChipSpec>[
      if (config.ch4VppEnabled)
        (label: 'CH4 Vpp', id: 'ch4_vpp', color: const Color(0xFF66BB6A)),
      if (config.ch4MeanEnabled)
        (label: 'CH4 Mean', id: 'ch4_mean', color: const Color(0xFFFFA726)),
      if (config.ch4RmsEnabled)
        (label: 'CH4 Rms', id: 'ch4_rms', color: const Color(0xFFFFA726)),
      if (config.ch4DutyEnabled)
        (label: 'CH4 Duty', id: 'ch4_duty', color: const Color(0xFF66BB6A)),
      if (config.ch4FreqEnabled)
        (label: 'CH4 Freq', id: 'ch4_freq', color: const Color(0xFF66BB6A)),
    ];
    final gainSpecs = <_LegendChipSpec>[
      if (config.gainDbEnabled)
        (label: 'Gain (dB)', id: 'gain_db', color: _gainColor),
    ];

    // Every chip uses the width of the longest label, so the rows stay
    // aligned regardless of the label text.
    final allSpecs = <_LegendChipSpec>[
      ...ch1Specs,
      ...ch2Specs,
      ...ch3Specs,
      ...ch4Specs,
      ...gainSpecs,
    ];
    final chipWidth = _legendChipWidth(allSpecs.map((spec) => spec.label));

    List<Widget> chipsFor(List<_LegendChipSpec> specs) => [
      for (final spec in specs)
        _legendChip(spec.label, spec.id, spec.color, width: chipWidth),
    ];

    final ch1Chips = chipsFor(ch1Specs);
    final ch2Chips = chipsFor(ch2Specs);
    final ch3Chips = chipsFor(ch3Specs);
    final ch4Chips = chipsFor(ch4Specs);
    final gainChips = chipsFor(gainSpecs);

    final showCh1Probe =
        config.ch1VppEnabled ||
        config.ch1MeanEnabled ||
        config.ch1RmsEnabled ||
        config.gainDbEnabled;
    final showCh2Probe =
        config.ch2VppEnabled ||
        config.ch2MeanEnabled ||
        config.ch2RmsEnabled ||
        config.gainDbEnabled;
    final showCh3Probe =
        config.ch3VppEnabled || config.ch3MeanEnabled || config.ch3RmsEnabled;
    final showCh4Probe =
        config.ch4VppEnabled || config.ch4MeanEnabled || config.ch4RmsEnabled;

    addGroup(ch1Chips, [
      if (showCh1Probe && ch1Chips.isNotEmpty) probeLabel(1),
    ]);
    addGroup(ch2Chips, [
      if (showCh2Probe && ch2Chips.isNotEmpty) probeLabel(2),
    ]);
    addGroup(ch3Chips, [
      if (showCh3Probe && ch3Chips.isNotEmpty) probeLabel(3),
    ]);
    addGroup(ch4Chips, [
      if (showCh4Probe && ch4Chips.isNotEmpty) probeLabel(4),
    ]);
    addGroup(gainChips, [
      if (config.gainDbEnabled && ch1Chips.isEmpty) probeLabel(1),
      if (config.gainDbEnabled && ch2Chips.isEmpty) probeLabel(2),
    ]);

    if (groups.isEmpty) return const SizedBox.shrink();
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: groups,
    );
  }

  /// Format a probe divider value (10.0 → "10x", 1.0 → "1x").
  String _fmtProbe(double value) {
    if (value == value.roundToDouble()) return '${value.round()}x';
    return '${value.toStringAsFixed(1)}x';
  }

  /// Width shared by every legend chip, sized to the widest label.
  double _legendChipWidth(Iterable<String> labels) {
    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    );
    var maxTextWidth = 0.0;
    for (final label in labels) {
      painter.text = TextSpan(
        text: label,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
      );
      painter.layout();
      if (painter.width > maxTextWidth) maxTextWidth = painter.width;
    }
    painter.dispose();
    // 8 px horizontal padding and 1 px border per side, plus a little room
    // for the button theme's letter spacing.
    return (maxTextWidth + 18).ceilToDouble();
  }

  /// A clickable legend chip that toggles its plot line.
  ///
  /// Uses a [TextButton] so the chip shows the same mouse-over highlight as
  /// the Time domain button in the Wave Tools panel. [width] is shared by all
  /// chips so the legend rows stay aligned regardless of the label text.
  Widget _legendChip(
    String label,
    String id,
    Color color, {
    required double width,
  }) {
    final hidden = _hiddenLines.contains(id);
    return TextButton(
      onPressed: () {
        setState(() {
          if (hidden) {
            _hiddenLines.remove(id);
          } else {
            _hiddenLines.add(id);
          }
        });
      },
      style: TextButton.styleFrom(
        foregroundColor: hidden ? Colors.white38 : Colors.white,
        backgroundColor: hidden
            ? const Color(0xFF172A45).withValues(alpha: 0.3)
            : color.withValues(alpha: 0.15),
        minimumSize: Size(width, 0),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(4),
          side: BorderSide(
            color: hidden
                ? const Color(0xFF475569).withValues(alpha: 0.3)
                : color.withValues(alpha: 0.5),
          ),
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 11,
          fontWeight: hidden ? FontWeight.normal : FontWeight.bold,
        ),
      ),
    );
  }

  /// Alarm messages of the current recording, shown in the side panel.
  ///
  /// Newest entry first; the side panel itself scrolls.
  Widget _buildAlarmsSection() {
    final active = _points.isNotEmpty
        ? _points.last.activeAlarms
        : const <String>{};
    final events = _alarmEvents;

    return SectionFrame(
      title: 'Alarms',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.warning_amber_rounded,
                size: 14,
                color: Colors.redAccent,
              ),
              const SizedBox(width: 6),
              Text(
                '${events.length} ${events.length == 1 ? 'event' : 'events'}',
                style: const TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ],
          ),
          if (active.isNotEmpty) ...[
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 4,
              children: [
                for (final parameterId in active)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.redAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(4),
                      border: Border.all(
                        color: Colors.redAccent.withValues(alpha: 0.6),
                      ),
                    ),
                    child: Text(
                      '${dataLoggerParameterLabel(parameterId)} active',
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          if (events.isEmpty)
            const Text(
              'No alarms during this recording.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            )
          else
            for (final event in events.reversed) _buildAlarmEventRow(event),
        ],
      ),
    );
  }

  /// One alarm message: recording time, parameter, value and breached bound.
  Widget _buildAlarmEventRow(DataLoggerAlarmEvent event) {
    final parameter = dataLoggerParameterById(event.parameterId);
    final unit = parameter?.unit ?? '';
    final bound = event.direction == DataLoggerAlarmDirection.belowLower
        ? event.lower
        : event.upper;
    final relation = event.direction == DataLoggerAlarmDirection.belowLower
        ? 'below lower'
        : 'above upper';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 70,
            child: Text(
              't=${_fmtAlarmTime(event.elapsedSeconds)}',
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          const Icon(
            Icons.warning_amber_rounded,
            size: 12,
            color: Colors.redAccent,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              '${event.parameterLabel} ${_fmtStat(event.value, unit)} '
              '$relation ${_fmtStat(bound, unit)}',
              style: TextStyle(
                color: parameter == null
                    ? Colors.white70
                    : _parameterColor(parameter.channel),
                fontSize: 10,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Per-parameter statistics of the recording, shown in the side panel.
  Widget _buildDeltasSection() {
    final config = _config;
    if (config == null) return const SizedBox.shrink();
    final statistics = computeDataLoggerStatistics(
      config: config,
      points: _points,
    );

    final rows = <Widget>[];
    for (final parameter in dataLoggerParameters) {
      final stats = statistics[parameter.id];
      if (stats == null) continue;
      rows.add(_buildDeltaRow(parameter, stats));
    }

    return SectionFrame(
      title: 'Deltas',
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SizedBox(height: 10),
          const Text(
            'Change per parameter',
            style: TextStyle(color: Colors.white54, fontSize: 10),
          ),
          const SizedBox(height: 4),
          if (rows.isEmpty)
            const Text(
              'No data recorded.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            )
          else
            ...rows,
        ],
      ),
    );
  }

  /// One parameter row inside the deltas section.
  Widget _buildDeltaRow(
    DataLoggerParameter parameter,
    ParameterStatistics stats,
  ) {
    final mean = stats.mean;
    final deviation = stats.standardDeviation;
    final trend = stats.trendPerMinute;
    final drift = stats.driftPercent;
    final values =
        'μ ${_fmtStat(mean, stats.unit)}'
        '${deviation == null ? '' : ' · σ ${_fmtStat(deviation, stats.unit)}'}'
        '${trend == null ? '' : ' · ${_fmtSignedStat(trend, stats.unit)}/min'}'
        '${drift == null ? '' : ' · ${drift >= 0 ? '+' : ''}${drift.toStringAsFixed(1)}%'}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 78,
            child: Text(
              parameter.label,
              style: TextStyle(
                color: _parameterColor(parameter.channel),
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            child: Text(
              values,
              style: const TextStyle(color: Colors.white70, fontSize: 10),
            ),
          ),
        ],
      ),
    );
  }

  /// Channel color used by the delta rows, matching the plot lines.
  Color _parameterColor(String channel) => switch (channel) {
    'ch1' => const Color(0xFFFFFF00),
    'ch2' => const Color(0xFFFF20FF),
    'ch3' => const Color(0xFF4FC3F7),
    'ch4' => const Color(0xFF66BB6A),
    _ => _gainColor,
  };

  String _fmtStat(double? value, String unit) {
    if (value == null || !value.isFinite) return '—';
    switch (unit) {
      case 'Hz':
        return '${_fmtSi(value)}Hz';
      case '%':
        return '${value.toStringAsFixed(1)}%';
      case 'dB':
        return '${value.toStringAsFixed(2)}dB';
      default:
        return '${value.toStringAsFixed(3)}$unit';
    }
  }

  String _fmtSignedStat(double value, String unit) {
    final text = _fmtStat(value, unit);
    return value >= 0 ? '+$text' : text;
  }

  String _fmtAlarmTime(double seconds) {
    if (seconds < 120) return '${seconds.round()}s';
    final minutes = seconds ~/ 60;
    final rest = seconds.round() % 60;
    return rest == 0 ? '${minutes}min' : '${minutes}min ${rest}s';
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        color: Color(0xFF172A45),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(12),
          topRight: Radius.circular(12),
        ),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(
                Icons.sync,
                color: _status == DataLoggerStatus.running
                    ? Colors.greenAccent
                    : Colors.cyanAccent,
                size: 20,
              ),
              const SizedBox(width: 8),
              Text(
                _status == DataLoggerStatus.stopped
                    ? _isRecordingComplete
                          ? 'Data Logger — Complete'
                          : 'Data Logger — Stopped'
                    : 'Data Logger',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          Row(
            children: [
              const SizedBox(width: 8),
              const ReportViewerButton(category: PdfReportCategory.logger),
              const SizedBox(width: 8),
              IconButton(
                icon: const Icon(Icons.close, color: Colors.white70, size: 20),
                onPressed: () {
                  _service?.stop();
                  widget.onClose();
                },
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Configuration form shown below the header while the logger is idle.
  ///
  /// The chart window replaces this section as soon as recording starts.
  Widget _buildConfigSection() {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F1D33),
        borderRadius: const BorderRadius.only(
          bottomLeft: Radius.circular(12),
          bottomRight: Radius.circular(12),
        ),
        border: const Border(top: BorderSide(color: Color(0xFF475569))),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DataLoggerDialog(
          currentConfig: _config,
          status: _status,
          channelCount: widget.channelCount,
          onStart: _onStart,
          onRestart: _onRestart,
          onConfigChanged: _onConfigChanged,
        ),
      ),
    );
  }
}
