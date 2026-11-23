/// Horizontal viewport of the Bode plot's X axis.
///
/// The viewport is stored as a zoom factor and a normalised centre position so
/// it survives new sweep points arriving. The axis can be linear or
/// logarithmic (log-frequency sweeps and log-spaced amplitude sweeps).
library;

import 'dart:math' as math;

/// Zoom and pan state of the Bode plot's horizontal axis.
class BodeViewport {
  /// Fully zoomed-out view: the whole configured axis.
  static const double minZoom = 1.0;

  /// Visible fraction of the full axis is `1 / zoom`.
  final double zoom;

  /// Centre of the visible range as a fraction of the full axis (0..1).
  final double centerFraction;

  const BodeViewport({this.zoom = minZoom, this.centerFraction = 0.5});

  bool get isZoomed => zoom > minZoom + 1e-6;

  /// Label for the zoom controls, e.g. `2.0x`.
  String get zoomLabel =>
      zoom < 10 ? '${zoom.toStringAsFixed(1)}x' : '${zoom.toStringAsFixed(0)}x';

  /// Maximum zoom for a sweep with [pointCount] samples.
  ///
  /// The limit keeps at least two adjacent samples in view, so the zoom depth
  /// grows with the number of captured points.
  static double maxZoomForPointCount(int pointCount) {
    if (pointCount < 2) return minZoom;
    return (pointCount - 1).toDouble();
  }

  /// Returns the visible `(min, max)` values of the full axis.
  (double, double) visibleRange({
    required double fullMin,
    required double fullMax,
    required bool log,
    required double maxZoom,
  }) {
    if (!fullMin.isFinite ||
        !fullMax.isFinite ||
        fullMax <= fullMin ||
        (log && fullMin <= 0)) {
      return (fullMin, fullMax);
    }
    final effectiveZoom = zoom.clamp(minZoom, maxZoom).toDouble();
    final half = 0.5 / effectiveZoom;
    final center = centerFraction.clamp(half, 1 - half);
    if (log) {
      final logMin = math.log(fullMin);
      final logMax = math.log(fullMax);
      final logSpan = logMax - logMin;
      final logCenter = logMin + center * logSpan;
      final logHalf = logSpan * half;
      return (math.exp(logCenter - logHalf), math.exp(logCenter + logHalf));
    }
    final span = fullMax - fullMin;
    final centerValue = fullMin + center * span;
    final halfSpan = span * half;
    return (
      math.max(fullMin, centerValue - halfSpan),
      math.min(fullMax, centerValue + halfSpan),
    );
  }

  /// Zooms by [factor] around the current centre.
  BodeViewport zoomBy(double factor, double maxZoom) {
    if (!factor.isFinite || factor <= 0) return this;
    final newZoom = (zoom * factor).clamp(minZoom, maxZoom).toDouble();
    return BodeViewport(
      zoom: newZoom,
      centerFraction: _clampCenter(centerFraction, newZoom, maxZoom),
    );
  }

  /// Zooms to [newZoom] while keeping the value at [fraction] (0 = left edge,
  /// 1 = right edge of the plot) under the pointer.
  BodeViewport zoomAt({
    required double newZoom,
    required double fraction,
    required double fullMin,
    required double fullMax,
    required bool log,
    required double maxZoom,
  }) {
    if (!newZoom.isFinite ||
        newZoom <= 0 ||
        !fullMin.isFinite ||
        !fullMax.isFinite ||
        fullMax <= fullMin ||
        (log && fullMin <= 0)) {
      return this;
    }
    final targetZoom = newZoom.clamp(minZoom, maxZoom).toDouble();
    final anchor = fraction.clamp(0.0, 1.0);
    final (visibleMin, visibleMax) = visibleRange(
      fullMin: fullMin,
      fullMax: fullMax,
      log: log,
      maxZoom: maxZoom,
    );
    double newCenter;
    if (log) {
      final logMin = math.log(fullMin);
      final logMax = math.log(fullMax);
      final logSpan = logMax - logMin;
      final logAnchor =
          math.log(visibleMin) +
          anchor * (math.log(visibleMax) - math.log(visibleMin));
      final logNewCenter = logAnchor + (0.5 - anchor) * logSpan / targetZoom;
      newCenter = (logNewCenter - logMin) / logSpan;
    } else {
      final anchorValue = visibleMin + anchor * (visibleMax - visibleMin);
      final newSpan = (fullMax - fullMin) / targetZoom;
      final centerValue = anchorValue + (0.5 - anchor) * newSpan;
      newCenter = (centerValue - fullMin) / (fullMax - fullMin);
    }
    return BodeViewport(
      zoom: targetZoom,
      centerFraction: _clampCenter(newCenter, targetZoom, maxZoom),
    );
  }

  /// Pans by [visibleFractionDelta] of the visible width.
  ///
  /// A positive value moves the visible window towards higher values.
  BodeViewport panBy(double visibleFractionDelta, double maxZoom) {
    if (!visibleFractionDelta.isFinite || !isZoomed) return this;
    final newCenter = centerFraction + visibleFractionDelta / zoom;
    return BodeViewport(
      zoom: zoom,
      centerFraction: _clampCenter(newCenter, zoom, maxZoom),
    );
  }

  BodeViewport reset() => const BodeViewport();

  static double _clampCenter(double center, double zoom, double maxZoom) {
    final half = 0.5 / zoom.clamp(minZoom, maxZoom);
    return center.clamp(half, 1 - half).toDouble();
  }

  @override
  bool operator ==(Object other) =>
      other is BodeViewport &&
      other.zoom == zoom &&
      other.centerFraction == centerFraction;

  @override
  int get hashCode => Object.hash(zoom, centerFraction);
}
