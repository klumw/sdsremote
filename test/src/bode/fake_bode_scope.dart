import 'package:sdsremote/src/bode/bode_models.dart';
import 'package:sdsremote/src/bode/bode_scope.dart';

/// Scriptable [BodeScope] for service tests.
class FakeBodeScope implements BodeScope {
  int prepareCalls = 0;
  int readCalls = 0;
  int autoSetCalls = 0;
  int restoreCalls = 0;
  final List<double> frequencies = <double>[];

  /// `(frequencyHz, frequencyAnalysis)` for every timebase preparation.
  final List<(double, bool)> timebaseCalls = <(double, bool)>[];

  double vinRms = 1.0;

  /// Optional per-read Vin values; consumed before [vinRms].
  final List<double> vinSequence = <double>[];
  double voutRms = 0.5;
  double? vinVpp = 2.0;
  double? voutVpp = 1.0;
  int vppReadCalls = 0;
  double? lastExpectedVinVpp;
  double? lastExpectedVoutVpp;
  double? phaseDeg = -45;
  double? thdPercent = 1.5;
  bool lastMeasureThd = false;
  Set<BodeMetric> lastMeasurements = const <BodeMetric>{};
  Map<BodeMetric, double?> measurementValues = const <BodeMetric, double?>{};
  bool outOfRangeOnce = false;
  Duration readDelay = Duration.zero;

  @override
  Future<void> prepare({
    required int vinChannel,
    required int voutChannel,
    required bool measurePhase,
  }) async {
    prepareCalls++;
  }

  @override
  Future<void> preparePointTimebase(
    double frequencyHz, {
    required bool frequencyAnalysis,
  }) async {
    timebaseCalls.add((frequencyHz, frequencyAnalysis));
  }

  @override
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
  }) async {
    readCalls++;
    frequencies.add(frequencyHz);
    lastMeasureThd = measureThd;
    lastMeasurements = <BodeMetric>{
      ...measurements,
      if (measureThd) BodeMetric.thdPercent,
    };
    if (measureVpp) vppReadCalls++;
    lastExpectedVinVpp = expectedVinVpp;
    lastExpectedVoutVpp = expectedVoutVpp;
    if (readDelay > Duration.zero) {
      await Future<void>.delayed(readDelay);
    }
    if (outOfRangeOnce) {
      outOfRangeOnce = false;
      return const BodeReading(outOfRange: true, error: 'Signal outside range');
    }
    final phase = measurePhase ? phaseDeg : null;
    final vin = vinSequence.isNotEmpty ? vinSequence.removeAt(0) : vinRms;
    final extras = <String, double?>{
      for (final metric in lastMeasurements)
        metric.key: metric == BodeMetric.thdPercent
            ? thdPercent
            : measurementValues[metric],
    };
    return BodeReading(
      vinRms: vin,
      voutRms: voutRms,
      vinVpp: measureVpp ? vinVpp : null,
      voutVpp: measureVpp ? voutVpp : null,
      phaseDeg: phase,
      delaySeconds: phase == null ? null : -phase / (360.0 * frequencyHz),
      thdPercent: lastMeasurements.contains(BodeMetric.thdPercent)
          ? thdPercent
          : null,
      measurements: extras,
      phaseSource: phase == null ? BodePhaseSource.none : BodePhaseSource.mead,
    );
  }

  @override
  Future<void> autoSet() async {
    autoSetCalls++;
  }

  @override
  Future<void> restore() async {
    restoreCalls++;
  }
}
