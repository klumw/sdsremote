import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/ai/arbitrary_waveform_chat_controller.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_waveform.dart';
import 'package:sdsremote/src/signal_generator/models.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_controller.dart';
import 'package:sdsremote/src/signal_generator/siggen_window_protocol.dart';
import 'package:sdsremote/src/widgets/arbitrary_waveform_chat_panel.dart';
import 'package:sdsremote/src/widgets/arbitrary_waveform_preview.dart';
import 'package:sdsremote/src/widgets/osci_chat_window.dart';
import 'package:sdsremote/src/widgets/signal_generator_panel.dart';
import 'package:sdsremote/src/widgets/signal_generator_window.dart';
import 'package:sdsremote/src/widgets/waveform_drawing_pad.dart';

import 'fake_siggen_window_client.dart';

const _configuredAiSettings = SigGenAiSettings(
  apiKeyName: 'DEEPSEEK_API_KEY',
  apiToken: '12345678',
  model: 'deepseek:deepseek-flash',
);

Future<SignalGeneratorPanelController> _pumpPanel(
  WidgetTester tester, {
  FakeSigGenWindowClient? client,
}) async {
  final fake = client ?? FakeSigGenWindowClient();
  final controller = SignalGeneratorPanelController(
    client: fake,
    refreshInterval: Duration.zero,
  );
  await controller.init();
  await tester.pumpWidget(
    MaterialApp(home: SignalGeneratorPanel(controller: controller)),
  );
  await tester.pumpAndSettle();
  addTearDown(controller.dispose);
  return controller;
}

