import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../digital/digital_models.dart';
import '../digital/digital_waveform_painter.dart';
import '../waveform/waveform_models.dart' show ZoomState;

/// Digital chart with vertical drag-to-reposition, mouse wheel zoom and
/// automatic hover time measurement.
///
/// Dragging over a visible channel moves that channel's lane; the offset is
/// expressed in lane-height units and persisted by the caller. The mouse
/// wheel zooms the time axis through [onZoomChanged]. Hovering a data lane
/// annotates both phase halves of the rectangular period under the pointer.
/// Time markers ([markers]) are draggable vertical lines; right-clicking a
/// marker handle opens the delete menu.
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
    required this.markers,
    required this.markerDistanceFraction,
    required this.onMarkerMoved,
    required this.onMarkerDeleted,
    required this.onMarkerDistanceMoved,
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
  final List<double> markers;
  final double markerDistanceFraction;
  final void Function(int markerIndex, double time) onMarkerMoved;
  final ValueChanged<int> onMarkerDeleted;
  final ValueChanged<double> onMarkerDistanceMoved;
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
  int? _draggingMarker;
  bool _draggingMarkerDistance = false;

  /// Zoom target of the current frame, so several wheel events within one
  /// frame compound instead of overwriting each other before the parent
  /// rebuilds with the new zoom.
  double? _wheelZoom;

  /// Channel and local x position under the hover measurement, or `null`
  /// when the pointer is not over a data lane.
  int? _hoverChannel;
  double? _hoverX;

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

  /// Tracks the hovered data lane and x position for the automatic time
  /// measurement. Sub-pixel moves keep the previous state to limit repaints.
  void _onHover(
    PointerHoverEvent event,
    double laneAreaHeight,
    double laneHeight,
  ) {
    final double dx = event.localPosition.dx;
    final int? channel = _hitTestChannel(
      event.localPosition.dy,
      laneAreaHeight,
      laneHeight,
    );
    final bool valid =
        channel != null && dx >= DigitalWaveformPainter.labelGutter;
    final int? nextChannel = valid ? channel : null;
    final double? nextX = valid ? dx : null;
    if (nextChannel == _hoverChannel &&
        (nextX == null || _hoverX == null || (nextX - _hoverX!).abs() < 0.5)) {
      return;
    }
    setState(() {
      _hoverChannel = nextChannel;
      _hoverX = nextX;
    });
  }

  void _clearHover() {
    if (_hoverChannel == null && _hoverX == null) return;
    setState(() {
      _hoverChannel = null;
      _hoverX = null;
    });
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
            cursor:
                _draggingChannel != null ||
                    _draggingMarker != null ||
                    _draggingMarkerDistance
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.basic,
            onHover: (event) => _onHover(event, laneAreaHeight, laneHeight),
            onExit: (_) => _clearHover(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onSecondaryTapUp: (details) {
                final markerIndex = _hitMarker(
                  details.localPosition,
                  size.width,
                  laneAreaHeight,
                );
                if (markerIndex != null) {
                  unawaited(
                    _showMarkerMenu(details.globalPosition, markerIndex),
                  );
                }
              },
              onPanStart: (details) {
                final markerIndex = _hitMarker(
                  details.localPosition,
                  size.width,
                  laneAreaHeight,
                );
                if (markerIndex != null) {
                  setState(() => _draggingMarker = markerIndex);
                  return;
                }
                if (_hitMarkerDistance(
                  details.localPosition,
                  size.width,
                  laneAreaHeight,
                )) {
                  setState(() => _draggingMarkerDistance = true);
                  return;
                }
                final channel = _hitTestChannel(
                  details.localPosition.dy,
                  laneAreaHeight,
                  laneHeight,
                );
                if (channel == null) return;
                setState(() => _draggingChannel = channel);
              },
              onPanUpdate: (details) {
                final marker = _draggingMarker;
                if (marker != null) {
                  final time = _timeForX(details.localPosition.dx, size.width);
                  if (time != null) widget.onMarkerMoved(marker, time);
                  return;
                }
                if (_draggingMarkerDistance) {
                  if (laneAreaHeight > 0) {
                    final fraction = (details.localPosition.dy / laneAreaHeight)
                        .clamp(0.03, 0.97);
                    widget.onMarkerDistanceMoved(fraction.toDouble());
                  }
                  return;
                }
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
              child: Stack(
                children: [
                  Positioned.fill(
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
                  Positioned.fill(
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: DigitalHoverMeasurementPainter(
                          traces: widget.traces,
                          channelVisible: widget.channelVisible,
                          channelOffsets: widget.channelOffsets,
                          timebase: widget.timebase,
                          tdDiv: widget.tdDiv,
                          trdl: widget.trdl,
                          zoom: widget.zoom,
                          display: widget.display,
                          digitalEnabled: widget.digitalEnabled,
                          // Copy so in-place marker edits invalidate the
                          // painter's shouldRepaint comparison.
                          markerTimes: List<double>.of(widget.markers),
                          markerDistanceFraction: widget.markerDistanceFraction,
                          hoverChannel: _hoverChannel,
                          hoverX: _hoverX,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  void _stopDrag() {
    if (_draggingChannel == null &&
        _draggingMarker == null &&
        !_draggingMarkerDistance) {
      return;
    }
    setState(() {
      _draggingChannel = null;
      _draggingMarker = null;
      _draggingMarkerDistance = false;
    });
  }

  /// Whether [local] is on the marker distance row, which is vertically
  /// draggable when at least two markers exist.
  bool _hitMarkerDistance(Offset local, double width, double laneAreaHeight) {
    if (widget.markers.length < 2 || laneAreaHeight <= 0) return false;
    final double plotWidth = width - DigitalWaveformPainter.labelGutter;
    if (plotWidth <= 0) return false;
    final range = digitalVisibleTimeRange(
      widget.tdDiv,
      widget.trdl,
      widget.zoom,
    );
    final double span = range.max - range.min;
    if (span <= 0) return false;
    var minX = double.infinity;
    var maxX = -double.infinity;
    for (final marker in widget.markers) {
      final double x =
          DigitalWaveformPainter.labelGutter +
          (marker - range.min) / span * plotWidth;
      if (x < minX) minX = x;
      if (x > maxX) maxX = x;
    }
    final double distanceY = digitalMarkerDistanceY(
      laneAreaHeight,
      widget.markerDistanceFraction,
    );
    return local.dx >= DigitalWaveformPainter.labelGutter &&
        local.dx >= minX - 12.0 &&
        local.dx <= maxX + 12.0 &&
        local.dy >= distanceY - 26.0 &&
        local.dy <= distanceY + 10.0;
  }

  /// Returns the marker whose handle or vertical line is under [local], if
  /// any. Markers take priority over channel lane dragging.
  int? _hitMarker(Offset local, double width, double laneAreaHeight) {
    final double plotWidth = width - DigitalWaveformPainter.labelGutter;
    if (plotWidth <= 0 || local.dy > laneAreaHeight) return null;
    final range = digitalVisibleTimeRange(
      widget.tdDiv,
      widget.trdl,
      widget.zoom,
    );
    final double span = range.max - range.min;
    if (span <= 0) return null;
    for (var index = 0; index < widget.markers.length; index++) {
      final double x =
          DigitalWaveformPainter.labelGutter +
          (widget.markers[index] - range.min) / span * plotWidth;
      final Rect handle = digitalMarkerTriangleRect(x);
      if (handle.inflate(3).contains(local)) return index;
      if (local.dx >= DigitalWaveformPainter.labelGutter &&
          (local.dx - x).abs() <= 4.0) {
        return index;
      }
    }
    return null;
  }

  /// Time under the local x position [x], clamped to the visible range.
  double? _timeForX(double x, double width) {
    final double plotWidth = width - DigitalWaveformPainter.labelGutter;
    if (plotWidth <= 0) return null;
    final range = digitalVisibleTimeRange(
      widget.tdDiv,
      widget.trdl,
      widget.zoom,
    );
    final double span = range.max - range.min;
    if (span <= 0) return null;
    final double fraction =
        ((x - DigitalWaveformPainter.labelGutter) / plotWidth).clamp(0.0, 1.0);
    return range.min + fraction * span;
  }

  Future<void> _showMarkerMenu(Offset globalPosition, int markerIndex) async {
    final RenderObject? overlay = Overlay.of(
      context,
    ).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final int? selected = await showMenu<int>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<int>>[
        PopupMenuItem<int>(
          value: markerIndex,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.delete_outline, size: 16),
              const SizedBox(width: 8),
              Text('Delete marker ${markerIndex + 1}'),
            ],
          ),
        ),
      ],
    );
    if (selected != null) widget.onMarkerDeleted(selected);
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
