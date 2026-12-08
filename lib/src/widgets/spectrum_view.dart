import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../spectrum/spectrum_models.dart';
import '../spectrum/spectrum_viewport.dart';
import '../spectrum/windows.dart';
import '../waveform/clock_detection.dart'
    show fftTargetPeriodsOnScreen, minSpectrumSignalVpp;
import '../waveform/waveform_models.dart'
    show CursorState, waveformChannelColor;
import 'spectrum_cursor_painter.dart';
import 'spectrum_painter.dart';
import 'section_frame.dart';

const String _allChannelsValue = 'all';

/// Interactive spectrum tab: analysis controls, overlaid traces, metric
/// cards and the automatic peak table of the selected channel.
class SpectrumView extends StatefulWidget {
  const SpectrumView({
    super.key,
    required this.result,
    required this.settings,
    required this.selectedChannel,
    required this.showAllChannels,
    required this.logFrequency,
    required this.loading,
    required this.viewport,
    required this.onViewportChanged,
    required this.onChannelSelectionChanged,
    required this.onSettingsChanged,
    required this.onLogFrequencyChanged,
    this.onResetAveraging,
    this.channelNotices = const [],
    this.plotKey,
    this.cursors = const CursorState(),
    this.onCursorsChanged,
  });

  final SpectrumResult? result;
  final SpectrumSettings settings;

  /// Channel whose metric cards, peak markers and peak table are shown.
  final String selectedChannel;

  /// Overlays every acquired channel; when false only [selectedChannel] is
  /// drawn.
  final bool showAllChannels;

  final bool logFrequency;
  final bool loading;

  /// Zoom and pan window of the spectrum chart. Owned by the parent so the
  /// shared Zoom controls in the Wave Tools panel can drive it.
  final SpectrumViewport viewport;

  /// Reports every zoom/pan change of the chart.
  final ValueChanged<SpectrumViewport> onViewportChanged;

  /// Reports the channel selected for display, or `null` for the overlay of
  /// all acquired channels.
  final ValueChanged<String?> onChannelSelectionChanged;
  final ValueChanged<SpectrumSettings> onSettingsChanged;
  final ValueChanged<bool> onLogFrequencyChanged;

  /// Clears the accumulated average/hold trace. Null hides the Reset button.
  final VoidCallback? onResetAveraging;

  /// Channels that are part of the acquisition but have no spectrum trace,
  /// with the reason. Rendered as left-aligned notices at the bottom.
  final List<SpectrumChannelNotice> channelNotices;

  final GlobalKey? plotKey;

  /// Frequency/level cursors shown over the spectrum chart.
  ///
  /// The state is owned by the parent so it survives switching between the
  /// time-domain and spectrum views.
  final CursorState cursors;

  /// Reports every cursor change: line drags, info-panel drags and resets.
  final ValueChanged<CursorState>? onCursorsChanged;

  @override
  State<SpectrumView> createState() => _SpectrumViewState();
}

class _SpectrumViewState extends State<SpectrumView> {
  bool _dragging = false;
  SpectrumCursorHit _hoveredCursor = SpectrumCursorHit.none;
  SpectrumCursorHit _dragCursor = SpectrumCursorHit.none;

  SpectrumViewport get viewport => widget.viewport;

  SpectrumResult? get result => widget.result;
  SpectrumSettings get settings => widget.settings;
  String get selectedChannel => widget.selectedChannel;
  bool get showAllChannels => widget.showAllChannels;
  bool get logFrequency => widget.logFrequency;
  bool get loading => widget.loading;
  GlobalKey? get plotKey => widget.plotKey;
  ValueChanged<String?> get onChannelSelectionChanged =>
      widget.onChannelSelectionChanged;
  ValueChanged<SpectrumSettings> get onSettingsChanged =>
      widget.onSettingsChanged;
  ValueChanged<bool> get onLogFrequencyChanged => widget.onLogFrequencyChanged;

