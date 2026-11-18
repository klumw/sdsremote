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

  /// Height of the bus value strip at the bottom, when enabled.
  static const double busStripHeight = 34.0;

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
        ? math.max(0.0, size.height - busStripHeight)
        : size.height;
    _drawGrid(canvas, size, plotRect, laneAreaHeight);
    _drawLabels(canvas, size, laneAreaHeight);
    if (display.busEnabled) {
      _drawBusBackdrop(canvas, size, laneAreaHeight);
    }

    if (!digitalEnabled) return;
    final tb = timebase;
    if (tb == null ||
        tb.pointCount <= 1 ||
        tb.sampleInterval <= 0 ||
        tdDiv <= 0 ||
        plotRect.width <= 0) {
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
      _drawBusStrip(
        canvas,
        plotRect,
        size,
        laneAreaHeight,
        tb,
        visibleTMin,
        visibleTMax,
      );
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

  void _drawBusBackdrop(Canvas canvas, Size size, double laneAreaHeight) {
    final rect = Rect.fromLTWH(
      0,
      laneAreaHeight,
      size.width,
      size.height - laneAreaHeight,
    );
    canvas.drawRect(rect, Paint()..color = const Color(0xFF0E2038));
    canvas.drawLine(
      Offset(0, laneAreaHeight),
      Offset(size.width, laneAreaHeight),
      Paint()
        ..color = Colors.white.withAlpha(64)
        ..strokeWidth = 1.2,
    );

    final painter = TextPainter(
      text: TextSpan(
        text: display.busGroup.label,
        style: const TextStyle(color: Colors.white54, fontSize: 9),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(
      canvas,
      Offset(
        6,
        laneAreaHeight + (size.height - laneAreaHeight - painter.height) / 2,
      ),
    );
  }

  void _drawBusStrip(
    Canvas canvas,
    Rect plotRect,
    Size size,
    double laneAreaHeight,
    DigitalTimebase tb,
    double visibleTMin,
    double visibleTMax,
  ) {
    if (plotRect.width <= 0) return;
    final double textY = laneAreaHeight + (size.height - laneAreaHeight) / 2;

    if (!digitalBusHasData(traces, display.busGroup)) {
      final painter = TextPainter(
        text: const TextSpan(
          text: '—',
          style: TextStyle(color: Colors.white38, fontSize: 10),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      painter.paint(
        canvas,
        Offset(
          plotRect.left + (plotRect.width - painter.width) / 2,
          textY - painter.height / 2,
        ),
      );
      return;
    }

    final int bitCount = display.busGroup.bitCount;
    final int columns = plotRect.width.ceil();
    final double span = visibleTMax - visibleTMin;
    var anyDrawn = false;

    void drawRun(int startColumn, int endColumn, int value) {
      final double runWidth = (endColumn - startColumn).toDouble();
      if (runWidth < 24) return;
      final text = display.busFormat.format(value, bitCount);
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            color: Colors.white70,
            fontSize: 9,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      if (painter.width + 8 > runWidth) return;
      final double centerX = plotRect.left + (startColumn + endColumn) / 2;
      painter.paint(
        canvas,
        Offset(centerX - painter.width / 2, textY - painter.height / 2),
      );
      anyDrawn = true;
    }

    int? runValue;
    var runStart = 0;
    for (var column = 0; column < columns; column++) {
      final double x = plotRect.left + column + 0.5;
      final double time =
          visibleTMin + span * (x - plotRect.left) / plotRect.width;
      final int sample = (tb.sampleForTime(time) ?? 0).clamp(
        0,
        tb.pointCount - 1,
      );
      final value = digitalBusValue(traces, display.busGroup, sample);
      if (runValue == null) {
        runValue = value;
        runStart = column;
      } else if (value != runValue) {
        drawRun(runStart, column, runValue);
        runValue = value;
        runStart = column;
      }
    }
    if (runValue != null) {
      drawRun(runStart, columns, runValue);
    }

    // Fast-changing buses have no run wide enough for a label. Show the value
    // at the centre of the visible span instead of leaving the strip empty.
    if (!anyDrawn) {
      final double centerTime = (visibleTMin + visibleTMax) / 2;
      final int sample = (tb.sampleForTime(centerTime) ?? 0).clamp(
        0,
        tb.pointCount - 1,
      );
      final value = digitalBusValue(traces, display.busGroup, sample);
      final text = display.busFormat.format(value, bitCount);
      final painter = TextPainter(
        text: TextSpan(
          text: text,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 10,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(plotRect.center.dx, textY),
          width: painter.width + 16,
          height: 20,
        ),
        const Radius.circular(5),
      );
      canvas.drawRRect(rect, Paint()..color = const Color(0xFF172A45));
      canvas.drawRRect(
        rect,
        Paint()
          ..color = Colors.white24
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.8,
      );
      painter.paint(
        canvas,
        Offset(
          plotRect.center.dx - painter.width / 2,
          textY - painter.height / 2,
        ),
      );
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
