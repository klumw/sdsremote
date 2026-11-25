import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../waveform/histogram.dart';
import '../waveform/waveform_models.dart';
import '../waveform/waveform_view_transform.dart';

/// Draws the amplitude histogram as a panel at the right edge of the chart,
/// aligned to the selected channel's visible voltage axis.
class HistogramPainter extends CustomPainter {
  HistogramPainter({
    required this.result,
    required this.channel,
    required this.params,
    required this.zoom,
    required this.gaussianFit,
    this.rightInset = 0,
  });

  final HistogramResult? result;
  final HistogramSource channel;
  final DeviceParams params;
  final ZoomState zoom;
  final bool gaussianFit;

  /// Space kept free on the right, e.g. for the vertical pan slider.
  final double rightInset;

  static const double _panelWidth = 150;
  static const double _margin = 8;

  String get _channelKey => switch (channel) {
    HistogramSource.ch1 => 'ch1',
    HistogramSource.ch2 => 'ch2',
    HistogramSource.ch3 => 'ch3',
    HistogramSource.ch4 => 'ch4',
  };

  @override
  void paint(Canvas canvas, Size size) {
    final histogram = result;
    if (histogram == null || !histogram.hasData) return;
    final color = waveformChannelColor(_channelKey);
    final vdiv = params.vdivFor(_channelKey) ?? 1.0;
    final voffset = params.voffsetFor(_channelKey) ?? 0.0;
    final transform = WaveformViewTransform.forChannel(
      params: params,
      zoom: zoom,
      size: size,
      vdiv: vdiv,
      voffset: voffset,
    );
    final vMin = transform.vMin;
    final vMax = transform.vMax;
    if (!(vMax > vMin)) return;

    final panelWidth = math.min(_panelWidth, size.width * 0.3);
    final right = size.width - rightInset - _margin;
    final left = right - panelWidth;
    final top = _margin;
    final bottom = size.height - _margin;
    if (left < 0 || bottom - top < 40 || panelWidth < 40) return;

    final rect = Rect.fromLTRB(left, top, right, bottom);
    final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(6));
    canvas.drawRRect(rrect, Paint()..color = const Color(0xCC0A192F));
    canvas.drawRRect(
      rrect,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF475569),
    );

    // Match the channel's raster mapping exactly: vMin..vMax spans the full
    // chart height. The panel background is inset, so bars are clipped to it.
    double mapV(double value) => (vMax - value) / (vMax - vMin) * size.height;

    final maxCount = histogram.maxCount <= 0 ? 1.0 : histogram.maxCount;
    final barMax = panelWidth - 12;
    final barRight = right - 4;

    canvas.save();
    canvas.clipRRect(rrect);
    final fill = Paint()..color = color.withValues(alpha: 0.45);
    for (var i = 0; i < histogram.counts.length; i++) {
      final count = histogram.counts[i];
      if (count == 0) continue;
      final low = histogram.binEdges[i];
      final high = histogram.binEdges[i + 1];
      if (high < vMin || low > vMax) continue;
      final yTop = mapV(math.min(high, vMax));
      final yBottom = mapV(math.max(low, vMin));
      final barWidth = count / maxCount * barMax;
      if (barWidth <= 0 || yBottom <= yTop) continue;
      canvas.drawRect(
        Rect.fromLTRB(barRight - barWidth, yTop, barRight, yBottom),
        fill,
      );
    }

    if (gaussianFit &&
        histogram.fitMean != null &&
        histogram.fitSigma != null) {
      final path = Path();
      var started = false;
      for (var i = 0; i <= 80; i++) {
        final value = vMin + (vMax - vMin) * i / 80;
        final count = histogram.gaussianCountAt(value);
        final x = barRight - count / maxCount * barMax;
        final y = mapV(value);
        if (!started) {
          path.moveTo(x, y);
          started = true;
        } else {
          path.lineTo(x, y);
        }
      }
      if (started) {
        final paint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..color = Colors.white70;
        if (histogram.fitIsFallback) {
          _drawDashedPath(canvas, path, paint);
        } else {
          canvas.drawPath(path, paint);
        }
      }
    }

    _drawText(
      canvas,
      'HIST ${channel.label}',
      Offset(left + 6, top + 5),
      color,
    );
    _drawText(
      canvas,
      'n ${histogram.sampleCount}',
      Offset(left + 6, top + 17),
      Colors.white54,
    );
    _drawText(
      canvas,
      'max ${histogram.maxCount.round()}',
      Offset(left + 6, top + 29),
      Colors.white54,
    );
    canvas.restore();
  }

  /// Draws [path] dashed: the fallback curve has no valid least-squares fit
  /// behind it, so it is visually distinguished from a real fit.
  void _drawDashedPath(Canvas canvas, Path path, Paint paint) {
    const dashLength = 5.0;
    const gapLength = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gapLength;
      }
    }
  }

  void _drawText(Canvas canvas, String text, Offset offset, Color color) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          color: color,
          fontSize: 9,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, offset);
  }

  @override
  bool shouldRepaint(HistogramPainter oldDelegate) =>
      oldDelegate.result != result ||
      oldDelegate.channel != channel ||
      oldDelegate.params != params ||
      oldDelegate.zoom != zoom ||
      oldDelegate.gaussianFit != gaussianFit ||
      oldDelegate.rightInset != rightInset;
}
