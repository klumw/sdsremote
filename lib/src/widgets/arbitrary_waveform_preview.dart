/// Compact preview painter for a normalized arbitrary waveform.
library;

import 'package:flutter/material.dart';

/// Number of vertical grid divisions that makes the preview cells square.
///
/// The preview is four divisions high. The horizontal division count follows
/// from the available width so that one grid cell is as wide as it is high.
@visibleForTesting
int arbPreviewVerticalDivisions(Size size) {
  if (size.height <= 0 || size.width <= 0) return 1;
  final cellHeight = size.height / _arbPreviewHorizontalDivisions;
  return (size.width / cellHeight).round().clamp(1, 64);
}

const int _arbPreviewHorizontalDivisions = 4;

/// Draws one period of a normalized shape in the ARB dialog.
class ArbWaveformPreview extends StatelessWidget {
  const ArbWaveformPreview({
    super.key,
    required this.samples,
    this.color = Colors.cyanAccent,
    this.height = 140,
  });

  final List<double> samples;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _ArbWaveformPainter(samples: samples, color: color),
      ),
    );
  }
}

class _ArbWaveformPainter extends CustomPainter {
  const _ArbWaveformPainter({required this.samples, required this.color});

  final List<double> samples;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = const Color(0xFF06101F);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
      background,
    );

    final verticalDivisions = arbPreviewVerticalDivisions(size);
    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    for (var index = 1; index < verticalDivisions; index++) {
      final x = size.width * index / verticalDivisions;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var index = 1; index < _arbPreviewHorizontalDivisions; index++) {
      final y = size.height * index / _arbPreviewHorizontalDivisions;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    final center = Paint()
      ..color = Colors.white.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    canvas.drawLine(
      Offset(0, size.height / 2),
      Offset(size.width, size.height / 2),
      center,
    );

    if (samples.isEmpty) return;

    final trace = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    final envelope = Paint()
      ..color = color.withValues(alpha: 0.35)
      ..strokeWidth = 1;

    final path = Path();
    final columns = size.width.floor().clamp(1, 4096);
    for (var column = 0; column < columns; column++) {
      final start = (column * samples.length / columns).floor();
      final end = (((column + 1) * samples.length / columns).ceil()).clamp(
        start + 1,
        samples.length,
      );
      var minValue = samples[start];
      var maxValue = samples[start];
      for (var index = start + 1; index < end; index++) {
        final value = samples[index];
        if (value < minValue) minValue = value;
        if (value > maxValue) maxValue = value;
      }
      final x = column + 0.5;
      final yMin = _y(maxValue, size.height);
      final yMax = _y(minValue, size.height);
      canvas.drawLine(Offset(x, yMin), Offset(x, yMax), envelope);
      final middle = (yMin + yMax) / 2;
      if (column == 0) {
        path.moveTo(x, middle);
      } else {
        path.lineTo(x, middle);
      }
    }
    canvas.drawPath(path, trace);
  }

  static double _y(double value, double height) {
    final normalized = value.clamp(-1.0, 1.0);
    return (1 - normalized) * height / 2;
  }

  @override
  bool shouldRepaint(covariant _ArbWaveformPainter oldDelegate) =>
      oldDelegate.samples != samples || oldDelegate.color != color;
}
