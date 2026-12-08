import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../digital_data_block.dart';
import '../digital_models.dart';
import 'protocol_models.dart';

/// Edge list of one digital line with full sample resolution where available.
///
/// Samples are stored as original acquisition-sample indices. When the list
/// was built from a decimated render trace, [sampleStride] is greater than one
/// and [fullResolution] is false.
@immutable
class DigitalEdgeList {
  const DigitalEdgeList({
    required this.channel,
    required this.risingSamples,
    required this.fallingSamples,
    required this.initialLevel,
    required this.pointCount,
    required this.startTimeSeconds,
    required this.sampleIntervalSeconds,
    required this.sampleStride,
    required this.fullResolution,
    required this.capped,
  });

  final int channel;

  /// Ascending samples where the level changes to high.
  final Uint32List risingSamples;

  /// Ascending samples where the level changes to low.
  final Uint32List fallingSamples;

  /// Level at sample 0.
  final bool initialLevel;

  /// Number of valid samples in the record.
  final int pointCount;

  /// Time of sample 0.
  final double startTimeSeconds;

  /// Time between two original samples.
  final double sampleIntervalSeconds;

  /// Decimation stride of the source trace (1 = full resolution).
  final int sampleStride;

  /// Whether every sample is represented exactly.
  final bool fullResolution;

  /// Whether the transition list was cut at the collector limit.
  final bool capped;

  int get edgeCount => risingSamples.length + fallingSamples.length;

  bool get hasEdges => edgeCount > 0;

  int get lastEdgeSample {
    final int lastRising = risingSamples.isEmpty ? -1 : risingSamples.last;
    final int lastFalling = fallingSamples.isEmpty ? -1 : fallingSamples.last;
    return math.max(lastRising, lastFalling);
  }

  double get endTimeSeconds =>
      pointCount > 0 ? timeForSample(pointCount - 1) : startTimeSeconds;

  double timeForSample(int sample) =>
      startTimeSeconds + sample * sampleIntervalSeconds;

  /// Whether the level at [sample] is known from this edge list.
  bool coversSample(int sample) {
    if (sample < 0 || sample >= pointCount) return false;
    if (!capped || edgeCount == 0) return true;
    return sample <= lastEdgeSample;
  }

  /// Level at [sample], derived from the initial level and the edge parity.
  bool levelAtSample(int sample) {
    final int clamped = sample < 0 ? 0 : sample;
    final int toggles =
        _upperBound(risingSamples, clamped) +
        _upperBound(fallingSamples, clamped);
    return toggles.isEven ? initialLevel : !initialLevel;
  }

  /// Rising and falling samples merged into one ascending array.
  Uint32List mergedSamples() {
    final int total = edgeCount;
    if (total == 0) return Uint32List(0);
    final merged = Uint32List(total);
    var risingIndex = 0;
    var fallingIndex = 0;
    var target = 0;
    while (risingIndex < risingSamples.length &&
        fallingIndex < fallingSamples.length) {
      if (risingSamples[risingIndex] <= fallingSamples[fallingIndex]) {
        merged[target++] = risingSamples[risingIndex++];
      } else {
        merged[target++] = fallingSamples[fallingIndex++];
      }
    }
    while (risingIndex < risingSamples.length) {
      merged[target++] = risingSamples[risingIndex++];
    }
    while (fallingIndex < fallingSamples.length) {
      merged[target++] = fallingSamples[fallingIndex++];
    }
    return merged;
  }
}

/// Timing statistics of one digital line.
@immutable
class ChannelSignalFeatures {
  const ChannelSignalFeatures({
    required this.channel,
    required this.edges,
    required this.medianFrequencyHz,
    required this.dutyPercent,
    required this.periodJitterPercent,
    required this.idleHighFraction,
    required this.observationSeconds,
  });

  final int channel;
  final DigitalEdgeList edges;

  /// Frequency derived from the median period between same-polarity edges.
  final double medianFrequencyHz;

  /// Duty cycle in percent, from the median high and low pulse widths.
  final double dutyPercent;

  /// RMS period deviation in percent of the median period.
  final double periodJitterPercent;

  /// Fraction of the observed record spent at the high level.
  final double idleHighFraction;

