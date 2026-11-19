import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../digital/digital_models.dart';
import '../digital/digital_waveform_painter.dart';
import '../waveform/waveform_models.dart' show ZoomState;

/// Digital chart with vertical drag-to-reposition and mouse wheel zoom.
///
/// Dragging over a visible channel moves that channel's lane; the offset is
/// expressed in lane-height units and persisted by the caller. The mouse
/// wheel zooms the time axis through [onZoomChanged].
class DigitalChart extends StatefulWidget {
  const DigitalChart({
    super.key,
    required this.traces,
    required this.channelVisible,
    required this.channelOffsets,
    required this.timebase,
    required this.tdDiv,
    required this.trdl,
    required this.zoom,
    required this.display,
    required this.digitalEnabled,
    required this.onZoomChanged,
    required this.onChannelRowChanged,
  });

  final List<DigitalTrace?> traces;
  final List<bool> channelVisible;
  final List<double> channelOffsets;
  final DigitalTimebase? timebase;
  final double tdDiv;
  final double trdl;
  final ZoomState zoom;
  final DigitalDisplaySettings display;
  final bool digitalEnabled;
  final ValueChanged<double> onZoomChanged;
  final void Function(int channel, int targetRow) onChannelRowChanged;

  @override
  State<DigitalChart> createState() => _DigitalChartState();
}

class _DigitalChartState extends State<DigitalChart> {
  /// Zoom range applied by the mouse wheel.
  static const double minZoom = 1.0;
  static const double maxZoom = 4.0;

  /// Scroll distance (logical pixels) that multiplies the zoom by 1.25.
  static const double _scrollNotch = 120.0;

  int? _draggingChannel;

  /// Zoom target of the current frame, so several wheel events within one
  /// frame compound instead of overwriting each other before the parent
  /// rebuilds with the new zoom.
  double? _wheelZoom;

  @override
  void didUpdateWidget(DigitalChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.zoom.zoomFactor != oldWidget.zoom.zoomFactor) {
      _wheelZoom = null;
    }
  }

  /// Zooms the time axis with the mouse wheel: scrolling up zooms in,
  /// scrolling down zooms out, clamped to [minZoom]–[maxZoom].
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final double dy = event.scrollDelta.dy;
    if (dy == 0) return;
    final double base = _wheelZoom ?? widget.zoom.zoomFactor;
    final double next = (base * math.pow(1.25, -dy / _scrollNotch))
        .clamp(minZoom, maxZoom)
        .toDouble();
    if (next == base) return;
    _wheelZoom = next;
    widget.onZoomChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final laneAreaHeight = widget.display.busEnabled
            ? math.max(
                0.0,
                size.height -
                    DigitalWaveformPainter.busStripHeightFor(widget.traces),
              )
            : size.height;
        final laneHeight = digitalLaneHeight(laneAreaHeight);
        return Listener(
          onPointerSignal: _onPointerSignal,
          child: MouseRegion(
            cursor: _draggingChannel != null
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.grab,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanStart: (details) {
                final channel = _hitTestChannel(
                  details.localPosition.dy,
                  laneAreaHeight,
                  laneHeight,
                );
                if (channel == null) return;
                setState(() => _draggingChannel = channel);
              },
              onPanUpdate: (details) {
                final channel = _draggingChannel;
                if (channel == null ||
                    laneHeight <= 0 ||
                    details.localPosition.dy >= laneAreaHeight) {
                  return;
                }
                final row = (details.localPosition.dy / laneHeight)
                    .floor()
                    .clamp(0, digitalLaneCount - 1);
                widget.onChannelRowChanged(channel, row);
              },
              onPanEnd: (_) => _stopDrag(),
              onPanCancel: _stopDrag,
              child: RepaintBoundary(
                child: CustomPaint(
                  key: const ValueKey('digital-chart'),
                  painter: DigitalWaveformPainter(
                    traces: widget.traces,
                    channelVisible: widget.channelVisible,
                    channelOffsets: widget.channelOffsets,
                    timebase: widget.timebase,
                    tdDiv: widget.tdDiv,
                    trdl: widget.trdl,
                    zoom: widget.zoom,
                    display: widget.display,
                    digitalEnabled: widget.digitalEnabled,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _stopDrag() {
    if (_draggingChannel == null) return;
    setState(() => _draggingChannel = null);
  }

  int? _hitTestChannel(double y, double height, double laneHeight) {
    if (laneHeight <= 0 || y < 0 || y >= height) return null;
    int? best;
    var bestDistance = laneHeight * 0.75;
    for (var channel = 0; channel < 16; channel++) {
      if (!widget.channelVisible[channel]) continue;
      final center = digitalChannelCenterY(
        channel,
        height,
        widget.channelOffsets[channel],
      );
      final distance = (y - center).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = channel;
      }
    }
    return best;
  }
}
