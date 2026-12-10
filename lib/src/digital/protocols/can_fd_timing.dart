import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'can_fd_models.dart';
import 'can_fd_signal.dart';

/// Start of one frame found by the idle/SOF scanner.
@immutable
class CanFdFrameStart {
  const CanFdFrameStart({required this.time, required this.edgeIndex});

  /// Time of the recessive-to-dominant SOF edge in seconds.
  final double time;

  /// Index of the first edge after the SOF edge.
  final int edgeIndex;
}

/// One physical bit sampled by the bit clock.
@immutable
class CanFdSampledBit {
  const CanFdSampledBit({
    required this.dominant,
    required this.startSeconds,
    required this.sampleSeconds,
    required this.endSeconds,
    required this.timingDomain,
  });

  /// Sampled logical value: true = dominant.
  final bool dominant;

  /// Start of the bit cell.
  final double startSeconds;

  /// Time the value was sampled at.
  final double sampleSeconds;

  /// End of the bit cell before a potential rate switch.
  final double endSeconds;

  /// Timing domain the bit belongs to.
  final CanFdTimingDomain timingDomain;
}

/// Finds frame starts and creates bit readers for one edge list.
class CanFdBitClock {
  CanFdBitClock({required this.edges, required this.settings})
    : _nominalPeriod = 1 / settings.nominalBitRate,
      _dataPeriod = 1 / settings.dataBitRate,
      _nominalSamplePoint = settings.nominalSamplePoint,
      _dataSamplePoint = settings.dataSamplePoint;

  /// Digitized signal.
  final CanFdEdgeList edges;

  /// Decoder settings.
  final CanFdDecoderSettings settings;

  final double _nominalPeriod;
  final double _dataPeriod;
  final double _nominalSamplePoint;
  final double _dataSamplePoint;

  /// Small time tolerance used to decide which side of a sample instant an
  /// edge belongs to.
  static const double timeEpsilon = 1e-12;

  /// Finds the next frame start at or after [fromTime].
  ///
  /// A start requires [CanFdDecoderSettings.minIdleBits] nominal bit times of
  /// recessive level followed by a recessive-to-dominant edge. A small
  /// tolerance keeps back-to-back frames (exactly 11 recessive bits after the
  /// ACK/EOF/IFS sequence) decodable with jittery edges.
  CanFdFrameStart? findFrameStart(double fromTime) {
    final double idleSeconds = (settings.minIdleBits - 0.1) * _nominalPeriod;
    var index = _upperBound(edges.edgeTimes, fromTime);
    bool level = edges.levelAt(fromTime);
    double? recessiveStart = level ? null : fromTime;
    while (index < edges.edgeTimes.length) {
      final double time = edges.edgeTimes[index];
      final bool dominant = edges.edgeLevels[index] != 0;
      if (dominant) {
        if (recessiveStart != null && time - recessiveStart >= idleSeconds) {
          return CanFdFrameStart(time: time, edgeIndex: index + 1);
        }
        recessiveStart = null;
      } else {
        recessiveStart = time;
      }
      index++;
    }
    return null;
  }

  /// Creates a reader positioned on the SOF bit of [start].
  CanFdFrameBitReader readerFor(CanFdFrameStart start) => CanFdFrameBitReader._(
    edges: edges,
    start: start,
    nominalPeriod: _nominalPeriod,
    dataPeriod: _dataPeriod,
    nominalSamplePoint: _nominalSamplePoint,
    dataSamplePoint: _dataSamplePoint,
    ackToleranceSeconds: settings.ackTolerancePercent / 100 * _nominalPeriod,
  );
}

/// Reads physical bits of one frame at the configured sample points.
class CanFdFrameBitReader {
  CanFdFrameBitReader._({
    required this.edges,
    required CanFdFrameStart start,
    required double nominalPeriod,
    required double dataPeriod,
    required double nominalSamplePoint,
    required double dataSamplePoint,
    required this.ackToleranceSeconds,
  }) : _nominalPeriod = nominalPeriod,
       _dataPeriod = dataPeriod,
       _nominalSamplePoint = nominalSamplePoint,
       _dataSamplePoint = dataSamplePoint,
       _boundary = start.time,
       _period = nominalPeriod,
       _samplePoint = nominalSamplePoint,
       _lastSample = start.time - CanFdBitClock.timeEpsilon,
       _lastBitEnd = start.time,
       _levelIndex = start.edgeIndex,
       _level = true,
       _dataPhase = false;

  /// Digitized signal.
  final CanFdEdgeList edges;

  /// ACK-slot search window in seconds.
  final double ackToleranceSeconds;

