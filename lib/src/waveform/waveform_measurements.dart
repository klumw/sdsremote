/// Deterministic time-domain measurements for oscilloscope waveforms.
///
/// This library is intentionally free of Flutter dependencies so the same
/// code runs in unit tests and in background processing. It performs no I/O.
///
/// Measurements are computed from the acquisition data *before* the display
/// decimation performed by `convertChannel`, so rise/fall times and overshoot
/// retain the full sample resolution. Very large acquisitions are analysed
/// with a bounded stride; the limitation is reported in
/// [WaveformMeasurements.notes] instead of failing silently.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../instrument/measurement.dart'
    show defaultMeasurementFractionDigits, formatMeasurementValue;
import 'measurement_gate.dart';
import 'waveform_converter.dart';

/// Default upper bound for the number of samples used for a measurement.
///
/// Typical acquisitions contain 1201 points; deep-memory acquisitions can
/// exceed 10 million samples. Analysing every sample of such a record would
/// add noticeable latency, so the measurement streams over a strided subset
/// and records the reduction in the result notes.
const int defaultMaxAnalysisPoints = 2000000;

/// Time-domain measurement result for one channel.
///
/// A value that cannot be determined from the data is `null` and explained in
/// [notes] — it is never silently reported as zero.
class WaveformMeasurements {
  /// Channel identifier, `'ch1'` … `'ch4'`.
  final String channel;

  /// Vertical scale in volts per division used for this acquisition.
  ///
  /// Stored with the measurement so a history entry can show the settings it
  /// was captured with. `null` when the measurement was not taken from a raw
  /// instrument acquisition, for example when it was derived from points.
  final double? verticalScaleVoltsPerDiv;

  /// Vertical offset in volts used for this acquisition.
  ///
  /// `null` under the same conditions as [verticalScaleVoltsPerDiv].
  final double? offsetVolts;

  /// Highest and lowest sampled voltage.
  final double? vMax;
  final double? vMin;

  /// Peak-to-peak voltage, `vMax - vMin`.
  final double? vPp;

  /// Arithmetic mean and RMS of all analysed samples.
  final double? vMean;
  final double? vRms;

  /// High and low levels derived from the 95 % and 5 % percentiles.
  final double? vTop;
  final double? vBase;

  /// Frequency and period derived from the rising mid-level crossings.
  final double? frequencyHz;
  final double? periodSeconds;

  /// Sample standard deviation of the measured periods (period jitter).
  final double? periodStdDevSeconds;

  /// Number of complete periods detected in the acquisition.
  final int periodCount;

  /// Duty cycle as a percentage and the high pulse width statistics.
  final double? dutyPercent;
  final double? pulseWidthSeconds;
  final double? pulseWidthMinSeconds;
  final double? pulseWidthMaxSeconds;
  final double? pulseWidthStdDevSeconds;

  /// Mean 10–90 % rise and fall times of [vTop] − [vBase].
  final double? riseTimeSeconds;
  final double? fallTimeSeconds;

  /// Overshoot above [vTop] and undershoot below [vBase], relative to
  /// [vTop] − [vBase] and expressed as a percentage.
  final double? overshootPercent;
  final double? undershootPercent;

  /// Signed area under the waveform in volt-seconds, integrated with the
  /// trapezoidal rule over the measured window.
  final double? areaVoltSeconds;

  /// Area of the parts above and below 0 V.
  final double? positiveAreaVoltSeconds;
  final double? negativeAreaVoltSeconds;

  /// Mean voltage, RMS and area of one cycle, averaged over the detected
  /// periods.
  final double? cycleMeanVolts;
  final double? cycleRmsVolts;
  final double? cycleAreaVoltSeconds;

  /// Number of mid-level edges detected after hysteresis filtering.
  final int risingEdgeCount;
  final int fallingEdgeCount;

  /// Number of analysed samples.
  final int sampleCount;

  /// Effective interval between analysed samples in seconds.
  final double? sampleIntervalSeconds;

  /// Human-readable explanations for values that are unavailable or for
  /// analysis limitations.
  final List<String> notes;

  const WaveformMeasurements({
    required this.channel,
    this.verticalScaleVoltsPerDiv,
    this.offsetVolts,
    this.vMax,
    this.vMin,
    this.vPp,
    this.vMean,
    this.vRms,
    this.vTop,
    this.vBase,
    this.frequencyHz,
    this.periodSeconds,
    this.periodStdDevSeconds,
    this.periodCount = 0,
    this.dutyPercent,
    this.pulseWidthSeconds,
    this.pulseWidthMinSeconds,
    this.pulseWidthMaxSeconds,
    this.pulseWidthStdDevSeconds,
    this.riseTimeSeconds,
    this.fallTimeSeconds,
    this.overshootPercent,
    this.undershootPercent,
    this.areaVoltSeconds,
    this.positiveAreaVoltSeconds,
    this.negativeAreaVoltSeconds,
    this.cycleMeanVolts,
    this.cycleRmsVolts,
    this.cycleAreaVoltSeconds,
    this.risingEdgeCount = 0,
    this.fallingEdgeCount = 0,
    required this.sampleCount,
    this.sampleIntervalSeconds,
    this.notes = const [],
  });

  /// Whether any sample was available for analysis.
  bool get hasData => sampleCount > 0;

  /// Whether periodic properties (frequency, duty) are available.
  bool get hasPeriodicMeasurements => periodCount > 0 && frequencyHz != null;
}

/// Statistical summary of one metric over several acquisitions.
class MeasurementStatistics {
  /// Number of finite metric values that contributed to the statistics.
  final int count;

