import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_formula.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_waveform.dart';
import 'package:sdsremote/src/signal_generator/fy6900_driver.dart';
import 'package:sdsremote/src/signal_generator/models.dart';
import 'package:sdsremote/src/signal_generator/signal_generator_service.dart';

import 'fake_fy6900_transport.dart';
import 'fake_jds6600_transport.dart';

void main() {
  ArbDesignRequest request({int slot = 2}) => ArbDesignRequest(
    channel: 1,
    slot: slot,
    formula: 'sin(2*pi*f*t) + 0.2*sin(6*pi*f*t)',
    frequencyHz: 1000,
    amplitudeVpp: 2,
    offsetV: 0.5,
    phaseDeg: 0,
  );

  group('SignalGeneratorService arbitrary waveform (JDS6600)', () {
    late FakeJds6600Transport transport;
    late SignalGeneratorService service;

    setUp(() {
      transport = FakeJds6600Transport();
      service = SignalGeneratorService(
        transportFactory: (_) => transport,
        pollInterval: Duration.zero,
      );
    });

    tearDown(() async {
      await service.shutdown();
    });

    test('uploads, selects the slot and applies settings in order', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await service.applyArbitraryWaveform(request());

      expect(transport.arbitraryUploads[2], isNotNull);
      expect(transport.arbitraryUploads[2]!.length, 2048);
      expect(transport.registers[21], equals([102]));
      expect(service.ch1.waveform, Jds6600Waveform.arbitrary);
      expect(service.ch1.arbitrarySlot, 2);
      expect(service.ch1.frequencyHz, 1000);
      expect(service.ch1.amplitudeVpp, 2);
      expect(service.ch1.offsetV, 0.5);

      final uploadIndex = transport.sentCommands.indexWhere(
        (command) => command.startsWith(':a02='),
      );
      final waveformIndex = transport.sentCommands.indexOf(':w21=102.');
      expect(uploadIndex, greaterThanOrEqualTo(0));
      expect(waveformIndex, greaterThan(uploadIndex));
    });

    test('uploads a hand-drawn waveform without a formula', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await service.applyArbitraryWaveform(
        request().copyWith(
          formula: '',
          drawnSamples: const [0.0, 1.0, 0.0, -1.0],
        ),
      );

      expect(transport.arbitraryUploads[2], isNotNull);
      expect(transport.arbitraryUploads[2]!.length, 2048);
      expect(service.ch1.waveform, Jds6600Waveform.arbitrary);
      expect(service.ch1.arbitrarySlot, 2);
    });

    test('smooths a hand-drawn waveform when requested', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();
      final drawing = List<double>.generate(
        16,
        (index) => index.isEven ? 0.5 : -0.5,
      );

      await service.applyArbitraryWaveform(
        request().copyWith(formula: '', drawnSamples: drawing),
      );
      final rawUpload = List<int>.of(transport.arbitraryUploads[2]!);

      await service.applyArbitraryWaveform(
        request().copyWith(
          formula: '',
          drawnSamples: drawing,
          smoothDrawing: true,
        ),
      );
      final smoothUpload = List<int>.of(transport.arbitraryUploads[2]!);

      expect(smoothUpload.length, 2048);
      expect(smoothUpload, isNot(equals(rawUpload)));
    });

    test('rejects an invalid formula before uploading', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await expectLater(
        service.applyArbitraryWaveform(request().copyWith(formula: 'x = 1')),
        throwsA(isA<ArbFormulaException>()),
      );

      expect(transport.arbitraryUploads, isEmpty);
      expect(
        transport.sentCommands.where((command) => command.startsWith(':a')),
        isEmpty,
      );
    });

    test('rejects an out-of-range slot before uploading', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await expectLater(
        service.applyArbitraryWaveform(request(slot: 61)),
        throwsA(isA<Jds6600RangeException>()),
      );

      expect(transport.arbitraryUploads, isEmpty);
    });

    test('rejects an out-of-range frequency before uploading', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await expectLater(
        service.applyArbitraryWaveform(request().copyWith(frequencyHz: 7e6)),
        throwsA(isA<Jds6600RangeException>()),
      );

      expect(transport.arbitraryUploads, isEmpty);
    });
  });

  group('SignalGeneratorService arbitrary waveform (FY6900)', () {
    late FakeFy6900Transport transport;
    late SignalGeneratorService service;

    setUp(() {
      transport = FakeFy6900Transport();
      service = SignalGeneratorService(
        driverFactory: (_) => Fy6900Driver(transport),
        pollInterval: Duration.zero,
      );
    });

    tearDown(() async {
      await service.shutdown();
    });

    test('uploads the raw payload and selects the slot', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await service.applyArbitraryWaveform(request());

      expect(transport.uploadedSlot, 2);
      expect(transport.uploadedPayload.length, 16384);
      expect(service.ch1.waveform, Jds6600Waveform.arbitrary);
      expect(service.ch1.arbitrarySlot, 2);
      expect(service.ch1.frequencyHz, 1000);
      expect(transport.sentCommands, contains('WMW37'));
    });

    test('rejects an out-of-range slot before uploading', () async {
      await service.connect('/dev/fake');
      transport.sentCommands.clear();

      await expectLater(
        service.applyArbitraryWaveform(request(slot: 65)),
        throwsA(isA<Jds6600RangeException>()),
      );

      expect(transport.uploadedPayload, isEmpty);
    });
  });
}
