/// Horizontal time viewport of the Data Logger chart.
///
/// The viewport stores a zoom factor and a normalised centre position so the
/// chart can be zoomed and panned without touching the recorded data. The
/// time axis is linear and always starts at 0.
library;

/// Zoom and pan state of the Data Logger's horizontal time axis.
class DataLoggerViewport {
  /// Fully zoomed-out view: the whole recording.
  static const double minZoom = 1.0;

  /// Visible fraction of the full time axis is `1 / zoom`.
  final double zoom;

  /// Centre of the visible range as a fraction of the full axis (0..1).
  final double centerFraction;

  const DataLoggerViewport({this.zoom = minZoom, this.centerFraction = 0.5});

  bool get isZoomed => zoom > minZoom + 1e-6;

  /// Label for the zoom controls, e.g. `2.0x`.
  String get zoomLabel =>
      zoom < 10 ? '${zoom.toStringAsFixed(1)}x' : '${zoom.toStringAsFixed(0)}x';

  /// Maximum zoom for a recording with [pointCount] samples.
  ///
  /// The limit keeps at least two adjacent samples in view, so the zoom depth
  /// grows with the number of recorded points.
  static double maxZoomForPointCount(int pointCount) {
    if (pointCount < 2) return minZoom;
    return (pointCount - 1).toDouble();
  }

  /// Returns the visible `(start, end)` time in seconds.
  (double, double) visibleRange({
    required double fullMax,
    required double maxZoom,
  }) {
    if (!fullMax.isFinite || fullMax <= 0) return (0, fullMax);
    final effectiveZoom = zoom.clamp(minZoom, maxZoom).toDouble();
    final half = 0.5 / effectiveZoom;
    final center = centerFraction.clamp(half, 1 - half);
    final centerTime = center * fullMax;
    final halfSpan = fullMax * half;
    return (
      (centerTime - halfSpan).clamp(0.0, fullMax),
      (centerTime + halfSpan).clamp(0.0, fullMax),
    );
  }

  /// Zooms by [factor] around the current centre.
  DataLoggerViewport zoomBy(double factor, double maxZoom) {
    if (!factor.isFinite || factor <= 0) return this;
    final newZoom = (zoom * factor).clamp(minZoom, maxZoom).toDouble();
    return DataLoggerViewport(
      zoom: newZoom,
      centerFraction: _clampCenter(centerFraction, newZoom, maxZoom),
    );
  }

  /// Zooms to [newZoom] while keeping the time at [fraction] (0 = left edge,
  /// 1 = right edge of the plot) under the pointer.
  DataLoggerViewport zoomAt({
    required double newZoom,
    required double fraction,
    required double fullMax,
    required double maxZoom,
  }) {
    if (!newZoom.isFinite ||
        newZoom <= 0 ||
        !fullMax.isFinite ||
        fullMax <= 0) {
      return this;
    }
    final targetZoom = newZoom.clamp(minZoom, maxZoom).toDouble();
    final anchor = fraction.clamp(0.0, 1.0);
    final (visibleMin, visibleMax) = visibleRange(
      fullMax: fullMax,
      maxZoom: maxZoom,
    );
    final anchorTime = visibleMin + anchor * (visibleMax - visibleMin);
    final newSpan = fullMax / targetZoom;
    final centerTime = anchorTime + (0.5 - anchor) * newSpan;
    final newCenter = (centerTime / fullMax).clamp(0.0, 1.0).toDouble();
    return DataLoggerViewport(
      zoom: targetZoom,
      centerFraction: _clampCenter(newCenter, targetZoom, maxZoom),
    );
  }

  /// Pans by [visibleFractionDelta] of the visible width.
  ///
  /// A positive value moves the visible window towards later times.
  DataLoggerViewport panBy(double visibleFractionDelta, double maxZoom) {
    if (!visibleFractionDelta.isFinite || !isZoomed) return this;
    final newCenter = centerFraction + visibleFractionDelta / zoom;
    return DataLoggerViewport(
      zoom: zoom,
      centerFraction: _clampCenter(newCenter, zoom, maxZoom),
    );
  }

  DataLoggerViewport reset() => const DataLoggerViewport();

  static double _clampCenter(double center, double zoom, double maxZoom) {
    final half = 0.5 / zoom.clamp(minZoom, maxZoom);
    return center.clamp(half, 1 - half).toDouble();
  }

  @override
  bool operator ==(Object other) =>
      other is DataLoggerViewport &&
      other.zoom == zoom &&
      other.centerFraction == centerFraction;

  @override
  int get hashCode => Object.hash(zoom, centerFraction);
}
