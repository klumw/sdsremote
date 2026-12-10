import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../instrument/measurement.dart' show formatMeasurementValue;
import '../waveform/waveform_measurements.dart' show formatTime;
import '../waveform/waveform_models.dart'
    show WaveformData, ZoomState, waveformChannelColors;
import 'digital_models.dart';
import 'protocols/protocol_models.dart';

/// Number of digital lanes in the chart.
const int digitalLaneCount = 16;

/// Maximum number of analog lanes shown above the digital lanes.
const int maxAnalogLaneCount = 4;

/// Total number of lanes: the analog band plus the digital lanes.
///
/// Two-channel instruments have no digital lines; [showDigitalLanes] removes
/// their rows so the analog band fills the chart.
int digitalTotalLaneCount(
  int analogChannelCount, {
  bool showDigitalLanes = true,
}) =>
    (analogChannelCount < 0 ? 0 : analogChannelCount) +
    (showDigitalLanes ? digitalLaneCount : 0);

/// Height of one lane.
///
/// The analog band shares the row height with the digital lanes, so the
/// chart keeps one common lane grid.
double digitalLaneHeight(
  double height, {
  int analogChannelCount = 0,
  bool showDigitalLanes = true,
}) {
  final int total = digitalTotalLaneCount(
    analogChannelCount,
    showDigitalLanes: showDigitalLanes,
  );
  return total <= 0 ? 0.0 : height / total;
}

/// Height of the analog lane band above the digital lanes.
double analogLaneBandHeight(
  double height,
  int analogChannelCount, {
  bool showDigitalLanes = true,
}) =>
    (analogChannelCount < 0 ? 0 : analogChannelCount) *
    digitalLaneHeight(
      height,
      analogChannelCount: analogChannelCount,
      showDigitalLanes: showDigitalLanes,
    );

/// Y coordinate of an analog channel's lane centre inside the analog band.
///
/// [offset] is the local vertical position in lane-height units; 0 keeps the
/// channel in its default lane.
double analogChannelCenterY(
  int channel,
  double height,
  int analogChannelCount,
  double offset, {
  bool showDigitalLanes = true,
}) =>
    ((channel + 0.5) + offset) *
    digitalLaneHeight(
      height,
      analogChannelCount: analogChannelCount,
      showDigitalLanes: showDigitalLanes,
    );

/// Y coordinate of a digital channel's lane centre.
///
/// The analog band sits above the digital lanes, so the digital rows start
/// after [analogChannelCount] lane heights. [offset] is relative to the
/// channel's default lane inside the digital band.
double digitalChannelCenterY(
  int channel,
  double height,
  double offset, {
  int analogChannelCount = 0,
  bool showDigitalLanes = true,
}) =>
    analogLaneBandHeight(
      height,
      analogChannelCount,
      showDigitalLanes: showDigitalLanes,
    ) +
    ((channel + 0.5) + offset) *
        digitalLaneHeight(
          height,
          analogChannelCount: analogChannelCount,
          showDigitalLanes: showDigitalLanes,
        );

/// Visible time range of the digital chart for [tdDiv] at [zoom].
({double min, double max}) digitalVisibleTimeRange(
  double tdDiv,
  double trdl,
  ZoomState zoom,
) {
  final double displaySpan = tdDiv * DigitalWaveformPainter.hDivisions;
  final double centerTime = trdl + (zoom.panX - 0.5) * displaySpan;
  final double visibleSpan = displaySpan / zoom.zoomFactor;
  return (min: centerTime - visibleSpan / 2, max: centerTime + visibleSpan / 2);
}

/// Height of the band above the topmost data lane. The upper part holds the
/// marker triangles, the lower part the time ruler, so hover annotations over
/// the lanes cannot cover either.
const double digitalMarkerBandHeight = 34.0;

/// Height of the time ruler row at the bottom of the marker band.
const double digitalTimeRulerHeight = 14.0;

/// Geometry of the triangular marker handle inside the marker band.
const double digitalMarkerHalfWidth = 11.0;
const double digitalMarkerHeight = 14.0;
const double digitalMarkerTop = 2.0;

/// Rect of the triangular marker handle anchored at [x].
Rect digitalMarkerTriangleRect(double x) => Rect.fromLTWH(
  x - digitalMarkerHalfWidth,
  digitalMarkerTop,
  digitalMarkerHalfWidth * 2,
  digitalMarkerHeight,
);

/// Vertical y of the marker distance row for [laneAreaHeight] and [fraction].
///
/// The returned y is in canvas coordinates: the row is vertically centred in
/// the lanes at the default fraction of 0.5 and stays clear of the marker
/// band and the bottom edge.
double digitalMarkerDistanceY(double laneAreaHeight, double fraction) {
  final double minY = 12.0;
  final double maxY = math.max(minY, laneAreaHeight - 12.0);
  final double relative = (laneAreaHeight * fraction)
      .clamp(minY, maxY)
      .toDouble();
  return digitalMarkerBandHeight + relative;
}

