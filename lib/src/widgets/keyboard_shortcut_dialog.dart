import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../shortcuts/keyboard_shortcut.dart';
import '../shortcuts/shortcut_action.dart';

/// Opens the central keyboard shortcut dialog.
Future<void> showKeyboardShortcutDialog(
  BuildContext context, {
  required Map<ShortcutAction, KeyboardShortcut> shortcuts,
  required void Function(ShortcutAction action, KeyboardShortcut shortcut)
  onShortcutChanged,
  List<ShortcutAction> actions = ShortcutAction.values,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => KeyboardShortcutDialog(
      shortcuts: shortcuts,
      actions: actions,
      onShortcutChanged: onShortcutChanged,
    ),
  );
}

/// Central dialog that lists every configurable global shortcut and lets the
/// user record a new key combination for each action.
class KeyboardShortcutDialog extends StatefulWidget {
  const KeyboardShortcutDialog({
    super.key,
    required this.shortcuts,
    required this.onShortcutChanged,
    this.actions = ShortcutAction.values,
  });

  /// Current shortcut for every action, keyed by action.
  final Map<ShortcutAction, KeyboardShortcut> shortcuts;

  /// Called after the user pressed Set in the capture popup.
  final void Function(ShortcutAction action, KeyboardShortcut shortcut)
  onShortcutChanged;

  /// Actions listed in the dialog, in display order.
  ///
  /// Actions that are not listed keep their shortcut for conflict checks but
  /// have no row, which hides shortcuts that cannot fire in the current
  /// configuration.
  final List<ShortcutAction> actions;

  @override
  State<KeyboardShortcutDialog> createState() => _KeyboardShortcutDialogState();
}

class _KeyboardShortcutDialogState extends State<KeyboardShortcutDialog> {
  late final Map<ShortcutAction, KeyboardShortcut> _shortcuts = {
    for (final action in ShortcutAction.values)
      action: widget.shortcuts[action] ?? action.defaultShortcut,
  };

