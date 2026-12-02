import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/widgets/osci_settings_panel.dart';

Future<void> _pumpPanel(
  WidgetTester tester, {
  required bool isUsb,
  String signalGenerator = 'none',
  ValueChanged<String>? onSignalGeneratorChanged,
  VoidCallback? onOpenShortcuts,
  VoidCallback? onOpenAiConfiguration,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Stack(
          children: [
            SettingsPanel(
              offset: const Offset(20, 20),
              ipAddress: '192.168.1.100',
              isUsb: isUsb,
              signalGenerator: signalGenerator,
              onSignalGeneratorChanged: onSignalGeneratorChanged ?? (_) {},
              onOpenShortcuts: onOpenShortcuts ?? () {},
              onOpenAiConfiguration: onOpenAiConfiguration ?? () {},
              saveWithParams: false,
              askForFilenamePrefix: false,
              callbacks: SettingsPanelCallbacks(
                onSave: (_, _) {},
                onClose: () {},
                onDrag: (_) {},
              ),
              onSaveWithParamsChanged: (_) {},
              onAskForFilenamePrefixChanged: (_) {},
            ),
          ],
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('pairs the requested settings fields in the same row', (
    tester,
  ) async {
    await _pumpPanel(tester, isUsb: false);

    double dyOf(String text) => tester.getCenter(find.text(text)).dy;

    expect(
      dyOf('Oscilloscope IP Address'),
      closeTo(dyOf('Oscilloscope Connection Mode'), 1),
    );
    expect(dyOf('Screenshot Target'), closeTo(dyOf('Signal Generator'), 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('panel keeps its size when USB mode hides the IP field', (
    tester,
  ) async {
    await _pumpPanel(tester, isUsb: false);
    final panel = find.byKey(const ValueKey('settings-panel'));
    final visibility = find.byKey(const ValueKey('ip-address-visibility'));
    final sizeBefore = tester.getSize(panel);
    expect(tester.widget<Visibility>(visibility).visible, isTrue);

    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('USB').last);
    await tester.pumpAndSettle();

    expect(tester.getSize(panel), sizeBefore);
    expect(tester.widget<Visibility>(visibility).visible, isFalse);
    expect(find.text('Oscilloscope IP Address'), findsOneWidget);
    final ipField = tester.widget<TextField>(
      find.ancestor(
        of: find.text('Oscilloscope IP Address'),
        matching: find.byType(TextField),
      ),
    );
    expect(ipField.enabled, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows Shortcuts and AI Configuration buttons', (tester) async {
    var shortcutsOpened = false;
    var aiOpened = false;
    await _pumpPanel(
      tester,
      isUsb: false,
      onOpenShortcuts: () => shortcutsOpened = true,
      onOpenAiConfiguration: () => aiOpened = true,
    );

    expect(find.text('SHORTCUTS'), findsOneWidget);
    expect(find.text('AI CONFIGURATION'), findsOneWidget);
    expect(find.text('Window shortcut'), findsNothing);
    expect(find.text('Signal Generator Window'), findsNothing);
    expect(find.text('Calculator'), findsNothing);
    expect(find.text('Screenshot Hotkey'), findsNothing);
    expect(find.text('AI Provider'), findsNothing);
    expect(find.text('AI API Token'), findsNothing);
    expect(find.text('LLM Model'), findsNothing);
    expect(find.text('SKILLS'), findsNothing);

    await tester.tap(find.text('SHORTCUTS'));
    await tester.pump();
    expect(shortcutsOpened, isTrue);

    await tester.tap(find.text('AI CONFIGURATION'));
    await tester.pump();
    expect(aiOpened, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('places both save switches on the same row', (tester) async {
    await _pumpPanel(tester, isUsb: false);

    final saveTop = tester.getTopLeft(find.text('Save csv data')).dy;
    final askTop = tester.getTopLeft(find.text('Ask for filename on save')).dy;
    expect(askTop, closeTo(saveTop, 1));

    final switches = find.byType(Switch);
    expect(switches, findsNWidgets(2));
    expect(
      tester.getCenter(switches.at(0)).dy,
      closeTo(tester.getCenter(switches.at(1)).dy, 1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('signal generator dropdown offers all entries', (tester) async {
    String selected = 'none';

    await _pumpPanel(
      tester,
      isUsb: false,
      onSignalGeneratorChanged: (value) => selected = value,
    );

    expect(find.text('Signal Generator'), findsOneWidget);
    expect(find.text('No Signal Generator'), findsOneWidget);

    await tester.tap(find.text('No Signal Generator'));
    await tester.pumpAndSettle();
    expect(find.text('JDS6600'), findsOneWidget);
    expect(find.text('FY6900'), findsOneWidget);

    await tester.tap(find.text('FY6900'));
    await tester.pumpAndSettle();

    expect(selected, 'fy6900');
    expect(tester.takeException(), isNull);
  });
}