  /// Covered record span in seconds.
  final double observationSeconds;

  int get edgeCount => edges.edgeCount;

  bool get hasEdges => edges.hasEdges;

  double get sampleIntervalSeconds => edges.sampleIntervalSeconds;

  int get sampleStride => edges.sampleStride;

  bool get fullResolution => edges.fullResolution;

  bool get capped => edges.capped;

  double get medianPeriodSeconds =>
      medianFrequencyHz > 0 ? 1 / medianFrequencyHz : 0;

  /// Period of one bit clock in original sample units.
  double get medianPeriodSamples => sampleIntervalSeconds > 0
      ? medianPeriodSeconds / sampleIntervalSeconds
      : 0;

  /// Effective sample interval after any render decimation.
  double get effectiveSampleIntervalSeconds =>
      sampleIntervalSeconds * (sampleStride > 0 ? sampleStride : 1);

  /// Loose clock test used to build the candidate set. Detectors apply their
  /// own, stricter checks on top of this.
  bool get isClockLike =>
      edges.risingSamples.length >= 3 &&
      medianFrequencyHz > 0 &&
      periodJitterPercent <= 5.0 &&
      dutyPercent >= 30.0 &&
      dutyPercent <= 70.0;
}

/// Extracts timing features and full-resolution edge lists from a capture.
class SignalFeatureExtractor {
  SignalFeatureExtractor._();

  /// Edge cap used by the shared detection pass.
  static const int defaultMaxEdgesPerChannel = 50000;

  /// Transition cap for full-resolution payload scans.
  static const int defaultMaxTransitions = 2000000;

  /// Features of every active channel, indexed by digital channel.
  static List<ChannelSignalFeatures?> analyzeCapture(
    DigitalCapture capture, {
    int maxEdgesPerChannel = defaultMaxEdgesPerChannel,
  }) {
    final features = List<ChannelSignalFeatures?>.filled(
      capture.channelCount,
      null,
    );
    for (final channel in capture.activeChannels) {
      features[channel] = analyzeChannel(
        capture,
        channel,
        maxEdgesPerChannel: maxEdgesPerChannel,
      );
    }
    return features;
  }

  /// Features of one channel from the render-resolution edge list.
  static ChannelSignalFeatures? analyzeChannel(
    DigitalCapture capture,
    int channel, {
    int maxEdgesPerChannel = defaultMaxEdgesPerChannel,
  }) {
    final edges = buildEdges(
      capture,
      channel,
      maxTransitions: maxEdgesPerChannel,
    );
    if (edges == null) return null;
    return featuresFromEdges(edges);
  }

  /// Builds the edge list of [channel].
  ///
  /// With [fullResolution] the packed payload is scanned sample by sample.
  /// Without it the render trace's transition list is used, which may be
  /// decimated but is much cheaper to obtain.
  static DigitalEdgeList? buildEdges(
    DigitalCapture capture,
    int channel, {
    bool fullResolution = false,
    int maxTransitions = defaultMaxTransitions,
  }) {
    if (channel < 0 || channel >= capture.channelCount) return null;
    final timebase = capture.timebase;
    if (timebase == null || timebase.sampleInterval <= 0) return null;

    final raw = capture.raw;
    final payload = raw != null && channel < raw.packedChannels.length
        ? raw.packedChannels[channel]
        : null;
    if (fullResolution && payload != null && payload.isNotEmpty) {
      final declared = raw!.pointCounts[channel];
      return _edgesFromPayload(
        channel: channel,
        payload: payload,
        declaredPoints: declared,
        timebase: timebase,
        maxTransitions: maxTransitions,
      );
    }

    final trace = capture.traces[channel];
    if (trace != null && trace.pointCount > 0) {
      return _edgesFromTrace(trace, timebase, maxTransitions);
    }
    if (payload != null && payload.isNotEmpty) {
      // A payload without a render trace is still usable.
      final declared = raw?.pointCounts[channel] ?? 0;
      return _edgesFromPayload(
        channel: channel,
        payload: payload,
        declaredPoints: declared,
        timebase: timebase,
        maxTransitions: maxTransitions,
      );
    }
    return null;
  }