  final double? min;
  final double? max;
  final double? mean;

  /// Sample standard deviation (`n − 1` denominator); `null` for `count < 2`.
  final double? standardDeviation;

  const MeasurementStatistics({
    required this.count,
    this.min,
    this.max,
    this.mean,
    this.standardDeviation,
  });

  const MeasurementStatistics.empty()
    : count = 0,
      min = null,
      max = null,
      mean = null,
      standardDeviation = null;
}

/// Statistics of the last acquisitions of one channel, keyed by metric name.
///
/// Metric names match the fields of [WaveformMeasurements], e.g. `vPp`,
/// `vRms`, `frequencyHz` or `dutyPercent`.
class WaveformChannelStatistics {
  final String channel;
  final int measurementCount;
  final Map<String, MeasurementStatistics> metrics;

  const WaveformChannelStatistics({
    required this.channel,
    required this.measurementCount,
    required this.metrics,
  });
}

/// Measures [points] (time in seconds, voltage in volts) of [channel].
///
/// The list may contain non-uniform or missing samples; the actual timestamps
/// are used for all frequency and edge calculations. Non-finite samples are
/// ignored and reported in [WaveformMeasurements.notes].
WaveformMeasurements measureWaveform({
  required String channel,
  required List<(double, double)> points,
  double hysteresisRatio = 0.05,
  double maxPeriodRelativeStdDev = 0.2,
  int maxAnalysisPoints = defaultMaxAnalysisPoints,
  MeasurementGate gate = const MeasurementGate(),
}) {
  if (points.isEmpty) {
    return WaveformMeasurements(
      channel: channel,
      sampleCount: 0,
      notes: const ['no samples'],
    );
  }
  final series = _GatedSeries(
    _PointSeries(points, _strideFor(points.length, maxAnalysisPoints)),
    gate,
  );
  return _measureSeries(
    channel: channel,
    series: series,
    hysteresisRatio: hysteresisRatio,
    maxPeriodRelativeStdDev: maxPeriodRelativeStdDev,
  );
}

/// Measures a raw acquisition channel directly from its 8-bit sample codes.
///
/// The voltage conversion uses the Siglent scale
/// ([WaveformConverter.toVoltage]) and the sample times follow
/// `1 / sampleRate`, unless [sampleIntervalSeconds] is given. The explicit
/// interval is required when the instrument sparses the transfer with WFSU
/// `SP` or delivers fewer points than the requested display window: `SARA?`
/// then reports the acquisition rate, not the spacing of the transferred
/// record (`sparsing / SARA`). Callers can derive it from the acquisition
/// parameters with the same rule as `WaveformConverter.computeTimeAxis`.
///
/// Streaming over [rawData] avoids building a full `(time, voltage)` list for
/// deep-memory acquisitions.
///
/// The leading samples that `convertChannel` discards for the display are
/// skipped here as well, because the acquisition artifact they contain would
/// otherwise corrupt min/max and overshoot measurements.
WaveformMeasurements measureRawChannel({
  required String channel,
  required Uint8List rawData,
  required double vdiv,
  required double voffset,
  required double sampleRate,
  double? sampleIntervalSeconds,
  int leadingSamplesToSkip = 8,
  double hysteresisRatio = 0.05,
  double maxPeriodRelativeStdDev = 0.2,
  int maxAnalysisPoints = defaultMaxAnalysisPoints,
  MeasurementGate gate = const MeasurementGate(),
}) {
  if (rawData.isEmpty) {
    return WaveformMeasurements(
      channel: channel,
      verticalScaleVoltsPerDiv: vdiv,
      offsetVolts: voffset,
      sampleCount: 0,
      notes: const ['no samples'],
    );
  }
  final series = _GatedSeries(
    _RawSeries(
      rawData,
      vdiv: vdiv,
      voffset: voffset,
      sampleRate: sampleRate,
      sampleIntervalSeconds: sampleIntervalSeconds,
      leadingSamplesToSkip: leadingSamplesToSkip,
      stride: _strideFor(rawData.length, maxAnalysisPoints),
    ),
    gate,
  );
  return _measureSeries(
    channel: channel,
    series: series,
    hysteresisRatio: hysteresisRatio,
    maxPeriodRelativeStdDev: maxPeriodRelativeStdDev,
    verticalScaleVoltsPerDiv: vdiv,
    offsetVolts: voffset,
  );
}