  final double _nominalPeriod;
  final double _dataPeriod;
  final double _nominalSamplePoint;
  final double _dataSamplePoint;

  double _boundary;
  double _period;
  double _samplePoint;
  double _lastSample;
  double _lastBitEnd;
  int _levelIndex;
  bool _level;
  bool _dataPhase;

  /// Whether the current domain is the FD data phase.
  bool get isDataPhase => _dataPhase;

  /// End of the most recently sampled bit after a rate switch.
  double get lastBitEnd => _lastBitEnd;

  /// End of the usable record.
  double get endSeconds => edges.endSeconds;

  /// Reads and samples the next physical bit.
  ///
  /// Returns `null` when the record ends before the sample point.
  CanFdSampledBit? readBit() {
    var boundary = _boundary;
    final double samplePoint = _samplePoint;
    final double period = _period;
    var scanIndex = _levelIndex;
    // Hard sync: the first unconsumed recessive-to-dominant edge before the
    // sample point restarts the bit time. At most four re-anchors are accepted
    // so a noisy edge train can never loop forever.
    // SPEC-CHECK: an edge exactly at the sample instant belongs to the next
    // bit; confirmed convention, real frames should stress the boundary.
    for (var attempt = 0; attempt < 4; attempt++) {
      final double sample = boundary + samplePoint * period;
      final int? candidate = _firstRisingEdge(
        scanIndex,
        _lastSample - CanFdBitClock.timeEpsilon,
        sample - CanFdBitClock.timeEpsilon,
      );
      if (candidate == null) break;
      boundary = edges.edgeTimes[candidate];
      scanIndex = candidate + 1;
    }
    final double sampleTime = boundary + samplePoint * period;
    if (sampleTime > edges.endSeconds + CanFdBitClock.timeEpsilon) {
      return null;
    }
    _advanceLevelTo(sampleTime - CanFdBitClock.timeEpsilon);
    final bool dominant = _level;
    final double bitEnd = boundary + period;
    _boundary = bitEnd;
    _lastSample = sampleTime;
    _lastBitEnd = bitEnd;
    return CanFdSampledBit(
      dominant: dominant,
      startSeconds: boundary,
      sampleSeconds: sampleTime,
      endSeconds: bitEnd,
      timingDomain: _dataPhase
          ? CanFdTimingDomain.data
          : CanFdTimingDomain.nominal,
    );
  }

  /// Switches to the data bit rate after the BRS sample point.
  ///
  /// The remaining part of the BRS bit becomes `(1 - SP_data) * T_data`.
  // SPEC-CHECK: the BRS bit is sampled nominally; the remaining bit time is
  // (1 - SP_data) * T_data per the task requirement.
  void switchToDataPhase() {
    _period = _dataPeriod;
    _samplePoint = _dataSamplePoint;
    _dataPhase = true;
    _boundary = _lastSample + (1 - _dataSamplePoint) * _dataPeriod;
    _lastBitEnd = _boundary;
  }

  /// Switches back to the nominal bit rate after the CRC-delimiter sample
  /// point.
  // SPEC-CHECK: the CRC delimiter is sampled in the data domain; the
  // remaining bit time is (1 - SP_nom) * T_nom.
  void switchToNominalPhase() {
    _period = _nominalPeriod;
    _samplePoint = _nominalSamplePoint;
    _dataPhase = false;
    _boundary = _lastSample + (1 - _nominalSamplePoint) * _nominalPeriod;
    _lastBitEnd = _boundary;
  }

  /// Whether any edge lies within [windowSeconds] of [time].
  bool hasEdgeNear(double time, {double? windowSeconds}) =>
      edges.hasEdgeNear(time, windowSeconds ?? ackToleranceSeconds);

  /// Level at an arbitrary time, independent of the sequential cursor.
  bool levelAt(double time) => edges.levelAt(time);

  int? _firstRisingEdge(int fromIndex, double lower, double upper) {
    if (upper <= lower) return null;
    var index = math.max(0, fromIndex);
    while (index < edges.edgeTimes.length) {
      final double time = edges.edgeTimes[index];
      if (time <= lower) {
        index++;
        continue;
      }
      if (time >= upper) return null;
      if (edges.edgeLevels[index] != 0) return index;
      index++;
    }
    return null;
  }

  void _advanceLevelTo(double time) {
    while (_levelIndex < edges.edgeTimes.length &&
        edges.edgeTimes[_levelIndex] <= time) {
      _level = edges.edgeLevels[_levelIndex] != 0;
      _levelIndex++;
    }
  }
}

int _upperBound(List<double> values, double limit) {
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
