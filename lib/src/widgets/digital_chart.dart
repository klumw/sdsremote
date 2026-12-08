import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../digital/digital_models.dart';
import '../digital/digital_waveform_painter.dart';
import '../digital/protocols/protocol_models.dart';
import '../waveform/waveform_models.dart' show WaveformData, ZoomState;

/// Digital chart with vertical drag-to-reposition, mouse wheel zoom and
/// automatic hover time measurement.
///
/// Dragging over a visible channel moves that channel's lane; the offset is
/// expressed in lane-height units and persisted by the caller. The mouse
/// wheel zooms the time axis through [onZoomChanged]. Hovering a data lane
/// annotates both phase halves of the rectangular period under the pointer.
/// Time markers ([markers]) are draggable vertical lines; right-clicking a
/// marker handle opens the label/delete menu. Right-clicking a D0–D15 label
/// in the gutter edits that channel's custom name. While zoomed, a horizontal
/// drag anywhere pans the visible time window while a vertical drag on a lane
/// still repositions that channel; when not zoomed, dragging a lane repositions
/// the channel.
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
    required this.markerLabels,
    required this.markerDistanceFraction,
    required this.channelLabels,
    required this.onMarkerMoved,
    required this.onMarkerDeleted,
    required this.onMarkerDistanceMoved,
    required this.onMarkerLabelChanged,
    required this.onChannelLabelChanged,
    required this.onZoomChanged,
    required this.onPanXChanged,
    required this.onChannelRowChanged,
    this.analogChannelCount = 0,
    this.analogTraces = const <WaveformData?>[],
    this.analogLogicTraces = const <DigitalTrace?>[],
    this.analogChannelVisible = const <bool>[],
    this.analogChannelOffsets = const <double>[],
    this.showDigitalLanes = true,
    this.onAnalogChannelRowChanged,
    this.decodeResult,
    this.decodeHighlightIndices = const <int>{},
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
  final List<String?> markerLabels;
  final double markerDistanceFraction;
  final List<String?> channelLabels;
  final ProtocolDecodeResult? decodeResult;

  /// Indices of decoded elements that match the protocol search.
  final Set<int> decodeHighlightIndices;

  final void Function(int markerIndex, double time) onMarkerMoved;
  final ValueChanged<int> onMarkerDeleted;
  final ValueChanged<double> onMarkerDistanceMoved;
  final void Function(int markerIndex, String? label) onMarkerLabelChanged;
  final void Function(int channel, String? label) onChannelLabelChanged;
  final ValueChanged<double> onZoomChanged;
  final ValueChanged<double> onPanXChanged;
  final void Function(int channel, int targetRow) onChannelRowChanged;

  /// Number of analog lanes shown above the digital lanes.
  final int analogChannelCount;

  /// Compressed analog waveforms, index 0 = CH1.
  final List<WaveformData?> analogTraces;

  /// Logic-level conversion of the analog lanes for the hover measurement.
  final List<DigitalTrace?> analogLogicTraces;

  /// Local visibility of the analog channels.
  final List<bool> analogChannelVisible;

  /// Analog lane positions inside the analog band.
  final List<double> analogChannelOffsets;

  /// Whether the 16 digital lane rows are part of the chart layout.
  ///
  /// Two-channel instruments have no digital lines; the analog lanes then
  /// fill the complete lane area and the bus strip is hidden.
  final bool showDigitalLanes;

  /// Moves an analog channel to an analog lane row.
  final void Function(int channel, int targetRow)? onAnalogChannelRowChanged;

  /// Zoom range applied by the mouse wheel.
  static const double minZoom = 1.0;
  static const double maxZoom = 16.0;

  @override
  State<DigitalChart> createState() => _DigitalChartState();
}

class _DigitalChartState extends State<DigitalChart> {
  /// Scroll distance (logical pixels) that multiplies the zoom by 1.25.
  static const double _scrollNotch = 120.0;

  int? _draggingChannel;
  int? _draggingAnalogChannel;
  int? _draggingMarker;
  bool _draggingMarkerDistance = false;
  bool _draggingView = false;
  double _panDragStartPanX = 0.0;
  double _panDragStartX = 0.0;

  /// Pointer-down position of the current drag, used to decide between a
  /// vertical lane drag and a horizontal view pan while zoomed.
  Offset? _panDownPosition;

