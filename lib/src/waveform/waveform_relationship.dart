/// Phase and delay between two acquired channels.
///
/// The measurement aligns the rising mid-level crossings of both waveforms
/// and reports the median delay of the signal relative to the reference. The
/// result is independent of the acquisition transport and free of Flutter
/// dependencies.
library;

import 'dart:math' as math;

import 'measurement_gate.dart';

/// Phase and delay of [signalChannel] relative to [referenceChannel].
class PhaseDelayResult {
  const PhaseDelayResult({
    required this.referenceChannel,
    required this.signalChannel,
    required this.delaySeconds,
    required this.phaseDegrees,
    required this.frequencyHz,
  });

  final String referenceChannel;
  final String signalChannel;

  /// Positive when the signal arrives after the reference.
  final double delaySeconds;

  /// Phase lag in degrees, in the range −180° to +180°.
  final double phaseDegrees;

  final double frequencyHz;
}

/// Measures the delay and phase of [signalPoints] relative to
/// [referencePoints].
///
/// Both lists contain `(time in seconds, voltage in volts)` pairs. The
/// optional [frequencyHz] is normally taken from the reference measurement;
/// without it the period is derived from the reference crossings. Returns
/// null when either waveform has no usable rising crossing inside the gate.
PhaseDelayResult? measurePhaseDelay({
  required String referenceChannel,
  required String signalChannel,
  required List<(double, double)> referencePoints,
  required List<(double, double)> signalPoints,
  double? frequencyHz,
  MeasurementGate gate = const MeasurementGate(),
}) {
  final reference = _clean(referencePoints);
  final signal = _clean(signalPoints);
  if (reference.length < 3 || signal.length < 3) return null;

  var start = math.max(reference.first.$1, signal.first.$1);
  var end = math.min(reference.last.$1, signal.last.$1);
  if (!(end > start)) return null;

  if (gate.isActive) {
    final (gateStart, gateEnd) = gate.resolve(
      reference.first.$1,
      reference.last.$1,
    );
    start = math.max(start, gateStart);
    end = math.min(end, gateEnd);
    if (!(end > start)) return null;
  }

  final referenceWindow = _within(reference, start, end);
  final signalWindow = _within(signal, start, end);
  final referenceCrossings = _risingCrossings(referenceWindow);
  final signalCrossings = _risingCrossings(signalWindow);
  if (referenceCrossings.isEmpty || signalCrossings.isEmpty) return null;

  var period = frequencyHz != null && frequencyHz.isFinite && frequencyHz > 0
      ? 1 / frequencyHz
      : null;
  if (period == null && referenceCrossings.length >= 2) {
    final intervals = <double>[
      for (var i = 1; i < referenceCrossings.length; i++)
        referenceCrossings[i] - referenceCrossings[i - 1],
    ].where((value) => value > 0).toList();
    if (intervals.isNotEmpty) period = _median(intervals);
  }
  if (period == null || !period.isFinite || period <= 0) return null;

  final delays = <double>[];
  for (final referenceTime in referenceCrossings) {
    double? bestDelta;
    var bestDistance = double.infinity;
    for (final signalTime in signalCrossings) {
      var delta = signalTime - referenceTime;
      // A phase closer than half a period is the same alignment.
      delta -= period * (delta / period).roundToDouble();
      final distance = delta.abs();
      if (distance < bestDistance) {
        bestDistance = distance;
        bestDelta = delta;
      }
    }
    if (bestDelta != null && bestDistance <= period * 0.5) {
      delays.add(bestDelta);
    }
  }
  if (delays.isEmpty) return null;

  final delay = _median(delays);
  var phase = 360 * delay / period;
  phase -= 360 * (phase / 360).roundToDouble();
  return PhaseDelayResult(
    referenceChannel: referenceChannel,
    signalChannel: signalChannel,
    delaySeconds: delay,
    phaseDegrees: phase,
    frequencyHz: frequencyHz ?? 1 / period,
  );
}

List<(double, double)> _clean(List<(double, double)> points) {
  return <(double, double)>[
    for (final point in points)
      if (point.$1.isFinite && point.$2.isFinite) point,
  ]..sort((a, b) => a.$1.compareTo(b.$1));
}

List<(double, double)> _within(
  List<(double, double)> points,
  double start,
  double end,
) => <(double, double)>[
  for (final point in points)
    if (point.$1 >= start && point.$1 <= end) point,
];

/// Rising mid-level crossings with a small hysteresis.
List<double> _risingCrossings(List<(double, double)> points) {
  if (points.length < 2) return const <double>[];
  final levels = _levels(points);
  final amplitude = levels.$2 - levels.$1;
  if (amplitude <= 0) return const <double>[];
  final mid = (levels.$1 + levels.$2) / 2;
  final hysteresis = amplitude * 0.05;

  final crossings = <double>[];
  var armed = false;
  for (var i = 1; i < points.length; i++) {
    final (previousTime, previousVoltage) = points[i - 1];
    final (time, voltage) = points[i];
    if (previousVoltage < mid - hysteresis) armed = true;
    if (previousVoltage > mid + hysteresis) armed = false;
    if (armed && previousVoltage < mid && voltage >= mid) {
      final span = voltage - previousVoltage;
      final fraction = span == 0 ? 0.0 : (mid - previousVoltage) / span;
      crossings.add(previousTime + (time - previousTime) * fraction);
      armed = false;
    }
  }
  return crossings;
}

/// Low and high levels from the 5 % and 95 % voltage percentiles.
(double, double) _levels(List<(double, double)> points) {
  final voltages = <double>[for (final point in points) point.$2]..sort();
  if (voltages.isEmpty) return (0, 0);
  final low =
      voltages[(voltages.length * 0.05).floor().clamp(0, voltages.length - 1)];
  final high =
      voltages[(voltages.length * 0.95).floor().clamp(0, voltages.length - 1)];
  if (high > low) return (low, high);
  return (voltages.first, voltages.last);
}

double _median(List<double> values) {
  final sorted = List<double>.of(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}
