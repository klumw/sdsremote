/// Deterministic expansion of explicit frequencies and an optional range.
///
/// The planner accepts explicitly named frequencies together with a
/// start/stop range and a point count. Both parts are merged into one
/// ascending, duplicate-free frequency list before the plan is built.
library;

import 'dart:math' as math;

/// A start/stop frequency range with an optional point count.
class FrequencyRange {
  const FrequencyRange({
    required this.start,
    required this.stop,
    this.pointCount,
    this.linear = false,
  });

  /// First frequency in Hz.
  final double start;

  /// Last frequency in Hz.
  final double stop;

  /// Number of points, including both endpoints, or null for the default.
  final int? pointCount;

  /// Whether the points are spaced linearly; false selects logarithmic.
  final bool linear;

  /// Whether the bounds describe a usable range.
  bool get isValid =>
      start.isFinite && stop.isFinite && start > 0 && stop > start;
}

/// Whether two frequency values represent the same point.
///
/// The relative tolerance removes duplicates created by floating-point
/// rounding or by an explicit value that coincides with a generated range
/// point.
bool frequenciesAreClose(double a, double b) {
  final scale = math.max(1.0, math.max(a.abs(), b.abs()));
  return (a - b).abs() <= 1e-9 * scale;
}

/// Generates [pointCount] frequencies from [start] to [stop] inclusive.
///
/// Both endpoints are exact values from the range. [pointCount] must be at
/// least 2.
List<double> generateFrequencyRange({
  required double start,
  required double stop,
  required int pointCount,
  required bool linear,
}) {
  final points = <double>[start];
  if (pointCount <= 1) return points;
  final ratio = stop / start;
  final step = (stop - start) / (pointCount - 1);
  for (var index = 1; index < pointCount - 1; index++) {
    points.add(
      linear
          ? start + step * index
          : start * math.pow(ratio, index / (pointCount - 1)),
    );
  }
  points.add(stop);
  return points;
}

/// Merges explicit frequencies with the points of an optional [range].
///
/// With a range the result is ascending and duplicate-free. Without a range
/// the explicit order is preserved and only duplicates are removed. Invalid
/// non-positive values are dropped.
List<double> combineFrequencyPoints(
  Iterable<double> explicit, {
  FrequencyRange? range,
  int defaultPointCount = 10,
  int maxPointCount = 50,
}) {
  final explicitValues = <double>[];
  for (final value in explicit) {
    if (!value.isFinite || value <= 0) continue;
    if (explicitValues.any(
      (existing) => frequenciesAreClose(existing, value),
    )) {
      continue;
    }
    explicitValues.add(value);
  }
  final activeRange = range;
  if (activeRange == null || !activeRange.isValid) return explicitValues;

  final count = (activeRange.pointCount ?? defaultPointCount)
      .clamp(2, maxPointCount)
      .toInt();
  final rangePoints = generateFrequencyRange(
    start: activeRange.start,
    stop: activeRange.stop,
    pointCount: count,
    linear: activeRange.linear,
  );
  final combined = <double>[...explicitValues, ...rangePoints]..sort();
  final result = <double>[];
  for (final value in combined) {
    if (result.isNotEmpty && frequenciesAreClose(result.last, value)) {
      continue;
    }
    result.add(value);
  }
  return result;
}