  Future<void> _editShortcut(ShortcutAction action) async {
    final result = await showDialog<KeyboardShortcut>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ShortcutCaptureDialog(
        action: action,
        current: _shortcuts[action]!,
        otherShortcuts: {
          for (final other in widget.actions)
            if (other != action) other: _shortcuts[other]!,
        },
      ),
    );
    if (result == null || !mounted) return;
    setState(() => _shortcuts[action] = result);
    widget.onShortcutChanged(action, result);
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('keyboard-shortcut-dialog'),
        width: 560,
        constraints: BoxConstraints(maxHeight: screenSize.height - 96),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E).withValues(alpha: 0.97),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 20,
              spreadRadius: 5,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Click a shortcut to record a new key combination.',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                    const SizedBox(height: 16),
                    for (
                      var index = 0;
                      index < widget.actions.length;
                      index++
                    ) ...[
                      _buildActionRow(widget.actions[index]),
                      if (index < widget.actions.length - 1)
                        const SizedBox(height: 12),
                    ],
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('keyboard-shortcut-close-button'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: const BoxDecoration(
        color: Color(0xFF252525),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.keyboard, color: Colors.cyanAccent, size: 22),
          const SizedBox(width: 10),
          const Expanded(
            child: Text(
              'Keyboard Shortcuts',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 16,
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.close, color: Colors.white60, size: 20),
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(),
            onPressed: () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildActionRow(ShortcutAction action) {
    final shortcut = _shortcuts[action]!;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF252525),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              action.label,
              style: const TextStyle(color: Colors.white, fontSize: 14),
            ),
          ),
          const SizedBox(width: 16),
          OutlinedButton(
            key: ValueKey('shortcut-button-${action.name}'),
            onPressed: () => _editShortcut(action),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.cyanAccent,
              side: const BorderSide(color: Colors.white24),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Text(
              shortcut.label,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Small popup that records one key combination for [action].
class _ShortcutCaptureDialog extends StatefulWidget {
  const _ShortcutCaptureDialog({
    required this.action,
    required this.current,
    required this.otherShortcuts,
  });

  final ShortcutAction action;
  final KeyboardShortcut current;

  /// Shortcuts of the other listed actions; used to reject duplicate
  /// assignments. Shortcuts of hidden actions are not checked.
  final Map<ShortcutAction, KeyboardShortcut> otherShortcuts;

  @override
  State<_ShortcutCaptureDialog> createState() => _ShortcutCaptureDialogState();
}

class _ShortcutCaptureDialogState extends State<_ShortcutCaptureDialog> {
  final FocusNode _focusNode = FocusNode(debugLabel: 'shortcut-capture');
  KeyboardShortcut? _pending;
  String? _rejectedKeyLabel;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusNode.requestFocus();
    });
  }

  @override
  void dispose() {
    _focusNode.dispose();
    super.dispose();
  }

  ShortcutAction? get _conflictAction {
    final pending = _pending;
    if (pending == null) return null;
    for (final entry in widget.otherShortcuts.entries) {
      if (entry.value.id == pending.id) return entry.key;
    }
    return null;
  }

  bool get _canSet {
    final pending = _pending;
    return pending != null && pending.isValid && _conflictAction == null;
  }

  String get _statusText {
    final rejected = _rejectedKeyLabel;
    if (rejected != null) {
      return 'The key "$rejected" cannot be used for a shortcut.';
    }
    final pending = _pending;
    if (pending == null) {
      return 'Press the key combination now, e.g. Alt + Shift + C.';
    }
    if (!pending.isValid) {
      return 'Add Ctrl, Alt or Meta, or use an F-key.';
    }
    final conflict = _conflictAction;
    if (conflict != null) {
      return 'Already used by ${conflict.label}.';
    }
    return 'Ready to set.';
  }

  Color get _statusColor {
    if (_canSet) return Colors.greenAccent;
    if (_pending != null || _rejectedKeyLabel != null) {
      return Colors.orangeAccent;
    }
    return Colors.white54;
  }

  void _handleKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return;
    }
    if (KeyboardShortcut.isModifierKey(key)) return;
    final shortcut = KeyboardShortcut.fromKeyEvent(event);
    setState(() {
      if (shortcut == null) {
        _pending = null;
        _rejectedKeyLabel = KeyboardShortcut.displayKeyLabel(key);
      } else {
        _pending = shortcut;
        _rejectedKeyLabel = null;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pending = _pending;
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('shortcut-capture-dialog'),
        width: 400,
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: const Color(0xFF1E1E1E).withValues(alpha: 0.98),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.5),
              blurRadius: 20,
              spreadRadius: 5,
            ),
          ],
        ),
        child: KeyboardListener(
          focusNode: _focusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.keyboard, color: Colors.cyanAccent, size: 20),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Set Shortcut',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                '${widget.action.label} — current: ${widget.current.label}',
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              const SizedBox(height: 14),
              Image.asset(
                'assets/icons/keyboard.png',
                height: 130,
                fit: BoxFit.contain,
                errorBuilder: (_, _, _) => const SizedBox(height: 130),
              ),
              const SizedBox(height: 14),
              Container(
                height: 58,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                decoration: BoxDecoration(
                  color: const Color(0xFF252525),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _canSet ? Colors.greenAccent : Colors.white24,
                    width: 1.5,
                  ),
                ),
                child: Text(
                  pending?.label ?? 'Press a key combination…',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: pending != null ? Colors.white : Colors.white38,
                    fontFamily: 'monospace',
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                _statusText,
                style: TextStyle(color: _statusColor, fontSize: 12),
              ),
              const SizedBox(height: 4),
              const Text(
                'Esc cancels.',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  TextButton(
                    key: const ValueKey('shortcut-cancel-button'),
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Cancel'),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    key: const ValueKey('shortcut-set-button'),
                    onPressed: _canSet
                        ? () => Navigator.of(context).pop(_pending)
                        : null,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.cyan[800],
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 22,
                        vertical: 12,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: const Text(
                      'Set',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
