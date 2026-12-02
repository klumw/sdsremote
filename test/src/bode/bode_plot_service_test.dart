import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/bode/bode_models.dart';
import 'package:sdsremote/src/bode/bode_plot_service.dart';
import 'package:sdsremote/src/signal_generator/fy6900_driver.dart';
import 'package:sdsremote/src/signal_generator/signal_generator_service.dart';

import '../signal_generator/fake_fy6900_transport.dart';
import '../signal_generator/fake_jds6600_transport.dart';
import 'fake_bode_scope.dart';

void main() {
  late FakeJds6600Transport transport;
  late SignalGeneratorService generator;
  late FakeBodeScope scope;
  late BodePlotService service;

  setUp(() async {
    transport = FakeJds6600Transport();
    generator = SignalGeneratorService(
      transportFactory: (_) => transport,
      pollInterval: Duration.zero,
    );
    scope = FakeBodeScope();
    service = BodePlotService(
      signalGenerator: generator,
      scope: scope,
      skipSettling: true,
    );
    await generator.connect('/dev/ttyUSB0');
  });

  tearDown(() async {
    service.dispose();
    await generator.shutdown();
  });

  test('runs the full sweep and leaves the generator safe', () async {
    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 1000,
        pointCount: 3,
        measurePhase: true,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(service.points.length, 3);
    expect(service.points.first.frequencyHz, closeTo(100, 1e-6));
    expect(service.points.last.frequencyHz, closeTo(1000, 1e-6));
    expect(service.points.first.gainDb, closeTo(-6.0206, 1e-3));
    expect(service.points.first.phaseDeg, -45);
    expect(service.points.first.phaseSource, BodePhaseSource.mead);
    expect(scope.prepareCalls, 1);
    expect(scope.autoSetCalls, 1);
    expect(scope.readCalls, 3);
    expect(scope.restoreCalls, 1);
    expect(transport.sentCommands, contains(':w20=1,0.'));
    expect(transport.sentCommands, contains(':w20=0,0.'));
    expect(transport.sentCommands, contains(':w32=0,0,0,0.'));
    expect(generator.outputs.ch1, isFalse);
    expect(generator.outputs.ch2, isFalse);
  });

  test('runs an amplitude sweep and records Vpp and the ratio', () async {
    await service.start(
      const BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 2,
        pointCount: 3,
        amplitudeSpacing: BodeSpacing.linear,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(service.points.length, 3);
    expect(service.points.map((point) => point.amplitudeVpp), [1.0, 1.5, 2.0]);
    expect(service.points.every((point) => point.frequencyHz == 1000), isTrue);
    expect(
      service.points.every((point) => (point.gainDb! - -6.0206).abs() < 1e-3),
      isTrue,
    );
    expect(service.points.first.vinVpp, 2);
    expect(service.points.first.voutVpp, 1);
    expect(service.points.first.voutVppRmsRatio, closeTo(2, 1e-9));
    expect(scope.vppReadCalls, 3);
    expect(scope.lastExpectedVinVpp, 2.0);
    expect(scope.prepareCalls, 1);
    expect(scope.autoSetCalls, 1);
    expect(scope.restoreCalls, 1);
    expect(transport.sentCommands, contains(':w25=1000.'));
    expect(transport.sentCommands, contains(':w25=1500.'));
    expect(transport.sentCommands, contains(':w25=2000.'));
    expect(generator.outputs.ch1, isFalse);
    expect(generator.outputs.ch2, isFalse);
  });

  test('amplitude gain ignores asymmetric peak-to-peak noise', () async {
    // Both channels carry the same signal, as in a through connection. The
    // input channel's fixed coarse scale inflates its PKPK reading, the
    // output channel's fine scale does not; the RMS values stay equal.
    scope.vinRms = 1.0;
    scope.voutRms = 1.0;
    scope.vinVpp = 2.4;
    scope.voutVpp = 2.0;

    await service.start(
      const BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 2,
        pointCount: 2,
        amplitudeSpacing: BodeSpacing.linear,
      ),
    );

    expect(service.status, BodeStatus.completed);
    for (final point in service.points) {
      expect(point.gainDb, closeTo(0, 1e-9));
    }
  });

  test('amplitude sweep leaves points below 0.1 Vpp empty', () async {
    scope.vinRms = 0.3;
    scope.voutRms = 0.3;
    scope.vinVpp = 0.05;
    scope.voutVpp = 2.0;

    await service.start(
      const BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 2,
        pointCount: 2,
        amplitudeSpacing: BodeSpacing.linear,
      ),
    );

    expect(service.points, hasLength(2));
    expect(service.points.every((point) => point.gainDb == null), isTrue);
    expect(service.points.every((point) => !point.valid), isTrue);
    expect(
      service.points.every(
        (point) => point.note?.contains('Vin below 0.1 Vpp') ?? false,
      ),
      isTrue,
    );
  });

  test('amplitude sweep flags a Vout below 0.1 Vpp', () async {
    scope.vinRms = 1.0;
    scope.voutRms = 0.3;
    scope.vinVpp = 2.0;
    scope.voutVpp = 0.05;

    await service.start(
      const BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 2,
        pointCount: 2,
        amplitudeSpacing: BodeSpacing.linear,
      ),
    );

    expect(service.points, hasLength(2));
    expect(service.points.every((point) => point.gainDb == null), isTrue);
    expect(service.points.first.note, contains('Vout below 0.1 Vpp'));
  });

  test('amplitude sweep invalidates a point without Vpp values', () async {
    scope.vinRms = 1.0;
    scope.voutRms = 0.5;
    scope.vinVpp = 2.0;
    scope.voutVpp = null;

    await service.start(
      const BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 2,
        pointCount: 2,
        amplitudeSpacing: BodeSpacing.linear,
      ),
    );

    expect(service.points, hasLength(2));
    expect(service.points.every((point) => point.gainDb == null), isTrue);
    expect(service.points.every((point) => !point.valid), isTrue);
    expect(
      service.points.first.note,
      contains('Peak-to-peak measurement missing'),
    );
  });

  test(
    'amplitude sweep predicts the output level for the next point',
    () async {
      await service.start(
        const BodeConfig(
          mode: BodeMode.amplitudeSweep,
          sweepFrequencyHz: 1000,
          startAmplitudeVpp: 1,
          stopAmplitudeVpp: 2,
          pointCount: 3,
          amplitudeSpacing: BodeSpacing.linear,
        ),
      );

      // The last point (2 Vpp) follows the 1.5 Vpp point whose Vout is 1 V:
      // 1 V * 2 / 1.5 = 1.333 Vpp.
      expect(scope.lastExpectedVoutVpp, closeTo(4 / 3, 1e-9));
    },
  );

  test('rejects an invalid amplitude sweep before touching devices', () async {
    await service.start(
      const BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 10,
        stopAmplitudeVpp: 1,
      ),
    );

    expect(service.status, BodeStatus.error);
    expect(service.errorMessage, contains('Stop amplitude'));
    expect(scope.prepareCalls, 0);
    expect(scope.readCalls, 0);
  });

  test('keeps the generator output on when configured', () async {
    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 1000,
        pointCount: 3,
        turnOffOutputsAfterSweep: false,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(generator.outputs.ch1, isTrue);
    expect(generator.outputs.ch2, isFalse);
    expect(transport.sentCommands, isNot(contains(':w20=0,0.')));
  });

  test(
    'rejects an invalid configuration before touching the devices',
    () async {
      await service.start(
        const BodeConfig(startFrequencyHz: 1000, stopFrequencyHz: 100),
      );

      expect(service.status, BodeStatus.error);
      expect(service.errorMessage, contains('Stop frequency'));
      expect(scope.prepareCalls, 0);
      expect(scope.readCalls, 0);
    },
  );

  test('retries an out-of-range point once after auto-set', () async {
    scope.outOfRangeOnce = true;

    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 2,
      ),
    );

    expect(scope.autoSetCalls, 2);
    expect(service.status, BodeStatus.completed);
    expect(service.points.length, 2);
    expect(service.points.every((point) => point.valid), isTrue);
  });

  test('retries a collapsed Vin reading', () async {
    scope.vinSequence.addAll([0.01, 1.0, 1.0, 1.0]);

    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 3,
      ),
    );

    expect(scope.readCalls, 4);
    expect(service.points.every((point) => point.valid), isTrue);
    expect(service.points.first.gainDb, closeTo(-6.0206, 1e-3));
  });

  test('marks a persistently collapsed Vin point invalid', () async {
    scope.voutRms = 0.005;
    scope.vinSequence.addAll(List<double>.filled(6, 0.01));

    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 2,
      ),
    );

    expect(scope.readCalls, 6);
    expect(service.points.every((point) => !point.valid), isTrue);
    expect(service.points.first.note, contains('Unstable measurement'));
  });

  test('does not plot points below 5 mV on Vout', () async {
    scope.voutRms = 0.004;

    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 2,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(service.points.length, 2);
    expect(service.points.every((point) => !point.valid), isTrue);
    expect(service.points.every((point) => point.gainDb == null), isTrue);
    expect(service.points.first.note, contains('Vout below 5 mV'));
  });

  test('does not plot points below 5 mV on Vin', () async {
    scope.vinRms = 0.004;

    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 2,
      ),
    );

    expect(service.points.every((point) => !point.valid), isTrue);
    expect(service.points.every((point) => point.gainDb == null), isTrue);
    expect(service.points.first.note, contains('Vin below 5 mV'));
  });

  test('keeps points at exactly 5 mV', () async {
    scope.voutRms = 0.005;

    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 2,
      ),
    );

    expect(service.points.every((point) => point.valid), isTrue);
  });

  test('cancels a running sweep and turns the outputs off', () async {
    scope.readDelay = const Duration(milliseconds: 20);

    final future = service.start(
      const BodeConfig(
        startFrequencyHz: 10,
        stopFrequencyHz: 1000,
        pointCount: 50,
      ),
    );
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await service.stop();
    await future;

    expect(service.status, BodeStatus.cancelled);
    expect(generator.outputs.ch1, isFalse);
    expect(generator.outputs.ch2, isFalse);
    expect(transport.sentCommands, contains(':w20=0,0.'));
  });

  test('clears completed results', () async {
    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 200,
        pointCount: 2,
      ),
    );
    expect(service.points, isNotEmpty);

    service.clear();

    expect(service.points, isEmpty);
    expect(service.status, BodeStatus.idle);
    expect(service.completedPoints, 0);
  });

  test('runs a sweep on an FY6900', () async {
    final fyTransport = FakeFy6900Transport();
    final fyGenerator = SignalGeneratorService(
      driverFactory: (_) => Fy6900Driver(fyTransport),
      pollInterval: Duration.zero,
    );
    final fyService = BodePlotService(
      signalGenerator: fyGenerator,
      scope: FakeBodeScope(),
      skipSettling: true,
    );
    addTearDown(() async {
      fyService.dispose();
      await fyGenerator.shutdown();
    });
    await fyGenerator.connect('/dev/ttyUSB0');

    await fyService.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 1000,
        pointCount: 3,
      ),
    );

    expect(fyService.status, BodeStatus.completed);
    expect(fyService.points.length, 3);
    expect(fyTransport.sentCommands, contains('WMF00000100.000000'));
    expect(fyTransport.sentCommands, contains('WMF00001000.000000'));
    expect(fyTransport.sentCommands, contains('WMN1'));
    expect(fyTransport.sentCommands, contains('WMN0'));
    expect(fyGenerator.outputs.ch1, isFalse);
    expect(fyGenerator.outputs.ch2, isFalse);
  });

  test('frequency analysis is forced by THD metrics', () {
    const config = BodeConfig(
      analysisMode: BodeAnalysisMode.timeDomain,
      measurements: <BodeMetric>{BodeMetric.thdPlusNoisePercent},
    );

    expect(config.usesFrequencyAnalysis, isTrue);
    expect(config.analysisModeLabel, 'Frequency analysis');
  });

  test('a gain-only sweep uses the time domain', () async {
    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 1000,
        pointCount: 3,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(service.config?.usesFrequencyAnalysis, isFalse);
    expect(scope.timebaseCalls, hasLength(3));
    expect(scope.timebaseCalls.every((call) => !call.$2), isTrue);
    expect(scope.timebaseCalls.first.$1, closeTo(100, 1e-6));
    expect(scope.timebaseCalls.last.$1, closeTo(1000, 1e-6));
  });

  test('a THD sweep sets the frequency-analysis timebase per point', () async {
    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 1000,
        pointCount: 3,
        measureThd: true,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(service.config?.usesFrequencyAnalysis, isTrue);
    expect(scope.timebaseCalls, hasLength(3));
    expect(scope.timebaseCalls.every((call) => call.$2), isTrue);
  });

  test('frequency analysis can be forced for a gain sweep', () async {
    await service.start(
      const BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 1000,
        pointCount: 2,
        analysisMode: BodeAnalysisMode.frequencyAnalysis,
      ),
    );

    expect(service.status, BodeStatus.completed);
    expect(service.config?.usesFrequencyAnalysis, isTrue);
    expect(scope.timebaseCalls.every((call) => call.$2), isTrue);
  });
}
