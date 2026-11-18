/// Mouse drawing pad for a hand-drawn arbitrary waveform.
library;

import 'package:flutter/material.dart';

import 'arbitrary_waveform_preview.dart';

/// Lets the user draw one period of a waveform from left to right.
class WaveformDrawingPad extends StatefulWidget {
  const WaveformDrawingPad({
    super.key,
    required this.onChanged,
    this.initialSamples,
    this.dimension = 220,
    this.sampleCount = 256,
  });

  final List<double>? initialSamples;
  final ValueChanged<List<double>> onChanged;

  /// Square edge length of the drawing area.
  final double dimension;
  final int sampleCount;

  @override
  State<WaveformDrawingPad> createState() => _WaveformDrawingPadState();
}

class _WaveformDrawingPadState extends State<WaveformDrawingPad> {
  final List<Offset> _points = <Offset>[];
  Size _size = Size.zero;

  void _startStroke(Offset position) {
    setState(() {
      _points
        ..clear()
        ..add(_clamp(position));
    });
  }

  void _extendStroke(Offset position) {
    if (_points.isEmpty) return;
    setState(() => _points.add(_clamp(position)));
  }

  void _finishStroke() {
    if (_points.length < 2 || _size.width <= 0 || _size.height <= 0) {
      setState(_points.clear);
      return;
    }
    final sorted = List<Offset>.of(_points)
      ..sort((a, b) => a.dx.compareTo(b.dx));
    final samples = List<double>.filled(widget.sampleCount, 0.0);
    for (var index = 0; index < widget.sampleCount; index++) {
      final x = index / widget.sampleCount * _size.width;
      samples[index] = _sampleAt(sorted, x);
    }
    widget.onChanged(List.unmodifiable(samples));
  }

  double _sampleAt(List<Offset> points, double x) {
    if (x <= points.first.dx) return _normalizedY(points.first.dy);
    if (x >= points.last.dx) return _normalizedY(points.last.dy);
    for (var index = 1; index < points.length; index++) {
      final right = points[index];
      if (x <= right.dx) {
        final left = points[index - 1];
        final span = right.dx - left.dx;
        final fraction = span <= 0 ? 0.0 : (x - left.dx) / span;
        final y = left.dy + (right.dy - left.dy) * fraction;
        return _normalizedY(y);
      }
    }
    return _normalizedY(points.last.dy);
  }

  double _normalizedY(double y) {
    if (_size.height <= 0) return 0;
    return (1 - 2 * (y / _size.height)).clamp(-1.0, 1.0);
  }

  Offset _clamp(Offset position) {
    return Offset(
      position.dx.clamp(0.0, _size.width),
      position.dy.clamp(0.0, _size.height),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox.square(
      dimension: widget.dimension,
      child: LayoutBuilder(
        builder: (context, constraints) {
          _size = Size(constraints.maxWidth, constraints.maxHeight);
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onPanStart: (details) => _startStroke(details.localPosition),
            onPanUpdate: (details) => _extendStroke(details.localPosition),
            onPanEnd: (_) => _finishStroke(),
            onPanCancel: _finishStroke,
            child: CustomPaint(
              painter: _DrawingPadPainter(
                points: List<Offset>.unmodifiable(_points),
                samples: _points.isEmpty ? widget.initialSamples : null,
              ),
            ),
          );
        },
      ),
    );
  }
}

class _DrawingPadPainter extends CustomPainter {
  const _DrawingPadPainter({required this.points, required this.samples});

  final List<Offset> points;
  final List<double>? samples;

  @override
  void paint(Canvas canvas, Size size) {
    final background = Paint()..color = const Color(0xFF06101F);
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(6)),
      background,
    );

    final grid = Paint()
      ..color = Colors.white.withValues(alpha: 0.08)
      ..strokeWidth = 1;
    final verticalDivisions = arbPreviewVerticalDivisions(size);
    for (var index = 1; index < verticalDivisions; index++) {
      final x = size.width * index / verticalDivisions;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var index = 1; index < 4; index++) {
      final y = size.height * index / 4;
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

    final trace = Paint()
      ..color = Colors.cyanAccent
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;

    if (points.length >= 2) {
      final path = Path()..moveTo(points.first.dx, points.first.dy);
      for (final point in points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, trace);
      return;
    }

    final samples = this.samples;
    if (samples != null && samples.length >= 2) {
      final path = Path();
      for (var index = 0; index < samples.length; index++) {
        final x = size.width * index / (samples.length - 1);
        final y = (1 - samples[index].clamp(-1.0, 1.0)) * size.height / 2;
        if (index == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, trace);
      return;
    }

    final textPainter = TextPainter(
      text: const TextSpan(
        text: 'Draw one period from left to right',
        style: TextStyle(color: Colors.white38, fontSize: 12),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: size.width - 16);
    textPainter.paint(
      canvas,
      Offset(
        (size.width - textPainter.width) / 2,
        (size.height - textPainter.height) / 2,
      ),
    );
  }

  @override
  bool shouldRepaint(covariant _DrawingPadPainter oldDelegate) => true;
}
