import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/shortcuts/keyboard_shortcut.dart';
import 'package:sdsremote/src/shortcuts/shortcut_action.dart';
import 'package:sdsremote/src/widgets/keyboard_shortcut_dialog.dart';

void main() {
  group('ShortcutAction defaults', () {
    test('the signal generator defaults to Ctrl+Shift+J', () {
      final shortcut = ShortcutAction.signalGenerator.defaultShortcut;
      expect(shortcut.id, 'ctrl+shift+j');
      expect(shortcut.label, 'Ctrl + Shift + J');
    });

    test('the calculator defaults to Ctrl+R', () {
      final shortcut = ShortcutAction.calculator.defaultShortcut;
      expect(shortcut.id, 'ctrl+r');
      expect(shortcut.label, 'Ctrl + R');
    });

    test('the screenshot hotkey defaults to Ctrl+Shift+S', () {
      final shortcut = ShortcutAction.screenshot.defaultShortcut;
      expect(shortcut.id, 'ctrl+shift+s');
      expect(shortcut.label, 'Ctrl + Shift + S');
    });

    test('the default shortcuts are unique', () {
      final ids = ShortcutAction.values
          .map((action) => action.defaultShortcut.id)
          .toSet();
      expect(ids, hasLength(ShortcutAction.values.length));
    });
  });

  group('KeyboardShortcut parsing', () {
    test('accepts canonical ids', () {
      expect(KeyboardShortcut.tryParse('ctrl+shift+j')?.id, 'ctrl+shift+j');
      expect(KeyboardShortcut.tryParse(' CTRL + ALT + S ')?.id, 'ctrl+alt+s');
    });

    test('accepts legacy underscore ids and display labels', () {
      expect(KeyboardShortcut.tryParse('ctrl_j')?.id, 'ctrl+j');
      expect(KeyboardShortcut.tryParse('ctrl_shift_s')?.id, 'ctrl+shift+s');
      expect(KeyboardShortcut.tryParse('ctrl_alt_c')?.id, 'ctrl+alt+c');
      expect(KeyboardShortcut.tryParse('F11')?.id, 'f11');
      expect(KeyboardShortcut.tryParse('Ctrl+Shift+P')?.id, 'ctrl+shift+p');
    });

    test('rejects malformed values', () {
      expect(KeyboardShortcut.tryParse(null), isNull);
      expect(KeyboardShortcut.tryParse(''), isNull);
      expect(KeyboardShortcut.tryParse('unknown'), isNull);
      expect(KeyboardShortcut.tryParse('ctrl+shift'), isNull);
      expect(KeyboardShortcut.tryParse('ctrl+a+b'), isNull);
    });

    test('falls back to the default for invalid preferences', () {
      final fallback = ShortcutAction.calculator.defaultShortcut;
      expect(
        KeyboardShortcut.fromPreference('nonsense', fallback: fallback).id,
        'ctrl+r',
      );
      expect(
        KeyboardShortcut.fromPreference(null, fallback: fallback).id,
        'ctrl+r',
      );
      // Parseable but not assignable: it would fire while typing.
      expect(
        KeyboardShortcut.fromPreference('shift+c', fallback: fallback).id,
        'ctrl+r',
      );
    });
  });

  group('KeyboardShortcut validation', () {
    test('accepts modifier combinations and standalone function keys', () {
      expect(
        KeyboardShortcut(key: LogicalKeyboardKey.keyR, control: true).isValid,
        isTrue,
      );
      expect(
        KeyboardShortcut(
          key: LogicalKeyboardKey.keyC,
          alt: true,
          shift: true,
        ).isValid,
        isTrue,
      );
      expect(KeyboardShortcut(key: LogicalKeyboardKey.f9).isValid, isTrue);
    });

    test('rejects typing keys without a non-shift modifier', () {
      expect(KeyboardShortcut(key: LogicalKeyboardKey.keyA).isValid, isFalse);
      expect(KeyboardShortcut(key: LogicalKeyboardKey.digit1).isValid, isFalse);
      expect(
        KeyboardShortcut(key: LogicalKeyboardKey.keyC, shift: true).isValid,
        isFalse,
      );
      expect(KeyboardShortcut(key: LogicalKeyboardKey.f13).isValid, isFalse);
    });
  });

  testWidgets('dialog lists every action and records a shortcut', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final changes = <ShortcutAction, KeyboardShortcut>{};
    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardShortcutDialog(
          shortcuts: {
            for (final action in ShortcutAction.values)
              action: action.defaultShortcut,
          },
          onShortcutChanged: (action, shortcut) => changes[action] = shortcut,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Keyboard Shortcuts'), findsOneWidget);
    expect(find.text('Signal Generator Window'), findsOneWidget);
    expect(find.text('Calculator Window'), findsOneWidget);
    expect(find.text('Screenshot Hotkey'), findsOneWidget);
    expect(find.text('Ctrl + Shift + J'), findsOneWidget);
    expect(find.text('Ctrl + R'), findsOneWidget);
    expect(find.text('Ctrl + Shift + S'), findsOneWidget);

    await tester.tap(find.text('Ctrl + R'));
    await tester.pumpAndSettle();

    expect(find.text('Set Shortcut'), findsOneWidget);
    expect(find.text('Press a key combination…'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyK);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(find.text('Ctrl + Alt + K'), findsOneWidget);

    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();

    expect(changes[ShortcutAction.calculator]?.id, 'ctrl+alt+k');
    expect(find.text('Set Shortcut'), findsNothing);
    expect(find.text('Ctrl + Alt + K'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hides actions that are not in the actions list', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardShortcutDialog(
          actions: const [ShortcutAction.calculator, ShortcutAction.screenshot],
          shortcuts: {
            for (final action in ShortcutAction.values)
              action: action.defaultShortcut,
          },
          onShortcutChanged: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Signal Generator Window'), findsNothing);
    expect(find.text('Calculator Window'), findsOneWidget);
    expect(find.text('Screenshot Hotkey'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden actions do not reserve their shortcut', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final changes = <ShortcutAction, KeyboardShortcut>{};
    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardShortcutDialog(
          actions: const [ShortcutAction.calculator, ShortcutAction.screenshot],
          shortcuts: {
            for (final action in ShortcutAction.values)
              action: action.defaultShortcut,
          },
          onShortcutChanged: (action, shortcut) => changes[action] = shortcut,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ctrl + R'));
    await tester.pumpAndSettle();

    // Ctrl+Shift+J belongs to the hidden signal generator action. Since the
    // generator row is not listed, the combination is free for the calculator.
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyJ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(find.text('Ready to set.'), findsOneWidget);
    await tester.tap(find.text('Set'));
    await tester.pumpAndSettle();

    expect(changes[ShortcutAction.calculator]?.id, 'ctrl+shift+j');
    expect(tester.takeException(), isNull);
  });

  testWidgets('capture popup rejects duplicate shortcuts', (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      MaterialApp(
        home: KeyboardShortcutDialog(
          shortcuts: {
            for (final action in ShortcutAction.values)
              action: action.defaultShortcut,
          },
          onShortcutChanged: (_, _) {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Calculator already uses Ctrl+R; try to assign it to the screenshot
    // action as well.
    await tester.tap(find.text('Ctrl + Shift + S'));
    await tester.pumpAndSettle();

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.keyR);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(find.text('Already used by Calculator Window.'), findsOneWidget);
    final setButton = tester.widget<ElevatedButton>(
      find.byKey(const ValueKey('shortcut-set-button')),
    );
    expect(setButton.onPressed, isNull);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Set Shortcut'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
