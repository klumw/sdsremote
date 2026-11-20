/// Configurable global keyboard shortcuts shared by every action that can be
/// triggered while the application is running.
library;

import 'package:flutter/services.dart';

/// One global shortcut: a non-modifier key plus the modifiers that must be
/// held with it.
///
/// Shortcuts are persisted as canonical strings such as `ctrl+shift+j`.
/// Legacy preference values written by the former per-feature shortcut
/// classes (`ctrl_shift_j`, `f11`, ...) are still parsed.
class KeyboardShortcut {
  const KeyboardShortcut({
    required this.key,
    this.control = false,
    this.shift = false,
    this.alt = false,
    this.meta = false,
  });

  /// The non-modifier key of the combination.
  final LogicalKeyboardKey key;

  final bool control;
  final bool shift;
  final bool alt;
  final bool meta;

  /// Canonical, preference-safe encoding, e.g. `ctrl+shift+j`.
  String get id {
    final token = _keyTokens[key.keyId];
    final parts = <String>[
      if (control) 'ctrl',
      if (shift) 'shift',
      if (alt) 'alt',
      if (meta) 'meta',
      token ?? 'key${key.keyId}',
    ];
    return parts.join('+');
  }

  /// Human-readable label, e.g. `Ctrl + Shift + J`.
  String get label {
    final parts = <String>[
      if (control) 'Ctrl',
      if (shift) 'Shift',
      if (alt) 'Alt',
      if (meta) 'Meta',
      displayKeyLabel(key),
    ];
    return parts.join(' + ');
  }

  /// Whether the key belongs to the supported shortcut catalog.
  bool get isSupported => _keyTokens.containsKey(key.keyId);

  /// Whether this combination may be assigned as a global shortcut.
  ///
  /// A plain letter, digit or punctuation key would fire while the user types,
  /// so it requires Ctrl, Alt or Meta. Function keys are allowed on their own.
  bool get isValid {
    if (!isSupported) return false;
    if (control || alt || meta) return true;
    return _functionKeyIds.contains(key.keyId);
  }

  /// True when [event] is the key-down event of this shortcut with exactly
  /// the configured modifiers.
  bool matches(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    if (event.logicalKey != key) return false;
    final keyboard = HardwareKeyboard.instance;
    if (keyboard.isControlPressed != control) return false;
    if (keyboard.isShiftPressed != shift) return false;
    if (keyboard.isAltPressed != alt) return false;
    if (keyboard.isMetaPressed != meta) return false;
    return true;
  }

  /// Builds a shortcut from the key event currently being recorded.
  ///
  /// Returns null when [event] is not a key-down event, when only a modifier
  /// was pressed, or when the key is not part of the supported catalog.
  static KeyboardShortcut? fromKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return null;
    final key = event.logicalKey;
    if (isModifierKey(key) || !_keyTokens.containsKey(key.keyId)) return null;
    final keyboard = HardwareKeyboard.instance;
    return KeyboardShortcut(
      key: key,
      control: keyboard.isControlPressed,
      shift: keyboard.isShiftPressed,
      alt: keyboard.isAltPressed,
      meta: keyboard.isMetaPressed,
    );
  }

  /// Parses a canonical id (`ctrl+shift+j`), a legacy underscore id
  /// (`ctrl_shift_j`) or a display label (`Ctrl + Shift + J`).
  ///
  /// Returns null for unknown keys and malformed values.
  static KeyboardShortcut? tryParse(String? value) {
    if (value == null) return null;
    final normalized = value.trim().toLowerCase();
    if (normalized.isEmpty) return null;

    final rawTokens = normalized.contains('+')
        ? normalized.split('+')
        : normalized.split('_');
    var control = false;
    var shift = false;
    var alt = false;
    var meta = false;
    LogicalKeyboardKey? key;
    for (final rawToken in rawTokens) {
      final token = rawToken.trim();
      if (token.isEmpty) continue;
      switch (token) {
        case 'ctrl' || 'control':
          control = true;
        case 'shift':
          shift = true;
        case 'alt' || 'option':
          alt = true;
        case 'meta' || 'win' || 'cmd' || 'super':
          meta = true;
        default:
          final resolved = _resolveKeyToken(token);
          if (key != null || resolved == null) return null;
          key = resolved;
      }
    }
    if (key == null) return null;
    return KeyboardShortcut(
      key: key,
      control: control,
      shift: shift,
      alt: alt,
      meta: meta,
    );
  }

  /// Restores a shortcut from a preference value, falling back to [fallback]
  /// when the stored value is missing, malformed or not assignable.
  static KeyboardShortcut fromPreference(
    String? value, {
    required KeyboardShortcut fallback,
  }) {
    final shortcut = tryParse(value);
    return shortcut != null && shortcut.isValid ? shortcut : fallback;
  }

  /// True for Ctrl, Shift, Alt and Meta keys, including their left/right
  /// variants.
  static bool isModifierKey(LogicalKeyboardKey key) =>
      _modifierKeys.contains(key);

  /// Human-readable name of [key] for display and the capture popup.
  static String displayKeyLabel(LogicalKeyboardKey key) {
    final label = key.keyLabel;
    if (label.isNotEmpty) return label;
    return _keyTokens[key.keyId]?.toUpperCase() ?? 'Key ${key.keyId}';
  }

  static LogicalKeyboardKey? _resolveKeyToken(String token) {
    final canonical = _tokenAliases[token] ?? token;
    return _shortcutKeys[canonical];
  }
}

