import 'package:flutter/material.dart';

import '../waveform/waveform_compare.dart';
import '../waveform/waveform_models.dart';
import '../waveform/histogram.dart';
import 'ai_assistant_button.dart';
import '../waveform/waveform_marker.dart';
import 'section_frame.dart';
import 'trigger_controls.dart';
import 'zoom_section.dart';

/// A panel that displays oscilloscope device parameters (timebase, V/div, etc.).
class DeviceParametersPanel extends StatefulWidget {
  final DeviceParams params;
  final bool ch1Enabled;
  final bool ch2Enabled;
  final bool ch3Enabled;
  final bool ch4Enabled;

  /// Analog channel count of the connected instrument (2 or 4).
  final int channelCount;

  final bool isOnline;

  /// Compact summary of the current acquisition settings, if known.
  final String? acquisitionSummary;

  /// Opens the native acquisition-settings dialog.
  final VoidCallback? onOpenAcquisitionSettings;

  /// Opens the native channel-settings dialog.
  final VoidCallback? onOpenChannelSettings;

  /// Number of waveform captures kept in the in-memory history.
  final int historyCount;

  /// Approximate memory footprint of the stored captures.
  final int historyBytes;

  /// Playback state line, or null when no stored capture is displayed.
  final String? historyPlaybackLabel;

  /// Opens the waveform history browser. Null hides the section.
  final VoidCallback? onOpenHistory;

  /// Opens the trigger setup popup shared with the Digital Panel.
  final VoidCallback? onOpenTriggerSetup;

  /// Named time markers of the analog plot.
  final List<WaveformMarker> markers;

  /// Add/edit/delete actions for the analog markers. Null hides the section.
  final VoidCallback? onAddMarker;
  final void Function(int index)? onEditMarker;
  final void Function(int index)? onDeleteMarker;
  final VoidCallback? onClearMarkers;

  final bool cursorsXEnabled;
  final bool cursorsYEnabled;

  /// Zoom factor of the active view (time domain or spectrum). The same Zoom
  /// elements serve both views; the parent switches the values.
  final double zoomFactor;

  /// Zoom limits of the active view: 1.0x to 4.0x for the time domain,
  /// 1.0x to 1000x for the spectrum.
  final double minZoom;
  final double maxZoom;

  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomReset;

  final ValueChanged<String>? onChannelToggle;
  final ValueChanged<bool>? onCursorXToggled;
  final ValueChanged<bool>? onCursorYToggled;
  final bool refVisible;
  final String? refLabel; // "REF" when a reference is loaded

  /// Subtle hint shown in the reference section, e.g. when the loaded file
  /// has no timing metadata and cannot be compared with the current settings.
  final String? referenceTimingNote;

  final VoidCallback? onLoadReference;
  final ValueChanged<bool>? onRefToggled;
  final bool refMoving; // "Move Reference" mode armed
  final ValueChanged<bool>? onRefMovingToggled;
  final ReferenceOffset refOffset; // manual alignment offset of the reference
  final VoidCallback? onRefReset;
  final bool diffAvailable; // a reference and live data are available
  final bool diffVisible;
  final ValueChanged<bool>? onDiffToggled;
  final ComparisonMetrics? comparison;
  final VoidCallback? onUseCurrentAsReference;

  /// Status of the Math traces M1–M4.
  final List<MathTraceStatus> mathTraces;

  /// Opens the Math popup.
  final VoidCallback? onOpenMath;

  /// Quick visibility toggle for one Math slot.
  final void Function(int index, bool visible)? onMathTraceToggled;

  /// Histogram overlay settings, shown only while the time view is active.
  final HistogramSettings? histogram;
  final HistogramResult? histogramResult;
  final ValueChanged<HistogramSettings>? onHistogramSettingsChanged;

  /// Opens the Waveform AI assistant. The button is hidden when null.
  final VoidCallback? onOpenAi;

  /// Whether the waveform window currently shows the time-domain chart.
  final bool timeDomainSelected;

  /// Whether the waveform window currently shows the spectrum chart.
  final bool spectrumSelected;

