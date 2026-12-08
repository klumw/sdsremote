import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../digital_models.dart';
import 'protocol_detector.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// Standard CAN 2.0 bit rates offered by the decode controls, in bit/s.
///
/// An automatically inferred rate is snapped to the closest entry of this
/// list when it lies within four percent.
const List<int> canStandardBitRates = <int>[
  10000,
  20000,
  50000,
  100000,
  125000,
  250000,
  500000,
  800000,
  1000000,
];

/// Lowest bit rate the decode controls accept, in bit/s.
const int canMinBitRate = 10000;

/// Highest bit rate the decode controls accept, in bit/s.
const int canMaxBitRate = 1000000;

/// Polarity of the line that carries the CAN bus signal.
///
/// A CAN bus is differential; a logic capture sees one of its wires (CAN_H or
/// CAN_L) or the RX output of a transceiver. The dominant level is the level
/// of a dominant bit: high when CAN_H is probed directly, low at a
/// transceiver's RX pin.
enum CanPolarity {
  auto('Auto'),
  dominantHigh('Dominant high'),
  dominantLow('Dominant low');

  const CanPolarity(this.label);

  /// Short display name used by the control panel and the report.
  final String label;

  /// Reads the `polarity` setting; unknown values fall back to auto.
  static CanPolarity fromSetting(Object? value) {
    switch (value?.toString().toLowerCase()) {
      case 'dominanthigh':
      case 'high':
        return CanPolarity.dominantHigh;
      case 'dominantlow':
      case 'low':
        return CanPolarity.dominantLow;
      default:
        return CanPolarity.auto;
    }
  }
}

/// Decoder settings of one CAN assignment.
@immutable
class CanDecoderSettings {
  const CanDecoderSettings({this.bitRate, this.polarity = CanPolarity.auto});

  factory CanDecoderSettings.fromAssignment(ProtocolAssignment assignment) {
    final Object? rawRate = assignment.settings['bitRate'];
    return CanDecoderSettings(
      bitRate: rawRate is num && rawRate > 0 ? rawRate.round() : null,
      polarity: CanPolarity.fromSetting(assignment.settings['polarity']),
    );
  }

  /// Bit rate in bit/s; `null` asks the decoder to infer it.
  final int? bitRate;

  /// Polarity of the decoded line.
  final CanPolarity polarity;

  CanDecoderSettings copyWith({int? bitRate, CanPolarity? polarity}) =>
      CanDecoderSettings(
        bitRate: bitRate ?? this.bitRate,
        polarity: polarity ?? this.polarity,
      );

  Map<String, Object?> toMap() => <String, Object?>{
    if (bitRate != null) 'bitRate': bitRate,
    'polarity': polarity.name,
  };
}

/// Result of an automatic bit-rate search.
@immutable
class CanAutoAnalysis {
  const CanAutoAnalysis({
    required this.settings,
    required this.bitSamples,
    required this.validFrames,
    required this.crcErrors,
    required this.formErrors,
    required this.startEdges,
    required this.standardRate,
  });

  /// Effective settings with a concrete bit rate.
  final CanDecoderSettings settings;

  /// Measured bit period in acquisition samples.
  final double bitSamples;

  /// Number of frames with a valid CRC.
  final int validFrames;

  /// Number of structurally valid frames with a CRC mismatch.
  final int crcErrors;

  /// Number of malformed frames that were rejected.
  final int formErrors;

  /// Number of start-of-frame edges that were evaluated.
  final int startEdges;

  /// Whether the bit rate corresponds to a standard CAN rate.
  final bool standardRate;
}

/// Decodes classic CAN 2.0A (11-bit ID) and CAN 2.0B (29-bit ID) frames from
/// the full-resolution edge list of one digital line.
///
/// The decoder accepts CAN_H, CAN_L or the RX output of a transceiver. The
/// dominant level is taken from [CanDecoderSettings.polarity]; with
/// [CanPolarity.auto] it is derived from the idle level of the record.
///
/// A frame is found from a recessive-to-dominant start-of-frame edge after at
/// least two and a half recessive bit periods. The bit cells are sampled at
/// their centres, stuffed bits are removed, and the identifier, frame format,
/// data length code, data bytes and CRC are decoded. The CRC delimiter, ACK
/// delimiter and end of frame must be recessive, which rejects frames that
/// are malformed or were decoded with the wrong bit rate.
class CanProtocolDecoder implements DigitalProtocolDecoder {
  const CanProtocolDecoder();

  /// Smallest supported number of acquisition samples per bit.
  static const double _minSamplesPerBit = 4;

  /// Recessive time a start-of-frame edge needs after the previous edge.
  ///
  /// The intermission between two frames is three recessive bits, so a
  /// transition that follows less recessive time belongs to a running frame.
  static const double _minRecessiveBitsBeforeSof = 2.5;

  /// Upper bound of sampled bit cells of one frame including stuff bits.
  static const int _maxPhysicalCells = 400;

  @override
  DigitalProtocol get protocol => DigitalProtocol.can;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    final int? primaryChannel = assignment.channels[ProtocolRole.canBus];
    if (primaryChannel == null) return null;
    final primary = SignalFeatureExtractor.buildEdges(
      capture,
      primaryChannel,
      fullResolution: true,
    );
    if (primary == null || primary.pointCount <= 0 || primary.edgeCount == 0) {
      return null;
    }
    final settings = CanDecoderSettings.fromAssignment(assignment);
    final int? secondaryChannel = assignment.channels[ProtocolRole.canLow];
    if (secondaryChannel == null || secondaryChannel == primaryChannel) {
      return decodeFromEdges(
        assignment: assignment,
        settings: settings,
        line: primary,
      );
    }