/// Computes min/max/mean/standard deviation for the metrics of [measurements].
///
/// All entries are expected to belong to the same channel (the channel of the
/// first entry is reported). `null` and non-finite metric values are skipped;
/// metrics without a single finite value are omitted from the result.
WaveformChannelStatistics measureChannelStatistics(
  List<WaveformMeasurements> measurements,
) {
  final channel = measurements.isEmpty ? '' : measurements.first.channel;
  final metrics = <String, MeasurementStatistics>{};

  void add(String key, double? Function(WaveformMeasurements) selector) {
    final values = <double>[];
    for (final measurement in measurements) {
      final value = selector(measurement);
      if (value != null && value.isFinite) values.add(value);
    }
    if (values.isNotEmpty) {
      metrics[key] = _statistics(values);
    }
  }

  add('verticalScaleVoltsPerDiv', (m) => m.verticalScaleVoltsPerDiv);
  add('offsetVolts', (m) => m.offsetVolts);
  add('vMax', (m) => m.vMax);
  add('vMin', (m) => m.vMin);
  add('vPp', (m) => m.vPp);
  add('vMean', (m) => m.vMean);
  add('vRms', (m) => m.vRms);
  add('vTop', (m) => m.vTop);
  add('vBase', (m) => m.vBase);
  add('frequencyHz', (m) => m.frequencyHz);
  add('periodSeconds', (m) => m.periodSeconds);
  add('periodStdDevSeconds', (m) => m.periodStdDevSeconds);
  add('dutyPercent', (m) => m.dutyPercent);
  add('pulseWidthSeconds', (m) => m.pulseWidthSeconds);
  add('pulseWidthMinSeconds', (m) => m.pulseWidthMinSeconds);
  add('pulseWidthMaxSeconds', (m) => m.pulseWidthMaxSeconds);
  add('pulseWidthStdDevSeconds', (m) => m.pulseWidthStdDevSeconds);
  add('riseTimeSeconds', (m) => m.riseTimeSeconds);
  add('fallTimeSeconds', (m) => m.fallTimeSeconds);
  add('overshootPercent', (m) => m.overshootPercent);
  add('undershootPercent', (m) => m.undershootPercent);
  add('areaVoltSeconds', (m) => m.areaVoltSeconds);
  add('positiveAreaVoltSeconds', (m) => m.positiveAreaVoltSeconds);
  add('negativeAreaVoltSeconds', (m) => m.negativeAreaVoltSeconds);
  add('cycleMeanVolts', (m) => m.cycleMeanVolts);
  add('cycleRmsVolts', (m) => m.cycleRmsVolts);
  add('cycleAreaVoltSeconds', (m) => m.cycleAreaVoltSeconds);
  add('risingEdgeCount', (m) => m.risingEdgeCount.toDouble());
  add('fallingEdgeCount', (m) => m.fallingEdgeCount.toDouble());
  add('periodCount', (m) => m.periodCount.toDouble());
  add('sampleCount', (m) => m.sampleCount.toDouble());
  add('sampleIntervalSeconds', (m) => m.sampleIntervalSeconds);

  return WaveformChannelStatistics(
    channel: channel,
    measurementCount: measurements.length,
    metrics: metrics,
  );
}

/// Aggregate value that [aggregateWaveformMeasurements] materializes.
enum MeasurementAggregate {
  /// Arithmetic mean of every stored acquisition.
  mean,

  /// Minimum over every stored acquisition.
  min,

  /// Maximum over every stored acquisition.
  max,
}

/// Builds a [WaveformMeasurements] whose values are one aggregate of
/// [statistics].
///
/// The measurement panel uses it to show the `mean`, `min` and `max` history
/// entries. Integer counts are rounded from the aggregate value; metrics
/// without a stored value stay `null`.
WaveformMeasurements aggregateWaveformMeasurements(
  WaveformChannelStatistics statistics,
  MeasurementAggregate aggregate,
) {
  double? value(String key) {
    final metric = statistics.metrics[key];
    if (metric == null) return null;
    return switch (aggregate) {
      MeasurementAggregate.mean => metric.mean,
      MeasurementAggregate.min => metric.min,
      MeasurementAggregate.max => metric.max,
    };
  }

  int count(String key) => value(key)?.round() ?? 0;

  final acquisitionLabel = statistics.measurementCount == 1
      ? '1 stored acquisition'
      : '${statistics.measurementCount} stored acquisitions';
  return WaveformMeasurements(
    channel: statistics.channel,
    verticalScaleVoltsPerDiv: value('verticalScaleVoltsPerDiv'),
    offsetVolts: value('offsetVolts'),
    vMax: value('vMax'),
    vMin: value('vMin'),
    vPp: value('vPp'),
    vMean: value('vMean'),
    vRms: value('vRms'),
    vTop: value('vTop'),
    vBase: value('vBase'),
    frequencyHz: value('frequencyHz'),
    periodSeconds: value('periodSeconds'),
    periodStdDevSeconds: value('periodStdDevSeconds'),
    periodCount: count('periodCount'),
    dutyPercent: value('dutyPercent'),
    pulseWidthSeconds: value('pulseWidthSeconds'),
    pulseWidthMinSeconds: value('pulseWidthMinSeconds'),
    pulseWidthMaxSeconds: value('pulseWidthMaxSeconds'),
    pulseWidthStdDevSeconds: value('pulseWidthStdDevSeconds'),
    riseTimeSeconds: value('riseTimeSeconds'),
    fallTimeSeconds: value('fallTimeSeconds'),
    overshootPercent: value('overshootPercent'),
    undershootPercent: value('undershootPercent'),
    areaVoltSeconds: value('areaVoltSeconds'),
    positiveAreaVoltSeconds: value('positiveAreaVoltSeconds'),
    negativeAreaVoltSeconds: value('negativeAreaVoltSeconds'),
    cycleMeanVolts: value('cycleMeanVolts'),
    cycleRmsVolts: value('cycleRmsVolts'),
    cycleAreaVoltSeconds: value('cycleAreaVoltSeconds'),
    risingEdgeCount: count('risingEdgeCount'),
    fallingEdgeCount: count('fallingEdgeCount'),
    sampleCount: count('sampleCount'),
    sampleIntervalSeconds: value('sampleIntervalSeconds'),
    notes: ['${aggregate.name} over $acquisitionLabel'],
  );
}

