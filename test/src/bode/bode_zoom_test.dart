import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/bode/bode_math.dart';
import 'package:sdsremote/src/bode/bode_models.dart';
import 'package:sdsremote/src/signal_generator/signal_generator_service.dart';
import 'package:sdsremote/src/widgets/bode_plot_panel.dart';

import '../signal_generator/fake_jds6600_transport.dart';

const _config = BodeConfig(startFrequencyHz: 100, stopFrequencyHz: 20000);

/// Log-spaced sweep points between 100 Hz and 20 kHz.
List<BodePoint> _points({int count = 61}) => [
  for (var i = 0; i < count; i++)
    BodePoint(
      frequencyHz: 100 * math.pow(200, i / (count - 1)).toDouble(),
      gainDb: -i.toDouble(),
      phaseDeg: -10.0 * i,
    ),
];

Future<GlobalKey> _pumpPanel(
  WidgetTester tester, {
  required BodeStatus status,
  List<BodePoint>? points,
}) async {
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
          key: UniqueKey(),
          getInstrument: () async => null,
          signalGenerator: generator,
          isOnline: true,
          generatorDetected: true,
          onClose: () {},
          plotKey: plotKey,
          savedStatus: status,
          savedPoints: points ?? _points(),
          savedConfig: _config,
        ),
      ),
    ),
  );
  await tester.pump();
  return plotKey;
}

void main() {
  testWidgets('Zoom controls appear only with more than 30 points', (
    tester,
  ) async {
    await _pumpPanel(tester, status: BodeStatus.completed);
    expect(find.text('Zoom'), findsOneWidget);
    expect(find.text('NEW'), findsOneWidget);

    await _pumpPanel(
      tester,
      status: BodeStatus.completed,
      points: _points(count: 30),
    );
    expect(find.text('Zoom'), findsNothing);

    await _pumpPanel(tester, status: BodeStatus.running);
    expect(find.text('Zoom'), findsNothing);
    expect(find.text('STOP'), findsOneWidget);
  });

  testWidgets('zoom buttons respect the point-count limit', (tester) async {
    await _pumpPanel(tester, status: BodeStatus.completed);

    expect(find.text('1.0x'), findsOneWidget);

    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();
    expect(find.text('4.0x'), findsOneWidget);

    await tester.tap(find.byTooltip('Zoom out'));
    await tester.pump();
    expect(find.text('2.0x'), findsOneWidget);

    await tester.tap(find.byTooltip('Reset zoom'));
    await tester.pump();
    expect(find.text('1.0x'), findsOneWidget);

    // 61 points allow 60x; further presses clamp at the limit.
    for (var i = 0; i < 10; i++) {
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pump();
    }
    expect(find.text('60x'), findsOneWidget);
  });

  testWidgets('mouse wheel zooms around the pointer', (tester) async {
    final plotKey = await _pumpPanel(tester, status: BodeStatus.completed);

    expect(find.text('1.0x'), findsOneWidget);

    final pointer = TestPointer(2, PointerDeviceKind.mouse);
    pointer.hover(tester.getCenter(find.byKey(plotKey)));
    await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
    await tester.pump();
    expect(find.text('1.3x'), findsOneWidget);

    await tester.sendEventToBinding(pointer.scroll(const Offset(0, 120)));
    await tester.pump();
    expect(find.text('1.0x'), findsOneWidget);

    expect(tester.takeException(), isNull);
  });

  testWidgets('the cursor maps to the zoomed frequency window', (tester) async {
    final plotKey = await _pumpPanel(tester, status: BodeStatus.completed);

    final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await gesture.addPointer(location: const Offset(1, 1));
    addTearDown(gesture.removePointer);

    Future<void> hoverAt(double fraction) async {
      final topLeft = tester.getTopLeft(find.byKey(plotKey));
      final size = tester.getSize(find.byKey(plotKey));
      // Frequency-sweep chart margins; the same values the hover mapping uses.
      const leftMargin = 72.0;
      const rightMargin = 20.0;
      final plotWidth = size.width - leftMargin - rightMargin;
      await gesture.moveTo(
        topLeft + Offset(leftMargin + fraction * plotWidth, size.height / 2),
      );
      await tester.pump();
    }

    await hoverAt(0);
    expect(find.text('Frequency: 100 Hz'), findsOneWidget);

    // 2x log zoom centred on the axis: 376 Hz – 5.32 kHz. The cursor snaps
    // to the nearest of the 61 log-spaced sweep points (indices 15 and 45).
    final leftEdgeNearest = 100 * math.pow(200, 15 / 60).toDouble();
    final rightEdgeNearest = 100 * math.pow(200, 45 / 60).toDouble();
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pump();

    await hoverAt(0);
    expect(
      find.text('Frequency: ${formatFrequencyHz(leftEdgeNearest)}'),
      findsOneWidget,
    );

    // The plot rect excludes its right border pixel, so hover just inside.
    await hoverAt(0.99);
    expect(
      find.text('Frequency: ${formatFrequencyHz(rightEdgeNearest)}'),
      findsOneWidget,
    );

    expect(tester.takeException(), isNull);
  });
}