  @override
  void didUpdateWidget(SpectrumView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.result, widget.result) ||
        oldWidget.logFrequency != widget.logFrequency) {
      _dragging = false;
      _dragCursor = SpectrumCursorHit.none;
      _hoveredCursor = SpectrumCursorHit.none;
    }
  }

  void _panBy(double visibleFraction) {
    widget.onViewportChanged(viewport.panBy(visibleFraction));
  }

  MouseCursor get _mouseCursor {
    switch (_hoveredCursor) {
      case SpectrumCursorHit.panel:
        return SystemMouseCursors.move;
      case SpectrumCursorHit.x1:
      case SpectrumCursorHit.x2:
        return SystemMouseCursors.resizeColumn;
      case SpectrumCursorHit.y1:
      case SpectrumCursorHit.y2:
        return SystemMouseCursors.resizeRow;
      case SpectrumCursorHit.none:
        return viewport.isZoomed
            ? (_dragging
                  ? SystemMouseCursors.grabbing
                  : SystemMouseCursors.grab)
            : SystemMouseCursors.basic;
    }
  }

  void _onChartHover(PointerHoverEvent event, SpectrumPlotGeometry? geometry) {
    if (geometry == null) return;
    final hit = hitTestSpectrumCursor(
      position: event.localPosition,
      geometry: geometry,
      cursors: widget.cursors,
    );
    if (hit != _hoveredCursor) {
      setState(() => _hoveredCursor = hit);
    }
  }

  void _onChartExit() {
    if (_hoveredCursor != SpectrumCursorHit.none) {
      setState(() => _hoveredCursor = SpectrumCursorHit.none);
    }
  }

  void _onChartPanStart(
    DragStartDetails details,
    SpectrumPlotGeometry? geometry,
  ) {
    if (geometry == null) return;
    final hit = hitTestSpectrumCursor(
      position: details.localPosition,
      geometry: geometry,
      cursors: widget.cursors,
    );
    if (hit != SpectrumCursorHit.none) {
      setState(() {
        _dragCursor = hit;
        _hoveredCursor = hit;
      });
      return;
    }
    if (viewport.isZoomed) {
      setState(() => _dragging = true);
    }
  }

  void _onChartPanUpdate(
    DragUpdateDetails details,
    SpectrumPlotGeometry? geometry,
  ) {
    if (geometry == null) return;
    if (_dragCursor != SpectrumCursorHit.none) {
      _dragCursorTo(details.localPosition, details.delta, geometry);
      return;
    }
    if (_dragging) {
      _panBy(-details.delta.dx / geometry.plot.width);
    }
  }

  void _dragCursorTo(
    Offset position,
    Offset delta,
    SpectrumPlotGeometry geometry,
  ) {
    final current = widget.cursors;
    final next = switch (_dragCursor) {
      SpectrumCursorHit.panel => current.copyWith(
        cursorInfoOffset: clampSpectrumCursorInfoOffset(
          current.cursorInfoOffset + delta,
          geometry,
          current,
        ),
      ),
      SpectrumCursorHit.x1 => current.copyWith(
        cursorX1: geometry.fractionForScreenX(position.dx),
      ),
      SpectrumCursorHit.x2 => current.copyWith(
        cursorX2: geometry.fractionForScreenX(position.dx),
      ),
      SpectrumCursorHit.y1 => current.copyWith(
        cursorY1: geometry.fractionForScreenY(position.dy),
      ),
      SpectrumCursorHit.y2 => current.copyWith(
        cursorY2: geometry.fractionForScreenY(position.dy),
      ),
      SpectrumCursorHit.none => null,
    };
    if (next != null) {
      widget.onCursorsChanged?.call(next);
    }
  }

  void _onChartPanEnd() {
    if (!_dragging && _dragCursor == SpectrumCursorHit.none) return;
    setState(() {
      _dragging = false;
      _dragCursor = SpectrumCursorHit.none;
    });
  }

  void _handlePointerSignal(
    PointerSignalEvent event,
    double plotWidth,
    SpectrumAxisRange axis,
  ) {
    if (event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0 ||
        !axis.isValid ||
        plotWidth <= 1) {
      return;
    }
    final localX = event.localPosition.dx;
    final fraction = ((localX - spectrumPlotLeftPadding) / plotWidth)
        .clamp(0.0, 1.0)
        .toDouble();
    final factor = math
        .exp((-event.scrollDelta.dy).clamp(-200.0, 200.0) * 0.002)
        .clamp(0.5, 2.0)
        .toDouble();
    final next = viewport.zoomAt(
      newZoom: viewport.zoom * factor,
      fraction: fraction,
      fullMin: axis.min,
      fullMax: axis.max,
      log: axis.log,
    );
    if (next == viewport) return;
    widget.onViewportChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final traces = result?.traces ?? const <SpectrumTrace>[];
    final detail =
        result?.traceFor(selectedChannel) ??
        (traces.isNotEmpty ? traces.first : null);
    final detailLabel = detail == null
        ? ''
        : showAllChannels
        ? 'All channels (details ${detail.channel.toUpperCase()})'
        : detail.channel.toUpperCase();
    final chartTraces = showAllChannels ? traces : <SpectrumTrace>[?detail];
    final axis = spectrumAxisRange(chartTraces, logFrequency);
    final (visibleMin, visibleMax) = viewport.visibleRange(
      fullMin: axis.min,
      fullMax: axis.max,
      log: axis.log,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildControls(traces, detail),
        if (settings.window == SpectrumWindow.rectangular) ...[
          const SizedBox(height: 6),
          Row(
            children: [
              const Icon(
                Icons.warning_amber,
                size: 13,
                color: Colors.amberAccent,
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  'Rectangular window: only use for coherently sampled '
                  'signals. Leakage can hide small peaks.',
                  style: TextStyle(
                    color: Colors.amberAccent.withValues(alpha: 0.85),
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Expanded(child: _buildChart(detail, axis)),
        if (axis.isValid) ...[
          const SizedBox(height: 4),
          _buildViewportStatus(axis, visibleMin, visibleMax),
        ],
        if (detail != null) ...[
          const SizedBox(height: 8),
          Text(
            '$detailLabel  |  FFT ${detail.fftSize}  |  '
            'fs ${formatSpectrumFrequency(detail.sampleRate)}  |  '
            'df ${formatSpectrumFrequency(detail.resolutionHz)}  |  '
            'Full scale ${detail.fullScaleVolts.toStringAsFixed(3)} V  |  '
            'Window ${_windowLabel(settings.window)}'
            '${settings.unit.isPsd ? '  |  ENBW ${formatSpectrumFrequency(detail.enbwHz)}' : ''}'
            '${detail.welchSegments > 1 ? '  |  Welch x${detail.welchSegments}' : ''}'
            '${settings.averaging != SpectrumAveraging.off ? '  |  ${_averagingLabel(settings.averaging)} x${detail.acquisitionCount}' : ''}',
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: _buildMetrics(detail)),
              const SizedBox(width: 8),
              Expanded(child: _buildPeaks(detail)),
            ],
          ),
        ],
        if (widget.channelNotices.isNotEmpty) ...[
          const SizedBox(height: 8),
          _buildChannelNotices(),
        ],
      ],
    );
  }

  /// Left-aligned explanations for acquired channels without a spectrum.
  Widget _buildChannelNotices() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final notice in widget.channelNotices)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${notice.channel.toUpperCase()}: ',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  TextSpan(text: _noticeMessage(notice.issue)),
                  TextSpan(
                    text: ' ${_noticeHint(notice.issue)}',
                    style: const TextStyle(color: Colors.white38),
                  ),
                ],
              ),
              textAlign: TextAlign.left,
              style: const TextStyle(color: Colors.amberAccent, fontSize: 10),
            ),
          ),
      ],
    );
  }

  String _noticeMessage(SpectrumChannelIssue issue) => switch (issue) {
    SpectrumChannelIssue.noData => 'no spectrum view available (no data).',
    SpectrumChannelIssue.tooFewSamples =>
      'no spectrum view available (record too short).',
    SpectrumChannelIssue.tooFewPeriods =>
      'no spectrum view available (too few signal periods).',
    SpectrumChannelIssue.signalTooSmall =>
      'no spectrum view available (signal below '
          '${(minSpectrumSignalVpp * 1000).round()} mVpp).',
  };

  String _noticeHint(SpectrumChannelIssue issue) => switch (issue) {
    SpectrumChannelIssue.noData =>
      'Enable the channel and acquire a waveform to display it.',
    SpectrumChannelIssue.tooFewSamples =>
      'Increase the memory depth or timebase, then acquire again.',
    SpectrumChannelIssue.tooFewPeriods =>
      'Lower the timebase so at least $fftTargetPeriodsOnScreen periods are '
          'visible, then acquire again.',
    SpectrumChannelIssue.signalTooSmall =>
      'Use a larger signal or add amplification (at least '
          '${(minSpectrumSignalVpp * 1000).round()} mVpp).',
  };

  Widget _buildControls(List<SpectrumTrace> traces, SpectrumTrace? detail) {
    final channels = [for (final trace in traces) trace.channel];
    final selected = detail?.channel;
    final fftOptions = _fftOptions();

    return Wrap(
      spacing: 12,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        if (selected != null)
          _control(
            'Channel',
            _dropdown<String>(
              value: showAllChannels ? _allChannelsValue : selected,
              items: [_allChannelsValue, ...channels],
              label: _channelLabel,
              onChanged: (value) {
                if (value == null) return;
                onChannelSelectionChanged(
                  value == _allChannelsValue ? null : value,
                );
              },
            ),
          ),
        _control(
          'Window',
          _dropdown<SpectrumWindow>(
            value: settings.window,
            items: SpectrumWindow.values,
            label: _windowLabel,
            onChanged: (value) {
              if (value != null) {
                onSettingsChanged(settings.copyWith(window: value));
              }
            },
          ),
        ),
        _control(
          'FFT size',
          _dropdown<int>(
            value: fftOptions.contains(settings.fftSize) ? settings.fftSize : 0,
            items: fftOptions,
            label: _fftLabel,
            onChanged: (value) {
              if (value != null) {
                onSettingsChanged(settings.copyWith(fftSize: value));
              }
            },
          ),
        ),
        _control(
          'Welch',
          SizedBox(
            height: 30,
            child: Transform.scale(
              scale: 0.7,
              child: Switch(
                key: const ValueKey('spectrum-welch'),
                value: settings.welch,
                onChanged: (value) =>
                    onSettingsChanged(settings.copyWith(welch: value)),
              ),
            ),
          ),
        ),
        _control(
          'Trace',
          _dropdown<SpectrumAveraging>(
            value: settings.averaging,
            items: SpectrumAveraging.values,
            label: _averagingLabel,
            onChanged: (value) {
              if (value != null) {
                onSettingsChanged(settings.copyWith(averaging: value));
              }
            },
          ),
        ),
        if (settings.averaging != SpectrumAveraging.off &&
            widget.onResetAveraging != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: TextButton.icon(
              onPressed: widget.onResetAveraging,
              icon: const Icon(Icons.restart_alt, size: 16),
              label: const Text('Reset', style: TextStyle(fontSize: 11)),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                minimumSize: const Size(0, 30),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(6),
                  side: const BorderSide(color: Color(0xFF475569)),
                ),
              ),
            ),
          ),
        _control(
          'Unit',
          _dropdown<SpectrumUnit>(
            value: settings.unit,
            items: SpectrumUnit.values,
            label: spectrumUnitLabel,
            onChanged: (value) {
              if (value != null) {
                onSettingsChanged(settings.copyWith(unit: value));
              }
            },
          ),
        ),
        _control(
          'Peak markers',
          _dropdown<int>(
            value: settings.peakCount,
            items: const [3, 5, 10],
            label: (value) => '$value',
            onChanged: (value) {
              if (value != null) {
                onSettingsChanged(settings.copyWith(peakCount: value));
              }
            },
          ),
        ),
        _control(
          'Logarithmic',
          SizedBox(
            height: 30,
            // 30% smaller than the default Material switch.
            child: Transform.scale(
              scale: 0.7,
              child: Switch(
                key: const ValueKey('spectrum-log-frequency'),
                value: logFrequency,
                onChanged: onLogFrequencyChanged,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _control(String label, Widget child) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white54, fontSize: 10),
        ),
        const SizedBox(height: 4),
        child,
      ],
    );
  }

  Widget _dropdown<T>({
    required T value,
    required List<T> items,
    required String Function(T) label,
    required ValueChanged<T?> onChanged,
  }) {
    final values = items.contains(value) ? items : [value, ...items];
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(4),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isDense: true,
          dropdownColor: const Color(0xFF172A45),
          style: const TextStyle(color: Colors.white, fontSize: 12),
          iconEnabledColor: Colors.white54,
          items: [
            for (final item in values)
              DropdownMenuItem<T>(value: item, child: Text(label(item))),
          ],
          onChanged: onChanged,
        ),
      ),
    );
  }

  Widget _buildViewportStatus(
    SpectrumAxisRange axis,
    double visibleMin,
    double visibleMax,
  ) {
    final span = visibleMax - visibleMin;
    final range =
        'View ${formatSpectrumFrequencyForSpan(visibleMin, span)}'
        ' – ${formatSpectrumFrequencyForSpan(visibleMax, span)}';
    final hint = viewport.isZoomed
        ? '${viewport.zoomLabel} · mouse wheel zooms · drag pans'
        : 'Mouse wheel zooms horizontally';
    return Row(
      children: [
        const Icon(Icons.zoom_in_map, size: 12, color: Colors.white38),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            range,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white54, fontSize: 10),
          ),
        ),
        const SizedBox(width: 8),
        Flexible(
          child: Text(
            hint,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.end,
            style: const TextStyle(color: Colors.white38, fontSize: 10),
          ),
        ),
      ],
    );
  }

  Widget _buildChart(SpectrumTrace? detail, SpectrumAxisRange axis) {
    final traces = result?.traces ?? const <SpectrumTrace>[];
    return SectionFrame(
      title: 'Spectrum',
      child: LayoutBuilder(
        builder: (context, constraints) {
          final plotWidth = math.max(
            1.0,
            constraints.maxWidth -
                spectrumPlotLeftPadding -
                spectrumPlotRightPadding,
          );
          final geometry = computeSpectrumPlotGeometry(
            size: Size(constraints.maxWidth, constraints.maxHeight),
            result: result,
            detailChannel: detail?.channel ?? selectedChannel,
            showAllChannels: showAllChannels,
            logFrequency: logFrequency,
            viewport: viewport,
          );
          final showCursors =
              geometry != null &&
              (widget.cursors.cursorsXEnabled ||
                  widget.cursors.cursorsYEnabled);
          return MouseRegion(
            cursor: _mouseCursor,
            onHover: (event) => _onChartHover(event, geometry),
            onExit: (_) => _onChartExit(),
            child: Listener(
              onPointerSignal: (event) =>
                  _handlePointerSignal(event, plotWidth, axis),
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onPanStart: (details) => _onChartPanStart(details, geometry),
                onPanUpdate: (details) => _onChartPanUpdate(details, geometry),
                onPanEnd: (_) => _onChartPanEnd(),
                onPanCancel: _onChartPanEnd,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        key: plotKey,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            CustomPaint(
                              painter: SpectrumPainter(
                                result: result,
                                detailChannel:
                                    detail?.channel ?? selectedChannel,
                                showAllChannels: showAllChannels,
                                logFrequency: logFrequency,
                                viewport: viewport,
                              ),
                              child: const SizedBox.expand(),
                            ),
                            if (showCursors)
                              CustomPaint(
                                key: const ValueKey('spectrum-cursor-overlay'),
                                painter: SpectrumCursorPainter(
                                  geometry: geometry,
                                  cursors: widget.cursors,
                                ),
                                child: const SizedBox.expand(),
                              ),
                          ],
                        ),
                      ),
                    ),
                    if (loading)
                      const Center(
                        child: SizedBox(
                          width: 28,
                          height: 28,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ),
                    if (!loading && traces.isEmpty)
                      const Center(
                        child: Text(
                          'Acquire a waveform to see the spectrum.',
                          style: TextStyle(color: Colors.white54, fontSize: 13),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildMetrics(SpectrumTrace trace) {
    final metrics = trace.metrics;
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        _metricCard(
          'Fundamental',
          '${formatSpectrumFrequency(metrics.fundamentalHz)}\n'
              '${_db(metrics.fundamentalDbfs)} dBFS',
          trace.channel,
        ),
        _metricCard(
          'THD',
          '${_percent(metrics.thdPercent)}\n${_db(metrics.thdDb)} dB',
          trace.channel,
        ),
        _metricCard('THD+N', '${_db(metrics.thdPlusNDb)} dB', trace.channel),
        _metricCard('SNR', '${_db(metrics.snrDb)} dB', trace.channel),
        _metricCard('SINAD', '${_db(metrics.sinadDb)} dB', trace.channel),
        _metricCard(
          'ENOB',
          metrics.enobBits.isFinite
              ? '${metrics.enobBits.toStringAsFixed(2)} bit'
              : '-',
          trace.channel,
        ),
        _metricCard('SFDR', '${_db(metrics.sfdrDb)} dBc', trace.channel),
        _metricCard(
          'Noise floor',
          '${_db(metrics.noiseFloorDbfs)} dBFS',
          trace.channel,
        ),
      ],
    );
  }

  Widget _metricCard(String label, String value, String channel) {
    final color = waveformChannelColor(channel);
    return Container(
      width: 118,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.35),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 9),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }

  Widget _buildPeaks(SpectrumTrace trace) {
    final color = waveformChannelColor(trace.channel);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.35),
        border: Border.all(color: color.withValues(alpha: 0.35)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Peak markers - ${trace.channel.toUpperCase()}',
            style: TextStyle(
              color: color,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(height: 4),
          if (trace.peaks.isEmpty)
            const Text(
              'No peaks above the noise threshold.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            )
          else
            Table(
              columnWidths: const {
                0: FixedColumnWidth(22),
                1: FlexColumnWidth(1.25),
                2: FlexColumnWidth(1.1),
                3: FlexColumnWidth(0.9),
                4: FlexColumnWidth(0.9),
              },
              children: [
                _tableRow(const [
                  '#',
                  'Frequency',
                  'Amplitude',
                  'dBFS',
                  'dBc',
                ], header: true),
                for (final peak in trace.peaks)
                  _tableRow([
                    '${peak.marker}',
                    formatSpectrumFrequency(peak.frequencyHz),
                    '${peak.amplitudeVpk.toStringAsFixed(4)} V',
                    _db(peak.dbfs),
                    _db(peak.relativeToFundamentalDb),
                  ]),
              ],
            ),
        ],
      ),
    );
  }

  TableRow _tableRow(List<String> cells, {bool header = false}) {
    return TableRow(
      children: [
        for (final cell in cells)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 3),
            child: Text(
              cell,
              style: TextStyle(
                color: header ? Colors.white70 : Colors.white,
                fontSize: header ? 9 : 10,
                fontWeight: header ? FontWeight.bold : FontWeight.normal,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
    );
  }

  List<int> _fftOptions() {
    final options = <int>{
      0,
      settings.fftSize,
      4096,
      8192,
      16384,
      65536,
      262144,
      1048576,
    };
    return options
        .where(
          (value) =>
              value == 0 ||
              value == settings.fftSize ||
              value <= settings.maxFftSize,
        )
        .toList()
      ..sort();
  }

  String _fftLabel(int value) =>
      value == 0 ? 'Auto' : '${(value / 1024).round()}k';

  String _channelLabel(String value) =>
      value == _allChannelsValue ? 'All channels' : value.toUpperCase();

  String _windowLabel(SpectrumWindow window) => switch (window) {
    SpectrumWindow.rectangular => 'Rectangular',
    SpectrumWindow.hann => 'Hann',
    SpectrumWindow.hamming => 'Hamming',
    SpectrumWindow.blackmanHarris => 'Blackman-Harris',
    SpectrumWindow.flatTop => 'Flat-top',
  };

  String _averagingLabel(SpectrumAveraging mode) => switch (mode) {
    SpectrumAveraging.off => 'Off',
    SpectrumAveraging.average => 'Average',
    SpectrumAveraging.peakHold => 'Peak hold',
    SpectrumAveraging.minHold => 'Min hold',
  };

  String _db(double value) => value.isFinite ? value.toStringAsFixed(1) : '-';

  String _percent(double value) =>
      value.isFinite ? '${value.toStringAsFixed(3)} %' : '-';
}