/// Formats a duration in seconds with an SI prefix (`s`, `ms`, `µs`, `ns`).
///
/// The painter keeps its own private formatter; this top-level helper is the
/// reusable variant for measurement panels and reports.
///
/// [fractionDigits] limits the decimal places of the scaled mantissa and
/// defaults to [defaultMeasurementFractionDigits].
String formatTime(
  double seconds, {
  int fractionDigits = defaultMeasurementFractionDigits,
}) => formatMeasurementValue(seconds, 's', fractionDigits: fractionDigits);

/// Returns the stride that limits an analysis to [maxAnalysisPoints] samples.
int _strideFor(int sampleCount, int maxAnalysisPoints) {
  if (maxAnalysisPoints <= 0 || sampleCount <= maxAnalysisPoints) return 1;
  return (sampleCount / maxAnalysisPoints).ceil();
}

/// Runs the shared measurement algorithm over [series].
WaveformMeasurements _measureSeries({
  required String channel,
  required _SampleSeries series,
  required double hysteresisRatio,
  required double maxPeriodRelativeStdDev,
  double? verticalScaleVoltsPerDiv,
  double? offsetVolts,
}) {
  final notes = <String>[];
  final n = series.length;
  final hasTimeAxis = series.sampleIntervalSeconds != null;
  final areaMetrics = _areaMetrics(series);

  if (!hasTimeAxis) {
    notes.add('sample interval unavailable; periodic measurements unavailable');
  }

  if (series.stride > 1) {
    notes.add(
      'analysis limited to ${series.length} of '
      '${series.sourceSampleCount} samples',
    );
  }

  // Pass 1: level statistics.
  var vMin = double.infinity;
  var vMax = -double.infinity;
  var sum = 0.0;
  var sumSquares = 0.0;
  var finiteCount = 0;
  var skippedNonFinite = 0;
  for (var i = 0; i < n; i++) {
    final v = series.voltageAt(i);
    if (!v.isFinite) {
      skippedNonFinite++;
      continue;
    }
    finiteCount++;
    sum += v;
    sumSquares += v * v;
    if (v < vMin) vMin = v;
    if (v > vMax) vMax = v;
  }
  if (skippedNonFinite > 0) {
    notes.add('$skippedNonFinite non-finite samples ignored');
  }
  if (finiteCount == 0) {
    notes.add('no finite samples');
    return WaveformMeasurements(
      channel: channel,
      verticalScaleVoltsPerDiv: verticalScaleVoltsPerDiv,
      offsetVolts: offsetVolts,
      sampleCount: 0,
      sampleIntervalSeconds: series.sampleIntervalSeconds,
      notes: notes,
    );
  }

  final sampleCount = finiteCount;
  final vMean = sum / sampleCount;
  final vRms = math.sqrt(sumSquares / sampleCount);
  final vPp = vMax - vMin;

  if (vPp == 0) {
    notes.add('flatline signal; dynamic measurements unavailable');
    return WaveformMeasurements(
      channel: channel,
      verticalScaleVoltsPerDiv: verticalScaleVoltsPerDiv,
      offsetVolts: offsetVolts,
      vMax: vMax,
      vMin: vMin,
      vPp: 0,
      vMean: vMean,
      vRms: vRms,
      vTop: vMax,
      vBase: vMin,
      areaVoltSeconds: areaMetrics.area,
      positiveAreaVoltSeconds: areaMetrics.positive,
      negativeAreaVoltSeconds: areaMetrics.negative,
      sampleCount: sampleCount,
      sampleIntervalSeconds: series.sampleIntervalSeconds,
      notes: notes,
    );
  }

  var (vBase, vTop) = _percentileLevels(series, vMin, vMax);
  if (vTop - vBase <= 0) {
    // A low-duty pulse puts the high level above the 5 %/95 % window: at a
    // 2 % duty cycle the 95th percentile is still the baseline, so the first
    // pass sees no amplitude. Retry with tighter tails before declaring the
    // levels indistinguishable.
    (vBase, vTop) = _percentileLevels(
      series,
      vMin,
      vMax,
      lowFraction: 0.005,
      highFraction: 0.995,
    );
  }
  final amplitude = vTop - vBase;

  if (amplitude <= 0) {
    notes.add('no distinguishable high and low levels');
    return WaveformMeasurements(
      channel: channel,
      verticalScaleVoltsPerDiv: verticalScaleVoltsPerDiv,
      offsetVolts: offsetVolts,
      vMax: vMax,
      vMin: vMin,
      vPp: vPp,
      vMean: vMean,
      vRms: vRms,
      vTop: vTop,
      vBase: vBase,
      areaVoltSeconds: areaMetrics.area,
      positiveAreaVoltSeconds: areaMetrics.positive,
      negativeAreaVoltSeconds: areaMetrics.negative,
      sampleCount: sampleCount,
      sampleIntervalSeconds: series.sampleIntervalSeconds,
      notes: notes,
    );
  }

  final mid = (vTop + vBase) / 2;
  final lowRef = vBase + 0.1 * amplitude;
  final highRef = vBase + 0.9 * amplitude;
  final hysteresis = amplitude * hysteresisRatio;
  final midLow = mid - hysteresis;
  final midHigh = mid + hysteresis;

  final risingTimes = <double>[];
  final fallingTimes = <double>[];
  final riseDurations = <double>[];
  final fallDurations = <double>[];
  final periods = <double>[];
  final dutyRatios = <double>[];
  final pulseWidths = <double>[];
  final cycleWindows = <(double, double)>[];

  double? prevT;
  double? prevV;
  var lowArmed = false;
  var highArmed = false;
  double? lastLowRefUpT;
  double? lastHighRefDownT;
  _Edge? pendingRise;
  _Edge? pendingFall;
  double? cycleStartT;
  double? lastHighDuration;

  for (var i = 0; i < n; i++) {
    final v = series.voltageAt(i);
    if (!v.isFinite) continue;
    final t = series.timeAt(i);

    if (prevV != null) {
      final pv = prevV;
      final pt = prevT!;

      // Threshold crossings used for the 10–90 % transition times.
      if (pv < lowRef && v >= lowRef) {
        lastLowRefUpT = _interpolateTime(pt, pv, t, v, lowRef);
      }
      if (pv > highRef && v <= highRef) {
        lastHighRefDownT = _interpolateTime(pt, pv, t, v, highRef);
      }

      // Complete transitions that were confirmed at the mid level earlier.
      final rise = pendingRise;
      if (rise != null && pv < highRef && v >= highRef) {
        rise.highTime = _interpolateTime(pt, pv, t, v, highRef);
        if (rise.lowTime case final double lowTime) {
          final duration = rise.highTime! - lowTime;
          if (duration > 0) riseDurations.add(duration);
        }
        pendingRise = null;
      }
      final fall = pendingFall;
      if (fall != null && pv > lowRef && v <= lowRef) {
        fall.lowTime = _interpolateTime(pt, pv, t, v, lowRef);
        if (fall.highTime case final double highTime) {
          final duration = fall.lowTime! - highTime;
          if (duration > 0) fallDurations.add(duration);
        }
        pendingFall = null;
      }

      // Mid-level crossings with hysteresis. The arming state comes from the
      // previous sample, so a single steep step is not missed.
      if (pv < mid && v >= mid && lowArmed) {
        final tCross = _interpolateTime(pt, pv, t, v, mid);
        risingTimes.add(tCross);
        if (cycleStartT case final double cycleStart) {
          if (lastHighDuration case final double highDuration) {
            final period = tCross - cycleStart;
            if (period > 0) {
              periods.add(period);
              dutyRatios.add(highDuration / period);
              pulseWidths.add(highDuration);
              cycleWindows.add((cycleStart, tCross));
            }
          }
        }
        cycleStartT = tCross;
        lastHighDuration = null;
        final edge = _Edge(lowTime: lastLowRefUpT);
        if (pv < highRef && v >= highRef) {
          // The complete 10–90 % transition happened within one interval.
          edge.highTime = _interpolateTime(pt, pv, t, v, highRef);
          if (edge.lowTime case final double lowTime) {
            final duration = edge.highTime! - lowTime;
            if (duration > 0) riseDurations.add(duration);
          }
        } else {
          pendingRise = edge;
        }
        pendingFall = null;
        lastLowRefUpT = null;
        lastHighRefDownT = null;
      } else if (pv >= mid && v < mid && highArmed) {
        final tCross = _interpolateTime(pt, pv, t, v, mid);
        fallingTimes.add(tCross);
        if (cycleStartT != null) {
          lastHighDuration = tCross - cycleStartT;
        }
        final edge = _Edge(highTime: lastHighRefDownT);
        if (pv > lowRef && v <= lowRef) {
          // The complete 90–10 % transition happened within one interval.
          edge.lowTime = _interpolateTime(pt, pv, t, v, lowRef);
          if (edge.highTime case final double highTime) {
            final duration = edge.lowTime! - highTime;
            if (duration > 0) fallDurations.add(duration);
          }
        } else {
          pendingFall = edge;
        }
        pendingRise = null;
        lastHighRefDownT = null;
        lastLowRefUpT = null;
      }
    }

    if (v < midLow) {
      lowArmed = true;
      highArmed = false;
    } else if (v > midHigh) {
      highArmed = true;
      lowArmed = false;
    }
    prevT = t;
    prevV = v;
  }

  // Fallback for records shorter than two rising edges: derive the period
  // from mid-level crossings in both directions. At 1 ms/div a 100 Hz sine
  // covers only ~1.4 periods; depending on phase this yields one complete
  // period (three crossings) or only a half period (two crossings).
  final fallbackPeriods = <double>[];
  final fallbackDuties = <double>[];
  final fallbackHighs = <double>[];
  double? fallbackHalfPeriod;
  if (hasTimeAxis && periods.isEmpty) {
    final crossings = <({double time, bool rising})>[
      for (final t in risingTimes) (time: t, rising: true),
      for (final t in fallingTimes) (time: t, rising: false),
    ]..sort((a, b) => a.time.compareTo(b.time));

    final intervals = <({double duration, bool high})>[];
    for (var i = 0; i + 1 < crossings.length; i++) {
      final duration = crossings[i + 1].time - crossings[i].time;
      if (duration > 0) {
        intervals.add((duration: duration, high: crossings[i].rising));
      }
    }

    // Consecutive high/low intervals form one complete period.
    for (var i = 0; i + 1 < intervals.length; i += 2) {
      final first = intervals[i];
      final second = intervals[i + 1];
      final period = first.duration + second.duration;
      if (period <= 0) continue;
      final high = first.high ? first.duration : second.duration;
      fallbackPeriods.add(period);
      fallbackDuties.add(high / period);
      fallbackHighs.add(high);
      cycleWindows.add((crossings[i].time, crossings[i + 2].time));
    }
    if (fallbackPeriods.isEmpty && intervals.length == 1) {
      fallbackHalfPeriod = 2 * intervals.first.duration;
    }
  }

  // Periodic metrics, gated on a stable period so noise does not produce
  // invented frequency or PWM values.
  var periodCount = periods.length;
  double? periodMean;
  double? periodStdDev;
  double? frequency;
  double? duty;
  double? pulseWidth;
  double? pulseWidthMin;
  double? pulseWidthMax;
  double? pulseWidthStdDev;

  if (!hasTimeAxis) {
    // Edge counts remain valid, but frequency and duty depend on the time
    // axis, so they stay unavailable.
  } else if (periods.isNotEmpty) {
    final meanPeriod = _mean(periods)!;
    final deviation = _standardDeviation(periods) ?? 0.0;
    periodMean = meanPeriod;
    periodStdDev = deviation;
    final relativeDeviation = meanPeriod > 0
        ? deviation / meanPeriod
        : double.infinity;
    if (relativeDeviation <= maxPeriodRelativeStdDev && meanPeriod > 0) {
      frequency = 1 / meanPeriod;
      duty = _mean(dutyRatios)! * 100;
      pulseWidth = _mean(pulseWidths);
      pulseWidthMin = pulseWidths.reduce(math.min);
      pulseWidthMax = pulseWidths.reduce(math.max);
      pulseWidthStdDev = _standardDeviation(pulseWidths);
    } else {
      notes.add(
        'period unstable (relative standard deviation '
        '${(relativeDeviation * 100).toStringAsFixed(1)} %); '
        'periodic measurements unavailable',
      );
    }
  } else if (fallbackPeriods.isNotEmpty) {
    final meanPeriod = _mean(fallbackPeriods)!;
    final deviation = _standardDeviation(fallbackPeriods) ?? 0.0;
    periodMean = meanPeriod;
    periodStdDev = deviation;
    final relativeDeviation = meanPeriod > 0
        ? deviation / meanPeriod
        : double.infinity;
    if (relativeDeviation <= maxPeriodRelativeStdDev && meanPeriod > 0) {
      frequency = 1 / meanPeriod;
      duty = _mean(fallbackDuties)! * 100;
      pulseWidth = _mean(fallbackHighs);
      pulseWidthMin = fallbackHighs.reduce(math.min);
      pulseWidthMax = fallbackHighs.reduce(math.max);
      pulseWidthStdDev = _standardDeviation(fallbackHighs);
      periodCount = fallbackPeriods.length;
      notes.add(
        'frequency derived from a short record '
        '(less than two complete periods)',
      );
    } else {
      notes.add(
        'period unstable (relative standard deviation '
        '${(relativeDeviation * 100).toStringAsFixed(1)} %); '
        'periodic measurements unavailable',
      );
    }
  } else if (fallbackHalfPeriod != null && fallbackHalfPeriod > 0) {
    frequency = 1 / fallbackHalfPeriod;
    periodMean = fallbackHalfPeriod;
    periodStdDev = 0;
    notes.add(
      'frequency estimated from a half period; '
      'increase the timebase for a complete period',
    );
  } else if (risingTimes.length < 2) {
    notes.add('fewer than two rising edges; periodic measurements unavailable');
  } else {
    notes.add('no complete period; periodic measurements unavailable');
  }

  final riseTime = _meanPositive(riseDurations);
  final fallTime = _meanPositive(fallDurations);
  if (riseTime == null && risingTimes.isNotEmpty) {
    notes.add('no measurable 10–90 % rising transition');
  }
  if (fallTime == null && fallingTimes.isNotEmpty) {
    notes.add('no measurable 10–90 % falling transition');
  }

  final cycleMetrics = _cycleMetrics(series, cycleWindows);

  return WaveformMeasurements(
    channel: channel,
    verticalScaleVoltsPerDiv: verticalScaleVoltsPerDiv,
    offsetVolts: offsetVolts,
    vMax: vMax,
    vMin: vMin,
    vPp: vPp,
    vMean: vMean,
    vRms: vRms,
    vTop: vTop,
    vBase: vBase,
    frequencyHz: frequency,
    periodSeconds: periodMean,
    periodStdDevSeconds: periodStdDev,
    periodCount: periodCount,
    dutyPercent: duty,
    pulseWidthSeconds: pulseWidth,
    pulseWidthMinSeconds: pulseWidthMin,
    pulseWidthMaxSeconds: pulseWidthMax,
    pulseWidthStdDevSeconds: pulseWidthStdDev,
    riseTimeSeconds: riseTime,
    fallTimeSeconds: fallTime,
    overshootPercent: (vMax - vTop) / amplitude * 100,
    undershootPercent: (vBase - vMin) / amplitude * 100,
    areaVoltSeconds: areaMetrics.area,
    positiveAreaVoltSeconds: areaMetrics.positive,
    negativeAreaVoltSeconds: areaMetrics.negative,
    cycleMeanVolts: cycleMetrics.mean,
    cycleRmsVolts: cycleMetrics.rms,
    cycleAreaVoltSeconds: cycleMetrics.area,
    risingEdgeCount: risingTimes.length,
    fallingEdgeCount: fallingTimes.length,
    sampleCount: sampleCount,
    sampleIntervalSeconds: series.sampleIntervalSeconds,
    notes: notes,
  );
}