    final secondary = SignalFeatureExtractor.buildEdges(
      capture,
      secondaryChannel,
      fullResolution: true,
    );
    ProtocolDecodeResult? dual;
    final String fallbackReason;
    if (secondary == null ||
        secondary.pointCount <= 0 ||
        secondary.edgeCount == 0) {
      fallbackReason =
          '${digitalChannelName(secondaryChannel)} carries no signal data; '
          'the primary CAN line was decoded alone.';
    } else if (settings.polarity == CanPolarity.auto) {
      // A busy bus can spend more time dominant than recessive, so the idle
      // level alone cannot tell which line is CAN_H. Try both orientations
      // and keep the one whose frames pass the CRC check.
      dual = _decodeDifferential(
        assignment: assignment,
        settings: settings,
        primary: primary,
        secondary: secondary,
        dominantPrimaryHigh: true,
        physicalPolarity: CanPolarity.dominantHigh,
      );
      dual ??= _decodeDifferential(
        assignment: assignment,
        settings: settings,
        primary: primary,
        secondary: secondary,
        dominantPrimaryHigh: false,
        physicalPolarity: CanPolarity.dominantLow,
      );
      fallbackReason =
          'The two CAN lines are not a usable differential pair; the primary '
          'CAN line was decoded alone.';
    } else {
      dual = _decodeDifferential(
        assignment: assignment,
        settings: settings,
        primary: primary,
        secondary: secondary,
        dominantPrimaryHigh: settings.polarity == CanPolarity.dominantHigh,
        physicalPolarity: settings.polarity,
      );
      fallbackReason =
          'The two CAN lines are not a usable differential pair; the primary '
          'CAN line was decoded alone.';
    }
    if (dual != null) return dual;

