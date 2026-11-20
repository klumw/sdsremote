/// Actions that can be triggered through a configurable global shortcut.
library;

import 'package:flutter/services.dart';

import 'keyboard_shortcut.dart';

/// Central registry of every action that owns a global keyboard shortcut.
///
/// The id used in the preferences file is part of the persisted format and
/// must not change. [label] is shown in the keyboard shortcut dialog.
enum ShortcutAction {
  /// Opens or focuses the signal generator window.
  signalGenerator(
    preferenceKey: 'signal_generator_shortcut',
    label: 'Signal Generator Window',
    defaultShortcut: KeyboardShortcut(
      key: LogicalKeyboardKey.keyJ,
      control: true,
      shift: true,
    ),
  ),

  /// Opens or focuses the calculator window.
  calculator(
    preferenceKey: 'calculator_shortcut',
    label: 'Calculator Window',
    defaultShortcut: KeyboardShortcut(
      key: LogicalKeyboardKey.keyR,
      control: true,
    ),
  ),

  /// Captures the diagram currently shown.
  screenshot(
    preferenceKey: 'screenshot_shortcut',
    label: 'Screenshot Hotkey',
    defaultShortcut: KeyboardShortcut(
      key: LogicalKeyboardKey.keyS,
      control: true,
      shift: true,
    ),
  );

  const ShortcutAction({
    required this.preferenceKey,
    required this.label,
    required this.defaultShortcut,
  });

  /// Key used in `preferences/preferences.json`.
  final String preferenceKey;

  /// Action name shown on the left of the shortcut dialog row.
  final String label;

  /// Combination used until the user assigns a different one.
  final KeyboardShortcut defaultShortcut;
}