  /// Spectrum is only selectable once enough acquisition data is available.
  final bool spectrumAvailable;
  final VoidCallback? onTimeDomainPressed;
  final VoidCallback? onSpectrumPressed;

  const DeviceParametersPanel({
    super.key,
    required this.params,
    required this.ch1Enabled,
    required this.ch2Enabled,
    this.ch3Enabled = false,
    this.ch4Enabled = false,
    this.channelCount = 2,
    required this.isOnline,
    this.acquisitionSummary,
    this.onOpenAcquisitionSettings,
    this.onOpenChannelSettings,
    this.historyCount = 0,
    this.historyBytes = 0,
    this.historyPlaybackLabel,
    this.onOpenHistory,
    this.onOpenTriggerSetup,
    this.markers = const <WaveformMarker>[],
    this.onAddMarker,
    this.onEditMarker,
    this.onDeleteMarker,
    this.onClearMarkers,
    this.cursorsXEnabled = false,
    this.cursorsYEnabled = false,
    this.zoomFactor = 1.0,
    this.minZoom = 1.0,
    this.maxZoom = 4.0,
    this.onZoomOut,
    this.onZoomIn,
    this.onZoomReset,
    this.onChannelToggle,
    this.onCursorXToggled,
    this.onCursorYToggled,
    this.refVisible = false,
    this.refLabel,
    this.referenceTimingNote,
    this.onLoadReference,
    this.onRefToggled,
    this.refMoving = false,
    this.onRefMovingToggled,
    this.refOffset = const ReferenceOffset(),
    this.onRefReset,
    this.diffAvailable = false,
    this.diffVisible = false,
    this.onDiffToggled,
    this.comparison,
    this.onUseCurrentAsReference,
    this.mathTraces = const [],
    this.onOpenMath,
    this.onMathTraceToggled,
    this.histogram,
    this.histogramResult,
    this.onHistogramSettingsChanged,
    this.onOpenAi,
    this.timeDomainSelected = false,
    this.spectrumSelected = false,
    this.spectrumAvailable = true,
    this.onTimeDomainPressed,
    this.onSpectrumPressed,
  });

  @override
  State<DeviceParametersPanel> createState() => _DeviceParametersPanelState();
}