  /// Pending zoomed drag: its start position and the lane under it. The
  /// direction is decided on the first update, because the pan-start details
  /// still report the pointer-down position.
  Offset? _pendingDragStart;
  int? _pendingDragChannel;
  int? _pendingAnalogChannel;

  /// Zoom target of the current frame, so several wheel events within one
  /// frame compound instead of overwriting each other before the parent
  /// rebuilds with the new zoom.
  double? _wheelZoom;

  /// Channel and local x position under the hover measurement, or `null`
  /// when the pointer is not over a data lane.
  int? _hoverChannel;
  double? _hoverX;

  /// Decoded item under the pointer in the decode strip, when hovering one.
  DecodedItem? _hoverDecodeItem;

  @override
  void didUpdateWidget(DigitalChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.zoom.zoomFactor != oldWidget.zoom.zoomFactor) {
      _wheelZoom = null;
    }
  }

  /// Zooms the time axis with the mouse wheel: scrolling up zooms in,
  /// scrolling down zooms out, clamped to [DigitalChart.minZoom]–
  /// [DigitalChart.maxZoom].
  void _onPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    final double dy = event.scrollDelta.dy;
    if (dy == 0) return;
    final double base = _wheelZoom ?? widget.zoom.zoomFactor;
    final double next = (base * math.pow(1.25, -dy / _scrollNotch))
        .clamp(DigitalChart.minZoom, DigitalChart.maxZoom)
        .toDouble();
    if (next == base) return;
    _wheelZoom = next;
    widget.onZoomChanged(next);
  }

  /// Tracks the hovered data lane, x position and decode chip. Sub-pixel
  /// moves keep the previous state to limit repaints.
  void _onHover(
    PointerHoverEvent event,
    Size size,
    double laneAreaHeight,
    double laneHeight,
  ) {
    final double dx = event.localPosition.dx;
    final lane = _hitTestLane(
      event.localPosition.dy,
      laneAreaHeight,
      laneHeight,
    );
    final bool valid = lane != null && dx >= DigitalWaveformPainter.labelGutter;
    final int? nextChannel = valid
        ? (lane.analog ? digitalLaneCount + lane.channel : lane.channel)
        : null;
    final double? nextX = valid ? dx : null;
    final DecodedItem? nextDecodeItem = DigitalWaveformPainter.decodeItemAt(
      result: widget.decodeResult,
      local: event.localPosition,
      size: size,
      decodeTop: digitalMarkerBandHeight + laneAreaHeight,
      tdDiv: widget.tdDiv,
      trdl: widget.trdl,
      zoom: widget.zoom,
    );
    if (nextChannel == _hoverChannel &&
        identical(nextDecodeItem, _hoverDecodeItem) &&
        (nextX == null || _hoverX == null || (nextX - _hoverX!).abs() < 0.5)) {
      return;
    }
    setState(() {
      _hoverChannel = nextChannel;
      _hoverX = nextX;
      _hoverDecodeItem = nextDecodeItem;
    });
  }

  void _clearHover() {
    if (_hoverChannel == null && _hoverX == null && _hoverDecodeItem == null) {
      return;
    }
    setState(() {
      _hoverChannel = null;
      _hoverX = null;
      _hoverDecodeItem = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        // The bus strip decodes the digital lines; it has no meaning when the
        // instrument has no digital lanes.
        final display = widget.showDigitalLanes
            ? widget.display
            : widget.display.copyWith(busEnabled: false);
        final laneAreaHeight = math.max(
          0.0,
          size.height -
              digitalMarkerBandHeight -
              DigitalWaveformPainter.bottomStripHeightFor(
                traces: widget.traces,
                display: display,
                decode: widget.decodeResult,
              ),
        );
        final laneHeight = digitalLaneHeight(
          laneAreaHeight,
          analogChannelCount: widget.analogChannelCount,
          showDigitalLanes: widget.showDigitalLanes,
        );
        return Listener(
          onPointerSignal: _onPointerSignal,
          child: MouseRegion(
            cursor:
                _draggingChannel != null ||
                    _draggingAnalogChannel != null ||
                    _draggingMarker != null ||
                    _draggingMarkerDistance ||
                    _draggingView ||
                    _pendingDragStart != null
                ? SystemMouseCursors.grabbing
                : SystemMouseCursors.basic,
            onHover: (event) =>
                _onHover(event, size, laneAreaHeight, laneHeight),
            onExit: (_) => _clearHover(),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onPanDown: (details) {
                _panDownPosition = details.localPosition;
              },
              onSecondaryTapUp: (details) {
                if (details.localPosition.dx <
                    DigitalWaveformPainter.labelGutter) {
                  final channel = _channelAtLane(
                    details.localPosition.dy,
                    laneAreaHeight,
                    laneHeight,
                  );
                  if (channel != null) {
                    unawaited(
                      _showChannelLabelMenu(details.globalPosition, channel),
                    );
                  }
                  return;
                }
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
                // While zoomed, defer the drag mode to the first update: the
                // pan-start details still carry the pointer-down position, so
                // the movement direction is not known yet.
                if (widget.zoom.zoomFactor > 1.0) {
                  final Offset start =
                      _panDownPosition ?? details.localPosition;
                  final lane = _hitTestLane(
                    start.dy,
                    laneAreaHeight,
                    laneHeight,
                  );
                  setState(() {
                    _pendingDragStart = start;
                    _pendingDragChannel = lane != null && !lane.analog
                        ? lane.channel
                        : null;
                    _pendingAnalogChannel = lane != null && lane.analog
                        ? lane.channel
                        : null;
                  });
                  return;
                }
                final lane = _hitTestLane(
                  details.localPosition.dy,
                  laneAreaHeight,
                  laneHeight,
                );
                if (lane == null) return;
                setState(() {
                  if (lane.analog) {
                    _draggingAnalogChannel = lane.channel;
                  } else {
                    _draggingChannel = lane.channel;
                  }
                });
              },
              onPanUpdate: (details) {
                final Offset? pendingStart = _pendingDragStart;
                if (pendingStart != null) {
                  final Offset delta = details.localPosition - pendingStart;
                  if (delta.dx.abs() < 2.0 && delta.dy.abs() < 2.0) return;
                  final int? pendingChannel = _pendingDragChannel;
                  final int? pendingAnalog = _pendingAnalogChannel;
                  setState(() {
                    _pendingDragStart = null;
                    _pendingDragChannel = null;
                    _pendingAnalogChannel = null;
                    final bool vertical = delta.dy.abs() > delta.dx.abs();
                    if (vertical && pendingAnalog != null) {
                      _draggingAnalogChannel = pendingAnalog;
                    } else if (vertical && pendingChannel != null) {
                      _draggingChannel = pendingChannel;
                    } else {
                      _draggingView = true;
                      _panDragStartPanX = widget.zoom.panX;
                      _panDragStartX = pendingStart.dx;
                      _hoverChannel = null;
                      _hoverX = null;
                      _hoverDecodeItem = null;
                    }
                  });
                }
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
                if (_draggingView) {
                  final double plotWidth =
                      size.width - DigitalWaveformPainter.labelGutter;
                  if (plotWidth > 0) {
                    final double dx = details.localPosition.dx - _panDragStartX;
                    // Moving the content right shows earlier times.
                    final double nextPanX =
                        _panDragStartPanX -
                        dx / plotWidth / widget.zoom.zoomFactor;
                    widget.onPanXChanged(nextPanX);
                  }
                  return;
                }
                final double laneY =
                    details.localPosition.dy - digitalMarkerBandHeight;
                if (laneHeight <= 0 || laneY < 0 || laneY >= laneAreaHeight) {
                  return;
                }
                final int? analogChannel = _draggingAnalogChannel;
                if (analogChannel != null) {
                  if (widget.analogChannelCount <= 0) return;
                  final row = (laneY / laneHeight).floor().clamp(
                    0,
                    widget.analogChannelCount - 1,
                  );
                  widget.onAnalogChannelRowChanged?.call(analogChannel, row);
                  return;
                }
                final channel = _draggingChannel;
                if (channel == null) return;
                final double digitalY =
                    laneY -
                    analogLaneBandHeight(
                      laneAreaHeight,
                      widget.analogChannelCount,
                      showDigitalLanes: widget.showDigitalLanes,
                    );
                if (!widget.showDigitalLanes || digitalY < 0) return;
                final row = (digitalY / laneHeight).floor().clamp(
                  0,
                  digitalLaneCount - 1,
                );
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
                          display: display,
                          digitalEnabled: widget.digitalEnabled,
                          showDigitalLanes: widget.showDigitalLanes,
                          // Copy so in-place label edits invalidate the
                          // painter's shouldRepaint comparison.
                          channelLabels: List<String?>.of(widget.channelLabels),
                          analogChannelCount: widget.analogChannelCount,
                          analogTraces: widget.analogTraces,
                          analogChannelVisible: widget.analogChannelVisible,
                          analogChannelOffsets: widget.analogChannelOffsets,
                          decodeResult: widget.decodeResult,
                          decodeHighlightIndices: widget.decodeHighlightIndices,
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
                          display: display,
                          digitalEnabled: widget.digitalEnabled,
                          showDigitalLanes: widget.showDigitalLanes,
                          analogChannelCount: widget.analogChannelCount,
                          analogLogicTraces: widget.analogLogicTraces,
                          analogChannelVisible: widget.analogChannelVisible,
                          analogChannelOffsets: widget.analogChannelOffsets,
                          // Copy so in-place marker edits invalidate the
                          // painter's shouldRepaint comparison.
                          markerTimes: List<double>.of(widget.markers),
                          markerLabels: List<String?>.of(widget.markerLabels),
                          markerDistanceFraction: widget.markerDistanceFraction,
                          hoverChannel: _hoverChannel,
                          hoverX: _hoverX,
                          hoverDecodeItem: _hoverDecodeItem,
                          decodeResult: widget.decodeResult,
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
        _draggingAnalogChannel == null &&
        _draggingMarker == null &&
        !_draggingMarkerDistance &&
        !_draggingView &&
        _pendingDragStart == null) {
      return;
    }
    setState(() {
      _draggingChannel = null;
      _draggingAnalogChannel = null;
      _draggingMarker = null;
      _draggingMarkerDistance = false;
      _draggingView = false;
      _pendingDragStart = null;
      _pendingDragChannel = null;
      _pendingAnalogChannel = null;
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
    if (plotWidth <= 0 || local.dy > digitalMarkerBandHeight + laneAreaHeight) {
      return null;
    }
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

  String? _markerLabel(int index) =>
      index >= 0 && index < widget.markerLabels.length
      ? widget.markerLabels[index]
      : null;

  String? _channelLabel(int channel) =>
      channel >= 0 && channel < widget.channelLabels.length
      ? widget.channelLabels[channel]
      : null;

  Widget _menuRow(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [Icon(icon, size: 16), const SizedBox(width: 8), Text(text)],
  );

  /// Channel occupying the lane under [y], independent of its visibility so
  /// hidden channels can be labelled too. Only digital labels are editable.
  int? _channelAtLane(double y, double laneAreaHeight, double laneHeight) {
    if (!widget.showDigitalLanes) return null;
    final double analogHeight = analogLaneBandHeight(
      laneAreaHeight,
      widget.analogChannelCount,
      showDigitalLanes: widget.showDigitalLanes,
    );
    final double digitalHeight = laneAreaHeight - analogHeight;
    final double laneY = y - digitalMarkerBandHeight - analogHeight;
    if (laneHeight <= 0 || laneY < 0 || laneY >= digitalHeight) return null;
    final int row = (laneY / laneHeight).floor().clamp(0, digitalLaneCount - 1);
    for (var channel = 0; channel < 16; channel++) {
      final double offset = widget.channelOffsets[channel];
      final int channelRow = channel + (offset.isFinite ? offset.round() : 0);
      if (channelRow == row) return channel;
    }
    return null;
  }

  Future<void> _showMarkerMenu(Offset globalPosition, int markerIndex) async {
    final RenderObject? overlay = Overlay.of(
      context,
    ).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final String? current = _markerLabel(markerIndex);
    final bool hasLabel = current != null && current.isNotEmpty;
    final String? selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'edit-label',
          child: _menuRow(
            Icons.label_outline,
            hasLabel ? 'Edit label…' : 'Add label…',
          ),
        ),
        if (hasLabel)
          PopupMenuItem<String>(
            value: 'delete-label',
            child: _menuRow(Icons.label_off_outlined, 'Delete label'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'delete-marker',
          child: _menuRow(Icons.delete_outline, 'Delete marker'),
        ),
      ],
    );
    if (selected == null || !mounted) return;
    if (selected == 'edit-label') {
      final String? label = await _promptLabel(
        'Label for marker ${markerIndex + 1}',
        current,
      );
      if (!mounted) return;
      if (label != null) {
        widget.onMarkerLabelChanged(markerIndex, label.isEmpty ? null : label);
      }
    } else if (selected == 'delete-label') {
      widget.onMarkerLabelChanged(markerIndex, null);
    } else if (selected == 'delete-marker') {
      widget.onMarkerDeleted(markerIndex);
    }
  }

  Future<void> _showChannelLabelMenu(Offset globalPosition, int channel) async {
    final RenderObject? overlay = Overlay.of(
      context,
    ).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final String? current = _channelLabel(channel);
    final bool hasLabel = current != null && current.isNotEmpty;
    final String? selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'edit-label',
          child: _menuRow(
            Icons.label_outline,
            hasLabel ? 'Edit label…' : 'Add label…',
          ),
        ),
        if (hasLabel)
          PopupMenuItem<String>(
            value: 'delete-label',
            child: _menuRow(Icons.label_off_outlined, 'Delete label'),
          ),
      ],
    );
    if (selected == null || !mounted) return;
    if (selected == 'edit-label') {
      final String? label = await _promptLabel('Label for D$channel', current);
      if (!mounted) return;
      if (label != null) {
        widget.onChannelLabelChanged(channel, label.isEmpty ? null : label);
      }
    } else if (selected == 'delete-label') {
      widget.onChannelLabelChanged(channel, null);
    }
  }

  /// Prompts for a label text. Returns `null` when cancelled, otherwise the
  /// trimmed text; an empty result means the caller should delete the label.
  Future<String?> _promptLabel(String title, String? initial) async {
    final String? result = await showDialog<String>(
      context: context,
      builder: (context) => _LabelDialog(title: title, initial: initial ?? ''),
    );
    return result?.trim();
  }

  /// Lane under [y]: an analog row inside the analog band or a digital row.
  ({int channel, bool analog})? _hitTestLane(
    double y,
    double laneAreaHeight,
    double laneHeight,
  ) {
    final double laneY = y - digitalMarkerBandHeight;
    if (laneHeight <= 0 || laneY < 0 || laneY >= laneAreaHeight) return null;
    final double analogHeight = analogLaneBandHeight(
      laneAreaHeight,
      widget.analogChannelCount,
      showDigitalLanes: widget.showDigitalLanes,
    );
    if (laneY < analogHeight) {
      int? best;
      var bestDistance = laneHeight * 0.75;
      for (var channel = 0; channel < widget.analogChannelCount; channel++) {
        if (channel >= widget.analogChannelVisible.length ||
            !widget.analogChannelVisible[channel]) {
          continue;
        }
        final double offset = channel < widget.analogChannelOffsets.length
            ? widget.analogChannelOffsets[channel]
            : 0.0;
        final double center = (channel + 0.5 + offset) * laneHeight;
        final double distance = (laneY - center).abs();
        if (distance < bestDistance) {
          bestDistance = distance;
          best = channel;
        }
      }
      return best == null ? null : (channel: best, analog: true);
    }
    final double digitalY = laneY - analogHeight;
    final double digitalHeight = laneAreaHeight - analogHeight;
    if (!widget.showDigitalLanes || digitalY < 0 || digitalY >= digitalHeight) {
      return null;
    }
    int? best;
    var bestDistance = laneHeight * 0.75;
    for (var channel = 0; channel < 16; channel++) {
      if (!widget.channelVisible[channel]) continue;
      final double center =
          (channel + 0.5 + widget.channelOffsets[channel]) * laneHeight;
      final double distance = (digitalY - center).abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        best = channel;
      }
    }
    return best == null ? null : (channel: best, analog: false);
  }
}

/// Dialog that owns its [TextEditingController], so the controller outlives
/// the dialog's exit animation and the [TextField] unmount.
class _LabelDialog extends StatefulWidget {
  const _LabelDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_LabelDialog> createState() => _LabelDialogState();
}

class _LabelDialogState extends State<_LabelDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 24,
        decoration: const InputDecoration(
          hintText: 'Label text',
          counterText: '',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}