    final single = decodeFromEdges(
      assignment: assignment,
      settings: settings,
      line: primary,
      differentialOverride: false,
    );
    if (single == null) return null;
    return _withWarning(single, fallbackReason);
  }

  /// Decodes frames from an already-built edge list.
  static ProtocolDecodeResult? decodeFromEdges({
    required ProtocolAssignment assignment,
    required CanDecoderSettings settings,
    required DigitalEdgeList line,
    int maxFrames = 100000,
    bool? differentialOverride,
  }) {
    if (line.pointCount <= 0 || line.edgeCount == 0) return null;
    final int? secondaryChannel = assignment.channels[ProtocolRole.canLow];
    final bool differential =
        differentialOverride ??
        (secondaryChannel != null &&
            secondaryChannel != assignment.channels[ProtocolRole.canBus]);

    var effective = settings;
    var inferred = false;
    late final double bitSamples;
    late final bool standardRate;
    if (effective.bitRate == null) {
      final auto = inferSettings(
        line,
        base: effective,
        maxFrames: math.min(maxFrames, 64),
      );
      if (auto == null) return null;
      effective = auto.settings;
      bitSamples = auto.bitSamples;
      standardRate = auto.standardRate;
      inferred = true;
    } else {
      bitSamples = _bitSamplesFor(line, effective.bitRate!);
      if (bitSamples < _minSamplesPerBit) return null;
      standardRate = canStandardBitRates.contains(effective.bitRate);
    }

    final bool? inferredRecessive = _recessiveLevelFor(
      line,
      effective.polarity,
    );
    if (inferredRecessive == null) return null;
    bool recessiveHigh = inferredRecessive;
    final int minPulse = math.max(2, (bitSamples * 0.25).round());
    final filtered = _CanLine.filtered(line, minPulse);
    var result = _decodeLine(
      line: filtered,
      edges: line,
      recessiveHigh: recessiveHigh,
      bitSamples: bitSamples,
      maxFrames: maxFrames,
      differential: differential,
    );
    if (result.items.isEmpty && effective.polarity == CanPolarity.auto) {
      // A heavily loaded bus can spend more time dominant than recessive, so
      // the idle-level guess may be wrong. Retry with the opposite polarity.
      result = _decodeLine(
        line: filtered,
        edges: line,
        recessiveHigh: !recessiveHigh,
        bitSamples: bitSamples,
        maxFrames: maxFrames,
        differential: differential,
      );
      recessiveHigh = !recessiveHigh;
    }
    if (result.items.isEmpty) return null;

    final CanPolarity effectivePolarity = switch (effective.polarity) {
      CanPolarity.auto =>
        recessiveHigh ? CanPolarity.dominantLow : CanPolarity.dominantHigh,
      final explicit => explicit,
    };

    return ProtocolDecodeResult(
      assignment: assignment.copyWith(
        settings: CanDecoderSettings(
          bitRate: effective.bitRate,
          polarity: effectivePolarity,
        ).toMap(),
      ),
      items: List<DecodedItem>.unmodifiable(result.items),
      frameCount: result.items.length,
      framesPerSecond: effective.bitRate?.toDouble(),
      warnings: List<String>.unmodifiable(
        _warningsFor(
          settings: effective,
          bitSamples: bitSamples,
          inferred: inferred,
          standardRate: standardRate,
          result: result,
          fullResolution: line.fullResolution,
          capped: line.capped,
        ),
      ),
    );
  }

  /// Decodes a CAN_H/CAN_L pair differentially by combining both lines into
  /// one virtual differential signal and running the single-line decoder.
  static ProtocolDecodeResult? _decodeDifferential({
    required ProtocolAssignment assignment,
    required CanDecoderSettings settings,
    required DigitalEdgeList primary,
    required DigitalEdgeList secondary,
    required bool dominantPrimaryHigh,
    required CanPolarity physicalPolarity,
    int maxFrames = 100000,
  }) {
    final line = _buildDifferentialLine(
      primary,
      secondary,
      dominantPrimaryHigh: dominantPrimaryHigh,
    );
    if (line == null || line.pointCount <= 1 || line.edgeCount == 0) {
      return null;
    }
    // The virtual line is high while the bus is recessive, so decode it with
    // dominant-low physical semantics.
    final synthetic = settings.copyWith(polarity: CanPolarity.dominantLow);
    final result = decodeFromEdges(
      assignment: assignment,
      settings: synthetic,
      line: line,
      maxFrames: maxFrames,
      differentialOverride: true,
    );
    if (result == null) return null;
    final Object? rawRate = result.assignment.settings['bitRate'];
    final int? bitRate = rawRate is num ? rawRate.round() : settings.bitRate;
    return ProtocolDecodeResult(
      assignment: assignment.copyWith(
        settings: CanDecoderSettings(
          bitRate: bitRate,
          polarity: physicalPolarity,
        ).toMap(),
      ),
      items: result.items,
      frameCount: result.frameCount,
      framesPerSecond: result.framesPerSecond,
      wordLength: result.wordLength,
      warnings: result.warnings,
    );
  }

  /// Builds the virtual differential signal of a CAN_H/CAN_L pair.
  ///
  /// The result is high while the bus is recessive and low while it is
  /// dominant, so it can be decoded like a transceiver RX line. A short
  /// interval in which both lines show the same level is a transition skew
  /// and keeps the previous state.
  static DigitalEdgeList? _buildDifferentialLine(
    DigitalEdgeList primary,
    DigitalEdgeList secondary, {
    required bool dominantPrimaryHigh,
  }) {
    if (primary.sampleIntervalSeconds != secondary.sampleIntervalSeconds ||
        primary.startTimeSeconds != secondary.startTimeSeconds) {
      return null;
    }
    final int pointCount = math.min(primary.pointCount, secondary.pointCount);
    if (pointCount <= 1) return null;
    final Uint32List merged = _mergeSamples(
      primary.mergedSamples(),
      secondary.mergedSamples(),
    );
    if (merged.isEmpty) return null;

    bool? levelAt(int sample) {
      if (!primary.coversSample(sample) || !secondary.coversSample(sample)) {
        return null;
      }
      final bool first = primary.levelAtSample(sample);
      final bool second = secondary.levelAtSample(sample);
      if (first == second) return null;
      final bool dominant = dominantPrimaryHigh
          ? (first && !second)
          : (!first && second);
      return !dominant;
    }

    bool? initial = levelAt(0);
    var firstValidSample = 0;
    if (initial == null) {
      for (final sample in merged) {
        if (sample >= pointCount) break;
        final bool? level = levelAt(sample);
        if (level != null) {
          initial = level;
          firstValidSample = sample;
          break;
        }
      }
    }
    if (initial == null) return null;

    final rising = <int>[];
    final falling = <int>[];
    var current = initial;
    for (final sample in merged) {
      if (sample <= firstValidSample || sample >= pointCount) continue;
      final bool? level = levelAt(sample);
      if (level == null || level == current) continue;
      if (level) {
        rising.add(sample);
      } else {
        falling.add(sample);
      }
      current = level;
    }
    return DigitalEdgeList(
      channel: primary.channel,
      risingSamples: Uint32List.fromList(rising),
      fallingSamples: Uint32List.fromList(falling),
      initialLevel: initial,
      pointCount: pointCount,
      startTimeSeconds: primary.startTimeSeconds,
      sampleIntervalSeconds: primary.sampleIntervalSeconds,
      sampleStride: math.max(primary.sampleStride, secondary.sampleStride),
      fullResolution: primary.fullResolution && secondary.fullResolution,
      capped: primary.capped || secondary.capped,
    );
  }

  /// Whether two lines carry the complementary levels of a differential bus.
  ///
  /// The levels are compared in the middle of every interval between two
  /// transitions, so the sample moments of the edges themselves do not skew
  /// the result.
  static bool _areComplementary(DigitalEdgeList first, DigitalEdgeList second) {
    final Uint32List merged = _mergeSamples(
      first.mergedSamples(),
      second.mergedSamples(),
    );
    if (merged.length < 8) return false;
    final int pointCount = math.min(first.pointCount, second.pointCount);
    final int limit = math.min(merged.length, 4096);
    var previous = 0;
    var different = 0;
    var total = 0;
    for (var index = 0; index < limit; index++) {
      final int sample = merged[index];
      final int middle = previous + ((sample - previous) >> 1);
      if (middle < pointCount &&
          first.coversSample(middle) &&
          second.coversSample(middle)) {
        total++;
        if (first.levelAtSample(middle) != second.levelAtSample(middle)) {
          different++;
        }
      }
      previous = sample;
    }
    return total >= 6 && different / total >= 0.9;
  }

  static Uint32List _mergeSamples(Uint32List first, Uint32List second) {
    if (first.isEmpty) return second;
    if (second.isEmpty) return first;
    final merged = <int>[];
    var firstIndex = 0;
    var secondIndex = 0;
    while (firstIndex < first.length && secondIndex < second.length) {
      final int value;
      if (first[firstIndex] <= second[secondIndex]) {
        value = first[firstIndex++];
      } else {
        value = second[secondIndex++];
      }
      if (merged.isEmpty || merged.last != value) merged.add(value);
    }
    while (firstIndex < first.length) {
      final int value = first[firstIndex++];
      if (merged.isEmpty || merged.last != value) merged.add(value);
    }
    while (secondIndex < second.length) {
      final int value = second[secondIndex++];
      if (merged.isEmpty || merged.last != value) merged.add(value);
    }
    return Uint32List.fromList(merged);
  }

  static ProtocolDecodeResult _withWarning(
    ProtocolDecodeResult result,
    String warning,
  ) => ProtocolDecodeResult(
    assignment: result.assignment,
    items: result.items,
    frameCount: result.frameCount,
    framesPerSecond: result.framesPerSecond,
    wordLength: result.wordLength,
    warnings: List<String>.unmodifiable(<String>[warning, ...result.warnings]),
  );

  /// Infers the bit rate and polarity of [line].
  ///
  /// Candidate bit periods are derived from the pulse widths of the record
  /// and scored by the number of frames with a valid CRC. Returns `null` when
  /// no candidate produces a complete frame.
  static CanAutoAnalysis? inferSettings(
    DigitalEdgeList edges, {
    CanDecoderSettings base = const CanDecoderSettings(),
    int maxFrames = 64,
  }) {
    if (edges.pointCount <= 0 || edges.edgeCount < 8) return null;
    final bool? primary = _recessiveLevelFor(edges, base.polarity);
    if (primary == null) return null;
    final line = _CanLine.filtered(edges, 2);
    if (line.transitions.length < 8) return null;

    var analysis = _search(
      edges: edges,
      line: line,
      base: base,
      recessiveHigh: primary,
      maxFrames: maxFrames,
    );
    if (analysis == null && base.polarity == CanPolarity.auto) {
      analysis = _search(
        edges: edges,
        line: line,
        base: base,
        recessiveHigh: !primary,
        maxFrames: maxFrames,
      );
    }
    return analysis;
  }

  static bool? _recessiveLevelFor(DigitalEdgeList edges, CanPolarity polarity) {
    switch (polarity) {
      case CanPolarity.dominantHigh:
        // The dominant level is high, so the recessive idle level is low.
        return false;
      case CanPolarity.dominantLow:
        return true;
      case CanPolarity.auto:
        final features = SignalFeatureExtractor.featuresFromEdges(edges);
        if (features == null) return null;
        return features.idleHighFraction >= 0.5;
    }
  }

  static double _bitSamplesFor(DigitalEdgeList edges, int bitRate) {
    final double dt = edges.sampleIntervalSeconds;
    if (dt <= 0 || bitRate <= 0) return 0;
    return 1 / (bitRate * dt);
  }

  static CanAutoAnalysis? _search({
    required DigitalEdgeList edges,
    required _CanLine line,
    required CanDecoderSettings base,
    required bool recessiveHigh,
    required int maxFrames,
  }) {
    final Uint32List transitions = line.transitions;
    final widths = <double>[];
    for (var index = 1; index < transitions.length; index++) {
      final int width = transitions[index] - transitions[index - 1];
      if (width >= 2) widths.add(width.toDouble());
    }
    if (widths.length < 4) return null;
    widths.sort();

    // Seed candidates from the smallest distinct pulse widths plus the
    // quartiles. Dividing a pulse width by the number of bit periods it spans
    // recovers the bit period for typical frame patterns.
    final seeds = <double>[];
    for (final width in widths) {
      if (seeds.length >= 6) break;
      if (seeds.isNotEmpty && (seeds.last - width).abs() < 0.5) continue;
      seeds.add(width);
    }
    for (final fraction in const <double>[0.25, 0.5, 0.75]) {
      final int index = (widths.length * fraction).floor().clamp(
        0,
        widths.length - 1,
      );
      seeds.add(widths[index]);
    }
    final candidates = <double>[];
    for (final seed in seeds) {
      for (var divisor = 1; divisor <= 12; divisor++) {
        final double candidate = seed / divisor;
        if (candidate < _minSamplesPerBit) break;
        var duplicate = false;
        for (final existing in candidates) {
          if ((existing - candidate).abs() <= candidate * 0.01) {
            duplicate = true;
            break;
          }
        }
        if (!duplicate) candidates.add(candidate);
      }
    }
    if (candidates.isEmpty) return null;

    _CanBitRate? best;
    for (final candidate in candidates) {
      final _CanBitRate? rate = _evaluateRate(
        edges: edges,
        line: line,
        recessiveHigh: recessiveHigh,
        bitSamples: candidate,
        maxFrames: maxFrames,
      );
      if (rate != null && (best == null || rate.isBetterThan(best))) {
        best = rate;
      }
    }
    if (best == null) return null;
    final _CanBitRate? refined = _refineRate(
      edges: edges,
      line: line,
      recessiveHigh: recessiveHigh,
      start: best,
      widths: widths,
      maxFrames: maxFrames,
    );
    if (refined != null && refined.isBetterThan(best)) best = refined;

    return CanAutoAnalysis(
      settings: base.copyWith(bitRate: best.bitRate),
      bitSamples: best.bitSamples,
      validFrames: best.validFrames,
      crcErrors: best.crcErrors,
      formErrors: best.formErrors,
      startEdges: best.startEdges,
      standardRate: best.standard,
    );
  }

  /// Refines [start] with the measured pulse widths and the snapped standard
  /// rate, and returns the better of the two measurements.
  static _CanBitRate? _refineRate({
    required DigitalEdgeList edges,
    required _CanLine line,
    required bool recessiveHigh,
    required _CanBitRate start,
    required List<double> widths,
    required int maxFrames,
  }) {
    final double period = start.bitSamples;
    var sum = 0.0;
    var count = 0;
    for (final width in widths) {
      final int multiple = (width / period).round();
      if (multiple < 1 || multiple > 40) continue;
      if ((width - multiple * period).abs() > period * 0.2) continue;
      sum += width / multiple;
      count++;
    }
    if (count < 2) return null;
    final double refined = sum / count;
    final double? snapped = _snappedBitSamples(edges, refined);
    _CanBitRate? best;
    for (final bitSamples in <double>[refined, snapped ?? refined]) {
      final _CanBitRate? rate = _evaluateRate(
        edges: edges,
        line: line,
        recessiveHigh: recessiveHigh,
        bitSamples: bitSamples,
        maxFrames: maxFrames,
      );
      if (rate != null && (best == null || rate.isBetterThan(best))) {
        best = rate;
      }
    }
    return best;
  }

  static double? _snappedBitSamples(DigitalEdgeList edges, double bitSamples) {
    final int? snapped = _snapBitRate(edges, bitSamples);
    if (snapped == null) return null;
    return _bitSamplesFor(edges, snapped);
  }

  static int? _snapBitRate(DigitalEdgeList edges, double bitSamples) {
    final double dt = edges.sampleIntervalSeconds;
    if (dt <= 0 || bitSamples <= 0) return null;
    final int raw = (1 / (bitSamples * dt)).round();
    if (raw <= 0) return null;
    var best = raw;
    var bestDiff = double.infinity;
    for (final rate in canStandardBitRates) {
      final double diff = (rate - raw).abs() / rate;
      if (diff < bestDiff) {
        bestDiff = diff;
        best = rate;
      }
    }
    return bestDiff <= 0.04 ? best : raw;
  }

  static _CanBitRate? _evaluateRate({
    required DigitalEdgeList edges,
    required _CanLine line,
    required bool recessiveHigh,
    required double bitSamples,
    required int maxFrames,
  }) {
    if (bitSamples < _minSamplesPerBit) return null;
    final int minPulse = math.max(2, (bitSamples * 0.25).round());
    final filtered = minPulse > 2 ? _CanLine.filtered(edges, minPulse) : line;
    final result = _decodeLine(
      line: filtered,
      edges: edges,
      recessiveHigh: recessiveHigh,
      bitSamples: bitSamples,
      maxFrames: maxFrames,
    );
    final int validFrames = result.items
        .where((item) => item.metadata['crcOk'] == true)
        .length;
    final int crcErrors = result.items.length - validFrames;
    // A wrong bit rate can still produce plausible-looking frames, but it
    // practically never reproduces the CRC sequence. Requiring at least one
    // CRC-valid frame keeps the search from locking onto a wrong rate.
    if (validFrames == 0) return null;
    final int score =
        validFrames * 3 -
        crcErrors -
        result.formErrors -
        result.incompleteFrames;
    if (score <= 0) return null;

    final double dt = edges.sampleIntervalSeconds;
    final int rawBitRate = dt > 0 ? (1 / (bitSamples * dt)).round() : 0;
    final int? snapped = _snapBitRate(edges, bitSamples);
    final bool standard =
        (snapped != null && snapped != rawBitRate) ||
        canStandardBitRates.contains(rawBitRate);
    final int bitRate = snapped != null && snapped > 0 ? snapped : rawBitRate;
    if (bitRate <= 0) return null;
    final double snapDistance = standard
        ? (bitRate - rawBitRate).abs() / math.max(1, bitRate)
        : 1.0;
    return _CanBitRate(
      bitSamples: bitSamples,
      bitRate: bitRate,
      standard: standard,
      score: score,
      validFrames: validFrames,
      crcErrors: crcErrors,
      formErrors: result.formErrors,
      startEdges: result.startEdges,
      snapDistance: snapDistance,
    );
  }

  /// Decodes every frame of [line] whose start-of-frame edge is followed by
  /// enough recessive time.
  static _CanLineResult _decodeLine({
    required _CanLine line,
    required DigitalEdgeList edges,
    required bool recessiveHigh,
    required double bitSamples,
    int maxFrames = 100000,
    bool differential = false,
  }) {
    final bool dominant = !recessiveHigh;
    final Uint32List transitions = line.transitions;
    final items = <DecodedItem>[];
    var formErrors = 0;
    var incompleteFrames = 0;
    var startEdges = 0;
    var nextAllowed = 0;

    for (var index = 0; index < transitions.length; index++) {
      final int edge = transitions[index];
      // A start of frame leaves the recessive idle level towards dominant.
      if (line.levelAfter(index) != dominant) continue;
      if (edge < nextAllowed) continue;
      final int previous = index > 0 ? transitions[index - 1] : 0;
      if (edge - previous < bitSamples * _minRecessiveBitsBeforeSof) continue;
      startEdges++;

      final outcome = _decodeFrame(
        line: line,
        edges: edges,
        edge: edge,
        recessiveHigh: recessiveHigh,
        bitSamples: bitSamples,
        differential: differential,
      );
      switch (outcome.status) {
        case _CanFrameStatus.valid:
          items.add(outcome.frame!);
          nextAllowed = outcome.endSample! + 1;
          if (items.length >= maxFrames) {
            return _CanLineResult(
              items: items,
              formErrors: formErrors,
              incompleteFrames: incompleteFrames,
              startEdges: startEdges,
            );
          }
        case _CanFrameStatus.formError:
          formErrors++;
        case _CanFrameStatus.incomplete:
          incompleteFrames++;
      }
    }

    return _CanLineResult(
      items: items,
      formErrors: formErrors,
      incompleteFrames: incompleteFrames,
      startEdges: startEdges,
    );
  }

  /// Decodes one frame whose start-of-frame edge is at [edge].
  static _CanFrameOutcome _decodeFrame({
    required _CanLine line,
    required DigitalEdgeList edges,
    required int edge,
    required bool recessiveHigh,
    required double bitSamples,
    bool differential = false,
  }) {
    final logical = <int>[];
    var runLength = 0;
    var lastBit = 0;
    var headerLength = 0;
    var stuffEnd = 0;
    var extended = false;
    var remote = false;
    var identifier = 0;
    var rawDlc = 0;
    var dataLength = 0;
    var physical = 0;

    int? sampleCell(int cell) {
      if (cell < 0 || cell >= _maxPhysicalCells) return null;
      final double at = edge + (cell + 0.5) * bitSamples;
      final int sample = at.round();
      if (!edges.coversSample(sample)) return null;
      return line.levelAt(sample) == recessiveHigh ? 1 : 0;
    }

    while (physical < _maxPhysicalCells) {
      final int? bit = sampleCell(physical);
      if (bit == null) return const _CanFrameOutcome.incomplete();
      final bool stuffing = stuffEnd == 0 || logical.length < stuffEnd;
      if (stuffing && runLength == 5) {
        // After five equal bits the next bit must be the opposite stuff
        // bit. A violation means the frame is malformed or the bit rate or
        // polarity is wrong.
        if (bit == lastBit) return const _CanFrameOutcome.formError();
        runLength = 0;
        physical++;
        continue;
      }
      logical.add(bit);
      physical++;
      if (bit == lastBit) {
        runLength++;
      } else {
        lastBit = bit;
        runLength = 1;
      }

      if (headerLength == 0 && logical.length >= 14) {
        if (logical[0] != 0) return const _CanFrameOutcome.formError();
        // IDE (bit 13) selects the extended format.
        extended = logical[13] == 1;
        headerLength = extended ? 39 : 19;
      }
      if (headerLength != 0 &&
          stuffEnd == 0 &&
          logical.length >= headerLength) {
        if (extended && logical[12] != 1) {
          // The substitute remote request bit of an extended frame is always
          // recessive.
          return const _CanFrameOutcome.formError();
        }
        final int baseIdentifier = _bitsToInt(logical, 1, 11);
        if (extended) {
          final int extendedIdentifier = _bitsToInt(logical, 14, 18);
          identifier = (baseIdentifier << 18) | extendedIdentifier;
          remote = logical[32] == 1;
          rawDlc = _bitsToInt(logical, 35, 4);
        } else {
          identifier = baseIdentifier;
          remote = logical[12] == 1;
          rawDlc = _bitsToInt(logical, 15, 4);
        }
        // A remote frame carries no data field; the DLC requests its length.
        dataLength = remote ? 0 : math.min(rawDlc, 8);
        stuffEnd = headerLength + dataLength * 8 + 15;
      }
      if (stuffEnd != 0 && logical.length >= stuffEnd) break;
    }

    if (stuffEnd == 0 || logical.length < stuffEnd) {
      return const _CanFrameOutcome.incomplete();
    }

    final int crcStart = stuffEnd - 15;
    final int crcReceived = _bitsToInt(logical, crcStart, 15);
    final int crcComputed = _canCrc15(logical.sublist(0, crcStart));
    final bool crcOk = crcReceived == crcComputed;

    final data = <int>[
      for (var byte = 0; byte < dataLength; byte++)
        _bitsToInt(logical, headerLength + byte * 8, 8),
    ];

    // The CRC delimiter, acknowledge field and end of frame are fixed-form
    // fields: no stuff bits follow the CRC sequence.
    var cell = physical;
    int? readFixed() {
      final int? bit = sampleCell(cell);
      cell++;
      return bit;
    }

    final int? crcDelimiter = readFixed();
    final int? ackSlot = readFixed();
    final int? ackDelimiter = readFixed();
    if (crcDelimiter == null || ackSlot == null || ackDelimiter == null) {
      return const _CanFrameOutcome.incomplete();
    }
    final eofBits = <int>[];
    for (var index = 0; index < 7; index++) {
      final int? bit = readFixed();
      if (bit == null) return const _CanFrameOutcome.incomplete();
      eofBits.add(bit);
    }
    if (crcDelimiter != 1 ||
        ackDelimiter != 1 ||
        eofBits.any((bit) => bit != 1)) {
      return const _CanFrameOutcome.formError();
    }

    final int endCell = physical + 10;
    final int endSample = math.min(
      (edge + endCell * bitSamples).round(),
      edges.pointCount - 1,
    );
    final int lengthCode = math.min(rawDlc, 8);
    final item = DecodedItem(
      protocol: DigitalProtocol.can,
      channel: edges.channel,
      startSeconds: edges.timeForSample(edge),
      endSeconds: edges.timeForSample(endSample),
      label: _frameLabel(
        identifier: identifier,
        extended: extended,
        remote: remote,
        lengthCode: lengthCode,
        data: data,
        crcOk: crcOk,
      ),
      value: identifier,
      bitCount: extended ? 29 : 11,
      role: ProtocolRole.canBus,
      metadata: <String, Object?>{
        'kind': 'frame',
        'identifier': identifier,
        'extended': extended,
        'remote': remote,
        'dlc': rawDlc,
        'data': List<int>.unmodifiable(data),
        'dataLength': data.length,
        'crcOk': crcOk,
        'acked': ackSlot == 0,
        if (differential) 'differential': true,
      },
    );
    return _CanFrameOutcome.valid(item: item, lastSample: endSample);
  }

  /// Label of one frame: identifier, requested length, data bytes and a CRC
  /// error marker.
  static String _frameLabel({
    required int identifier,
    required bool extended,
    required bool remote,
    required int lengthCode,
    required List<int> data,
    required bool crcOk,
  }) {
    final buffer = StringBuffer(
      '0x${identifier.toRadixString(16).toUpperCase().padLeft(extended ? 8 : 3, '0')}',
    );
    if (remote) buffer.write(' R');
    buffer.write(' [$lengthCode]');
    for (final byte in data) {
      buffer.write(' ');
      buffer.write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
    if (!crcOk) buffer.write(' !');
    return buffer.toString();
  }

  /// Reads [count] bits starting at [start] in MSB-first order.
  static int _bitsToInt(List<int> bits, int start, int count) {
    var value = 0;
    for (var index = 0; index < count; index++) {
      value = (value << 1) | (bits[start + index] & 1);
    }
    return value;
  }

  /// CRC-15 of a classic CAN frame over [bits] (polynomial 0x4599).
  ///
  /// The bits are processed most significant first from the start of frame;
  /// the final register value is the transmitted CRC sequence.
  static int _canCrc15(List<int> bits) {
    var crc = 0;
    for (final bit in bits) {
      final int feedback = ((crc >> 14) & 1) ^ bit;
      crc = (crc << 1) & 0x7FFF;
      if (feedback != 0) crc ^= 0x4599;
    }
    return crc;
  }

  static List<String> _warningsFor({
    required CanDecoderSettings settings,
    required double bitSamples,
    required bool inferred,
    required bool standardRate,
    required _CanLineResult result,
    required bool fullResolution,
    required bool capped,
  }) {
    final warnings = <String>[];
    if (inferred) {
      warnings.add(
        'Bit rate inferred from the signal: ${settings.bitRate} bit/s.',
      );
    }
    if (!standardRate && settings.bitRate != null) {
      warnings.add('${settings.bitRate} bit/s is not a standard CAN bit rate.');
    }
    final int crcErrors = result.items
        .where((item) => item.metadata['crcOk'] == false)
        .length;
    if (crcErrors > 0) {
      warnings.add('$crcErrors frame(s) failed the CRC check.');
    }
    if (result.formErrors > 0) {
      warnings.add('${result.formErrors} malformed frame(s) were ignored.');
    }
    if (result.incompleteFrames > 0) {
      warnings.add(
        '${result.incompleteFrames} frame(s) were incomplete and ignored.',
      );
    }
    if (bitSamples < 5) {
      warnings.add(
        'Only ${bitSamples.toStringAsFixed(1)} samples per bit; increase the '
        'sample rate for reliable decoding.',
      );
    } else if (bitSamples < 10) {
      warnings.add(
        '${bitSamples.toStringAsFixed(1)} samples per bit; edge timing is '
        'marginal.',
      );
    }
    if (!fullResolution) {
      warnings.add(
        'Part of the capture was decimated; bit timing may be inaccurate.',
      );
    }
    if (capped) {
      warnings.add('The capture was truncated; decoding may be incomplete.');
    }
    return warnings;
  }
}

