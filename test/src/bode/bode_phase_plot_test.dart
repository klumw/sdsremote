import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/bode/bode_models.dart';
import 'package:sdsremote/src/signal_generator/signal_generator_service.dart';
import 'package:sdsremote/src/widgets/bode_plot_panel.dart';

import '../signal_generator/fake_jds6600_transport.dart';

void main() {
  testWidgets('phase tooltip shows the unwrapped phase across ±180°', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final plotKey = GlobalKey();
    final generator = SignalGeneratorService(
      transportFactory: (_) => FakeJds6600Transport(),
      pollInterval: Duration.zero,
    );
    await generator.connect('/dev/ttyUSB0');
    addTearDown(generator.shutdown);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BodePlotPanel(
            getInstrument: () async => null,
            signalGenerator: generator,
            isOnline: true,
            generatorDetected: true,
            onClose: () {},
            plotKey: plotKey,
            savedConfig: const BodeConfig(
              startFrequencyHz: 100,
              stopFrequencyHz: 10000,
              pointCount: 3,
              measurePhase: true,
            ),
            savedPoints: const [
              BodePoint(frequencyHz: 100, gainDb: -3, phaseDeg: -170),
              // Wrapped scope readings after the -180° crossing:
              // 170° -> -190°, 150° -> -210°.
              BodePoint(frequencyHz: 1000, gainDb: 0, phaseDeg: 170),
              BodePoint(frequencyHz: 10000, gainDb: -6, phaseDeg: 150),
            ],
            savedStatus: BodeStatus.completed,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: Offset.zero);
    addTearDown(gesture.removePointer);
    await tester.pump();

    final topLeft = tester.getTopLeft(find.byKey(plotKey));
    final size = tester.getSize(find.byKey(plotKey));
    // Hover near the right edge of the magnitude chart, which snaps to the
    // 10 kHz point with the wrapped reading 150°.
    await gesture.moveTo(
      topLeft + Offset(72 + 0.98 * (size.width - 72 - 20), 34 + 50),
    );
    await tester.pumpAndSettle();

    expect(find.text('Frequency: 10 kHz'), findsOneWidget);
    expect(find.text('Phase: -210.0°'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
