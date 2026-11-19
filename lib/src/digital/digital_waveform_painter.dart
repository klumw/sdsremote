import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../waveform/waveform_models.dart' show ZoomState;
import 'digital_models.dart';

/// Number of digital lanes in the chart.
const int digitalLaneCount = 16;

/// Height of one digital lane.
double digitalLaneHeight(double height) => height / digitalLaneCount;

/// Y coordinate of a channel's lane centre.
///
/// [offset] is the local vertical position in lane-height units; 0 keeps the
/// channel in its default lane.
double digitalChannelCenterY(int channel, double height, double offset) =>
    ((channel + 0.5) + offset) * digitalLaneHeight(height);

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

  static const int _hDivisions = 14;
  static const int _vDivisions = 8;
  static const double _labelGutter = 42.0;

  /// Height of one bus value row at the bottom, when enabled.
  static const double busRowHeight = 46.0;

  /// Total height of the bus strip for [traces]: one row per bus group with
  /// decoded data, and a single empty row when no group has data.
  static double busStripHeightFor(List<DigitalTrace?> traces) =>
      math.max(1, digitalBusGroupsWithData(traces).length) * busRowHeight;

  /// Height of one bus value badge inside a row.
  static const double _busBadgeHeight = 32.0;

  /// Outline colour of the bus value badges.
  static const Color _busOutlineColor = Color(0xFF2E86C1);

  /// Colour of the bus value text.
  static const Color _busTextColor = Color(0xFFC3C9CD);

  /// Colour of the transition markers between two bus values.
  static const Color _busTransitionColor = Color(0xFFD01A1A);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = const Color(0xFF0A192F),
    );

    final plotRect = Rect.fromLTWH(
      _labelGutter,
      0,
      math.max(0, size.width - _labelGutter),
      size.height,
    );
    final double laneAreaHeight = display.busEnabled
        ? math.max(0.0, size.height - busStripHeightFor(traces))
        : size.height;
    _drawGrid(canvas, size, plotRect, laneAreaHeight);
    _drawLabels(canvas, size, laneAreaHeight);
    if (display.busEnabled) {
      _drawBusSeparator(canvas, size, laneAreaHeight);
    }

    if (!digitalEnabled) return;
    final tb = timebase;
    if (tb == null ||
        tb.pointCount <= 1 ||
        tb.sampleInterval <= 0 ||
        tdDiv <= 0 ||
        plotRect.width <= 0) {
      if (display.busEnabled) {
        _drawBusEmpty(canvas, size, laneAreaHeight);
      }
      return;
    }

    final double displaySpan = tdDiv * _hDivisions;
    final double centerTime = trdl + (zoom.panX - 0.5) * displaySpan;
    final double visibleSpan = displaySpan / zoom.zoomFactor;
    final double visibleTMin = centerTime - visibleSpan / 2;
    final double visibleTMax = centerTime + visibleSpan / 2;

    final int firstSample = _sampleAtTime(tb, visibleTMin);
    final int lastSample = _sampleAtTime(tb, visibleTMax);
    final double laneHeight = digitalLaneHeight(laneAreaHeight);
    final double amplitude = laneHeight * display.traceHeightFraction;

    canvas.save();
    canvas.clipRect(
      Rect.fromLTWH(plotRect.left, 0, plotRect.width, laneAreaHeight),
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
        digitalChannelCenterY(channel, laneAreaHeight, channelOffsets[channel]),
        amplitude,
        tb,
        visibleTMin,
        visibleTMax,
        firstSample,
        lastSample,
      );
    }
    canvas.restore();

    if (display.busEnabled) {
      _drawBusStrip(canvas, size, laneAreaHeight, tb, visibleTMin, visibleTMax);
    }
  }

  void _drawGrid(
    Canvas canvas,
    Size size,
    Rect plotRect,
    double laneAreaHeight,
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
    final double majorStep = plotRect.width / _hDivisions;
    for (var division = 0; division <= _hDivisions * 5; division++) {
      final double x = plotRect.left + majorStep * division / 5;
      final bool isMajor = division % 5 == 0;
      canvas.drawLine(
        Offset(x, plotRect.top),
        Offset(x, laneAreaHeight),
        isMajor ? major : minor,
      );
    }

    // Horizontal grid: 8 major divisions plus one guide per digital lane.
    final double majorYStep = laneAreaHeight / _vDivisions;
    for (var division = 0; division <= _vDivisions; division++) {
      final double y = majorYStep * division;
      canvas.drawLine(
        Offset(plotRect.left, y),
        Offset(plotRect.right, y),
        major,
      );
    }
    final double laneHeight = laneAreaHeight / 16;
    for (var laneIndex = 1; laneIndex < 16; laneIndex++) {
      final double y = laneHeight * laneIndex;
      canvas.drawLine(
        Offset(plotRect.left, y),
        Offset(plotRect.right, y),
        laneIndex == 8 ? groupSeparator : lane,
      );
    }
  }

  void _drawLabels(Canvas canvas, Size size, double laneAreaHeight) {
    final double laneHeight = digitalLaneHeight(laneAreaHeight);
    final double fontSize = (laneHeight * 0.55).clamp(8.0, 11.0);
    for (var channel = 0; channel < 16; channel++) {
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
      final double centerY = digitalChannelCenterY(
        channel,
        laneAreaHeight,
        channelOffsets[channel],
      );
      painter.paint(canvas, Offset(6, centerY - painter.height / 2));
    }
  }

  /// Draws the separator between the lane area and the bus value strip.
  void _drawBusSeparator(Canvas canvas, Size size, double laneAreaHeight) {
    canvas.drawLine(
      Offset(0, laneAreaHeight),
      Offset(size.width, laneAreaHeight),
      Paint()
        ..color = Colors.white.withAlpha(48)
        ..strokeWidth = 1.0,
    );
  }

  /// Draws a muted hint when the bus strip is enabled without values.
  void _drawBusEmpty(Canvas canvas, Size size, double laneAreaHeight) {
    final double centerY = laneAreaHeight + (size.height - laneAreaHeight) / 2;
    final painter = TextPainter(
      text: const TextSpan(
        text: '—',
        style: TextStyle(color: Colors.white38, fontSize: 11),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset((size.width - painter.width) / 2, centerY - painter.height / 2),
    );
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
    double laneAreaHeight,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
  ) {
    final double stripHeight = size.height - laneAreaHeight;
    if (stripHeight <= 0 || size.width <= 0) return;
    final List<DigitalBusGroup> groups = digitalBusGroupsWithData(traces);
    if (groups.isEmpty) {
      _drawBusEmpty(canvas, size, laneAreaHeight);
      return;
    }

    final divider = Paint()
      ..color = Colors.white.withAlpha(32)
      ..strokeWidth = 1.0;
    for (var row = 1; row < groups.length; row++) {
      final double y = laneAreaHeight + row * busRowHeight;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), divider);
    }

    for (var row = 0; row < groups.length; row++) {
      _drawBusRow(
        canvas,
        size,
        groups[row],
        laneAreaHeight + row * busRowHeight,
        tb,
        visibleTMin,
        visibleTMax,
      );
    }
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
    final int columns = size.width.ceil();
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
      final double x = runStarts[index].toDouble();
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
      final double left = runStarts[index].toDouble();
      final double right = runEnds[index].toDouble();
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
        oldDelegate.digitalEnabled != digitalEnabled;
  }
}
