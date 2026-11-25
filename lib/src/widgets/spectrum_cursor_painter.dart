import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../waveform/cursor_geometry.dart';
import '../waveform/waveform_models.dart' show CursorState;
import 'spectrum_painter.dart';

/// Part of the spectrum chart under the pointer.
enum SpectrumCursorHit { none, panel, x1, x2, y1, y2 }

/// Distance in pixels within which a cursor line can be grabbed.
const double spectrumCursorHitDistance = 7;

/// Height of the spectrum cursor info panel.
///
/// The spectrum shows three X rows (F1, F2, ΔF) and three Y rows (L1, L2, ΔL),
/// unlike the time-domain panel's two X rows.
double spectrumCursorInfoPanelHeight(CursorState cursors) {
  final yRows = cursors.cursorsYEnabled ? 3 : 0;
  final xRows = cursors.cursorsXEnabled ? 3 : 0;
  final gap = (yRows > 0 && xRows > 0) ? cursorSectionGap : 0.0;
  return cursorHeaderHeight +
      (yRows + xRows) * cursorRowHeight +
      gap +
      2 * cursorPanelPadding;
}

/// Panel rectangle anchored at the top-right corner of the spectrum plot.
Rect? spectrumCursorInfoPanelRect(
  SpectrumPlotGeometry geometry,
  CursorState cursors,
) {
  if (!cursors.cursorsXEnabled && !cursors.cursorsYEnabled) return null;
  final height = spectrumCursorInfoPanelHeight(cursors);
  final left =
      geometry.plot.right -
      cursorPanelWidth -
      cursorPanelMargin +
      cursors.cursorInfoOffset.dx;
  final top =
      geometry.plot.top + cursorPanelMargin + cursors.cursorInfoOffset.dy;
  return Rect.fromLTWH(left, top, cursorPanelWidth, height);
}

/// Keeps the info panel inside the plot while it is dragged.
Offset clampSpectrumCursorInfoOffset(
  Offset proposed,
  SpectrumPlotGeometry geometry,
  CursorState cursors,
) {
  final height = spectrumCursorInfoPanelHeight(cursors);
  final availableX =
      geometry.plot.width - cursorPanelWidth - 2 * cursorPanelMargin;
  final minDx = math.min(0.0, -availableX);
  const maxDx = 0.0;
  final maxDy = math.max(
    0.0,
    geometry.plot.height - height - 2 * cursorPanelMargin,
  );
  return Offset(
    proposed.dx.clamp(minDx, maxDx).toDouble(),
    proposed.dy.clamp(0.0, maxDy).toDouble(),
  );
}

/// Returns the cursor element under [position], with the info panel and the
/// X lines taking precedence over the Y lines.
SpectrumCursorHit hitTestSpectrumCursor({
  required Offset position,
  required SpectrumPlotGeometry geometry,
  required CursorState cursors,
}) {
  final panel = spectrumCursorInfoPanelRect(geometry, cursors);
  if (panel != null && panel.contains(position)) {
    return SpectrumCursorHit.panel;
  }
  if (cursors.cursorsXEnabled) {
    final d1 = (position.dx - geometry.screenXForFraction(cursors.cursorX1))
        .abs();
    final d2 = (position.dx - geometry.screenXForFraction(cursors.cursorX2))
        .abs();
    if (d1 <= spectrumCursorHitDistance || d2 <= spectrumCursorHitDistance) {
      return d1 <= d2 ? SpectrumCursorHit.x1 : SpectrumCursorHit.x2;
    }
  }
  if (cursors.cursorsYEnabled) {
    final d1 = (position.dy - geometry.screenYForFraction(cursors.cursorY1))
        .abs();
    final d2 = (position.dy - geometry.screenYForFraction(cursors.cursorY2))
        .abs();
    if (d1 <= spectrumCursorHitDistance || d2 <= spectrumCursorHitDistance) {
      return d1 <= d2 ? SpectrumCursorHit.y1 : SpectrumCursorHit.y2;
    }
  }
  return SpectrumCursorHit.none;
}

/// Draws the frequency/level cursors and their draggable info panel over the
/// spectrum plot.
class SpectrumCursorPainter extends CustomPainter {
  SpectrumCursorPainter({required this.geometry, required this.cursors});

  final SpectrumPlotGeometry geometry;
  final CursorState cursors;