/// Detects CAN traffic on a single line and decodes it for validation.
///
/// Detection infers the bit rate and the bus polarity from the capture. A
/// detected line is assigned to the CAN bus role; standard and extended
/// frames are decoded without a separate setting.
class CanProtocolDetector
    implements DigitalProtocolDetector, DigitalProtocolDecoder {
  const CanProtocolDetector();

  @override
  DigitalProtocol get protocol => DigitalProtocol.can;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) => const CanProtocolDecoder().decode(capture, assignment);

  @override
  List<ProtocolDetection> detect(
    DigitalCapture capture,
    List<ChannelSignalFeatures?> features,
  ) {
    final timebase = capture.timebase;
    if (timebase == null || timebase.sampleInterval <= 0) return const [];

    final edgesByChannel = <int, DigitalEdgeList>{};
    DigitalEdgeList? edgesFor(int channel) {
      if (edgesByChannel.containsKey(channel)) return edgesByChannel[channel];
      final edges =
          SignalFeatureExtractor.buildEdges(
            capture,
            channel,
            fullResolution: true,
          ) ??
          (channel < features.length ? features[channel]?.edges : null);
      if (edges != null) edgesByChannel[channel] = edges;
      return edges;
    }

    final autoByChannel = <int, CanAutoAnalysis>{};
    final detections = <ProtocolDetection>[];
    for (final feature in features) {
      if (feature == null || feature.edgeCount < 8) continue;
      final edges = edgesFor(feature.channel);
      if (edges == null) continue;
      final auto = CanProtocolDecoder.inferSettings(edges, maxFrames: 64);
      if (auto == null || auto.validFrames < 2) continue;
      autoByChannel[feature.channel] = auto;
      final detection = _singleLineDetection(
        feature: feature,
        edges: edges,
        auto: auto,
      );
      if (detection != null) detections.add(detection);
    }

    // Pair complementary lines into a differential bus. Both orientations are
    // tried; only the CAN_H/CAN_L orientation yields CRC-valid frames.
    final dualByPair = <String, ProtocolDetection>{};
    final channels = autoByChannel.keys.toList()..sort();
    for (var firstIndex = 0; firstIndex < channels.length; firstIndex++) {
      for (
        var secondIndex = firstIndex + 1;
        secondIndex < channels.length;
        secondIndex++
      ) {
        final firstChannel = channels[firstIndex];
        final secondChannel = channels[secondIndex];
        final firstEdges = edgesByChannel[firstChannel]!;
        final secondEdges = edgesByChannel[secondChannel]!;
        final int largest = math.max(
          firstEdges.edgeCount,
          secondEdges.edgeCount,
        );
        if ((firstEdges.edgeCount - secondEdges.edgeCount).abs() >
            math.max(4, (largest * 0.1).round())) {
          continue;
        }
        if (!CanProtocolDecoder._areComplementary(firstEdges, secondEdges)) {
          continue;
        }
        for (final orientation in <({int high, int low})>[
          (high: firstChannel, low: secondChannel),
          (high: secondChannel, low: firstChannel),
        ]) {
          final detection = _dualLineDetection(
            highChannel: orientation.high,
            lowChannel: orientation.low,
            highEdges: edgesByChannel[orientation.high]!,
            lowEdges: edgesByChannel[orientation.low]!,
            highAuto: autoByChannel[orientation.high]!,
          );
          if (detection == null) continue;
          final key = '${orientation.high}:${orientation.low}';
          final existing = dualByPair[key];
          if (existing == null || detection.confidence > existing.confidence) {
            dualByPair[key] = detection;
          }
        }
      }
    }
    detections.addAll(dualByPair.values);
    return List<ProtocolDetection>.unmodifiable(detections);
  }

  ProtocolDetection? _singleLineDetection({
    required ChannelSignalFeatures feature,
    required DigitalEdgeList edges,
    required CanAutoAnalysis auto,
  }) {
    final settings = auto.settings;
    final assignment = ProtocolAssignment(
      protocol: DigitalProtocol.can,
      channels: <ProtocolRole, int>{ProtocolRole.canBus: feature.channel},
      settings: settings.toMap(),
    );
    final decode = CanProtocolDecoder.decodeFromEdges(
      assignment: assignment,
      settings: settings,
      line: edges,
      maxFrames: 256,
    );
    if (decode == null || decode.items.isEmpty) return null;

    final int frames = decode.items.length;
    final int crcOk = decode.items
        .where((item) => item.metadata['crcOk'] == true)
        .length;
    final double crcRate = crcOk / frames;
    if (crcRate < 0.5) return null;

    final double frameScore = (frames / 8).clamp(0.0, 1.0);
    var confidence =
        0.30 +
        0.30 * crcRate +
        0.25 * frameScore +
        0.15 * (auto.standardRate ? 1.0 : 0.5);
    if (feature.isClockLike) confidence *= 0.7;
    if (auto.bitSamples < 5) confidence *= 0.7;

    final warnings = <String>[...decode.warnings];
    if (feature.isClockLike) {
      warnings.add(
        'The line is periodic; a CAN decode of a clock-like signal can be '
        'coincidental. Check that the line really carries CAN traffic.',
      );
    }

    final evidence = <String>[
      '${digitalChannelName(feature.channel)}: '
          '${auto.standardRate ? 'standard' : 'non-standard'} bit rate '
          '${settings.bitRate} bit/s',
      'Bit period: ${auto.bitSamples.toStringAsFixed(2)} samples',
      'Decoded $frames frame(s), $crcOk with a valid CRC',
      'Bus polarity: '
          '${decode.assignment.settings['polarity'] == 'dominantHigh' ? 'dominant high' : 'dominant low'}',
      'A single line is decoded; connect CAN_H, CAN_L or the transceiver '
          'RX pin',
    ];

    return ProtocolDetection(
      assignment: decode.assignment,
      confidence: confidence.clamp(0.0, 0.85).toDouble(),
      evidence: List<String>.unmodifiable(evidence),
      decode: decode,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  ProtocolDetection? _dualLineDetection({
    required int highChannel,
    required int lowChannel,
    required DigitalEdgeList highEdges,
    required DigitalEdgeList lowEdges,
    required CanAutoAnalysis highAuto,
  }) {
    final settings = CanDecoderSettings(
      bitRate: highAuto.settings.bitRate,
      polarity: CanPolarity.dominantHigh,
    );
    final assignment = ProtocolAssignment(
      protocol: DigitalProtocol.can,
      channels: <ProtocolRole, int>{
        ProtocolRole.canBus: highChannel,
        ProtocolRole.canLow: lowChannel,
      },
      settings: settings.toMap(),
    );
    final decode = CanProtocolDecoder._decodeDifferential(
      assignment: assignment,
      settings: settings,
      primary: highEdges,
      secondary: lowEdges,
      dominantPrimaryHigh: true,
      physicalPolarity: CanPolarity.dominantHigh,
      maxFrames: 256,
    );
    if (decode == null || decode.items.length < 2) return null;

    final int frames = decode.items.length;
    final int crcOk = decode.items
        .where((item) => item.metadata['crcOk'] == true)
        .length;
    final double crcRate = crcOk / frames;
    if (crcRate < 0.5) return null;

    final double frameScore = (frames / 8).clamp(0.0, 1.0);
    var confidence =
        0.35 +
        0.30 * crcRate +
        0.25 * frameScore +
        0.15 * (highAuto.standardRate ? 1.0 : 0.5);
    if (highAuto.bitSamples < 5) confidence *= 0.7;

    final evidence = <String>[
      '${digitalChannelName(highChannel)}/${digitalChannelName(lowChannel)} '
          'differential pair (CAN_H/CAN_L)',
      'Bit rate: ${highAuto.settings.bitRate} bit/s',
      'Bit period: ${highAuto.bitSamples.toStringAsFixed(2)} samples',
      'Decoded $frames frame(s), $crcOk with a valid CRC',
      'Differential decoding cancels common-mode noise on the two wires',
    ];

    return ProtocolDetection(
      assignment: decode.assignment,
      confidence: confidence.clamp(0.0, 0.90).toDouble(),
      evidence: List<String>.unmodifiable(evidence),
      decode: decode,
      warnings: List<String>.unmodifiable(decode.warnings),
    );
  }
}

/// One line after narrow-pulse filtering.
@immutable
class _CanLine {
  const _CanLine({required this.transitions, required this.initialLevel});

  /// Builds the transition list of [edges], dropping pulses shorter than
  /// [minPulseSamples]. Dropping a pulse removes both of its transitions, so
  /// the parity of the remaining list is unchanged.
  factory _CanLine.filtered(DigitalEdgeList edges, int minPulseSamples) {
    final Uint32List merged = edges.mergedSamples();
    if (merged.length < 2 || minPulseSamples <= 0) {
      return _CanLine(transitions: merged, initialLevel: edges.initialLevel);
    }
    final kept = <int>[];
    var index = 0;
    while (index < merged.length) {
      if (index + 1 < merged.length &&
          merged[index + 1] - merged[index] < minPulseSamples) {
        index += 2;
        continue;
      }
      kept.add(merged[index]);
      index++;
    }
    return _CanLine(
      transitions: Uint32List.fromList(kept),
      initialLevel: edges.initialLevel,
    );
  }

  /// Ascending samples where the level changed.
  final Uint32List transitions;

  /// Level at sample 0.
  final bool initialLevel;

  /// Level after the transition at [index].
  bool levelAfter(int index) =>
      (index + 1).isEven ? initialLevel : !initialLevel;

  /// Level at [sample], derived from the initial level and edge parity.
  bool levelAt(int sample) {
    final int clamped = sample < 0 ? 0 : sample;
    return _upperBound(transitions, clamped).isEven
        ? initialLevel
        : !initialLevel;
  }
}

/// One decoded line with its error counters.
@immutable
class _CanLineResult {
  const _CanLineResult({
    required this.items,
    required this.formErrors,
    required this.incompleteFrames,
    required this.startEdges,
  });

  final List<DecodedItem> items;
  final int formErrors;
  final int incompleteFrames;
  final int startEdges;
}

/// Result of decoding one frame.
@immutable
class _CanFrameOutcome {
  const _CanFrameOutcome.valid({
    required DecodedItem item,
    required int lastSample,
  }) : status = _CanFrameStatus.valid,
       frame = item,
       endSample = lastSample;

  const _CanFrameOutcome.formError()
    : status = _CanFrameStatus.formError,
      frame = null,
      endSample = null;

  const _CanFrameOutcome.incomplete()
    : status = _CanFrameStatus.incomplete,
      frame = null,
      endSample = null;

  final _CanFrameStatus status;
  final DecodedItem? frame;
  final int? endSample;
}

enum _CanFrameStatus { valid, formError, incomplete }

/// One candidate bit rate of the automatic search.
@immutable
class _CanBitRate {
  const _CanBitRate({
    required this.bitSamples,
    required this.bitRate,
    required this.standard,
    required this.score,
    required this.validFrames,
    required this.crcErrors,
    required this.formErrors,
    required this.startEdges,
    required this.snapDistance,
  });

  final double bitSamples;
  final int bitRate;
  final bool standard;
  final int score;
  final int validFrames;
  final int crcErrors;
  final int formErrors;
  final int startEdges;
  final double snapDistance;

  bool isBetterThan(_CanBitRate other) {
    if (score != other.score) return score > other.score;
    if (standard != other.standard) return standard;
    if (validFrames != other.validFrames) {
      return validFrames > other.validFrames;
    }
    return snapDistance < other.snapDistance;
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