/// Returns the 5 % and 95 % voltage percentiles as `(base, top)`.
///
/// A histogram keeps the percentile calculation O(n) with bounded memory.
/// Its resolution is `range / 2047`, far below the 8-bit acquisition
/// resolution of the instrument.
(double base, double top) _percentileLevels(
  _SampleSeries series,
  double vMin,
  double vMax, {
  double lowFraction = 0.05,
  double highFraction = 0.95,
}) {
  const bins = 2048;
  final histogram = Int32List(bins);
  final range = vMax - vMin;
  var count = 0;
  for (var i = 0; i < series.length; i++) {
    final v = series.voltageAt(i);
    if (!v.isFinite) continue;
    var bin = (((v - vMin) / range) * (bins - 1)).round();
    if (bin < 0) bin = 0;
    if (bin >= bins) bin = bins - 1;
    histogram[bin]++;
    count++;
  }

  double valueAt(double fraction) {
    final rank = (fraction * (count - 1)).round();
    var cumulative = 0;
    for (var bin = 0; bin < bins; bin++) {
      cumulative += histogram[bin];
      if (cumulative > rank) {
        return vMin + bin / (bins - 1) * range;
      }
    }
    return vMax;
  }

  return (valueAt(lowFraction), valueAt(highFraction));
}