  /// Computes frequency, duty, jitter and idle level from [edges].
  static ChannelSignalFeatures? featuresFromEdges(DigitalEdgeList edges) {
    final double dt = edges.sampleIntervalSeconds;
    if (dt <= 0 || edges.pointCount <= 0) return null;
    final double observationSeconds = (edges.pointCount - 1) * dt;

    if (!edges.hasEdges) {
      return ChannelSignalFeatures(
        channel: edges.channel,
        edges: edges,
        medianFrequencyHz: 0,
        dutyPercent: 0,
        periodJitterPercent: 0,
        idleHighFraction: edges.initialLevel ? 1 : 0,
        observationSeconds: observationSeconds,
      );
    }

    final rising = edges.risingSamples;
    final falling = edges.fallingSamples;
    final periodSource = rising.length >= 2
        ? rising
        : (falling.length >= 2 ? falling : null);
    final periods = <double>[];
    if (periodSource != null) {
      for (var index = 1; index < periodSource.length; index++) {
        final double delta =
            (periodSource[index] - periodSource[index - 1]) * dt;
        if (delta > 0) periods.add(delta);
      }
    }
    final double medianPeriod = _median(periods) ?? 0;
    final double medianFrequency = medianPeriod > 0 ? 1 / medianPeriod : 0;

    final highWidths = <double>[];
    for (final int sample in rising) {
      final int? nextFalling = _firstGreater(falling, sample);
      if (nextFalling != null) {
        highWidths.add((nextFalling - sample) * dt);
      }
    }
    final lowWidths = <double>[];
    for (final int sample in falling) {
      final int? nextRising = _firstGreater(rising, sample);
      if (nextRising != null) {
        lowWidths.add((nextRising - sample) * dt);
      }
    }
    final double? medianHigh = _median(highWidths);
    final double? medianLow = _median(lowWidths);
    final double dutyPercent =
        (medianHigh != null && medianLow != null && medianHigh + medianLow > 0)
        ? medianHigh / (medianHigh + medianLow) * 100.0
        : _highFraction(edges) * 100.0;

    return ChannelSignalFeatures(
      channel: edges.channel,
      edges: edges,
      medianFrequencyHz: medianFrequency,
      dutyPercent: dutyPercent,
      periodJitterPercent: _periodJitterPercent(periods),
      idleHighFraction: _highFraction(edges),
      observationSeconds: observationSeconds,
    );
  }

  static DigitalEdgeList _edgesFromTrace(
    DigitalTrace trace,
    DigitalTimebase timebase,
    int maxTransitions,
  ) {
    final int limit = maxTransitions > 0
        ? math.min(trace.transitionSamples.length, maxTransitions)
        : trace.transitionSamples.length;
    final rising = <int>[];
    final falling = <int>[];
    var level = trace.initialLevel;
    for (var index = 0; index < limit; index++) {
      level = !level;
      final int sample = trace.transitionSamples[index] * trace.stride;
      if (level) {
        rising.add(sample);
      } else {
        falling.add(sample);
      }
    }
    return DigitalEdgeList(
      channel: trace.channel,
      risingSamples: Uint32List.fromList(rising),
      fallingSamples: Uint32List.fromList(falling),
      initialLevel: trace.initialLevel,
      pointCount: trace.pointCount,
      startTimeSeconds: timebase.startTime,
      sampleIntervalSeconds: timebase.sampleInterval,
      sampleStride: trace.stride,
      fullResolution: trace.stride <= 1,
      capped: trace.transitionSamples.length > limit,
    );
  }

