import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_waveform.dart';
import 'package:sdsremote/src/signal_generator/models.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_controller.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_protocol.dart';

import 'fake_siggen_window_client.dart';

void main() {
  ArbDesignRequest request() => const ArbDesignRequest(
    channel: 1,
    slot: 2,
    formula: 'sin(2*pi*f*t)',
    frequencyHz: 1000,
    amplitudeVpp: 2,
    offsetV: 0.5,
  );

  test('uploads an arbitrary waveform and syncs the draft', () async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    final controller = SignalGeneratorPanelController(
      client: client,
      refreshInterval: Duration.zero,
    );
    await controller.init();

    await controller.uploadArbitraryWaveform(request());

    expect(client.calls, contains('uploadArbitraryWaveform:1:2'));
    expect(controller.generator.ch1.waveform, Jds6600Waveform.arbitrary);
    expect(controller.generator.ch1.arbitrarySlot, 2);
    expect(controller.draft.waveform, Jds6600Waveform.arbitrary);
    expect(controller.draft.arbitrarySlot, 2);
    expect(controller.draft.frequencyHz, 1000);
    expect(controller.messageIsError, isFalse);
    controller.dispose();
  });

  test('reports a failed upload', () async {
    final client = FakeSigGenWindowClient(fakeWindowState())
      ..failMethods.add('uploadArbitraryWaveform:1:2');
    final controller = SignalGeneratorPanelController(
      client: client,
      refreshInterval: Duration.zero,
    );
    await controller.init();

    await controller.uploadArbitraryWaveform(request());

    expect(controller.message, 'Command failed');
    expect(controller.messageIsError, isTrue);
    controller.dispose();
  });

  test('labels an arbitrary slot with its number', () async {
    final client = FakeSigGenWindowClient(
      fakeWindowState(
        ch1: const SigGenChannelSnapshot.defaults().copyWith(
          waveform: Jds6600Waveform.arbitrary,
          arbitrarySlot: 4,
        ),
      ),
    );
    final controller = SignalGeneratorPanelController(
      client: client,
      refreshInterval: Duration.zero,
    );
    await controller.init();

    expect(
      controller.waveformLabelFor(Jds6600Waveform.arbitrary, arbitrarySlot: 4),
      'Arbitrary (slot 4)',
    );
    expect(controller.waveformLabelFor(Jds6600Waveform.arbitrary), 'Arbitrary');
    controller.dispose();
  });
}