/// Linearly interpolates the time at which the signal crosses [target].
double _interpolateTime(
  double t0,
  double v0,
  double t1,
  double v1,
  double target,
) {
  final denominator = v1 - v0;
  if (denominator == 0 || !denominator.isFinite) return t0;
  final fraction = ((target - v0) / denominator).clamp(0.0, 1.0).toDouble();
  return t0 + (t1 - t0) * fraction;
}

double? _mean(List<double> values) {
  if (values.isEmpty) return null;
  var sum = 0.0;
  for (final value in values) {
    sum += value;
  }
  return sum / values.length;
}

double? _meanPositive(List<double> values) {
  final positive = values.where((value) => value > 0 && value.isFinite);
  if (positive.isEmpty) return null;
  var sum = 0.0;
  var count = 0;
  for (final value in positive) {
    sum += value;
    count++;
  }
  return count == 0 ? null : sum / count;
}

/// Sample standard deviation (`n − 1`); `null` for fewer than two values.
double? _standardDeviation(List<double> values) {
  if (values.length < 2) return null;
  final mean = _mean(values)!;
  var sumSquares = 0.0;
  for (final value in values) {
    final deviation = value - mean;
    sumSquares += deviation * deviation;
  }
  return math.sqrt(sumSquares / (values.length - 1));
}

