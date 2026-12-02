/// Narrow oscilloscope interface used by the Bode sweep.
///
/// The implementation owns all SCPI details; the service only sees measured
/// AC RMS voltages and an optional phase.
library;

import 'bode_models.dart';

class BodeReading {
  const BodeReading({
    this.vinRms,
    this.voutRms,
    this.vinDcV,
    this.voutDcV,
    this.vinVpp,
    this.voutVpp,
    this.phaseDeg,
    this.delaySeconds,
    this.thdPercent,
    this.measurements = const <String, double?>{},
    this.phaseSource = BodePhaseSource.none,
    this.outOfRange = false,
    this.error,
  });

  /// AC RMS voltages (DC component removed), or null when unavailable.
  final double? vinRms;
  final double? voutRms;

  /// DC mean voltages, or null when unavailable.
  final double? vinDcV;
  final double? voutDcV;

  /// Peak-to-peak voltages; only populated when the read requested them.
  final double? vinVpp;
  final double? voutVpp;

  final double? phaseDeg;
  final double? delaySeconds;

  /// Measured output THD in percent, when the read requested it.
  final double? thdPercent;

  /// All additional values measured for this point, keyed by
  /// [BodeMetric.key].
  final Map<String, double?> measurements;

  final BodePhaseSource phaseSource;

  /// True when a PAVA response was `***` (signal outside the measurement
  /// range); the service may retry once after an auto-set.
  final bool outOfRange;
  final String? error;

  BodeReading copyWith({
    double? vinRms,
    double? voutRms,
    double? vinDcV,
    double? voutDcV,
    double? vinVpp,
    double? voutVpp,
    double? phaseDeg,
    double? delaySeconds,
    double? thdPercent,
    Map<String, double?>? measurements,
    BodePhaseSource? phaseSource,
    bool? outOfRange,
    String? error,
  }) {
    return BodeReading(
      vinRms: vinRms ?? this.vinRms,
      voutRms: voutRms ?? this.voutRms,
      vinDcV: vinDcV ?? this.vinDcV,
      voutDcV: voutDcV ?? this.voutDcV,
      vinVpp: vinVpp ?? this.vinVpp,
      voutVpp: voutVpp ?? this.voutVpp,
      phaseDeg: phaseDeg ?? this.phaseDeg,
      delaySeconds: delaySeconds ?? this.delaySeconds,
      thdPercent: thdPercent ?? this.thdPercent,
      measurements: measurements ?? this.measurements,
      phaseSource: phaseSource ?? this.phaseSource,
      outOfRange: outOfRange ?? this.outOfRange,
      error: error ?? this.error,
    );
  }
}

class BodeScopeException implements Exception {
  const BodeScopeException(this.message, [this.cause]);

  final String message;
  final Object? cause;

  @override
  String toString() => cause == null ? message : '$message (cause: $cause)';
}

abstract class BodeScope {
  /// Called once before the sweep. May perform an auto-setup and must leave
  /// both selected channels enabled/visible.
  Future<void> prepare({
    required int vinChannel,
    required int voutChannel,
    required bool measurePhase,
  });

  /// Sets the oscilloscope timebase for one sweep point.
  ///
  /// [frequencyHz] is the generator frequency of the point. Frequency
  /// analysis uses an FFT-optimized timebase with at least 80 visible
  /// periods; the time domain uses about four periods. The default is a
  /// no-op so lightweight test scopes keep working.
  Future<void> preparePointTimebase(
    double frequencyHz, {
    required bool frequencyAnalysis,
  }) async {}

  /// Measures one point. [frequencyHz] is used by the waveform fallback.
  ///
  /// Set [measureVpp] to also read the peak-to-peak voltages, which the
  /// amplitude sweep records alongside the RMS values. An amplitude sweep
  /// passes the generator setpoint as [expectedVinVpp] and the output level
  /// predicted from the previous point as [expectedVoutVpp] so both channels
  /// are scaled before the reading instead of clipping.
  Future<BodeReading> read({
    required int vinChannel,
    required int voutChannel,
    required double frequencyHz,
    required bool measurePhase,
    bool measureThd = false,
    Set<BodeMetric> measurements = const <BodeMetric>{},
    bool measureVpp = false,
    double? expectedVinVpp,
    double? expectedVoutVpp,
  });

  /// Re-runs the scope auto-setup (used after an out-of-range reading).
  Future<void> autoSet();

  /// Restores any scope state changed by [prepare].
  Future<void> restore();
}