class _DeviceParametersPanelState extends State<DeviceParametersPanel> {
  @override
  Widget build(BuildContext context) {
    final ch1Enabled = widget.ch1Enabled;
    final ch2Enabled = widget.ch2Enabled;
    final ch3Enabled = widget.ch3Enabled;
    final ch4Enabled = widget.ch4Enabled;
    final refLabel = widget.refLabel;
    final refVisible = widget.refVisible;
    final onRefToggled = widget.onRefToggled;
    final cursorsXEnabled = widget.cursorsXEnabled;
    final cursorsYEnabled = widget.cursorsYEnabled;
    final onCursorXToggled = widget.onCursorXToggled;
    final onCursorYToggled = widget.onCursorYToggled;
    return Container(
      width: 300,
      margin: const EdgeInsets.only(top: 24, bottom: 24, right: 24),
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFF172A45),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    "Wave Tools",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (widget.onOpenAi != null)
                  AiAssistantButton(
                    frameKey: const ValueKey('waveform-ai-button-frame'),
                    tooltip: 'Waveform AI assistant',
                    onPressed: widget.onOpenAi,
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Channel Status Section (channels are always enabled)
                  _buildBorderedSection(
                    Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildChannelStatus(
                              label: "CH1",
                              enabled: ch1Enabled,
                              activeColor: waveformChannelColors[0],
                              tooltip: 'Show or hide CH1.',
                            ),
                            const SizedBox(width: 4),
                            _buildChannelStatus(
                              label: "CH2",
                              enabled: ch2Enabled,
                              activeColor: waveformChannelColors[1],
                              tooltip: 'Show or hide CH2.',
                            ),
                            if (refLabel != null) ...[
                              const SizedBox(width: 4),
                              _buildChannelStatus(
                                label: refLabel,
                                enabled: refVisible,
                                activeColor: Colors.white54,
                                tooltip: 'Show or hide the reference waveform.',
                                onTap: onRefToggled != null
                                    ? () => onRefToggled(!refVisible)
                                    : null,
                              ),
                            ],
                          ],
                        ),
                        if (widget.channelCount >= 4) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _buildChannelStatus(
                                label: "CH3",
                                enabled: ch3Enabled,
                                activeColor: waveformChannelColors[2],
                                tooltip: 'Show or hide CH3.',
                              ),
                              const SizedBox(width: 4),
                              _buildChannelStatus(
                                label: "CH4",
                                enabled: ch4Enabled,
                                activeColor: waveformChannelColors[3],
                                tooltip: 'Show or hide CH4.',
                              ),
                            ],
                          ),
                        ],
                        if (widget.onOpenChannelSettings != null) ...[
                          const SizedBox(height: 8),
                          _buildActionRow(
                            icon: Icons.settings_input_component,
                            label: 'Channel Setup',
                            tooltip:
                                'Set coupling, probe, bandwidth, invert, '
                                'unit and skew.',
                            onTap: widget.onOpenChannelSettings,
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // View mode selector directly below the channel chips. The
                  // panel's rounded box groups the two chart-switching
                  // buttons.
                  _buildBorderedSection(
                    Row(
                      children: [
                        Expanded(
                          child: _buildViewModeButton(
                            'Time domain',
                            selected: widget.timeDomainSelected,
                            tooltip: 'Show the waveform over time.',
                            onPressed: widget.onTimeDomainPressed,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildViewModeButton(
                            'Spectrum',
                            selected: widget.spectrumSelected,
                            enabled: widget.spectrumAvailable,
                            tooltip: 'Show the frequency spectrum.',
                            onPressed: widget.onSpectrumPressed,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFF475569), height: 24),
                  if (widget.onOpenTriggerSetup != null) ...[
                    _buildTriggerSection(),
                    const SizedBox(height: 16),
                    const Divider(color: Color(0xFF475569), height: 24),
                  ],
                  _buildAcquisitionSection(),
                  const SizedBox(height: 16),
                  if (widget.onOpenHistory != null) ...[
                    const Divider(color: Color(0xFF475569), height: 24),
                    _buildHistorySection(),
                    const SizedBox(height: 16),
                  ],
                  const Divider(color: Color(0xFF475569), height: 24),
                  _buildCursorsSection(
                    cursorsXEnabled,
                    cursorsYEnabled,
                    onCursorXToggled,
                    onCursorYToggled,
                  ),
                  if (widget.onAddMarker != null) ...[
                    const SizedBox(height: 16),
                    const Divider(color: Color(0xFF475569), height: 24),
                    _buildMarkersSection(),
                  ],
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFF475569), height: 24),
                  ZoomSection(
                    zoomFactor: widget.zoomFactor,
                    minZoom: widget.minZoom,
                    maxZoom: widget.maxZoom,
                    onZoomOut: widget.onZoomOut,
                    onZoomIn: widget.onZoomIn,
                    onZoomReset: widget.onZoomReset,
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFF475569), height: 24),
                  if (widget.onOpenMath != null ||
                      widget.mathTraces.isNotEmpty) ...[
                    _buildMathSection(),
                    const SizedBox(height: 16),
                    const Divider(color: Color(0xFF475569), height: 24),
                  ],
                  if (widget.onHistogramSettingsChanged != null &&
                      widget.timeDomainSelected) ...[
                    _buildHistogramSection(),
                    const SizedBox(height: 16),
                    const Divider(color: Color(0xFF475569), height: 24),
                  ],
                  _buildReferenceSection(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A chart-switching button for the time-domain and spectrum views. The
  /// selected mode is highlighted; the rounded box stays visible while the
  /// button is disabled and only the content dims.
  Widget _buildViewModeButton(
    String label, {
    required bool selected,
    bool enabled = true,
    VoidCallback? onPressed,
    String? tooltip,
  }) {
    final active = enabled && selected;
    final button = TextButton(
      onPressed: enabled ? onPressed : null,
      style: TextButton.styleFrom(
        foregroundColor: active ? Colors.white : Colors.white54,
        disabledForegroundColor: Colors.white24,
        backgroundColor: active
            ? const Color(0xFF1E3A8A)
            : const Color(0xFF172A45),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: active ? Colors.blueAccent : const Color(0xFF475569),
            width: 0.8,
          ),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
    return _withTooltip(tooltip, button);
  }

  /// A labelled switch row, used for the cursor and reference toggles.
  Widget _buildToggleRow(
    String label,
    bool value,
    Color activeColor,
    ValueChanged<bool>? onChanged, {
    String? tooltip,
  }) {
    final row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                Icon(
                  value ? Icons.check_circle : Icons.radio_button_unchecked,
                  size: 16,
                  color: value ? activeColor : Colors.white38,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: value ? activeColor : Colors.white70,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ),
          // 30% smaller than the default Material switch.
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: activeColor,
              activeTrackColor: activeColor.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
    return _withTooltip(tooltip, row);
  }

  /// Wraps [child] in a tooltip when [message] is set.
  Widget _withTooltip(String? message, Widget child) =>
      message == null ? child : Tooltip(message: message, child: child);

  /// Trigger setup entry point shared with the Digital Panel.
  ///
  /// Shows only the action row; the explanation lives in the tooltip so the
  /// panel stays compact.
  Widget _buildTriggerSection() {
    return SectionFrame(
      title: 'Trigger',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Tooltip(
            message:
                'Set edge, serial, pulse, slope, interval, runt, dropout, '
                'video and window triggers.',
            child: _buildActionRow(
              icon: Icons.bolt,
              label: 'Trigger Setup',
              onTap: widget.isOnline ? widget.onOpenTriggerSetup : null,
            ),
          ),
        ],
      ),
    );
  }

  /// Native acquisition modes, memory depth and interpolation.
  ///
  /// The static explanation lives in the tooltip of the action row; the
  /// dynamic summary stays visible once it has been read.
  Widget _buildAcquisitionSection() {
    final summary = widget.acquisitionSummary;
    return SectionFrame(
      title: 'Acquisition',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          if (summary != null) ...[
            Text(
              summary,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 8),
          ],
          Tooltip(
            message: 'Read and change mode, memory depth and interpolation.',
            child: _buildActionRow(
              icon: Icons.tune,
              label: 'Acquire Setup',
              onTap: widget.onOpenAcquisitionSettings,
            ),
          ),
        ],
      ),
    );
  }

  /// Browsable history of completed waveform captures.
  Widget _buildHistorySection() {
    final count = widget.historyCount;
    final summary = count == 0
        ? 'No captures yet'
        : '$count ${count == 1 ? 'capture' : 'captures'} · '
              '${_formatHistoryBytes(widget.historyBytes)}';
    final playback = widget.historyPlaybackLabel;
    return SectionFrame(
      title: 'History',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Text(
            summary,
            style: const TextStyle(color: Colors.white54, fontSize: 11),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          if (playback != null) ...[
            const SizedBox(height: 4),
            Text(
              playback,
              style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ],
          const SizedBox(height: 8),
          _buildActionRow(
            key: const ValueKey('waveform-history-open'),
            icon: Icons.history,
            label: 'Open History',
            tooltip: 'Browse, replay and export past waveform captures.',
            onTap: widget.onOpenHistory,
          ),
        ],
      ),
    );
  }

  String _formatHistoryBytes(int bytes) {
    const int kib = 1024;
    const int mib = 1024 * 1024;
    if (bytes >= mib) return '${(bytes / mib).toStringAsFixed(1)} MB';
    if (bytes >= kib) return '${(bytes / kib).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  /// Add action for the named time markers of the analog chart.
  ///
  /// The markers themselves are drawn in the chart and edited or deleted
  /// there; the panel only offers the add action.
  Widget _buildMarkersSection() {
    final canAdd = widget.markers.length < analogMarkerLimit;
    return SectionFrame(
      title: 'Markers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          _buildActionRow(
            key: const ValueKey('analog-marker-add'),
            icon: Icons.bookmark_add,
            label: 'Add Time Marker',
            tooltip: canAdd
                ? 'Add a named time marker.'
                : 'Up to four markers.',
            onTap: canAdd ? widget.onAddMarker : null,
          ),
        ],
      ),
    );
  }

  /// Cursor switches, grouped in the same framed section as the reference
  /// controls.
  Widget _buildCursorsSection(
    bool cursorsXEnabled,
    bool cursorsYEnabled,
    ValueChanged<bool>? onCursorXToggled,
    ValueChanged<bool>? onCursorYToggled,
  ) {
    return SectionFrame(
      title: 'Cursors',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Vertical distance from the frame's top line to the first box.
          const SizedBox(height: 10),
          _buildToggleRow(
            'Cursors X',
            cursorsXEnabled,
            Colors.cyanAccent,
            onCursorXToggled,
            tooltip: 'Show the vertical time cursors.',
          ),
          const SizedBox(height: 8),
          _buildToggleRow(
            'Cursors Y',
            cursorsYEnabled,
            Colors.orangeAccent,
            onCursorYToggled,
            tooltip: 'Show the horizontal voltage cursors.',
          ),
        ],
      ),
    );
  }

  /// The Math traces: quick visibility chips for M1–M4 and the popup button.
  Widget _buildMathSection() {
    return SectionFrame(
      title: 'Math',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          if (widget.mathTraces.isEmpty)
            const Text(
              'No math trace configured.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            )
          else
            Row(
              children: [
                for (var i = 0; i < widget.mathTraces.length; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  Expanded(child: _buildMathChip(widget.mathTraces[i], i)),
                ],
              ],
            ),
          const SizedBox(height: 8),
          _buildActionRow(
            icon: Icons.functions,
            label: 'Math Setup',
            tooltip: 'Configure the Math traces M1–M4.',
            onTap: widget.onOpenMath,
          ),
        ],
      ),
    );
  }

  /// One compact M1–M4 chip; tapping it toggles the trace visibility.
  Widget _buildMathChip(MathTraceStatus status, int index) {
    final active = status.visible && status.hasData;
    final color = status.hasData ? status.color : Colors.white38;
    return Tooltip(
      message: status.summary,
      child: InkWell(
        onTap: widget.onMathTraceToggled == null
            ? null
            : () => widget.onMathTraceToggled!(index, !status.visible),
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
          decoration: BoxDecoration(
            color: const Color(
              0xFF172A45,
            ).withValues(alpha: active ? 0.6 : 0.3),
            border: Border.all(
              color: active ? status.color : const Color(0xFF475569),
              width: 0.8,
            ),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(height: 2),
              Text(
                status.label,
                style: TextStyle(
                  color: active ? Colors.white : Colors.white54,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The amplitude histogram: display switch, source/bins/window controls and
  /// the numeric statistics of the last computation.
  Widget _buildHistogramSection() {
    final settings = widget.histogram;
    if (settings == null) return const SizedBox.shrink();
    final result = widget.histogramResult;
    void update(HistogramSettings next) =>
        widget.onHistogramSettingsChanged?.call(next);
    return SectionFrame(
      title: 'Histogram',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          _buildToggleRow(
            'Show histogram',
            settings.enabled,
            Colors.cyanAccent,
            (value) => update(settings.copyWith(enabled: value)),
            tooltip:
                'Overlay the amplitude histogram in the time-domain '
                'chart.',
          ),
          const SizedBox(height: 6),
          TriggerDropdownRow<HistogramSource>(
            label: 'Source',
            value: settings.source,
            items: HistogramSource.values,
            labelOf: (source) => source.label,
            enabled: settings.enabled,
            onChanged: (source) {
              if (source != null) update(settings.copyWith(source: source));
            },
          ),
          TriggerIntegerRow(
            label: 'Bins',
            value: settings.bins,
            enabled: settings.enabled,
            onChanged: (bins) =>
                update(settings.copyWith(bins: bins.clamp(8, 512))),
          ),
          TriggerDropdownRow<HistogramWindow>(
            label: 'Window',
            value: settings.window,
            items: HistogramWindow.values,
            labelOf: (window) => window.label,
            enabled: settings.enabled,
            onChanged: (window) {
              if (window != null) update(settings.copyWith(window: window));
            },
          ),
          const SizedBox(height: 6),
          _buildToggleRow(
            'Gaussian fit',
            settings.gaussianFit,
            Colors.cyanAccent,
            (value) => update(settings.copyWith(gaussianFit: value)),
            tooltip: 'Overlay a Gaussian fit on the histogram.',
          ),
          if (result != null && result.hasData) ...[
            const SizedBox(height: 6),
            _paramRow('Samples', '${result.sampleCount}'),
            _paramRow('Mean', _fmtSi(result.mean, 'V')),
            _paramRow('Std dev', _fmtSi(result.stdDev, 'V')),
            _paramRow('Min', _fmtSi(result.min, 'V')),
            _paramRow('Max', _fmtSi(result.max, 'V')),
            _paramRow('Pk-pk', _fmtSi(result.peakToPeak, 'V')),
            if (settings.gaussianFit &&
                result.fitMean != null &&
                result.fitSigma != null) ...[
              _paramRow('Fit μ', _fmtSi(result.fitMean!, 'V')),
              _paramRow('Fit σ', _fmtSi(result.fitSigma!, 'V')),
            ],
          ] else if (settings.enabled) ...[
            const SizedBox(height: 6),
            const Text(
              'No histogram data.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
        ],
      ),
    );
  }

  /// The reference waveform section: loading a CSV, and — once one is loaded
  /// — manually aligning it against the live trace.
  ///
  /// The alignment offset is shown in divisions of the graticule, the unit
  /// the user counts on the screen.
  Widget _buildReferenceSection() {
    final refLoaded = widget.refLabel != null;
    final refVisible = widget.refVisible;
    final refOffset = widget.refOffset;

    return SectionFrame(
      title: 'Reference',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          // Vertical distance from the frame's top line to the first box.
          const SizedBox(height: 10),
          if (refLoaded) ...[
            // Aligning only makes sense while the reference is displayed, so the
            // switch stays disabled while the REF chip is switched off.
            _buildToggleRow(
              'Move Reference',
              widget.refMoving,
              Colors.lightBlueAccent,
              refVisible ? widget.onRefMovingToggled : null,
              tooltip: 'Drag the reference waveform in the plot.',
            ),
            const SizedBox(height: 4),
            if (widget.refMoving) ...[
              const SizedBox(height: 4),
              const Text(
                'Drag the reference in the plot. Hold Shift to snap to the '
                'grid.',
                style: TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
            const SizedBox(height: 8),
            _buildActionRow(
              icon: Icons.restart_alt,
              label: 'Reset Offset',
              tooltip: 'Reset the manual reference alignment.',
              onTap: refOffset.isZero ? null : widget.onRefReset,
              // Highlight the action while a manual alignment offset is active,
              // so the reset is easy to spot.
              accentColor: refOffset.isZero ? null : Colors.orangeAccent,
            ),
            const SizedBox(height: 8),
          ],
          _buildToggleRow(
            'Difference',
            widget.diffVisible,
            Colors.deepOrangeAccent,
            widget.diffAvailable ? widget.onDiffToggled : null,
            tooltip:
                'Show the difference between the live waveform and the '
                'reference.',
          ),
          if (widget.diffVisible) ...[
            const SizedBox(height: 6),
            _buildComparisonMetrics(),
          ],
          const SizedBox(height: 8),
          _buildActionRow(
            icon: Icons.content_copy,
            label: 'Use Current as Reference',
            tooltip: 'Use the current waveform as the reference.',
            onTap: widget.onUseCurrentAsReference,
          ),
          const SizedBox(height: 8),
          _buildActionRow(
            icon: Icons.file_open,
            label: 'Load Reference',
            tooltip: 'Load a reference waveform from a CSV file.',
            onTap: widget.onLoadReference,
          ),
          if (widget.referenceTimingNote != null) ...[
            const SizedBox(height: 6),
            Text(
              widget.referenceTimingNote!,
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 10,
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Deviation metrics of the difference trace, shown below its toggle.
  Widget _buildComparisonMetrics() {
    final comparison = widget.comparison;
    if (comparison == null || !comparison.hasData) {
      return const Text(
        'No overlapping data for comparison.',
        style: TextStyle(color: Colors.white54, fontSize: 11),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _metricRow('RMS error', comparison.rmsErrorVolts),
          _metricRow('Max deviation', comparison.maxAbsDeviationVolts),
          _metricRow('Mean error', comparison.meanErrorVolts),
          _paramRow(
            'Coverage',
            '${comparison.coveragePercent.toStringAsFixed(0)} %',
          ),
        ],
      ),
    );
  }

  Widget _metricRow(String label, double? value) =>
      _paramRow(label, value == null ? '—' : _fmtSi(value, 'V'));

  /// A full-width row that acts as a button, used for the panel's actions.
  /// A null [onTap] greys the row out instead of hiding it. [accentColor]
  /// overrides the icon and label colour, for example while an offset is
  /// active and the reset action needs attention.
  Widget _buildActionRow({
    Key? key,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    Color? accentColor,
    String? tooltip,
  }) {
    final enabled = onTap != null;
    final Color contentColor =
        accentColor ?? (enabled ? Colors.white70 : Colors.white38);
    final row = Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color:
                    accentColor ?? Colors.white.withAlpha(enabled ? 180 : 60),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: contentColor,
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
    return _withTooltip(tooltip, row);
  }

  Widget _buildBorderedSection(Widget child) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }

  Widget _buildChannelStatus({
    required String label,
    required bool enabled,
    required Color activeColor,
    VoidCallback? onTap,
    String? tooltip,
  }) {
    final button = _ChannelStatusButton(
      label: label,
      enabled: enabled,
      activeColor: activeColor,
      onTap:
          onTap ??
          (widget.onChannelToggle != null
              ? () => widget.onChannelToggle!(label)
              : null),
    );
    return _withTooltip(tooltip, button);
  }

  Widget _paramRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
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
                fontSize: 14,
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

  /// Format a value with SI prefix
  String _fmtSi(double v, String unit) {
    final abs = v.abs();
    double scaled;
    String prefix;
    if (abs == 0) return '0 $unit';
    if (abs >= 1e9) {
      scaled = v / 1e9;
      prefix = 'G';
    } else if (abs >= 1e6) {
      scaled = v / 1e6;
      prefix = 'M';
    } else if (abs >= 1e3) {
      scaled = v / 1e3;
      prefix = 'k';
    } else if (abs >= 1) {
      scaled = v;
      prefix = '';
    } else if (abs >= 1e-3) {
      scaled = v * 1e3;
      prefix = 'm';
    } else if (abs >= 1e-6) {
      scaled = v * 1e6;
      prefix = 'µ';
    } else {
      scaled = v * 1e9;
      prefix = 'n';
    }

    // Remove trailing zeros: 100.000 → 100, 1.500 → 1.5
    String s = scaled.toStringAsFixed(3);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return '$s $prefix$unit';
  }
}

/// A stateful widget that provides hover effect for channel status buttons.
class _ChannelStatusButton extends StatefulWidget {
  final String label;
  final bool enabled;
  final Color activeColor;
  final VoidCallback? onTap;

  const _ChannelStatusButton({
    required this.label,
    required this.enabled,
    required this.activeColor,
    this.onTap,
  });

  @override
  State<_ChannelStatusButton> createState() => _ChannelStatusButtonState();
}

class _ChannelStatusButtonState extends State<_ChannelStatusButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: _isHovered && widget.onTap != null
                ? widget.activeColor.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          foregroundDecoration: _isHovered && widget.onTap != null
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.activeColor.withValues(alpha: 0.4),
                  ),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.circle,
                size: 18,
                color: widget.enabled ? widget.activeColor : Colors.transparent,
              ),
              const SizedBox(width: 4),
              Text(
                widget.label,
                style: TextStyle(
                  color: widget.activeColor,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
