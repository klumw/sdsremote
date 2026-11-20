/// Configurable global shortcut that captures the visible diagram panel.
library;

import 'package:flutter/services.dart';

/// One selectable screenshot shortcut.
class ScreenshotShortcut {
  const ScreenshotShortcut({
    required this.id,
    required this.label,
    required this.key,
    this.control = false,
    this.shift = false,
    this.alt = false,
  });

  final String id;
  final String label;
  final LogicalKeyboardKey key;
  final bool control;
  final bool shift;
  final bool alt;

  /// The default Ctrl+Shift+S combination for the screenshot hotkey.
  static const ScreenshotShortcut defaultShortcut = ScreenshotShortcut(
    id: 'ctrl_shift_s',
    label: 'Ctrl+Shift+S',
    key: LogicalKeyboardKey.keyS,
    control: true,
    shift: true,
  );

  /// Selectable alternatives. Ctrl+Shift+S stays first because it is the
  /// default.
  static const List<ScreenshotShortcut> presets = [
    defaultShortcut,
    ScreenshotShortcut(
      id: 'ctrl_alt_s',
      label: 'Ctrl+Alt+S',
      key: LogicalKeyboardKey.keyS,
      control: true,
      alt: true,
    ),
    ScreenshotShortcut(
      id: 'ctrl_shift_p',
      label: 'Ctrl+Shift+P',
      key: LogicalKeyboardKey.keyP,
      control: true,
      shift: true,
    ),
    ScreenshotShortcut(id: 'f11', label: 'F11', key: LogicalKeyboardKey.f11),
  ];

  static ScreenshotShortcut fromPreference(String? value) {
    if (value == null || value.trim().isEmpty) return defaultShortcut;
    final normalized = value.trim().toLowerCase();
    for (final preset in presets) {
      if (preset.id == normalized || preset.label.toLowerCase() == normalized) {
        return preset;
      }
    }
    return defaultShortcut;
  }

  static ScreenshotShortcut byId(String id) => fromPreference(id);

  /// True when [event] is the key-down event of this shortcut with exactly
  /// the configured modifiers.
  bool matches(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != key) return false;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed != control) return false;
    if (keyboard.isShiftPressed != shift) return false;
    if (keyboard.isAltPressed != alt) return false;
    if (keyboard.isMetaPressed) return false;
    return true;
  }
}