MeasurementStatistics _statistics(List<double> values) {
  if (values.isEmpty) return const MeasurementStatistics.empty();
  var min = values.first;
  var max = values.first;
  var sum = 0.0;
  for (final value in values) {
    if (value < min) min = value;
    if (value > max) max = value;
    sum += value;
  }
  return MeasurementStatistics(
    count: values.length,
    min: min,
    max: max,
    mean: sum / values.length,
    standardDeviation: _standardDeviation(values),
  );
}

/// A read-only view over the samples selected for analysis.
abstract class _SampleSeries {
  /// Number of analysed samples.
  int get length;

  /// Number of samples in the source before analysis decimation.
  int get sourceSampleCount;

  /// Stride between analysed samples in the source.
  int get stride;

  /// Effective interval between analysed samples, or `null` if unknown.
  double? get sampleIntervalSeconds;

  /// Time of analysed sample [index] in seconds, relative to the first sample.
  double timeAt(int index);

  /// Voltage of analysed sample [index] in volts.
  double voltageAt(int index);
}

/// [_SampleSeries] over an already converted `(time, voltage)` list.
class _PointSeries implements _SampleSeries {
  final List<(double, double)> _points;

  @override
  final int stride;

  @override
  final int length;

  _PointSeries(List<(double, double)> points, this.stride)
    : _points = points,
      length = ((points.length - 1) ~/ stride) + 1;

  @override
  int get sourceSampleCount => _points.length;

  @override
  double? get sampleIntervalSeconds {
    if (_points.length < 2) return null;
    final diffs = <double>[];
    final limit = math.min(_points.length - 1, 1000);
    for (var i = 0; i < limit; i++) {
      final dt = _points[i + 1].$1 - _points[i].$1;
      if (dt.isFinite && dt > 0) diffs.add(dt);
    }
    if (diffs.isEmpty) return null;
    diffs.sort();
    final middle = diffs.length ~/ 2;
    final median = diffs.length.isOdd
        ? diffs[middle]
        : (diffs[middle - 1] + diffs[middle]) / 2;
    return median * stride;
  }

  @override
  double timeAt(int index) => _points[index * stride].$1 - _points.first.$1;

  @override
  double voltageAt(int index) => _points[index * stride].$2;
}

/// [_SampleSeries] over raw 8-bit acquisition bytes.
class _RawSeries implements _SampleSeries {
  final Uint8List _raw;
  final double _vdiv;
  final double _voffset;
  final double _sampleRate;
  final double? _sampleIntervalSeconds;
  final int _start;

  @override
  final int stride;

  @override
  late final int length;

  _RawSeries(
    Uint8List raw, {
    required double vdiv,
    required double voffset,
    required double sampleRate,
    required double? sampleIntervalSeconds,
    required int leadingSamplesToSkip,
    required this.stride,
  }) : _raw = raw,
       _vdiv = vdiv,
       _voffset = voffset,
       _sampleRate = sampleRate,
       _sampleIntervalSeconds = sampleIntervalSeconds,
       _start = raw.length > leadingSamplesToSkip * 4
           ? leadingSamplesToSkip
           : 0 {
    final usable = _raw.length - _start;
    length = ((usable - 1) ~/ stride) + 1;
  }

  @override
  int get sourceSampleCount => _raw.length;

  /// Interval between raw samples in seconds, or `null` if unknown.
  double? get _rawInterval =>
      _sampleIntervalSeconds ?? (_sampleRate > 0 ? 1 / _sampleRate : null);