/// Paints the 16 digital channels as stacked logic traces.
///
/// The painter deliberately does not reuse the analog waveform raster: logic
/// levels need staircase edges, not smoothed polylines. Sparse records are
/// drawn as exact step paths; dense records are aggregated per screen column
/// so the paint cost stays bounded regardless of the record depth.
class DigitalWaveformPainter extends CustomPainter {
  DigitalWaveformPainter({
    required this.traces,
    required this.channelVisible,
    required this.channelOffsets,
    required this.timebase,
    required this.tdDiv,
    required this.trdl,
    required this.zoom,
    required this.display,
    required this.digitalEnabled,
    this.showDigitalLanes = true,
    required this.channelLabels,
    this.analogChannelCount = 0,
    this.analogTraces = const <WaveformData?>[],
    this.analogChannelVisible = const <bool>[],
    this.analogChannelOffsets = const <double>[],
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

  /// Whether the 16 digital lane rows are part of the chart layout.
  ///
  /// Two-channel instruments have no digital lines; the analog lanes then
  /// fill the complete lane area and no D0–D15 labels are drawn.
  final bool showDigitalLanes;

  /// Optional custom names shown next to the D0–D15 lane labels.
  final List<String?> channelLabels;

  /// Number of analog channels shown above the digital lanes (0, 2 or 4).
  final int analogChannelCount;

  /// Compressed analog waveforms, index 0 = CH1.
  final List<WaveformData?> analogTraces;

  /// Local visibility of the analog channels, index 0 = CH1.
  final List<bool> analogChannelVisible;

  /// Analog lane positions inside the analog band, in lane-height units.
  final List<double> analogChannelOffsets;

  /// Optional validated decode result shown in the strip below the lanes.
  final ProtocolDecodeResult? decodeResult;

  /// Indices into [decodeResult.items] that match the protocol search.
  final Set<int> decodeHighlightIndices;

  /// Number of horizontal time divisions in the chart.
  static const int hDivisions = 14;
  static const int _vDivisions = 8;

  /// Width of the channel label gutter on the left edge.
  static const double labelGutter = 42.0;

  /// Height of one bus value row at the bottom, when enabled.
  static const double busRowHeight = 46.0;

  /// Total height of the bus strip for [traces]: one row per bus group with
  /// decoded data, and a single empty row when no group has data.
  static double busStripHeightFor(List<DigitalTrace?> traces) =>
      math.max(1, digitalBusGroupsWithData(traces).length) * busRowHeight;

  /// Height of one protocol decode row.
  static const double decodeRowHeight = 36.0;

  /// Ordered row keys of the decode strip.
  ///
  /// SPI decodes MOSI and MISO as separate rows; other protocols use one row.
  static List<String> decodeRowKeys(ProtocolDecodeResult? result) {
    if (result == null || result.items.isEmpty) return const <String>[];
    final keys = <String>[];
    var hasUnkeyed = false;
    for (final item in result.items) {
      final Object? line = item.metadata['line'];
      if (line == null) {
        hasUnkeyed = true;
        continue;
      }
      final String key = line.toString();
      if (!keys.contains(key)) keys.add(key);
    }
    if (hasUnkeyed || keys.isEmpty) keys.add('');
    return List<String>.unmodifiable(keys);
  }

  static String _decodeItemRowKey(DecodedItem item) =>
      item.metadata['line']?.toString() ?? '';

  static String _decodeRowLabel(ProtocolDecodeResult result, String key) =>
      switch (key) {
        'mosi' => 'MOSI',
        'miso' => 'MISO',
        'rx' => 'RX',
        'tx' => 'TX',
        _ => result.assignment.protocol.label,
      };

  /// Height of the decode strip for [result].
  static double decodeStripHeightFor(ProtocolDecodeResult? result) =>
      decodeRowKeys(result).length * decodeRowHeight;

  /// Decoded item under [local] when the pointer is inside the decode strip.
  ///
  /// The hit test mirrors the painted badges: the vertical position selects
  /// the row, the horizontal position selects the item whose time span
  /// contains the pointer.
  static DecodedItem? decodeItemAt({
    required ProtocolDecodeResult? result,
    required Offset local,
    required Size size,
    required double decodeTop,
    required double tdDiv,
    required double trdl,
    required ZoomState zoom,
  }) {
    if (result == null || result.items.isEmpty) return null;
    final List<String> rowKeys = decodeRowKeys(result);
    if (rowKeys.isEmpty) return null;
    final double rowOffset = local.dy - decodeTop;
    if (rowOffset < 0 || rowOffset >= rowKeys.length * decodeRowHeight) {
      return null;
    }
    final double plotWidth = math.max(0.0, size.width - labelGutter);
    if (local.dx < labelGutter || plotWidth <= 0 || tdDiv <= 0) return null;
    final int rowIndex = (rowOffset / decodeRowHeight).floor().clamp(
      0,
      rowKeys.length - 1,
    );
    final String rowKey = rowKeys[rowIndex];
    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double span = range.max - range.min;
    if (span <= 0) return null;
    final double time = range.min + (local.dx - labelGutter) / plotWidth * span;
    final items = result.items;
    var low = 0;
    var high = items.length;
    while (low < high) {
      final int middle = (low + high) >> 1;
      if (items[middle].endSeconds < time) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    for (var index = low; index < items.length; index++) {
      final DecodedItem item = items[index];
      if (item.startSeconds > time) break;
      if (time > item.endSeconds) continue;
      if (_decodeItemRowKey(item) == rowKey) return item;
    }
    return null;
  }

  /// Total height of the bottom strips: the decode row first, then bus rows.
  static double bottomStripHeightFor({
    required List<DigitalTrace?> traces,
    required DigitalDisplaySettings display,
    ProtocolDecodeResult? decode,
  }) =>
      decodeStripHeightFor(decode) +
      (display.busEnabled ? busStripHeightFor(traces) : 0.0);

  /// Height of one bus value badge inside a row.
  static const double _busBadgeHeight = 32.0;

  /// Outline colour of the bus value badges.
  static const Color _busOutlineColor = Color(0xFF2E86C1);

  /// Colour of the bus value text.
  static const Color _busTextColor = Color(0xFFC3C9CD);

  /// Colour of the transition markers between two bus values.
  static const Color _busTransitionColor = Color(0xFFD01A1A);

  /// Fallback outline colour of a decode badge.
  static const Color _decodeOutlineColor = Color(0xFF66BB6A);

  /// Colour of the decode text.
  static const Color _decodeTextColor = Color(0xFFE0E0E0);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0A192F),
    );

    final plotRect = Rect.fromLTWH(
      labelGutter,
      0,
      math.max(0, size.width - labelGutter),
      size.height,
    );
    final double laneTop = digitalMarkerBandHeight;
    final double decodeHeight = decodeStripHeightFor(decodeResult);
    final double bottomHeight = bottomStripHeightFor(
      traces: traces,
      display: display,
      decode: decodeResult,
    );
    final double laneAreaHeight = math.max(
      0.0,
      size.height - laneTop - bottomHeight,
    );
    final double laneBottom = laneTop + laneAreaHeight;
    final double busTop = laneBottom + decodeHeight;
    _drawGrid(
      canvas,
      size,
      plotRect,
      laneTop,
      laneAreaHeight,
      showDigitalLanes,
    );
    _drawLabels(canvas, size, laneTop, laneAreaHeight, showDigitalLanes);
    _drawTimeRuler(canvas, plotRect);
    if (decodeHeight > 0 || display.busEnabled) {
      _drawStripSeparator(canvas, size, laneBottom);
    }
    if (decodeHeight > 0 && display.busEnabled) {
      _drawStripSeparator(canvas, size, busTop);
    }
    // Analog lanes are independent of the digital mode; they are drawn from
    // the same frozen frame and therefore share the time axis.
    _drawAnalogTraces(
      canvas,
      plotRect,
      laneTop,
      laneAreaHeight,
      showDigitalLanes,
    );

    final tb = timebase;
    final bool timingAvailable =
        tb != null &&
        tb.pointCount > 1 &&
        tb.sampleInterval > 0 &&
        tdDiv > 0 &&
        plotRect.width > 0;
    if (!timingAvailable) {
      if (decodeHeight > 0) {
        _drawDecodeEmpty(canvas, size, laneBottom);
      }
      if (display.busEnabled) {
        _drawBusEmpty(canvas, size, busTop);
      }
      return;
    }

    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double visibleTMin = range.min;
    final double visibleTMax = range.max;

    final int firstSample = _sampleAtTime(tb, visibleTMin);
    final int lastSample = _sampleAtTime(tb, visibleTMax);
    final double laneHeight = digitalLaneHeight(
      laneAreaHeight,
      analogChannelCount: analogChannelCount,
      showDigitalLanes: showDigitalLanes,
    );
    final double amplitude = laneHeight * display.traceHeightFraction;

    if (digitalEnabled && showDigitalLanes) {
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(plotRect.left, laneTop, plotRect.width, laneAreaHeight),
      );
      for (var channel = 0; channel < 16; channel++) {
        if (!channelVisible[channel]) continue;
        final trace = traces[channel];
        if (trace == null || trace.pointCount <= 1) continue;
        _drawTrace(
          canvas,
          plotRect,
          trace,
          channel,
          laneTop +
              digitalChannelCenterY(
                channel,
                laneAreaHeight,
                channelOffsets[channel],
                analogChannelCount: analogChannelCount,
                showDigitalLanes: showDigitalLanes,
              ),
          amplitude,
          tb,
          visibleTMin,
          visibleTMax,
          firstSample,
          lastSample,
        );
      }
      canvas.restore();
    }