  static DigitalEdgeList _edgesFromPayload({
    required int channel,
    required Uint8List payload,
    required int declaredPoints,
    required DigitalTimebase timebase,
    required int maxTransitions,
  }) {
    final int payloadBits = payload.length * 8;
    final int declared = declaredPoints > 0 ? declaredPoints : payloadBits;
    final int validPoints = math.min(declared, payloadBits);
    final int limit = maxTransitions > 0 ? maxTransitions : 1 << 30;
    final rising = <int>[];
    final falling = <int>[];
    final bool initialLevel = digitalBitAt(payload, 0);
    var previous = initialLevel;
    var capped = false;
    if (validPoints > 0) {
      final int byteCount = (validPoints + 7) >> 3;
      outer:
      for (var byteIndex = 0; byteIndex < byteCount; byteIndex++) {
        final int value = payload[byteIndex];
        final int sampleBase = byteIndex << 3;
        final int validBits = math.min(8, validPoints - sampleBase);
        // Most bytes of a protocol capture are uniform. Handle them with a
        // single transition check instead of eight bit tests.
        if (value == 0x00 || value == 0xFF) {
          final bool level = value != 0x00;
          if (level != previous) {
            if (rising.length + falling.length >= limit) {
              capped = true;
              break outer;
            }
            if (level) {
              rising.add(sampleBase);
            } else {
              falling.add(sampleBase);
            }
            previous = level;
          }
          continue;
        }
        for (var bit = 0; bit < validBits; bit++) {
          final bool level = ((value >> bit) & 1) != 0;
          if (level == previous) continue;
          if (rising.length + falling.length >= limit) {
            capped = true;
            break outer;
          }
          final int sample = sampleBase + bit;
          if (level) {
            rising.add(sample);
          } else {
            falling.add(sample);
          }
          previous = level;
        }
      }
    }
    return DigitalEdgeList(
      channel: channel,
      risingSamples: Uint32List.fromList(rising),
      fallingSamples: Uint32List.fromList(falling),
      initialLevel: initialLevel,
      pointCount: validPoints,
      startTimeSeconds: timebase.startTime,
      sampleIntervalSeconds: timebase.sampleInterval,
      sampleStride: 1,
      fullResolution: true,
      capped: capped,
    );
  }

  static double _periodJitterPercent(List<double> periods) {
    if (periods.length < 3) return 0;
    final double median = _median(periods) ?? 0;
    if (median <= 0) return 0;
    // Digital receivers occasionally report a narrow spurious pulse on a slow
    // line. That turns single periods into gross outliers and would inflate
    // the jitter of an otherwise stable clock; a frame-sync line can lose
    // most of its regularity this way. Reject periods beyond three median
    // absolute deviations before computing the RMS deviation, so a glitch
    // does not hide a valid clock from the protocol detectors.
    final deviations = <double>[
      for (final period in periods) (period - median).abs(),
    ];
    final double mad = _median(deviations) ?? 0;
    final double band = 3 * mad;
    final filtered = <double>[
      for (final period in periods)
        if ((period - median).abs() <= band) period,
    ];
    final source = filtered.length >= 3 ? filtered : periods;
    var sum = 0.0;
    for (final period in source) {
      sum += period;
    }
    final double mean = sum / source.length;
    if (mean <= 0) return 0;
    var squared = 0.0;
    for (final period in source) {
      final double difference = period - mean;
      squared += difference * difference;
    }
    return math.sqrt(squared / source.length) / mean * 100.0;
  }

  /// Fraction of the record at the high level.
  static double _highFraction(DigitalEdgeList edges) {
    if (edges.pointCount <= 0) return 0;
    final merged = edges.mergedSamples();
    if (merged.isEmpty) return edges.initialLevel ? 1 : 0;

    var highSamples = 0;
    var previousSample = 0;
    var level = edges.initialLevel;
    for (final int sample in merged) {
      if (sample < previousSample) continue;
      if (level) highSamples += sample - previousSample;
      previousSample = sample;
      level = !level;
    }
    final int covered = edges.capped ? previousSample : edges.pointCount;
    if (covered <= 0) return edges.initialLevel ? 1 : 0;
    if (!edges.capped && level) {
      highSamples += edges.pointCount - previousSample;
    }
    return (highSamples / covered).clamp(0.0, 1.0).toDouble();
  }
}

int _upperBound(Uint32List values, int limit) {
  var low = 0;
  var high = values.length;
  while (low < high) {
    final int middle = (low + high) >> 1;
    if (values[middle] <= limit) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

int? _firstGreater(Uint32List values, int value) {
  final int index = _upperBound(values, value);
  return index < values.length ? values[index] : null;
}

double? _median(List<double> values) {
  if (values.isEmpty) return null;
  final sorted = List<double>.of(values)..sort();
  final int middle = sorted.length >> 1;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}