  @override
  double? get sampleIntervalSeconds {
    final interval = _rawInterval;
    return interval == null ? null : interval * stride;
  }

  @override
  double timeAt(int index) {
    final interval = _rawInterval;
    return interval == null ? index.toDouble() : index * stride * interval;
  }

  @override
  double voltageAt(int index) => WaveformConverter.toVoltage(
    _raw[_start + index * stride],
    _vdiv,
    _voffset,
  );
}

/// [_SampleSeries] restricted to the samples inside a [MeasurementGate].
class _GatedSeries implements _SampleSeries {
  _GatedSeries(this._base, MeasurementGate gate) {
    if (!gate.isActive || _base.length == 0) {
      _start = 0;
      _end = _base.length - 1;
      return;
    }
    final first = _base.timeAt(0);
    final last = _base.timeAt(_base.length - 1);
    final (startTime, endTime) = gate.resolve(first, last);
    _start = _lowerBoundTime(_base, startTime);
    _end = _upperBoundTime(_base, endTime) - 1;
  }

  final _SampleSeries _base;
  late final int _start;
  late final int _end;

  @override
  int get length => _end < _start ? 0 : _end - _start + 1;

  @override
  int get sourceSampleCount => _base.sourceSampleCount;

  @override
  int get stride => _base.stride;

  @override
  double? get sampleIntervalSeconds => _base.sampleIntervalSeconds;

  @override
  double timeAt(int index) => _base.timeAt(_start + index);

  @override
  double voltageAt(int index) => _base.voltageAt(_start + index);
}

/// First sample whose time is at or after [time].
int _lowerBoundTime(_SampleSeries series, double time) {
  var low = 0;
  var high = series.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (series.timeAt(middle) < time) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

/// First sample whose time is after [time].
int _upperBoundTime(_SampleSeries series, double time) {
  var low = 0;
  var high = series.length;
  while (low < high) {
    final middle = (low + high) >> 1;
    if (series.timeAt(middle) <= time) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

/// Trapezoidal area values of one analysis window.
class _AreaMetrics {
  const _AreaMetrics({this.area, this.positive, this.negative, this.duration});

  final double? area;
  final double? positive;
  final double? negative;
  final double? duration;

  bool get hasData => duration != null;
}

/// Integrates voltage over time with the trapezoidal rule.
_AreaMetrics _areaMetrics(_SampleSeries series) {
  var area = 0.0;
  var positive = 0.0;
  var negative = 0.0;
  var duration = 0.0;
  double? previousTime;
  double? previousVoltage;
  for (var i = 0; i < series.length; i++) {
    final voltage = series.voltageAt(i);
    if (!voltage.isFinite) continue;
    final time = series.timeAt(i);
    if (!time.isFinite) continue;
    if (previousVoltage != null) {
      final dt = time - previousTime!;
      if (dt > 0) {
        area += (previousVoltage + voltage) / 2 * dt;
        positive +=
            (math.max(previousVoltage, 0) + math.max(voltage, 0)) / 2 * dt;
        negative +=
            (math.min(previousVoltage, 0) + math.min(voltage, 0)) / 2 * dt;
        duration += dt;
      }
    }
    previousTime = time;
    previousVoltage = voltage;
  }
  if (duration <= 0) return const _AreaMetrics();
  return _AreaMetrics(
    area: area,
    positive: positive,
    negative: negative,
    duration: duration,
  );
}

/// Mean/RMS/area of the detected cycles.
class _CycleMetrics {
  const _CycleMetrics({this.mean, this.rms, this.area});

  final double? mean;
  final double? rms;
  final double? area;
}

/// Averages mean, RMS and area over [windows].
///
/// Each window is integrated sample by sample with the same trapezoidal rule
/// as [_areaMetrics]; the values are then averaged over the complete cycles.
_CycleMetrics _cycleMetrics(
  _SampleSeries series,
  List<(double, double)> windows,
) {
  if (windows.isEmpty || series.sampleIntervalSeconds == null) {
    return const _CycleMetrics();
  }
  final means = <double>[];
  final rmsValues = <double>[];
  final areas = <double>[];
  for (final (start, end) in windows) {
    final first = _lowerBoundTime(series, start);
    final last = _upperBoundTime(series, end) - 1;
    if (last <= first) continue;
    var sum = 0.0;
    var sumSquares = 0.0;
    var area = 0.0;
    var duration = 0.0;
    double? previousTime;
    double? previousVoltage;
    for (var i = first; i <= last; i++) {
      final voltage = series.voltageAt(i);
      if (!voltage.isFinite) continue;
      final time = series.timeAt(i);
      if (previousVoltage != null) {
        final dt = time - previousTime!;
        if (dt > 0) {
          sum += (previousVoltage + voltage) / 2 * dt;
          sumSquares +=
              (previousVoltage * previousVoltage + voltage * voltage) / 2 * dt;
          area += (previousVoltage + voltage) / 2 * dt;
          duration += dt;
        }
      }
      previousTime = time;
      previousVoltage = voltage;
    }
    if (duration <= 0) continue;
    means.add(sum / duration);
    rmsValues.add(math.sqrt(sumSquares / duration));
    areas.add(area);
  }
  if (means.isEmpty) return const _CycleMetrics();
  return _CycleMetrics(
    mean: _mean(means),
    rms: _mean(rmsValues),
    area: _mean(areas),
  );
}

/// One detected edge while its 10–90 % thresholds are still being located.
class _Edge {
  double? lowTime;
  double? highTime;

  _Edge({this.lowTime, this.highTime});
}