/// Supported non-modifier keys and their canonical preference tokens.
final Map<int, String> _keyTokens = <int, String>{
  for (var code = 0x61; code <= 0x7a; code++) code: String.fromCharCode(code),
  for (var code = 0x30; code <= 0x39; code++) code: String.fromCharCode(code),
  LogicalKeyboardKey.f1.keyId: 'f1',
  LogicalKeyboardKey.f2.keyId: 'f2',
  LogicalKeyboardKey.f3.keyId: 'f3',
  LogicalKeyboardKey.f4.keyId: 'f4',
  LogicalKeyboardKey.f5.keyId: 'f5',
  LogicalKeyboardKey.f6.keyId: 'f6',
  LogicalKeyboardKey.f7.keyId: 'f7',
  LogicalKeyboardKey.f8.keyId: 'f8',
  LogicalKeyboardKey.f9.keyId: 'f9',
  LogicalKeyboardKey.f10.keyId: 'f10',
  LogicalKeyboardKey.f11.keyId: 'f11',
  LogicalKeyboardKey.f12.keyId: 'f12',
  LogicalKeyboardKey.arrowUp.keyId: 'arrowup',
  LogicalKeyboardKey.arrowDown.keyId: 'arrowdown',
  LogicalKeyboardKey.arrowLeft.keyId: 'arrowleft',
  LogicalKeyboardKey.arrowRight.keyId: 'arrowright',
  LogicalKeyboardKey.home.keyId: 'home',
  LogicalKeyboardKey.end.keyId: 'end',
  LogicalKeyboardKey.pageUp.keyId: 'pageup',
  LogicalKeyboardKey.pageDown.keyId: 'pagedown',
  LogicalKeyboardKey.insert.keyId: 'insert',
  LogicalKeyboardKey.delete.keyId: 'delete',
  LogicalKeyboardKey.space.keyId: 'space',
  LogicalKeyboardKey.enter.keyId: 'enter',
  LogicalKeyboardKey.tab.keyId: 'tab',
  LogicalKeyboardKey.backspace.keyId: 'backspace',
  LogicalKeyboardKey.minus.keyId: 'minus',
  LogicalKeyboardKey.equal.keyId: 'equal',
  LogicalKeyboardKey.comma.keyId: 'comma',
  LogicalKeyboardKey.period.keyId: 'period',
  LogicalKeyboardKey.slash.keyId: 'slash',
  LogicalKeyboardKey.semicolon.keyId: 'semicolon',
  LogicalKeyboardKey.quote.keyId: 'quote',
  LogicalKeyboardKey.backquote.keyId: 'backquote',
  LogicalKeyboardKey.bracketLeft.keyId: 'bracketleft',
  LogicalKeyboardKey.bracketRight.keyId: 'bracketright',
  LogicalKeyboardKey.backslash.keyId: 'backslash',
};

/// Reverse lookup from a canonical token to the logical key.
final Map<String, LogicalKeyboardKey> _shortcutKeys =
    <String, LogicalKeyboardKey>{
      for (final entry in _keyTokens.entries)
        entry.value: LogicalKeyboardKey(entry.key),
    };

/// Friendly spellings accepted while parsing stored values and labels.
const Map<String, String> _tokenAliases = <String, String>{
  'return': 'enter',
  'del': 'delete',
  'ins': 'insert',
  'pgup': 'pageup',
  'pgdn': 'pagedown',
  'spacebar': 'space',
  'up': 'arrowup',
  'down': 'arrowdown',
  'left': 'arrowleft',
  'right': 'arrowright',
};

final Set<LogicalKeyboardKey> _modifierKeys = <LogicalKeyboardKey>{
  LogicalKeyboardKey.control,
  LogicalKeyboardKey.controlLeft,
  LogicalKeyboardKey.controlRight,
  LogicalKeyboardKey.shift,
  LogicalKeyboardKey.shiftLeft,
  LogicalKeyboardKey.shiftRight,
  LogicalKeyboardKey.alt,
  LogicalKeyboardKey.altLeft,
  LogicalKeyboardKey.altRight,
  LogicalKeyboardKey.meta,
  LogicalKeyboardKey.metaLeft,
  LogicalKeyboardKey.metaRight,
};

final Set<int> _functionKeyIds = <int>{
  for (var f = 1; f <= 12; f++) _shortcutKeys['f$f']?.keyId ?? -1,
};