    if (decodeHeight > 0) {
      _drawDecodeStrip(
        canvas,
        size,
        laneBottom,
        decodeResult!,
        visibleTMin,
        visibleTMax,
      );
    }
    if (display.busEnabled) {
      if (digitalEnabled) {
        _drawBusStrip(canvas, size, busTop, tb, visibleTMin, visibleTMax);
      } else {
        _drawBusEmpty(canvas, size, busTop);
      }
    }
  }

  void _drawGrid(
    Canvas canvas,
    Size size,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
    bool showDigitalLanes,
  ) {
    final major = Paint()
      ..color = Colors.white.withAlpha(77)
      ..strokeWidth = 1.0;
    final minor = Paint()
      ..color = Colors.white.withAlpha(30)
      ..strokeWidth = 1.0;
    final lane = Paint()
      ..color = Colors.white.withAlpha(16)
      ..strokeWidth = 1.0;
    final groupSeparator = Paint()
      ..color = Colors.white.withAlpha(64)
      ..strokeWidth = 1.2;

    // Vertical time grid: 14 major divisions with fifth-division minors.
    final double majorStep = plotRect.width / hDivisions;
    for (var division = 0; division <= hDivisions * 5; division++) {
      final double x = plotRect.left + majorStep * division / 5;
      final bool isMajor = division % 5 == 0;
      canvas.drawLine(
        Offset(x, laneTop),
        Offset(x, laneTop + laneAreaHeight),
        isMajor ? major : minor,
      );
    }

    // Horizontal grid: 8 major divisions plus one guide per digital lane.
    final double majorYStep = laneAreaHeight / _vDivisions;
    for (var division = 0; division <= _vDivisions; division++) {
      final double y = laneTop + majorYStep * division;
      canvas.drawLine(
        Offset(plotRect.left, y),
        Offset(plotRect.right, y),
        major,
      );
    }
    final int analogCount = analogChannelCount;
    final double laneHeight = digitalLaneHeight(
      laneAreaHeight,
      analogChannelCount: analogCount,
      showDigitalLanes: showDigitalLanes,
    );
    final int totalLanes = digitalTotalLaneCount(
      analogCount,
      showDigitalLanes: showDigitalLanes,
    );
    for (var laneIndex = 1; laneIndex < totalLanes; laneIndex++) {
      final double y = laneTop + laneHeight * laneIndex;
      final bool analogBoundary = analogCount > 0 && laneIndex == analogCount;
      final bool digitalGroupBoundary = laneIndex == analogCount + 8;
      canvas.drawLine(
        Offset(plotRect.left, y),
        Offset(plotRect.right, y),
        analogBoundary || digitalGroupBoundary ? groupSeparator : lane,
      );
    }
  }

  /// Draws the time ruler in the lower part of the marker band: ticks at the
  /// major and minor divisions and the absolute time of every major division,
  /// so positions on the chart can be read as times.
  void _drawTimeRuler(Canvas canvas, Rect plotRect) {
    if (tdDiv <= 0 || plotRect.width <= 0) return;
    final double top = digitalMarkerBandHeight - digitalTimeRulerHeight;
    final double bottom = digitalMarkerBandHeight;
    final double majorStep = plotRect.width / hDivisions;

    // Row separator above the ruler and baseline at the bottom.
    canvas.drawLine(
      Offset(plotRect.left, top + 0.5),
      Offset(plotRect.right, top + 0.5),
      Paint()
        ..color = Colors.white.withAlpha(24)
        ..strokeWidth = 1.0,
    );
    canvas.drawLine(
      Offset(plotRect.left, bottom - 0.5),
      Offset(plotRect.right, bottom - 0.5),
      Paint()
        ..color = Colors.white.withAlpha(48)
        ..strokeWidth = 1.0,
    );

    final Paint minorTick = Paint()
      ..color = Colors.white.withAlpha(40)
      ..strokeWidth = 1.0;
    final Paint majorTick = Paint()
      ..color = Colors.white.withAlpha(90)
      ..strokeWidth = 1.0;
    for (var division = 0; division <= hDivisions * 5; division++) {
      final double x = plotRect.left + majorStep * division / 5;
      final bool isMajor = division % 5 == 0;
      final double tickHeight = isMajor ? 6.0 : 3.0;
      canvas.drawLine(
        Offset(x, bottom - tickHeight),
        Offset(x, bottom),
        isMajor ? majorTick : minorTick,
      );
    }

    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double span = range.max - range.min;
    if (span <= 0) return;
    // Skip a label when it would collide with the previous one, so narrow
    // windows keep a readable ruler instead of overlapping text.
    double textRight = double.negativeInfinity;
    for (var division = 0; division <= hDivisions; division++) {
      final double time = range.min + span * division / hDivisions;
      final TextPainter label = TextPainter(
        text: TextSpan(
          text: formatTime(time, fractionDigits: 2),
          style: const TextStyle(color: Colors.white54, fontSize: 8.5),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double x = plotRect.left + majorStep * division;
      double left = x + 3.0;
      if (left + label.width > plotRect.right) {
        left = plotRect.right - label.width - 2.0;
      }
      if (left < plotRect.left || left < textRight + 6.0) continue;
      label.paint(canvas, Offset(left, top + 1.5));
      textRight = left + label.width;
    }
  }

  void _drawLabels(
    Canvas canvas,
    Size size,
    double laneTop,
    double laneAreaHeight,
    bool showDigitalLanes,
  ) {
    final int analogCount = analogChannelCount;
    final double laneHeight = digitalLaneHeight(
      laneAreaHeight,
      analogChannelCount: analogCount,
      showDigitalLanes: showDigitalLanes,
    );
    final double fontSize = (laneHeight * 0.55).clamp(8.0, 11.0);
    for (var index = 0; index < analogCount; index++) {
      final bool visible = index < analogChannelVisible.length
          ? analogChannelVisible[index]
          : false;
      final Color color = waveformChannelColors[index].withAlpha(
        visible ? 230 : 90,
      );
      final painter = TextPainter(
        text: TextSpan(
          text: 'CH${index + 1}',
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double offset = index < analogChannelOffsets.length
          ? analogChannelOffsets[index]
          : 0.0;
      final double centerY =
          laneTop +
          analogChannelCenterY(
            index,
            laneAreaHeight,
            analogCount,
            offset,
            showDigitalLanes: showDigitalLanes,
          );
      painter.paint(canvas, Offset(6, centerY - painter.height / 2));
    }
    final int digitalLabels = showDigitalLanes ? digitalLaneCount : 0;
    for (var channel = 0; channel < digitalLabels; channel++) {
      final visible = channelVisible[channel];
      final color = digitalChannelColors[channel].withAlpha(visible ? 230 : 90);
      final painter = TextPainter(
        text: TextSpan(
          text: 'D$channel',
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double centerY =
          laneTop +
          digitalChannelCenterY(
            channel,
            laneAreaHeight,
            channelOffsets[channel],
            analogChannelCount: analogCount,
            showDigitalLanes: showDigitalLanes,
          );
      painter.paint(canvas, Offset(6, centerY - painter.height / 2));

      final String? name = channel < channelLabels.length
          ? channelLabels[channel]
          : null;
      if (name == null || name.isEmpty) continue;
      final TextPainter namePainter = TextPainter(
        text: TextSpan(
          text: name,
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double left = labelGutter + 4.0;
      final double top = centerY - namePainter.height / 2;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            left - 3.0,
            top - 1.0,
            namePainter.width + 6.0,
            namePainter.height + 2.0,
          ),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xCC0A192F),
      );
      namePainter.paint(canvas, Offset(left, top));
    }
  }

  /// Draws the analog channels as compressed lanes above the digital traces.
  ///
  /// Every lane auto-fits the visible voltage range of its channel so the
  /// waveform fills the lane like a logic trace fills its row. A per-column
  /// min/max envelope keeps peaks visible at any decimation.
  void _drawAnalogTraces(
    Canvas canvas,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
    bool showDigitalLanes,
  ) {
    if (analogChannelCount <= 0 || analogTraces.isEmpty) return;
    if (tdDiv <= 0 || plotRect.width <= 0 || laneAreaHeight <= 0) return;
    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double visibleSpan = range.max - range.min;
    if (visibleSpan <= 0) return;
    final double laneHeight = digitalLaneHeight(
      laneAreaHeight,
      analogChannelCount: analogChannelCount,
      showDigitalLanes: showDigitalLanes,
    );
    final double amplitude = laneHeight * 0.7;
    final int columns = math.max(2, plotRect.width.ceil());

    for (var channel = 0; channel < analogChannelCount; channel++) {
      if (channel >= analogChannelVisible.length ||
          !analogChannelVisible[channel]) {
        continue;
      }
      if (channel >= analogTraces.length) continue;
      final WaveformData? data = analogTraces[channel];
      if (data == null || data.points.length < 2) continue;

      final double offset = channel < analogChannelOffsets.length
          ? analogChannelOffsets[channel]
          : 0.0;
      final double centerY =
          laneTop +
          analogChannelCenterY(
            channel,
            laneAreaHeight,
            analogChannelCount,
            offset,
            showDigitalLanes: showDigitalLanes,
          );
      final double laneTopY = centerY - laneHeight / 2;

      final lows = Float64List(columns);
      final highs = Float64List(columns);
      for (var column = 0; column < columns; column++) {
        lows[column] = double.infinity;
        highs[column] = double.negativeInfinity;
      }

      final points = data.points;
      final double dataSpan = points.last.$1 - points.first.$1;
      final bool expandToDisplay =
          dataSpan <= 0 || dataSpan < visibleSpan * 0.25;
      var found = false;
      for (var index = 0; index < points.length; index++) {
        final double x = expandToDisplay
            ? index / (points.length - 1) * plotRect.width
            : (points[index].$1 - range.min) / visibleSpan * plotRect.width;
        if (x < 0 || x >= plotRect.width) continue;
        final int column = x.floor().clamp(0, columns - 1);
        final double voltage = points[index].$2;
        if (voltage < lows[column]) lows[column] = voltage;
        if (voltage > highs[column]) highs[column] = voltage;
        found = true;
      }
      if (!found) continue;

      var minVoltage = double.infinity;
      var maxVoltage = double.negativeInfinity;
      for (var column = 0; column < columns; column++) {
        if (highs[column] < lows[column]) continue;
        if (lows[column] < minVoltage) minVoltage = lows[column];
        if (highs[column] > maxVoltage) maxVoltage = highs[column];
      }
      if (!minVoltage.isFinite || !maxVoltage.isFinite) continue;
      var padding = (maxVoltage - minVoltage) * 0.08;
      if (padding <= 0) padding = 0.5;
      final double vMin = minVoltage - padding;
      final double vMax = maxVoltage + padding;
      final double vMid = (vMin + vMax) / 2;
      final double vRange = vMax - vMin;

      double yFor(double voltage) =>
          centerY - (voltage - vMid) / vRange * amplitude;

      final path = Path();
      var started = false;
      for (var column = 0; column < columns; column++) {
        if (highs[column] < lows[column]) continue;
        final double x = plotRect.left + column + 0.5;
        final double top = yFor(highs[column]);
        final double bottom = yFor(lows[column]);
        if (!started) {
          path.moveTo(x, top);
          started = true;
        } else {
          path.lineTo(x, top);
        }
        path.lineTo(x, bottom);
      }
      if (!started) continue;

      final paint = Paint()
        ..color = waveformChannelColors[channel].withAlpha(220)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round;
      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(plotRect.left, laneTopY, plotRect.width, laneHeight),
      );
      canvas.drawPath(path, paint);
      canvas.restore();
    }
  }

  /// Draws the separator between the lane area and the bus value strip.
  void _drawStripSeparator(Canvas canvas, Size size, double top) {
    canvas.drawLine(
      Offset(0, top),
      Offset(size.width, top),
      Paint()
        ..color = Colors.white.withAlpha(48)
        ..strokeWidth = 1.0,
    );
  }

  /// Draws a muted hint when the bus strip is enabled without values.
  void _drawBusEmpty(Canvas canvas, Size size, double laneBottom) {
    final double centerY = laneBottom + (size.height - laneBottom) / 2;
    final painter = TextPainter(
      text: const TextSpan(
        text: '—',
        style: TextStyle(color: Colors.white38, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final double plotWidth = math.max(0.0, size.width - labelGutter);
    painter.paint(
      canvas,
      Offset(
        labelGutter + (plotWidth - painter.width) / 2,
        centerY - painter.height / 2,
      ),
    );
  }

  /// Draws a muted hint when a decode result exists but no timing is available.
  void _drawDecodeEmpty(Canvas canvas, Size size, double rowTop) {
    final String protocolLabel =
        decodeResult?.assignment.protocol.label ?? 'Decode';
    final rowLabel = TextPainter(
      text: TextSpan(
        text: protocolLabel,
        style: const TextStyle(
          color: _decodeTextColor,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    rowLabel.paint(
      canvas,
      Offset(8, rowTop + (decodeRowHeight - rowLabel.height) / 2),
    );

    final hint = TextPainter(
      text: const TextSpan(
        text: '—',
        style: TextStyle(color: Colors.white38, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final double plotWidth = math.max(0.0, size.width - labelGutter);
    hint.paint(
      canvas,
      Offset(
        labelGutter + (plotWidth - hint.width) / 2,
        rowTop + (decodeRowHeight - hint.height) / 2,
      ),
    );
  }

  /// Draws decoded protocol items as badges aligned to their time spans.
  ///
  /// The rows sit directly below the lanes, so each value lines up with the
  /// signal that carried it. SPI uses one row per data line; other protocols
  /// use a single row. Items are sorted by time and looked up with a binary
  /// search, keeping the paint cost independent of the record depth.
  void _drawDecodeStrip(
    Canvas canvas,
    Size size,
    double rowTop,
    ProtocolDecodeResult result,
    double visibleTMin,
    double visibleTMax,
  ) {
    final double plotLeft = labelGutter;
    final double plotWidth = math.max(0.0, size.width - plotLeft);
    final double span = visibleTMax - visibleTMin;
    if (plotWidth <= 0 || span <= 0 || result.items.isEmpty) return;

    final List<String> rowKeys = decodeRowKeys(result);
    final double plotRight = plotLeft + plotWidth;
    final double badgeHeight = decodeRowHeight - 10.0;
    const double radius = 4.0;
    final Paint outline = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final Paint fill = Paint();
    final int firstIndex = _firstDecodeItemEndingAfter(
      result.items,
      visibleTMin,
    );

    for (var rowIndex = 0; rowIndex < rowKeys.length; rowIndex++) {
      final String rowKey = rowKeys[rowIndex];
      final double currentRowTop = rowTop + rowIndex * decodeRowHeight;
      final rowLabel = TextPainter(
        text: TextSpan(
          text: _decodeRowLabel(result, rowKey),
          style: const TextStyle(
            color: _decodeTextColor,
            fontSize: 11,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      rowLabel.paint(
        canvas,
        Offset(8, currentRowTop + (decodeRowHeight - rowLabel.height) / 2),
      );

      final double top = currentRowTop + (decodeRowHeight - badgeHeight) / 2;
      final double bottom = top + badgeHeight;
      final double centerY = (top + bottom) / 2;

      canvas.save();
      canvas.clipRect(
        Rect.fromLTWH(plotLeft, currentRowTop, plotWidth, decodeRowHeight),
      );
      for (var index = firstIndex; index < result.items.length; index++) {
        final DecodedItem item = result.items[index];
        if (item.startSeconds > visibleTMax) break;
        if (_decodeItemRowKey(item) != rowKey) continue;
        final double x0 =
            plotLeft + (item.startSeconds - visibleTMin) / span * plotWidth;
        final double x1 =
            plotLeft + (item.endSeconds - visibleTMin) / span * plotWidth;
        final double left = math.max(plotLeft, x0);
        final double right = math.min(plotRight, x1);
        if (right - left < 0.75) continue;

        final Color color = _decodeItemColor(item);
        final bool highlighted = decodeHighlightIndices.contains(index);
        final RRect box = RRect.fromRectAndRadius(
          Rect.fromLTRB(left + 1.0, top, right - 1.0, bottom),
          const Radius.circular(radius),
        );
        fill.color = (highlighted ? Colors.yellowAccent : color).withAlpha(
          highlighted ? 70 : 28,
        );
        outline
          ..color = (highlighted ? Colors.yellowAccent : color).withAlpha(
            highlighted ? 255 : 220,
          )
          ..strokeWidth = highlighted ? 2.0 : 1.2;
        canvas.drawRRect(box, fill);
        canvas.drawRRect(box, outline);

        final double labelWidth = right - left - 6.0;
        if (labelWidth < 12.0) continue;
        final TextPainter label = TextPainter(
          text: TextSpan(
            text: item.label,
            style: const TextStyle(
              color: _decodeTextColor,
              fontSize: 9.5,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
          ellipsis: '…',
        )..layout(maxWidth: labelWidth);
        label.paint(
          canvas,
          Offset(
            left + 3.0 + (labelWidth - label.width) / 2,
            centerY - label.height / 2,
          ),
        );
      }
      canvas.restore();
    }
  }

  static Color _decodeItemColor(DecodedItem item) {
    if (item.protocol == DigitalProtocol.canFd) {
      if (item.metadata['status'] == 'incomplete') {
        return const Color(0xFF9E9E9E);
      }
      final Object? errors = item.metadata['errors'];
      if (errors is List && errors.isNotEmpty) {
        return const Color(0xFFFF7043);
      }
      return item.metadata['format'] == 'fd'
          ? const Color(0xFF42A5F5)
          : _decodeOutlineColor;
    }
    // SPI data lines and the two UART lines use their own row and colour.
    final Object? line = item.metadata['line'];
    if (line == 'mosi' || line == 'rx') return const Color(0xFF26A69A);
    if (line == 'miso' || line == 'tx') return const Color(0xFFFFB74D);
    // CAN frames with a broken CRC or a remote frame stand out.
    if (item.metadata['crcOk'] == false) return const Color(0xFFFF7043);
    if (item.metadata['remote'] == true) return const Color(0xFFFFB74D);
    // I2C elements identify their kind in metadata: addresses are teal, data
    // bytes stay green and a missing acknowledgement is highlighted.
    final Object? kind = item.metadata['kind'];
    if (kind != null) {
      if (item.metadata['ack'] == false) return const Color(0xFFFF7043);
      if (kind == 'address') return const Color(0xFF26A69A);
      return _decodeOutlineColor;
    }
    final Object? slot = item.metadata['slot'];
    if (slot == 'left') return const Color(0xFF26A69A);
    if (slot == 'right') return const Color(0xFFFFB74D);
    return _decodeOutlineColor;
  }

  static int _firstDecodeItemEndingAfter(List<DecodedItem> items, double time) {
    var low = 0;
    var high = items.length;
    while (low < high) {
      final int middle = (low + high) >> 1;
      if (items[middle].endSeconds < time) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low;
  }

  /// Draws one row per active bus group: the low bus (D0–D7) on top and the
  /// high bus (D8–D15) below it. A group without decoded data lines gets no
  /// row; when no group has data, a single muted hint is shown.
  ///
  /// Every stable value sits in a hexagonal badge with 45° pointed ends,
  /// matching the oscilloscope's system display, and each value change gets a
  /// pinched transition cell with a red X marker.
  void _drawBusStrip(
    Canvas canvas,
    Size size,
    double laneBottom,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
  ) {
    final double stripHeight = size.height - laneBottom;
    if (stripHeight <= 0 || size.width <= 0) return;
    final List<DigitalBusGroup> groups = digitalBusGroupsWithData(traces);
    if (groups.isEmpty) {
      _drawBusEmpty(canvas, size, laneBottom);
      return;
    }

    final divider = Paint()
      ..color = Colors.white.withAlpha(32)
      ..strokeWidth = 1.0;
    for (var row = 1; row < groups.length; row++) {
      final double y = laneBottom + row * busRowHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), divider);
    }

    for (var row = 0; row < groups.length; row++) {
      final double rowTop = laneBottom + row * busRowHeight;
      _drawBusRowLabel(canvas, groups[row], rowTop);
      _drawBusRow(
        canvas,
        size,
        groups[row],
        rowTop,
        tb,
        visibleTMin,
        visibleTMax,
      );
    }
  }

  /// Draws the `L`/`H` group letter in the left gutter next to a bus row.
  void _drawBusRowLabel(Canvas canvas, DigitalBusGroup group, double rowTop) {
    final TextPainter painter = TextPainter(
      text: TextSpan(
        text: group == DigitalBusGroup.low ? 'L' : 'H',
        style: const TextStyle(
          color: _busTextColor,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final double centerY = rowTop + busRowHeight / 2;
    painter.paint(canvas, Offset(8, centerY - painter.height / 2));
  }

  /// Draws the value badges of [group] inside the row starting at [rowTop].
  void _drawBusRow(
    Canvas canvas,
    Size size,
    DigitalBusGroup group,
    double rowTop,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
  ) {
    // The badges share the plot area with the traces so the values line up
    // with the signals; the gutter stays free for the L/H row labels.
    final double plotLeft = labelGutter;
    final double plotWidth = math.max(0.0, size.width - plotLeft);
    final int columns = plotWidth.ceil();
    final double span = visibleTMax - visibleTMin;
    if (columns <= 0 || span <= 0 || tb.pointCount <= 0) return;

    int sampleAt(double time) =>
        (tb.sampleForTime(time) ?? 0).clamp(0, tb.pointCount - 1);

    // Group the screen columns into runs of equal bus values.
    final List<int> runStarts = <int>[];
    final List<int> runEnds = <int>[];
    final List<int> runValues = <int>[];
    var runStart = 0;
    var runValue = digitalBusValue(traces, group, sampleAt(visibleTMin));
    for (var column = 0; column < columns; column++) {
      final double time = visibleTMin + span * (column + 0.5) / columns;
      final int value = digitalBusValue(traces, group, sampleAt(time));
      if (value != runValue) {
        runStarts.add(runStart);
        runEnds.add(column);
        runValues.add(runValue);
        runValue = value;
        runStart = column;
      }
    }
    runStarts.add(runStart);
    runEnds.add(columns);
    runValues.add(runValue);

    final double badgeHeight = math.min(_busBadgeHeight, busRowHeight - 8.0);
    if (badgeHeight <= 4) return;
    final double top = rowTop + (busRowHeight - badgeHeight) / 2;
    final double bottom = top + badgeHeight;
    final double mid = (top + bottom) / 2;
    final double chamfer = badgeHeight / 2;
    final double apexInset = chamfer / 2;
    final double waist = chamfer * 0.35;

    final outline = Paint()
      ..color = _busOutlineColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6
      ..strokeJoin = StrokeJoin.miter;

    // Transition cells between consecutive value runs.
    final marker = Paint()
      ..color = _busTransitionColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    final double markerHalfWidth = chamfer * 0.72;
    final double markerHalfHeight = chamfer * 0.30;
    for (var index = 1; index < runStarts.length; index++) {
      final double x = plotLeft + runStarts[index].toDouble();
      final Path cell = Path()
        ..moveTo(x - chamfer, top)
        ..lineTo(x + chamfer, top)
        ..lineTo(x + waist, mid)
        ..lineTo(x + chamfer, bottom)
        ..lineTo(x - chamfer, bottom)
        ..lineTo(x - waist, mid)
        ..close();
      canvas.drawPath(cell, outline);
      canvas.drawLine(
        Offset(x - markerHalfWidth, mid - markerHalfHeight),
        Offset(x + markerHalfWidth, mid + markerHalfHeight),
        marker,
      );
      canvas.drawLine(
        Offset(x - markerHalfWidth, mid + markerHalfHeight),
        Offset(x + markerHalfWidth, mid - markerHalfHeight),
        marker,
      );
    }

    // Value badges. Binary values omit the leading zeros of inactive high
    // channels so the digit count matches the active data lines.
    final int bitCount = display.busFormat == DigitalBusFormat.binary
        ? digitalBusActiveBitCount(traces, group)
        : group.bitCount;
    final double fontSize = (badgeHeight * 0.38).clamp(9.0, 13.0);
    for (var index = 0; index < runStarts.length; index++) {
      final double left = plotLeft + runStarts[index].toDouble();
      final double right = plotLeft + runEnds[index].toDouble();
      if (right - left < chamfer) continue;
      final double leftApex = left + apexInset;
      final double rightApex = right - apexInset;
      final double leftCorner = leftApex + chamfer;
      final double rightCorner = rightApex - chamfer;
      final Path badge = Path();
      if (rightCorner > leftCorner) {
        badge
          ..moveTo(leftCorner, top)
          ..lineTo(rightCorner, top)
          ..lineTo(rightApex, mid)
          ..lineTo(rightCorner, bottom)
          ..lineTo(leftCorner, bottom)
          ..lineTo(leftApex, mid)
          ..close();
      } else {
        // The run is narrower than the chamfers: keep only a diamond.
        final double center = (left + right) / 2;
        badge
          ..moveTo(center, top)
          ..lineTo(rightApex, mid)
          ..lineTo(center, bottom)
          ..lineTo(leftApex, mid)
          ..close();
      }
      canvas.drawPath(badge, outline);

      // Only lay out a label when the badge is wide enough to hold any text.
      final double labelSpan = right - left - 2 * apexInset;
      if (labelSpan < 12) continue;
      final painter = TextPainter(
        text: TextSpan(
          text: display.busFormat.format(runValues[index], bitCount),
          style: TextStyle(
            color: _busTextColor,
            fontSize: fontSize,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (painter.width + 6 <= labelSpan) {
        painter.paint(
          canvas,
          Offset(
            (left + right) / 2 - painter.width / 2,
            mid - painter.height / 2,
          ),
        );
      }
    }
  }

  void _drawTrace(
    Canvas canvas,
    Rect plotRect,
    DigitalTrace trace,
    int channel,
    double laneCenter,
    double amplitude,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
    int firstSample,
    int lastSample,
  ) {
    final int start = firstSample.clamp(0, trace.pointCount - 1);
    final int end = lastSample.clamp(0, trace.pointCount - 1);
    if (end <= start) return;

    final double highY = laneCenter - amplitude / 2;
    final double lowY = laneCenter + amplitude / 2;
    final paint = Paint()
      ..color = digitalChannelColors[channel]
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeJoin = StrokeJoin.miter;

    final int transitionCount = _countTransitions(trace, start, end);
    final int exactLimit = math.max(4096, (plotRect.width * 4).round());
    if (transitionCount <= exactLimit) {
      _drawExactSteps(
        canvas,
        plotRect,
        trace,
        paint,
        tb,
        visibleTMin,
        visibleTMax,
        start,
        end,
        highY,
        lowY,
      );
    } else {
      _drawPixelColumns(
        canvas,
        plotRect,
        trace,
        paint,
        tb,
        visibleTMin,
        visibleTMax,
        start,
        end,
        highY,
        lowY,
      );
    }
  }

  void _drawExactSteps(
    Canvas canvas,
    Rect plotRect,
    DigitalTrace trace,
    Paint paint,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
    int start,
    int end,
    double highY,
    double lowY,
  ) {
    final path = Path();
    bool level = trace.levelAtSample(start);
    double x = _timeToX(
      tb.timeForSample(start),
      plotRect,
      visibleTMin,
      visibleTMax,
    );
    path.moveTo(x, level ? highY : lowY);

    final int stride = trace.stride;
    int index = _upperBound(trace.transitionSamples, start ~/ stride);
    while (index < trace.transitionSamples.length) {
      final int transitionSample = trace.transitionSamples[index] * stride;
      if (transitionSample > end) break;
      x = _timeToX(
        tb.timeForSample(transitionSample),
        plotRect,
        visibleTMin,
        visibleTMax,
      );
      path.lineTo(x, level ? highY : lowY);
      level = !level;
      path.lineTo(x, level ? highY : lowY);
      index++;
    }
    x = _timeToX(tb.timeForSample(end), plotRect, visibleTMin, visibleTMax);
    path.lineTo(x, level ? highY : lowY);
    canvas.drawPath(path, paint);
  }

  void _drawPixelColumns(
    Canvas canvas,
    Rect plotRect,
    DigitalTrace trace,
    Paint paint,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
    int start,
    int end,
    double highY,
    double lowY,
  ) {
    final path = Path();
    final int columns = plotRect.width.ceil();
    final double span = visibleTMax - visibleTMin;
    for (var column = 0; column < columns; column++) {
      final double xLeft = plotRect.left + column;
      final double xRight = math.min(plotRect.right, xLeft + 1);
      final double tLeft =
          visibleTMin + span * (xLeft - plotRect.left) / plotRect.width;
      final double tRight =
          visibleTMin + span * (xRight - plotRect.left) / plotRect.width;
      final int sampleLeft = ((tLeft - tb.startTime) / tb.sampleInterval)
          .floor()
          .clamp(start, end);
      final int sampleRight = ((tRight - tb.startTime) / tb.sampleInterval)
          .ceil()
          .clamp(sampleLeft, end);
      final bool level = trace.levelAtSample(sampleLeft);
      if (trace.hasTransitionInRange(sampleLeft, sampleRight)) {
        final double xCenter = (xLeft + xRight) / 2;
        path.moveTo(xCenter, highY);
        path.lineTo(xCenter, lowY);
      } else {
        final double y = level ? highY : lowY;
        path.moveTo(xLeft, y);
        path.lineTo(xRight, y);
      }
    }
    canvas.drawPath(path, paint);
  }

  int _countTransitions(DigitalTrace trace, int start, int end) {
    final int stride = trace.stride;
    final int lowUnit = start ~/ stride;
    final int highUnit = end ~/ stride;
    return _upperBound(trace.transitionSamples, highUnit) -
        _upperBound(trace.transitionSamples, lowUnit);
  }

  int _sampleAtTime(DigitalTimebase tb, double time) {
    final int sample = tb.sampleForTime(time) ?? 0;
    return sample.clamp(0, tb.pointCount - 1);
  }

  double _timeToX(
    double time,
    Rect plotRect,
    double visibleTMin,
    double visibleTMax,
  ) {
    final double span = visibleTMax - visibleTMin;
    if (span <= 0) return plotRect.left;
    return plotRect.left + (time - visibleTMin) / span * plotRect.width;
  }

  static int _upperBound(Uint32List values, int limit) {
    int low = 0;
    int high = values.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (values[mid] <= limit) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low;
  }

  @override
  bool shouldRepaint(DigitalWaveformPainter oldDelegate) {
    return !identical(oldDelegate.traces, traces) ||
        !listEquals(oldDelegate.channelVisible, channelVisible) ||
        !listEquals(oldDelegate.channelOffsets, channelOffsets) ||
        !identical(oldDelegate.timebase, timebase) ||
        oldDelegate.tdDiv != tdDiv ||
        oldDelegate.trdl != trdl ||
        oldDelegate.zoom.zoomFactor != zoom.zoomFactor ||
        oldDelegate.zoom.panX != zoom.panX ||
        oldDelegate.display != display ||
        oldDelegate.digitalEnabled != digitalEnabled ||
        oldDelegate.showDigitalLanes != showDigitalLanes ||
        !identical(oldDelegate.decodeResult, decodeResult) ||
        !setEquals(
          oldDelegate.decodeHighlightIndices,
          decodeHighlightIndices,
        ) ||
        !listEquals(oldDelegate.channelLabels, channelLabels) ||
        oldDelegate.analogChannelCount != analogChannelCount ||
        !identical(oldDelegate.analogTraces, analogTraces) ||
        !listEquals(oldDelegate.analogChannelVisible, analogChannelVisible) ||
        !listEquals(oldDelegate.analogChannelOffsets, analogChannelOffsets);
  }
}

/// Draws the automatic hover time measurement for a digital lane.
///
/// The hovered rectangular phase and the following phase form one period:
/// the high phase is annotated above the trace, the low phase below it, with
/// dashed edge guides and SI-formatted durations. A badge below the duration
/// labels adds the frequency and the duty cycle; when the hovered lane sits
/// too close to the bottom edge, that badge flips above the durations.
class DigitalHoverMeasurementPainter extends CustomPainter {
  DigitalHoverMeasurementPainter({
    required this.traces,
    required this.channelVisible,
    required this.channelOffsets,
    required this.timebase,
    required this.tdDiv,
    required this.trdl,
    required this.zoom,
    required this.display,
    required this.digitalEnabled,
    this.showDigitalLanes = true,
    this.analogChannelCount = 0,
    this.analogLogicTraces = const <DigitalTrace?>[],
    this.analogChannelVisible = const <bool>[],
    this.analogChannelOffsets = const <double>[],
    required this.markerTimes,
    required this.markerLabels,
    required this.markerDistanceFraction,
    required this.hoverChannel,
    required this.hoverX,
    this.hoverDecodeItem,
    this.decodeResult,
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

  /// Number of analog lanes above the digital lanes, so the digital lane
  /// centres and heights use the same grid as the main painter.
  final int analogChannelCount;

  /// Whether the 16 digital lane rows are part of the chart layout.
  final bool showDigitalLanes;

  /// Logic-level conversion of the analog lanes, index 0 = CH1.
  final List<DigitalTrace?> analogLogicTraces;

  /// Local visibility of the analog lanes.
  final List<bool> analogChannelVisible;

  /// Analog lane positions inside the analog band.
  final List<double> analogChannelOffsets;
  final List<double> markerTimes;
  final List<String?> markerLabels;
  final double markerDistanceFraction;
  final int? hoverChannel;
  final double? hoverX;

  /// Decoded item under the pointer in the decode strip, when hovering one.
  final DecodedItem? hoverDecodeItem;

  final ProtocolDecodeResult? decodeResult;

  static const Color _color = Color(0xFFB8C0C8);
  static const Color _markerColor = Color(0xFFFFC107);
  static const Color _labelBackground = Color(0xE60A192F);
  static const double _lineGap = 9.0;
  static const double _tickHalfHeight = 4.0;
  static const double _dashLength = 3.0;
  static const double _dashGap = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;
    final double laneTop = digitalMarkerBandHeight;
    final double laneAreaHeight = math.max(
      0.0,
      size.height -
          laneTop -
          DigitalWaveformPainter.bottomStripHeightFor(
            traces: traces,
            display: display,
            decode: decodeResult,
          ),
    );
    final Rect plotRect = Rect.fromLTWH(
      DigitalWaveformPainter.labelGutter,
      0,
      math.max(0, size.width - DigitalWaveformPainter.labelGutter),
      size.height,
    );
    if (plotRect.width <= 0) return;

    // Marker handles live in the band above the lanes, so hover annotations
    // painted over the lanes can never cover them.
    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(plotRect.left, 0, plotRect.width, size.height),
    );
    _paintMarkers(canvas, plotRect, laneTop, laneAreaHeight);
    canvas.restore();

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(plotRect.left, laneTop, plotRect.width, laneAreaHeight),
    );
    _paintHoverMeasurement(canvas, plotRect, laneTop, laneAreaHeight);
    canvas.restore();

    _paintDecodeHover(canvas, size, plotRect, laneTop, laneAreaHeight);
  }

  void _paintHoverMeasurement(
    Canvas canvas,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
  ) {
    final int? channel = hoverChannel;
    final double? x = hoverX;
    final DigitalTimebase? tb = timebase;
    if (channel == null || x == null || tb == null) return;
    if (tb.pointCount <= 1 || tb.sampleInterval <= 0 || tdDiv <= 0) return;
    final bool analog = channel >= digitalLaneCount;
    final int laneChannel = analog ? channel - digitalLaneCount : channel;
    if (!analog && (!digitalEnabled || !showDigitalLanes)) return;
    final List<DigitalTrace?> laneTraces = analog ? analogLogicTraces : traces;
    final List<bool> laneVisible = analog
        ? analogChannelVisible
        : channelVisible;
    final List<double> laneOffsets = analog
        ? analogChannelOffsets
        : channelOffsets;
    if (laneChannel < 0 || laneChannel >= laneTraces.length) return;
    if (laneChannel >= laneVisible.length || !laneVisible[laneChannel]) {
      return;
    }
    final DigitalTrace? trace = laneTraces[laneChannel];
    if (trace == null || trace.pointCount <= 1) return;
    if (x < plotRect.left) return;

    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double visibleSpan = range.max - range.min;
    if (visibleSpan <= 0) return;
    final double hoverTime =
        range.min + (x - plotRect.left) / plotRect.width * visibleSpan;
    final int? hoverSample = tb.sampleForTime(hoverTime);
    if (hoverSample == null) return;
    final int sample = hoverSample.clamp(0, tb.pointCount - 1);
    final DigitalPulseMeasurement? pulse = digitalPulseMeasurementAt(
      trace,
      sample,
    );
    if (pulse == null) return;

    final double laneHeight = digitalLaneHeight(
      laneAreaHeight,
      analogChannelCount: analogChannelCount,
      showDigitalLanes: showDigitalLanes,
    );
    final double centerY = analog
        ? laneTop +
              analogChannelCenterY(
                laneChannel,
                laneAreaHeight,
                analogChannelCount,
                laneChannel < laneOffsets.length
                    ? laneOffsets[laneChannel]
                    : 0.0,
                showDigitalLanes: showDigitalLanes,
              )
        : laneTop +
              digitalChannelCenterY(
                laneChannel,
                laneAreaHeight,
                laneChannel < laneOffsets.length
                    ? laneOffsets[laneChannel]
                    : 0.0,
                analogChannelCount: analogChannelCount,
                showDigitalLanes: showDigitalLanes,
              );
    final double amplitude = laneHeight * display.traceHeightFraction;
    final double topY = math.max(
      laneTop + 10.0,
      centerY - amplitude / 2 - _lineGap,
    );
    final double bottomY = math.min(
      laneTop + laneAreaHeight - 10.0,
      centerY + amplitude / 2 + _lineGap,
    );
    if (bottomY <= topY) return;

    double xForSample(int edgeSample) =>
        plotRect.left +
        (tb.timeForSample(edgeSample) - range.min) /
            visibleSpan *
            plotRect.width;
    final double firstX = xForSample(pulse.firstEdgeSample);
    final double middleX = xForSample(pulse.middleEdgeSample);
    final double lastX = xForSample(pulse.lastEdgeSample);

    final Paint linePaint = Paint()
      ..color = _color
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;

    final double guideTop = topY - 12.0;
    final double guideBottom = bottomY + 12.0;
    for (final double guideX in <double>[firstX, middleX, lastX]) {
      _drawDashedVertical(canvas, guideX, guideTop, guideBottom, linePaint);
    }

    final bool highFirst = pulse.firstLevel;
    final double highDuration =
        (highFirst ? pulse.firstHalfSamples : pulse.secondHalfSamples) *
        tb.sampleInterval;
    final double lowDuration =
        (highFirst ? pulse.secondHalfSamples : pulse.firstHalfSamples) *
        tb.sampleInterval;
    final Rect highLabelBox = _drawSpan(
      canvas,
      plotRect,
      laneTop,
      laneAreaHeight,
      highFirst ? firstX : middleX,
      highFirst ? middleX : lastX,
      topY,
      highDuration,
      linePaint,
      labelAbove: true,
    );
    final Rect lowLabelBox = _drawSpan(
      canvas,
      plotRect,
      laneTop,
      laneAreaHeight,
      highFirst ? middleX : firstX,
      highFirst ? lastX : middleX,
      bottomY,
      lowDuration,
      linePaint,
      labelAbove: false,
    );

    final double period = highDuration + lowDuration;
    if (period > 0) {
      final double frequency = 1.0 / period;
      final double dutyPercent = highDuration / period * 100.0;
      final List<String> decoded = _decodeLabelsAt(decodeResult, hoverTime);
      final String decodeSuffix = decoded.isEmpty
          ? ''
          : ' · ${decoded.join(' · ')}';
      final TextPainter info = _measurementLabel(
        'f = ${formatMeasurementValue(frequency, 'Hz', fractionDigits: 2)}'
        ' · duty = ${dutyPercent.toStringAsFixed(1)} %'
        '$decodeSuffix',
      );
      // Below the duration labels by default; near the bottom edge (and when
      // there is more room there) above them instead.
      const double gap = 6.0;
      final double infoHeight = info.height + 4.0;
      final double spaceBelow =
          laneTop + laneAreaHeight - lowLabelBox.bottom - gap;
      final double spaceAbove = highLabelBox.top - laneTop - gap;
      final bool placeAbove =
          spaceBelow < infoHeight && spaceAbove > spaceBelow;
      final double infoCenterY = placeAbove
          ? highLabelBox.top - gap - infoHeight / 2
          : lowLabelBox.bottom + gap + infoHeight / 2;
      _drawLabelBox(
        canvas,
        plotRect,
        laneTop,
        laneAreaHeight,
        (firstX + lastX) / 2,
        infoCenterY,
        info,
      );
    }
  }

  /// Highlights the hovered decode chip and shows its full protocol label.
  ///
  /// The chip text is clipped when its time span is narrow, so the tooltip
  /// always carries the complete label including the MOSI/MISO prefix.
  void _paintDecodeHover(
    Canvas canvas,
    Size size,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
  ) {
    final DecodedItem? item = hoverDecodeItem;
    final ProtocolDecodeResult? result = decodeResult;
    if (item == null || result == null || tdDiv <= 0) {
      return;
    }
    final List<String> rowKeys = DigitalWaveformPainter.decodeRowKeys(result);
    final int rowIndex = rowKeys.indexOf(
      DigitalWaveformPainter._decodeItemRowKey(item),
    );
    if (rowIndex < 0) return;
    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double span = range.max - range.min;
    if (span <= 0 || plotRect.width <= 0) return;

    final double rowTop =
        laneTop +
        laneAreaHeight +
        rowIndex * DigitalWaveformPainter.decodeRowHeight;
    final double x0 =
        plotRect.left + (item.startSeconds - range.min) / span * plotRect.width;
    final double x1 =
        plotRect.left + (item.endSeconds - range.min) / span * plotRect.width;
    final double left = math.max(plotRect.left, x0);
    final double right = math.min(plotRect.right, x1);
    if (right - left < 0.75) return;

    final double badgeHeight = DigitalWaveformPainter.decodeRowHeight - 10.0;
    final double top =
        rowTop + (DigitalWaveformPainter.decodeRowHeight - badgeHeight) / 2;
    final Rect chip = Rect.fromLTRB(
      left + 1.0,
      top,
      right - 1.0,
      top + badgeHeight,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(chip, const Radius.circular(4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = _color.withAlpha(235),
    );

    final Object? fieldRanges = item.metadata['fieldRanges'];
    if (fieldRanges is List && fieldRanges.isNotEmpty) {
      final Paint tick = Paint()
        ..color = _color.withAlpha(150)
        ..strokeWidth = 1;
      canvas.save();
      canvas.clipRect(
        Rect.fromLTRB(left + 1, top, right - 1, top + badgeHeight),
      );
      for (final Object? raw in fieldRanges) {
        if (raw is! Map) continue;
        final Object? name = raw['name'];
        if (name == 'fixedStuff' || name == 'ifs') continue;
        for (final String key in const <String>['startSeconds', 'endSeconds']) {
          final Object? value = raw[key];
          if (value is! num) continue;
          final double x =
              plotRect.left +
              (value.toDouble() - range.min) / span * plotRect.width;
          if (x > left && x < right) {
            canvas.drawLine(Offset(x, top), Offset(x, top + badgeHeight), tick);
          }
        }
      }
      canvas.restore();
    }

    final TextPainter label = _measurementLabel(_decodeHoverText(item));
    final double centerX = (left + right) / 2;
    // Place the tooltip just above the decode strip so it never covers the
    // other data-line row.
    final double decodeTop = laneTop + laneAreaHeight;
    final double centerY = decodeTop - 6.0 - (label.height + 8.0) / 2;
    _drawTooltipBox(canvas, size, centerX, centerY, label);
  }

  /// Full text of a decoded item for the decode-chip tooltip.
  String _decodeHoverText(DecodedItem item) {
    if (item.protocol == DigitalProtocol.canFd) {
      final parts = <String>[item.label];
      if (item.bitCount != null) parts.add('${item.bitCount} bit');
      final Object? format = item.metadata['format'];
      if (format is String) {
        parts.add(format == 'fd' ? 'CAN FD' : 'Classic');
      }
      if (item.metadata['brs'] == true) parts.add('BRS');
      if (item.metadata['esi'] == true) parts.add('ESI');
      final Object? crcType = item.metadata['crcType'];
      if (crcType != null) parts.add('CRC-$crcType');
      return parts.join(' · ');
    }
    final String prefix = switch (item.metadata['line']) {
      'mosi' => 'MOSI ',
      'miso' => 'MISO ',
      _ => '',
    };
    final String bits = item.bitCount == null ? '' : ' · ${item.bitCount} bit';
    return '$prefix${item.label}$bits';
  }

  /// Draws the user's time markers and the distances between them.
  void _paintMarkers(
    Canvas canvas,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
  ) {
    if (markerTimes.isEmpty || tdDiv <= 0) return;
    final range = digitalVisibleTimeRange(tdDiv, trdl, zoom);
    final double span = range.max - range.min;
    if (span <= 0) return;
    double xForTime(double time) =>
        plotRect.left + (time - range.min) / span * plotRect.width;

    final Paint linePaint = Paint()
      ..color = _markerColor.withAlpha(170)
      ..strokeWidth = 1.2;
    final Paint handlePaint = Paint()..color = _markerColor;
    for (var index = 0; index < markerTimes.length; index++) {
      final double x = xForTime(markerTimes[index]);
      final Rect handle = digitalMarkerTriangleRect(x);
      final Path triangle = Path()
        ..moveTo(handle.left, handle.top)
        ..lineTo(handle.right, handle.top)
        ..lineTo(handle.center.dx, handle.bottom)
        ..close();
      canvas.drawLine(
        Offset(x, handle.bottom),
        Offset(x, laneTop + laneAreaHeight),
        linePaint,
      );
      canvas.drawPath(triangle, handlePaint);
    }

    // Marker labels sit next to the handle in the upper part of the band; the
    // lower part holds the time ruler.
    final double labelCenterY =
        (digitalMarkerBandHeight - digitalTimeRulerHeight) / 2.0;
    for (var index = 0; index < markerTimes.length; index++) {
      final String? text = index < markerLabels.length
          ? markerLabels[index]
          : null;
      if (text == null || text.isEmpty) continue;
      final double x = xForTime(markerTimes[index]);
      final Rect handle = digitalMarkerTriangleRect(x);
      final TextPainter label = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            color: _markerColor,
            fontSize: 9,
            fontWeight: FontWeight.w600,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final double boxWidth = label.width + 6.0;
      final double left = math.min(
        handle.right + 4.0,
        plotRect.right - boxWidth - 2.0,
      );
      final Rect box = Rect.fromLTWH(
        left,
        labelCenterY - label.height / 2 - 1.0,
        boxWidth,
        label.height + 2.0,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(box, const Radius.circular(3)),
        Paint()..color = _labelBackground,
      );
      label.paint(canvas, Offset(left + 3.0, labelCenterY - label.height / 2));
    }

    if (markerTimes.length < 2) return;
    final List<double> sorted = List<double>.of(markerTimes)..sort();
    final Paint spanPaint = Paint()
      ..color = _markerColor
      ..strokeWidth = 1.0
      ..strokeCap = StrokeCap.round;
    final double distanceY = digitalMarkerDistanceY(
      laneAreaHeight,
      markerDistanceFraction,
    );
    for (var index = 1; index < sorted.length; index++) {
      final double left = xForTime(sorted[index - 1]);
      final double right = xForTime(sorted[index]);
      if ((right - left).abs() < 2.0) continue;
      _drawSpan(
        canvas,
        plotRect,
        laneTop,
        laneAreaHeight,
        left,
        right,
        distanceY,
        sorted[index] - sorted[index - 1],
        spanPaint,
        labelAbove: true,
        labelColor: _markerColor,
      );
    }
  }

  /// Draws one duration span and returns the rect of its label box.
  Rect _drawSpan(
    Canvas canvas,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
    double startX,
    double endX,
    double y,
    double duration,
    Paint paint, {
    required bool labelAbove,
    Color labelColor = _color,
  }) {
    final double left = math.min(startX, endX);
    final double right = math.max(startX, endX);
    canvas.drawLine(Offset(left, y), Offset(right, y), paint);
    canvas.drawLine(
      Offset(left, y - _tickHalfHeight),
      Offset(left, y + _tickHalfHeight),
      paint,
    );
    canvas.drawLine(
      Offset(right, y - _tickHalfHeight),
      Offset(right, y + _tickHalfHeight),
      paint,
    );

    final TextPainter label = _measurementLabel(
      formatTime(duration),
      color: labelColor,
    );
    final double centerY = labelAbove
        ? y - 3.0 - (label.height + 4.0) / 2
        : y + 3.0 + (label.height + 4.0) / 2;
    return _drawLabelBox(
      canvas,
      plotRect,
      laneTop,
      laneAreaHeight,
      (left + right) / 2,
      centerY,
      label,
    );
  }

  /// Builds a measurement label with the shared overlay typography.
  TextPainter _measurementLabel(String text, {Color color = _color}) =>
      TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: 11,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

  /// Draws [label] in a rounded box, clamped to the plot and lane area, and
  /// returns the rect it occupies.
  Rect _drawLabelBox(
    Canvas canvas,
    Rect plotRect,
    double laneTop,
    double laneAreaHeight,
    double centerX,
    double centerY,
    TextPainter label,
  ) {
    final double width = label.width + 8.0;
    final double height = label.height + 4.0;
    final double halfWidth = width / 2;
    final double minCenter = plotRect.left + halfWidth;
    final double maxCenter = plotRect.right - halfWidth;
    final double x = maxCenter >= minCenter
        ? centerX.clamp(minCenter, maxCenter).toDouble()
        : plotRect.center.dx;
    final double halfHeight = height / 2;
    final double minCenterY = laneTop + halfHeight + 1.0;
    final double maxCenterY = laneTop + laneAreaHeight - halfHeight - 1.0;
    final double y = maxCenterY >= minCenterY
        ? centerY.clamp(minCenterY, maxCenterY).toDouble()
        : centerY;
    final Rect box = Rect.fromCenter(
      center: Offset(x, y),
      width: width,
      height: height,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(box, const Radius.circular(3)),
      Paint()..color = _labelBackground,
    );
    label.paint(canvas, Offset(x - label.width / 2, y - label.height / 2));
    return box;
  }

  /// Draws [label] in a tooltip box clamped to the canvas.
  void _drawTooltipBox(
    Canvas canvas,
    Size size,
    double centerX,
    double centerY,
    TextPainter label,
  ) {
    final double width = label.width + 12.0;
    final double height = label.height + 8.0;
    final double halfWidth = width / 2;
    final double halfHeight = height / 2;
    final double x = width + 4.0 <= size.width
        ? centerX
              .clamp(halfWidth + 2.0, size.width - halfWidth - 2.0)
              .toDouble()
        : size.width / 2;
    final double y = height + 4.0 <= size.height
        ? centerY
              .clamp(halfHeight + 2.0, size.height - halfHeight - 2.0)
              .toDouble()
        : centerY;
    final Rect box = Rect.fromCenter(
      center: Offset(x, y),
      width: width,
      height: height,
    );
    final RRect rounded = RRect.fromRectAndRadius(
      box,
      const Radius.circular(4),
    );
    canvas.drawRRect(rounded, Paint()..color = _labelBackground);
    canvas.drawRRect(
      rounded,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.0
        ..color = _color.withAlpha(120),
    );
    label.paint(canvas, Offset(x - label.width / 2, y - label.height / 2));
  }

  void _drawDashedVertical(
    Canvas canvas,
    double x,
    double top,
    double bottom,
    Paint paint,
  ) {
    var y = top;
    while (y < bottom) {
      canvas.drawLine(
        Offset(x, y),
        Offset(x, math.min(y + _dashLength, bottom)),
        paint,
      );
      y += _dashLength + _dashGap;
    }
  }

  @override
  bool shouldRepaint(DigitalHoverMeasurementPainter oldDelegate) {
    return !identical(oldDelegate.traces, traces) ||
        !listEquals(oldDelegate.channelVisible, channelVisible) ||
        !listEquals(oldDelegate.channelOffsets, channelOffsets) ||
        !identical(oldDelegate.timebase, timebase) ||
        oldDelegate.tdDiv != tdDiv ||
        oldDelegate.trdl != trdl ||
        oldDelegate.zoom.zoomFactor != zoom.zoomFactor ||
        oldDelegate.zoom.panX != zoom.panX ||
        oldDelegate.display != display ||
        oldDelegate.digitalEnabled != digitalEnabled ||
        oldDelegate.showDigitalLanes != showDigitalLanes ||
        oldDelegate.analogChannelCount != analogChannelCount ||
        !identical(oldDelegate.analogLogicTraces, analogLogicTraces) ||
        !listEquals(oldDelegate.analogChannelVisible, analogChannelVisible) ||
        !listEquals(oldDelegate.analogChannelOffsets, analogChannelOffsets) ||
        !listEquals(oldDelegate.markerTimes, markerTimes) ||
        !listEquals(oldDelegate.markerLabels, markerLabels) ||
        oldDelegate.markerDistanceFraction != markerDistanceFraction ||
        !identical(oldDelegate.decodeResult, decodeResult) ||
        oldDelegate.hoverChannel != hoverChannel ||
        oldDelegate.hoverX != hoverX ||
        !identical(oldDelegate.hoverDecodeItem, hoverDecodeItem);
  }
}

/// Labels of the decoded items whose time span contains [time].
///
/// SPI words on MOSI and MISO occupy the same span, so more than one label can
/// match. Items are sorted by time, so the scan stops at the first item that
/// starts after [time].
List<String> _decodeLabelsAt(ProtocolDecodeResult? result, double time) {
  if (result == null || result.items.isEmpty) return const <String>[];
  final items = result.items;
  var low = 0;
  var high = items.length;
  while (low < high) {
    final int middle = (low + high) >> 1;
    if (items[middle].endSeconds < time) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  final labels = <String>[];
  for (var index = low; index < items.length; index++) {
    final item = items[index];
    if (item.startSeconds > time) break;
    if (time > item.endSeconds) continue;
    final String prefix = switch (item.metadata['line']) {
      'mosi' => 'MOSI ',
      'miso' => 'MISO ',
      _ => '',
    };
    labels.add('$prefix${item.label}');
    if (labels.length >= 4) break;
  }
  return labels;
}
