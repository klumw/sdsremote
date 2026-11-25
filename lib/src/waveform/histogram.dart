import 'dart:math' as math;
import 'dart:typed_data';

import 'waveform_models.dart';

/// Channel offered as a histogram source.
enum HistogramSource {
  ch1,
  ch2,
  ch3,
  ch4;

  String get label => switch (this) {
    HistogramSource.ch1 => 'CH1',
    HistogramSource.ch2 => 'CH2',
    HistogramSource.ch3 => 'CH3',
    HistogramSource.ch4 => 'CH4',
  };
}

/// Time window used for the histogram.
enum HistogramWindow {
  fullRecord,
  visibleView;

  String get label => switch (this) {
    HistogramWindow.fullRecord => 'Full record',
    HistogramWindow.visibleView => 'Visible view',
  };
}

/// Configuration of the histogram overlay.
class HistogramSettings {
  final bool enabled;
  final HistogramSource source;
  final int bins;
  final HistogramWindow window;
  final bool gaussianFit;

  const HistogramSettings({
    this.enabled = false,
    this.source = HistogramSource.ch1,
    this.bins = 64,
    this.window = HistogramWindow.fullRecord,
    this.gaussianFit = false,
  });

  HistogramSettings copyWith({
    bool? enabled,
    HistogramSource? source,
    int? bins,
    HistogramWindow? window,
    bool? gaussianFit,
  }) {
    return HistogramSettings(
      enabled: enabled ?? this.enabled,
      source: source ?? this.source,
      bins: bins ?? this.bins,
      window: window ?? this.window,
      gaussianFit: gaussianFit ?? this.gaussianFit,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is HistogramSettings &&
      other.enabled == enabled &&
      other.source == source &&
      other.bins == bins &&
      other.window == window &&
      other.gaussianFit == gaussianFit;

  @override
  int get hashCode => Object.hash(enabled, source, bins, window, gaussianFit);
}

/// Bin edges, counts and statistics of one amplitude histogram.
class HistogramResult {
  /// Amplitude edges, length `bins + 1`.
  final Float64List binEdges;

  final Int32List counts;
  final double mean;
  final double stdDev;
  final double min;
  final double max;
  final double peakToPeak;
  final int sampleCount;
  final double maxCount;

  /// Least-squares Gaussian fit of the bin counts, when requested and valid.
  final double? fitMean;
  final double? fitSigma;

  /// True when [fitMean]/[fitSigma] are sample statistics used as a fallback
  /// because no valid least-squares fit was possible.
  final bool fitIsFallback;

  const HistogramResult({
    required this.binEdges,
    required this.counts,
    required this.mean,
    required this.stdDev,
    required this.min,
    required this.max,
    required this.peakToPeak,
    required this.sampleCount,
    required this.maxCount,
    this.fitMean,
    this.fitSigma,
    this.fitIsFallback = false,
  });

  bool get hasData => sampleCount > 0;

  double get binWidth => binEdges.length < 2 ? 0 : binEdges[1] - binEdges[0];

  /// Expected count in one bin at [value] for the fitted Gaussian.
  double gaussianCountAt(double value) {
    final mu = fitMean;
    final sigma = fitSigma;
    if (mu == null || sigma == null || sigma <= 0 || !value.isFinite) {
      return 0;
    }
    final density =
        math.exp(-((value - mu) * (value - mu)) / (2 * sigma * sigma)) /
        (sigma * math.sqrt(2 * math.pi));
    return density * sampleCount * binWidth;
  }
}

/// Builds an amplitude histogram over the finite samples of [data].
///
/// [startTime]/[endTime] restrict the time window; a null bound means the
/// full record. The record is scanned twice without copying the samples: once
/// for the statistics and once for the bin counts.
HistogramResult? computeHistogram(
  WaveformData? data, {
  double? startTime,
  double? endTime,
  int bins = 64,
  bool gaussianFit = false,
}) {
  if (data == null || data.points.isEmpty) return null;
  final binCount = bins.clamp(8, 512);
  final hasWindow = startTime != null || endTime != null;
  final lowTime = startTime ?? double.negativeInfinity;
  final highTime = endTime ?? double.infinity;

  var count = 0;
  var sum = 0.0;
  var sumSquares = 0.0;
  var min = double.infinity;
  var max = double.negativeInfinity;
  for (final point in data.points) {
    final time = point.$1;
    if (hasWindow && (time < lowTime || time > highTime)) continue;
    final value = point.$2;
    if (!value.isFinite) continue;
    count++;
    sum += value;
    sumSquares += value * value;
    if (value < min) min = value;
    if (value > max) max = value;
  }
  if (count == 0) return null;

  final mean = sum / count;
  final variance = math.max(0.0, sumSquares / count - mean * mean);
  final stdDev = math.sqrt(variance);

  var low = min;
  var high = max;
  if (high - low <= 0) {
    final padding = math.max(min.abs() * 0.01, 0.5);
    low -= padding;
    high += padding;
  }
  final edges = Float64List(binCount + 1);
  final span = high - low;
  for (var i = 0; i <= binCount; i++) {
    edges[i] = low + span * i / binCount;
  }

  final counts = Int32List(binCount);
  var maxCount = 0;
  for (final point in data.points) {
    final time = point.$1;
    if (hasWindow && (time < lowTime || time > highTime)) continue;
    final value = point.$2;
    if (!value.isFinite) continue;
    var index = ((value - low) / span * binCount).floor();
    if (index < 0) index = 0;
    if (index >= binCount) index = binCount - 1;
    counts[index]++;
    if (counts[index] > maxCount) maxCount = counts[index];
  }

  double? fitMean;
  double? fitSigma;
  var fitIsFallback = false;
  if (gaussianFit) {
    final fit = _fitGaussian(edges, counts);
    if (fit != null) {
      fitMean = fit.$1;
      fitSigma = fit.$2;
    } else {
      fitMean = mean;
      fitSigma = stdDev > 0 ? stdDev : null;
      fitIsFallback = true;
    }
  }

  return HistogramResult(
    binEdges: edges,
    counts: counts,
    mean: mean,
    stdDev: stdDev,
    min: min,
    max: max,
    peakToPeak: max - min,
    sampleCount: count,
    maxCount: maxCount.toDouble(),
    fitMean: fitMean,
    fitSigma: fitSigma,
    fitIsFallback: fitIsFallback,
  );
}

/// Least-squares fit of ln(count) = a·x² + b·x + c.
///
/// Returns the Gaussian mean and sigma when the quadratic has a negative
/// curvature and the result is finite.
(double, double)? _fitGaussian(Float64List edges, Int32List counts) {
  var s0 = 0.0;
  var s1 = 0.0;
  var s2 = 0.0;
  var s3 = 0.0;
  var s4 = 0.0;
  var t0 = 0.0;
  var t1 = 0.0;
  var t2 = 0.0;
  var used = 0;
  for (var i = 0; i < counts.length; i++) {
    final count = counts[i];
    if (count <= 1) continue;
    final x = (edges[i] + edges[i + 1]) / 2;
    final y = math.log(count.toDouble());
    final x2 = x * x;
    s0 += 1;
    s1 += x;
    s2 += x2;
    s3 += x2 * x;
    s4 += x2 * x2;
    t0 += y;
    t1 += y * x;
    t2 += y * x2;
    used++;
  }
  if (used < 5) return null;

  // [s4 s3 s2][a]   [t2]
  // [s3 s2 s1][b] = [t1]
  // [s2 s1 s0][c]   [t0]
  final det =
      s4 * (s2 * s0 - s1 * s1) -
      s3 * (s3 * s0 - s1 * s2) +
      s2 * (s3 * s1 - s2 * s2);
  if (det.abs() < 1e-18) return null;
  final detA =
      t2 * (s2 * s0 - s1 * s1) -
      s3 * (t1 * s0 - s1 * t0) +
      s2 * (t1 * s1 - s2 * t0);
  final a = detA / det;
  if (!a.isFinite || a >= 0) return null;
  final detB =
      s4 * (t1 * s0 - s1 * t0) -
      t2 * (s3 * s0 - s1 * s2) +
      s2 * (s3 * t0 - t1 * s2);
  final b = detB / det;
  final mean = -b / (2 * a);
  final sigma = math.sqrt(-1 / (2 * a));
  if (!mean.isFinite || !sigma.isFinite || sigma <= 0) return null;
  return (mean, sigma);
}
