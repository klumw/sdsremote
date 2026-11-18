import 'package:sdsremote/src/signal_generator/arbitrary_waveform.dart';
import 'package:sdsremote/src/signal_generator/models.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_host.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_protocol.dart';
import 'package:sdsremote/src/signal_generator/signal_generator_service.dart';
import 'package:test/test.dart';

import 'fake_jds6600_transport.dart';

class _RecordingSink implements SigGenWindowEventSink {
  final List<SigGenWindowState> states = <SigGenWindowState>[];

  @override
  Future<void> pushState(SigGenWindowState state) async {
    states.add(state);
  }
}

void main() {
  late FakeJds6600Transport transport;
  late SignalGeneratorService service;
  late SigGenWindowHost host;
  var mutable = true;

  ArbDesignRequest request({String formula = 'sin(2*pi*f*t)'}) {
    return ArbDesignRequest(
      channel: 1,
      slot: 2,
      formula: formula,
      frequencyHz: 1000,
      amplitudeVpp: 2,
      offsetV: 0,
    );
  }

  setUp(() async {
    mutable = true;
    transport = FakeJds6600Transport(deviceType: 15, serialNumber: 4242);
    service = SignalGeneratorService(
      transportFactory: (_) => transport,
      pollInterval: Duration.zero,
    );
    await service.connect('/dev/fake');
    host = SigGenWindowHost(
      service: service,
      sink: _RecordingSink(),
      canMutate: () => mutable,
    );
    host.activate();
  });

  tearDown(() async {
    host.dispose();
    await service.shutdown();
  });

  test(
    'dispatches an arbitrary waveform upload and returns the slot',
    () async {
      final result = await host.handleCommand(
        SigGenWindowMethods.uploadArbitraryWaveform,
        request().toJson(),
      );

      expect(result.ok, isTrue);
      expect(result.state.generator.ch1.waveform, Jds6600Waveform.arbitrary);
      expect(result.state.generator.ch1.arbitrarySlot, 2);
      expect(transport.arbitraryUploads[2], isNotNull);
    },
  );

  test('dispatches a hand-drawn waveform upload without a formula', () async {
    final result = await host.handleCommand(
      SigGenWindowMethods.uploadArbitraryWaveform,
      request(
        formula: '',
      ).copyWith(drawnSamples: const [0.0, 1.0, 0.0, -1.0]).toJson(),
    );

    expect(result.ok, isTrue);
    expect(transport.arbitraryUploads[2], isNotNull);
    expect(transport.arbitraryUploads[2]!.length, 2048);
    expect(result.state.generator.ch1.arbitrarySlot, 2);
  });

  test('dispatches a smoothed hand-drawn waveform upload', () async {
    final drawing = List<double>.generate(
      16,
      (index) => index.isEven ? 0.5 : -0.5,
    );
    await host.handleCommand(
      SigGenWindowMethods.uploadArbitraryWaveform,
      request(formula: '').copyWith(drawnSamples: drawing).toJson(),
    );
    final rawUpload = List<int>.of(transport.arbitraryUploads[2]!);

    final result = await host.handleCommand(
      SigGenWindowMethods.uploadArbitraryWaveform,
      request(
        formula: '',
      ).copyWith(drawnSamples: drawing, smoothDrawing: true).toJson(),
    );
    final smoothUpload = List<int>.of(transport.arbitraryUploads[2]!);

    expect(result.ok, isTrue);
    expect(smoothUpload.length, 2048);
    expect(smoothUpload, isNot(equals(rawUpload)));
  });

  test('snapshot JSON keeps the arbitrary slot', () async {
    final result = await host.handleCommand(
      SigGenWindowMethods.uploadArbitraryWaveform,
      request().toJson(),
    );
    final decoded = SigGenWindowState.fromJson(result.state.toJson());

    expect(decoded.generator.ch1.waveform, Jds6600Waveform.arbitrary);
    expect(decoded.generator.ch1.arbitrarySlot, 2);
  });

  test('maps a formula error to the formula error type', () async {
    final result = await host.handleCommand(
      SigGenWindowMethods.uploadArbitraryWaveform,
      request(formula: 'x = 1').toJson(),
    );

    expect(result.ok, isFalse);
    expect(result.errorType, 'formula');
    expect(transport.arbitraryUploads, isEmpty);
  });

  test('blocks the upload while a Bode sweep is running', () async {
    mutable = false;

    final result = await host.handleCommand(
      SigGenWindowMethods.uploadArbitraryWaveform,
      request().toJson(),
    );

    expect(result.ok, isFalse);
    expect(result.errorType, 'busy');
    expect(transport.arbitraryUploads, isEmpty);
  });
}