void main() {
  testWidgets('fits the minimum window size without overflow', (tester) async {
    tester.view.physicalSize = const Size(760, 750);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpPanel(tester);

    expect(tester.takeException(), isNull);
  });

  testWidgets('window reports ready after the initial painted frame', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient();
    var ready = false;

    await tester.pumpWidget(
      SignalGeneratorWindowApp(client: client, onReady: () => ready = true),
    );
    expect(ready, isFalse);

    await tester.pumpAndSettle();

    expect(ready, isTrue);
    expect(find.text('CH1'), findsWidgets);
  });

  testWidgets('pending hint and success message share the bottom bar', (
    tester,
  ) async {
    final controller = await _pumpPanel(tester);

    expect(find.text('Press APPLY CHANGES when finished'), findsNothing);

    controller.updateFrequencyText('2');
    await tester.pumpAndSettle();

    final hint = find.text('Press APPLY CHANGES when finished');
    expect(hint, findsOneWidget);
    final pendingBottom = tester.getBottomLeft(hint).dy;
    expect(pendingBottom, greaterThan(560));

    await tester.ensureVisible(find.text('APPLY CHANGES'));
    await tester.tap(find.text('APPLY CHANGES'));
    await tester.pumpAndSettle();

    expect(find.text('Press APPLY CHANGES when finished'), findsNothing);
    final success = find.text('Settings applied');
    expect(success, findsOneWidget);
    expect(tester.getBottomLeft(success).dy, equals(pendingBottom));
  });

  testWidgets('shows the two channel entries and CH1 fields', (tester) async {
    await _pumpPanel(tester);

    expect(find.text('CH1'), findsNWidgets(2));
    expect(find.text('CH2'), findsOneWidget);
    expect(find.text('Frequency Counter'), findsNothing);
    expect(find.text('Waveform'), findsOneWidget);
    expect(find.text('Frequency'), findsOneWidget);
    expect(find.text('Amplitude'), findsOneWidget);
    expect(find.text('DC Offset'), findsOneWidget);
    expect(find.text('Duty Cycle'), findsOneWidget);
    expect(find.text('Phase (CH2 vs CH1)'), findsOneWidget);
    expect(find.text('APPLY CHANGES'), findsOneWidget);
    expect(find.text('USE DEVICE VALUES'), findsNothing);
  });

  testWidgets('arbitrary device waveform shows its slot', (tester) async {
    final client = FakeSigGenWindowClient(
      fakeWindowState(
        ch1: const SigGenChannelSnapshot.defaults().copyWith(
          waveform: Jds6600Waveform.arbitrary,
          arbitrarySlot: 3,
        ),
      ),
    );
    final controller = await _pumpPanel(tester, client: client);

    expect(controller.draft.waveform, Jds6600Waveform.arbitrary);
    expect(controller.draft.arbitrarySlot, 3);
    expect(find.text('Arbitrary slot 3 (shared)'), findsWidgets);
    expect(find.textContaining('Arbitrary (slot 3)'), findsWidgets);
    expect(find.textContaining('Arbitrary'), findsWidgets);
    expect(find.text('Unknown'), findsNothing);
    expect(find.textContaining('(Unknown)'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('arbitrary slots show no waveform preview', (tester) async {
    // Tall enough that the preview sliver at the bottom is on stage.
    tester.view.physicalSize = const Size(760, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final controller = await _pumpPanel(tester);

    expect(find.byKey(const Key('siggen-preview-trace')), findsOneWidget);
    expect(find.text('No preview available'), findsNothing);

    controller.updateWaveform(Jds6600Waveform.arbitrary, arbitrarySlot: 3);
    await tester.pumpAndSettle();

    expect(find.text('No preview available'), findsOneWidget);
    expect(find.byKey(const Key('siggen-preview-trace')), findsNothing);

    controller.updateWaveform(Jds6600Waveform.sine);
    await tester.pumpAndSettle();

    expect(find.text('No preview available'), findsNothing);
    expect(find.byKey(const Key('siggen-preview-trace')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('waveform dropdown appends the generator arbitrary slots', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    final controller = await _pumpPanel(tester, client: client);

    controller.updateWaveform(Jds6600Waveform.arbitrary, arbitrarySlot: 7);
    await tester.pumpAndSettle();

    expect(find.text('Arbitrary slot 7 (shared)'), findsOneWidget);
    final dropdown = tester
        .widgetList<DropdownButton<String>>(find.byType(DropdownButton<String>))
        .firstWhere((button) => button.value == 'arbitrary:7');
    final values = dropdown.items!.map((item) => item.value).toList();
    expect(values, contains('__arbitrary_header'));
    expect(values, contains('arbitrary:1'));
    expect(values, contains('arbitrary:60'));
    expect(values, isNot(contains('arbitrary:61')));
    expect(
      values.indexOf('arbitrary:1'),
      greaterThan(values.indexOf(Jds6600Waveform.sine.name)),
    );

    client.calls.clear();
    await tester.ensureVisible(find.text('APPLY CHANGES'));
    await tester.tap(find.text('APPLY CHANGES'));
    await tester.pumpAndSettle();

    expect(client.calls, contains('setWaveform:1:arbitrary:7'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('FY6900 shows the device waveform name', (tester) async {
    final client = FakeSigGenWindowClient(
      fakeWindowState(
        family: SiggenFamily.fy6900,
        modelMHz: 60,
        ch1: const SigGenChannelSnapshot.defaults().copyWith(
          waveform: Jds6600Waveform.ramp,
        ),
      ),
    );
    final controller = await _pumpPanel(tester, client: client);

    expect(controller.draft.waveform, Jds6600Waveform.ramp);
    expect(find.text('Ramp'), findsOneWidget);
    expect(find.textContaining('(Ramp)'), findsOneWidget);
    expect(find.textContaining('(Triangle)'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH2 also exposes duty and phase', (tester) async {
    final controller = await _pumpPanel(tester);

    controller.selectDevice(SigGenDeviceSelection.ch2);
    await tester.pumpAndSettle();

    expect(find.text('Duty Cycle'), findsOneWidget);
    expect(find.text('Phase (CH2 vs CH1)'), findsOneWidget);
  });

  testWidgets('duty and phase are always visible on one row', (tester) async {
    final controller = await _pumpPanel(tester);

    expect(find.text('Duty Cycle'), findsOneWidget);
    expect(find.text('Phase (CH2 vs CH1)'), findsOneWidget);
    final dutyY = tester.getTopLeft(find.text('Duty Cycle')).dy;
    final phaseY = tester.getTopLeft(find.text('Phase (CH2 vs CH1)')).dy;
    expect((dutyY - phaseY).abs(), lessThan(1));

    controller.updateWaveform(Jds6600Waveform.square);
    await tester.pumpAndSettle();
    expect(find.text('Duty Cycle'), findsOneWidget);
    expect(find.text('Phase (CH2 vs CH1)'), findsOneWidget);
  });

  testWidgets('invalid input shows an error and disables apply', (
    tester,
  ) async {
    final controller = await _pumpPanel(tester);

    controller.updateFrequencyUnit('MHz');
    controller.updateFrequencyText('20');
    await tester.pumpAndSettle();

    expect(find.textContaining('outside'), findsOneWidget);
    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'APPLY CHANGES'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('apply sends changed values to the client', (tester) async {
    final client = FakeSigGenWindowClient();
    final controller = await _pumpPanel(tester, client: client);
    client.calls.clear();

    controller.updateFrequencyText('2');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('APPLY CHANGES'));
    await tester.tap(find.text('APPLY CHANGES'));
    await tester.pumpAndSettle();

    expect(client.calls, contains('setFrequency:1:2000.0'));
    expect(find.text('Settings applied'), findsOneWidget);
  });

  testWidgets('output switch is separate from apply', (tester) async {
    final client = FakeSigGenWindowClient();
    final controller = await _pumpPanel(tester, client: client);
    client.calls.clear();

    final outputSwitch = find.byType(Switch);
    expect(outputSwitch, findsOneWidget);
    final offLabel = find.byKey(const Key('output-off-label'));
    final onLabel = find.byKey(const Key('output-on-label'));
    expect(offLabel, findsOneWidget);
    expect(onLabel, findsOneWidget);
    expect(
      tester.getCenter(offLabel).dx,
      lessThan(tester.getCenter(outputSwitch).dx),
    );
    expect(
      tester.getCenter(outputSwitch).dx,
      lessThan(tester.getCenter(onLabel).dx),
    );

    await tester.tap(outputSwitch);
    await tester.pumpAndSettle();

    expect(client.calls, equals(['setOutput:1:true']));
    expect(controller.generator.ch1Output, isTrue);
  });

  testWidgets('spinners adjust frequency, amplitude, offset, duty and phase', (
    tester,
  ) async {
    final controller = await _pumpPanel(tester);

    expect(controller.draft.frequencyText, '1');
    await tester.tap(find.byTooltip('Increase Frequency'));
    await tester.pumpAndSettle();
    expect(controller.draft.frequencyText, '2');

    await tester.ensureVisible(find.byTooltip('Decrease Amplitude'));
    await tester.pump();
    await tester.tap(find.byTooltip('Decrease Amplitude'));
    await tester.pumpAndSettle();
    expect(controller.draft.amplitudeVpp, closeTo(0.9, 1e-9));

    await tester.ensureVisible(find.byTooltip('Increase DC Offset'));
    await tester.pump();
    await tester.tap(find.byTooltip('Increase DC Offset'));
    await tester.pumpAndSettle();
    expect(controller.draft.offsetV, closeTo(0.1, 1e-9));

    await tester.ensureVisible(find.byTooltip('Increase Duty Cycle'));
    await tester.pump();
    await tester.tap(find.byTooltip('Increase Duty Cycle'));
    await tester.pumpAndSettle();
    expect(controller.draft.dutyText, '51');

    await tester.ensureVisible(find.byTooltip('Increase Phase'));
    await tester.pump();
    await tester.tap(find.byTooltip('Increase Phase'));
    await tester.pumpAndSettle();
    expect(controller.draft.phaseText, '1');
  });

  testWidgets('offline generator disables the editor', (tester) async {
    final client = FakeSigGenWindowClient(fakeWindowState(connected: false));
    await _pumpPanel(tester, client: client);

    expect(find.text('OFFLINE'), findsOneWidget);
    expect(
      find.text('Signal generator offline — controls are disabled.'),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'APPLY CHANGES'),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('Bode sweep banner is shown and block mutations', (tester) async {
    final client = FakeSigGenWindowClient(fakeWindowState(mutable: false));
    final controller = await _pumpPanel(tester, client: client);

    expect(
      find.text('Bode sweep running — settings cannot be changed.'),
      findsOneWidget,
    );

    controller.updateFrequencyText('2');
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('APPLY CHANGES'));
    await tester.tap(find.text('APPLY CHANGES'));
    await tester.pumpAndSettle();

    expect(
      client.calls.where((call) => call.startsWith('setFrequency')),
      isEmpty,
    );
  });

  testWidgets('FY6900 limits and phase label follow the identity query', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(
      fakeWindowState(family: SiggenFamily.fy6900, modelMHz: 60),
    );
    final controller = await _pumpPanel(tester, client: client);

    expect(find.text('Phase (CH1)'), findsOneWidget);
    expect(find.textContaining('60 MHz'), findsWidgets);
    expect(find.textContaining('+12'), findsWidgets);
    expect(find.textContaining('99.9'), findsWidgets);
    expect(find.textContaining('square/rectangle'), findsOneWidget);
    expect(tester.takeException(), isNull);

    controller.selectDevice(SigGenDeviceSelection.ch2);
    await tester.pumpAndSettle();
    expect(find.text('Phase (CH2)'), findsOneWidget);
  });

  testWidgets('pushed generator family change updates the panel', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    final controller = await _pumpPanel(tester, client: client);

    controller.updateFrequencyText('2');
    await tester.pumpAndSettle();
    expect(controller.isDirty, isTrue);

    client.push(fakeWindowState(family: SiggenFamily.fy6900, modelMHz: 60));
    await tester.pumpAndSettle();

    expect(find.textContaining('60 MHz'), findsWidgets);
    expect(find.textContaining('+12'), findsWidgets);
    expect(find.textContaining('square/rectangle'), findsOneWidget);
    expect(controller.isDirty, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the arbitrary waveform dialog with both tabs', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    client.pushAiSettings(_configuredAiSettings);
    await _pumpPanel(tester, client: client);

    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();

    expect(find.text('ARBITRARY WAVEFORM'), findsWidgets);
    expect(find.byKey(const Key('arb-formula-field')), findsOneWidget);
    expect(find.text('FORMULA'), findsOneWidget);
    expect(find.text('WAVEFORM ASSISTANT'), findsOneWidget);
    expect(find.byKey(const Key('arb-upload-button')), findsOneWidget);

    // Each option label sits left of its switch, and both switches share one
    // row.
    final toggleTops = <double>[];
    for (final label in const ['Remove DC', 'Normalize to peak']) {
      final row = find
          .ancestor(of: find.text(label), matching: find.byType(Row))
          .first;
      final toggle = find.descendant(of: row, matching: find.byType(Switch));
      expect(toggle, findsOneWidget);
      final toggleTopLeft = tester.getTopLeft(toggle);
      expect(
        tester.getTopLeft(find.text(label)).dx,
        lessThan(toggleTopLeft.dx),
        reason: 'the $label switch must sit right of its label',
      );
      toggleTops.add(toggleTopLeft.dy);
    }
    expect(
      toggleTops[0],
      closeTo(toggleTops[1], 0.5),
      reason: 'both option switches must share one row',
    );

    // The formula field sits in the same row as the slot selector.
    final slotField = find
        .descendant(
          of: find.byKey(const Key('arb-dialog-frame')),
          matching: find.byType(DropdownButtonFormField<int>),
        )
        .first;
    expect(
      tester.getTopLeft(find.byKey(const Key('arb-formula-field'))).dy,
      closeTo(tester.getTopLeft(slotField).dy, 0.5),
      reason: 'the formula field must share the slot row',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('dialog and preview heights follow the window height', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(760, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await _pumpPanel(tester);
    await tester.ensureVisible(find.byKey(const Key('arb-open-button')));
    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();

    final frame = find.byKey(const Key('arb-dialog-frame'));
    final preview = find.byKey(const Key('arb-preview'));
    final actionRow = find
        .ancestor(
          of: find.byKey(const Key('arb-upload-button')),
          matching: find.byType(Row),
        )
        .first;
    double bottomGap() =>
        tester.getBottomLeft(frame).dy - tester.getBottomLeft(actionRow).dy;

    expect(tester.getSize(frame), const Size(720, 876));
    // The preview fills the free height so the action row sits at the bottom
    // edge of the panel (inside the 16 px tab padding).
    expect(bottomGap(), closeTo(16, 1));
    final previewHeight = tester.getSize(preview).height;

    // Resizing the window while the dialog is open stretches the preview; the
    // action row stays at the bottom.
    tester.view.physicalSize = const Size(760, 950);
    await tester.pumpAndSettle();
    expect(tester.getSize(frame), const Size(720, 926));
    expect(tester.getSize(preview).height, closeTo(previewHeight + 50, 1));
    expect(bottomGap(), closeTo(16, 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('assistant tab appears only after AI is configured', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    client.pushAiSettings(SigGenAiSettings.empty);
    await _pumpPanel(tester, client: client);

    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();

    expect(find.text('WAVEFORM ASSISTANT'), findsNothing);
    expect(find.byKey(const Key('arb-assistant-title')), findsNothing);

    client.pushAiSettings(_configuredAiSettings);
    await tester.pumpAndSettle();

    expect(find.text('WAVEFORM ASSISTANT'), findsOneWidget);
    await tester.tap(find.text('WAVEFORM ASSISTANT'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('arb-assistant-title')), findsOneWidget);
    expect(find.text('Ready'), findsOneWidget);

    client.pushAiSettings(SigGenAiSettings.empty);
    await tester.pumpAndSettle();
    expect(find.text('WAVEFORM ASSISTANT'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('formula button keeps the formula tab when AI is enabled later', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    client.pushAiSettings(SigGenAiSettings.empty);
    await _pumpPanel(tester, client: client);

    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();

    client.pushAiSettings(_configuredAiSettings);
    await tester.pumpAndSettle();

    expect(find.text('WAVEFORM ASSISTANT'), findsOneWidget);
    expect(tester.widget<TabBar>(find.byType(TabBar)).controller!.index, 0);
    expect(find.byKey(const Key('arb-formula-field')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('smooth drawing option toggles in the assistant header', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    client.pushAiSettings(_configuredAiSettings);
    await _pumpPanel(tester, client: client);

    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WAVEFORM ASSISTANT'));
    await tester.pumpAndSettle();

    final button = find.byKey(const Key('arb-smooth-button'));
    expect(button, findsOneWidget);
    Text label() => tester.widget<Text>(find.text('SMOOTH DRAWING'));
    expect(label().style?.color, Colors.white70);

    await tester.tap(button);
    await tester.pumpAndSettle();

    expect(label().style?.color, Colors.cyanAccent);
    expect(tester.takeException(), isNull);
  });

  testWidgets('draw button opens the drawing pad and clear resets it', (
    tester,
  ) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    client.pushAiSettings(_configuredAiSettings);
    await _pumpPanel(tester, client: client);

    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WAVEFORM ASSISTANT'));
    await tester.pumpAndSettle();
    expect(find.byType(WaveformDrawingPad), findsNothing);

    await tester.tap(find.byKey(const Key('arb-draw-button')));
    await tester.pumpAndSettle();
    expect(find.text('DRAW ONE PERIOD'), findsOneWidget);
    expect(find.byKey(const Key('arb-draw-clear-button')), findsOneWidget);
    expect(find.byType(WaveformDrawingPad), findsOneWidget);

    final pad = find.byType(WaveformDrawingPad);
    final padSize = tester.getSize(pad);
    expect(padSize.width, closeTo(padSize.height, 0.1));
    final chatSize = tester.getSize(find.byType(ChatWindow));
    expect(padSize.height, greaterThan(200));
    expect(padSize.height, closeTo(chatSize.height - 68, 0.5));
    final rect = tester.getRect(pad);
    final gesture = await tester.startGesture(
      Offset(rect.left + 20, rect.center.dy),
    );
    await gesture.moveTo(Offset(rect.center.dx, rect.top + 20));
    await gesture.moveTo(Offset(rect.right - 20, rect.center.dy));
    await gesture.up();
    await tester.pumpAndSettle();

    expect(find.text('256 points'), findsOneWidget);

    await tester.tap(find.byKey(const Key('arb-draw-clear-button')));
    await tester.pumpAndSettle();
    expect(find.text('No drawing'), findsOneWidget);

    await tester.tap(find.byKey(const Key('arb-draw-close-button')));
    await tester.pumpAndSettle();
    expect(find.byType(WaveformDrawingPad), findsNothing);

    await tester.tap(find.byKey(const Key('arb-draw-button')));
    await tester.pumpAndSettle();
    expect(find.byType(WaveformDrawingPad), findsOneWidget);
    await tester.tap(find.byKey(const Key('arb-draw-button')));
    await tester.pumpAndSettle();
    expect(find.byType(WaveformDrawingPad), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('sending a message hides the drawing pad', (tester) async {
    final client = FakeSigGenWindowClient(fakeWindowState());
    client.pushAiSettings(_configuredAiSettings);
    await _pumpPanel(tester, client: client);

    await tester.tap(find.byKey(const Key('arb-open-button')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('WAVEFORM ASSISTANT'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('arb-draw-button')));
    await tester.pumpAndSettle();
    expect(find.byType(WaveformDrawingPad), findsOneWidget);

    tester
        .widget<ChatWindow>(find.byType(ChatWindow))
        .onSendMessage('1 kHz, 3 Vpp, 0 V Offset');
    await tester.pumpAndSettle();

    expect(find.byType(WaveformDrawingPad), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('drawn design card shows a square preview', (tester) async {
    final chat = _DrawingDesignChatController(
      ArbDesignChatResult(
        request: ArbDesignRequest(
          channel: 1,
          slot: 3,
          formula: '',
          frequencyHz: 1000,
          amplitudeVpp: 3,
          offsetV: 0,
          drawnSamples: const [0.0, 1.0, 0.0, -1.0],
          smoothDrawing: true,
        ),
        summary: 'Hand-drawn sine',
        stats: const {'peak': 1.0},
        warnings: List<String>.generate(10, (index) => 'Warning $index'),
      ),
    );
    addTearDown(chat.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 720,
            height: 560,
            child: ArbitraryWaveformChatPanel(
              controller: chat,
              onLoadDesign: (_) {},
              onApplyDesign: (_) async => true,
              onClose: () {},
              onReloadSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('WAVEFORM DESIGN'), findsOneWidget);
    expect(
      find.text('Smoothed hand-drawn waveform (one period)'),
      findsOneWidget,
    );
    expect(find.text('LOAD INTO FORMULA'), findsNothing);
    final preview = find.byType(ArbWaveformPreview);
    expect(preview, findsOneWidget);
    final size = tester.getSize(preview);
    expect(size.width, size.height);
    expect(size.width, closeTo(180, 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('design card waits until the answer finished streaming', (
    tester,
  ) async {
    final chat = _DrawingDesignChatController(
      ArbDesignChatResult(
        request: ArbDesignRequest(
          channel: 1,
          slot: 3,
          formula: '',
          frequencyHz: 1000,
          amplitudeVpp: 3,
          offsetV: 0,
          drawnSamples: const [0.0, 1.0, 0.0, -1.0],
          smoothDrawing: true,
        ),
        summary: 'Hand-drawn sine',
      ),
    )..chatting = true;
    addTearDown(chat.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 720,
            height: 560,
            child: ArbitraryWaveformChatPanel(
              controller: chat,
              onLoadDesign: (_) {},
              onApplyDesign: (_) async => true,
              onClose: () {},
              onReloadSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();

    expect(find.text('WAVEFORM DESIGN'), findsNothing);

    chat.chatting = false;
    await tester.pumpAndSettle();

    expect(find.text('WAVEFORM DESIGN'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('design card stays fixed while the pointer moves over it', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final chat = _DrawingDesignChatController(
      ArbDesignChatResult(
        request: ArbDesignRequest(
          channel: 1,
          slot: 3,
          formula: '',
          frequencyHz: 1000,
          amplitudeVpp: 3,
          offsetV: 0,
          drawnSamples: const [0.0, 1.0, 0.0, -1.0],
          smoothDrawing: true,
        ),
        summary: 'Hand-drawn sine',
        stats: const {'peak': 1.0},
        warnings: List<String>.generate(10, (index) => 'Warning $index'),
      ),
    );
    addTearDown(chat.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 720,
            height: 560,
            child: ArbitraryWaveformChatPanel(
              controller: chat,
              onLoadDesign: (_) {},
              onApplyDesign: (_) async => true,
              onClose: () {},
              onReloadSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('arb-design-card'));
    expect(card, findsOneWidget);
    expect(find.byType(Scrollbar), findsWidgets);
    final before = tester.getTopLeft(card);
    final beforeSize = tester.getSize(card);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    Future<void> expectStable(String phase) async {
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getTopLeft(card).dy,
          closeTo(before.dy, 0.1),
          reason: '$phase frame $frame',
        );
        expect(
          tester.getSize(card),
          beforeSize,
          reason: '$phase size frame $frame',
        );
      }
    }

    await mouse.moveTo(tester.getCenter(card));
    await expectStable('card hover');
    await mouse.moveTo(tester.getCenter(find.text('UPLOAD & APPLY')));
    await expectStable('button hover');
    await mouse.moveTo(tester.getCenter(find.text('WAVEFORM DESIGN')));
    await expectStable('title hover');
    await mouse.moveTo(
      tester.getCenter(find.text('Smoothed hand-drawn waveform (one period)')),
    );
    await expectStable('drawing label hover');

    final rect = tester.getRect(card);
    for (var step = 0; step <= 40; step++) {
      await mouse.moveTo(
        Offset(rect.left + rect.width * step / 40, rect.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 16));
      expect(
        tester.getTopLeft(card).dy,
        closeTo(before.dy, 0.1),
        reason: 'sweep frame $step',
      );
      expect(
        tester.getSize(card),
        beforeSize,
        reason: 'sweep size frame $step',
      );
    }
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });

  testWidgets('formula design card stays fixed while the pointer moves', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final chat = _DrawingDesignChatController(
      ArbDesignChatResult(
        request: ArbDesignRequest(
          channel: 1,
          slot: 3,
          formula:
              'sin(2*pi*f*t) + 0.2*sin(6*pi*f*t) + 0.1*sin(10*pi*f*t) '
              '+ 0.05*sin(14*pi*f*t) + 0.025*sin(18*pi*f*t) '
              '+ 0.0125*sin(22*pi*f*t)',
          frequencyHz: 1000,
          amplitudeVpp: 3,
          offsetV: 0,
        ),
        summary: 'Sine',
      ),
    );
    addTearDown(chat.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 720,
            height: 560,
            child: ArbitraryWaveformChatPanel(
              controller: chat,
              onLoadDesign: (_) {},
              onApplyDesign: (_) async => true,
              onClose: () {},
              onReloadSettings: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final card = find.byKey(const Key('arb-design-card'));
    expect(card, findsOneWidget);
    expect(find.byType(Scrollbar), findsWidgets);
    final before = tester.getTopLeft(card);
    final beforeSize = tester.getSize(card);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: Offset.zero);
    addTearDown(mouse.removePointer);

    Future<void> expectStable(String phase) async {
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(
          tester.getTopLeft(card).dy,
          closeTo(before.dy, 0.1),
          reason: '$phase frame $frame',
        );
        expect(
          tester.getSize(card),
          beforeSize,
          reason: '$phase size frame $frame',
        );
      }
    }

    await mouse.moveTo(tester.getCenter(card));
    await expectStable('card hover');
    await mouse.moveTo(tester.getCenter(find.textContaining('sin(2*pi*f*t)')));
    await expectStable('formula hover');
    await mouse.moveTo(tester.getCenter(find.text('UPLOAD & APPLY')));
    await expectStable('button hover');
    debugDefaultTargetPlatformOverride = null;
    expect(tester.takeException(), isNull);
  });
}

class _DrawingDesignChatController extends ArbitraryWaveformChatController {
  _DrawingDesignChatController(this._result);

  final ArbDesignChatResult _result;
  bool _chatting = false;

  bool get chatting => _chatting;
  set chatting(bool value) {
    if (_chatting == value) return;
    _chatting = value;
    notifyListeners();
  }

  @override
  bool get isChatting => _chatting;

  @override
  List<Map<String, String>> get messages => const [
    {'role': 'user', 'content': 'Draw this waveform at 1 kHz, 3 Vpp.'},
    {'role': 'ai', 'content': 'Here is the design.'},
  ];

  @override
  List<ArbDesignChatResult> resultsFor(int messageIndex) =>
      messageIndex == 1 ? [_result] : const <ArbDesignChatResult>[];

  @override
  bool get isAvailable => false;

  @override
  String get statusLabel => 'AI not configured';
}