  @override
  void paint(Canvas canvas, Size size) {
    final plot = geometry.plot;
    final xPaint = Paint()
      ..color = Colors.cyanAccent
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;
    final yPaint = Paint()
      ..color = Colors.orangeAccent
      ..strokeWidth = 1.5
      ..style = PaintingStyle.stroke;

    if (cursors.cursorsXEnabled) {
      for (final fraction in [cursors.cursorX1, cursors.cursorX2]) {
        final x = geometry.screenXForFraction(fraction);
        _drawDashedLine(
          canvas,
          Offset(x, plot.top),
          Offset(x, plot.bottom),
          xPaint,
        );
      }
    }
    if (cursors.cursorsYEnabled) {
      for (final fraction in [cursors.cursorY1, cursors.cursorY2]) {
        final y = geometry.screenYForFraction(fraction);
        _drawDashedLine(
          canvas,
          Offset(plot.left, y),
          Offset(plot.right, y),
          yPaint,
        );
      }
    }

    final panel = spectrumCursorInfoPanelRect(geometry, cursors);
    if (panel != null) _drawInfoPanel(canvas, panel);
  }

  void _drawInfoPanel(Canvas canvas, Rect panel) {
    final background = RRect.fromRectAndRadius(panel, const Radius.circular(8));
    canvas.drawRRect(background, Paint()..color = const Color(0xCC0D1117));
    canvas.drawRRect(
      background,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0xFF475569),
    );

    final unit = spectrumUnitLabel(geometry.unit);
    String fmtLevel(double value) => '${value.toStringAsFixed(1)} $unit';

    final f1 = geometry.frequencyAtFraction(cursors.cursorX1);
    final f2 = geometry.frequencyAtFraction(cursors.cursorX2);
    final l1 = geometry.levelAtFraction(cursors.cursorY1);
    final l2 = geometry.levelAtFraction(cursors.cursorY2);

    var y = panel.top + cursorPanelPadding;

    void row(String label, String value, Color labelColor, Color valueColor) {
      final labelPainter = TextPainter(
        text: TextSpan(
          text: label,
          style: TextStyle(
            color: labelColor,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      final valuePainter = TextPainter(
        text: TextSpan(
          text: value,
          style: TextStyle(
            color: valueColor,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      labelPainter.paint(canvas, Offset(panel.left + cursorPanelPadding, y));
      valuePainter.paint(
        canvas,
        Offset(panel.right - cursorPanelPadding - valuePainter.width, y),
      );
      y += cursorRowHeight;
    }

    final header = TextPainter(
      text: const TextSpan(
        text: 'Cursor Info',
        style: TextStyle(
          color: Colors.blueAccent,
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    header.paint(canvas, Offset(panel.left + cursorPanelPadding, y));
    y += cursorHeaderHeight;

    if (cursors.cursorsYEnabled) {
      row('L1:', fmtLevel(l1), Colors.orangeAccent, Colors.orangeAccent);
      row('L2:', fmtLevel(l2), Colors.orangeAccent, Colors.orangeAccent);
      row(
        'ΔL:',
        fmtLevel((l1 - l2).abs()),
        Colors.white70,
        Colors.yellowAccent,
      );
      y += cursorSectionGap;
    }

    if (cursors.cursorsXEnabled) {
      row(
        'F1:',
        formatSpectrumFrequency(f1),
        Colors.cyanAccent,
        Colors.cyanAccent,
      );
      row(
        'F2:',
        formatSpectrumFrequency(f2),
        Colors.cyanAccent,
        Colors.cyanAccent,
      );
      row(
        'ΔF:',
        formatSpectrumFrequency((f2 - f1).abs()),
        Colors.white70,
        Colors.yellowAccent,
      );
    }
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    const double dashLength = 6;
    const double gapLength = 4;
    final dx = p2.dx - p1.dx;
    final dy = p2.dy - p1.dy;
    final totalLength = math.sqrt(dx * dx + dy * dy);
    if (totalLength == 0) return;

    final unitX = dx / totalLength;
    final unitY = dy / totalLength;
    var drawn = 0.0;
    var drawingDash = true;
    while (drawn < totalLength) {
      final segmentLength = drawingDash ? dashLength : gapLength;
      final remaining = totalLength - drawn;
      final actualLength = segmentLength < remaining
          ? segmentLength
          : remaining;
      if (drawingDash) {
        canvas.drawLine(
          Offset(p1.dx + unitX * drawn, p1.dy + unitY * drawn),
          Offset(
            p1.dx + unitX * (drawn + actualLength),
            p1.dy + unitY * (drawn + actualLength),
          ),
          paint,
        );
      }
      drawn += actualLength;
      drawingDash = !drawingDash;
    }
  }

  @override
  bool shouldRepaint(SpectrumCursorPainter oldDelegate) =>
      oldDelegate.cursors != cursors || oldDelegate.geometry != geometry;
}
