import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';

import '../waveform/lab_note.dart';
import 'lab_note_file_picker_dialog.dart';

/// Current editor content, reported while the user types, loads or clears.
typedef LabNoteDraft = ({String name, String text});

/// Opens the Markdown editor for the lab note of the current measurement.
///
/// The dialog is not dismissible by tapping outside; [Close] applies the
/// current text and returns it. [onChanged] reports every edit, load and
/// clear while the dialog is open; [onSaved] reports the content after a
/// successful save or load. [initialSavedText] is the content last saved to
/// or loaded from a file; when omitted, [initialText] is treated as saved.
Future<({String name, String text})?> showLabNoteDialog(
  BuildContext context, {
  required String initialName,
  required String initialText,
  String? initialSavedText,
  LabNoteStore? store,
  ValueChanged<LabNoteDraft>? onChanged,
  ValueChanged<LabNoteDraft>? onSaved,
}) {
  return showDialog<({String name, String text})>(
    context: context,
    barrierDismissible: false,
    builder: (_) => LabNoteDialog(
      initialName: initialName,
      initialText: initialText,
      initialSavedText: initialSavedText,
      store: store ?? LabNoteStore(),
      onChanged: onChanged,
      onSaved: onSaved,
    ),
  );
}

/// Markdown lab-note editor with preview, save and load.
class LabNoteDialog extends StatefulWidget {
  const LabNoteDialog({
    super.key,
    required this.initialName,
    required this.initialText,
    required this.store,
    this.initialSavedText,
    this.onChanged,
    this.onSaved,
  });

  final String initialName;
  final String initialText;
  final String? initialSavedText;
  final LabNoteStore store;

  /// Reports the current editor state after every change.
  final ValueChanged<LabNoteDraft>? onChanged;

  /// Reports the persisted state after a successful save or load.
  final ValueChanged<LabNoteDraft>? onSaved;

  @override
  State<LabNoteDialog> createState() => _LabNoteDialogState();
}

class _LabNoteDialogState extends State<LabNoteDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _textController;
  late String _savedText;
  bool _preview = false;
  bool _busy = false;
  String? _status;
  bool _statusIsError = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName);
    _textController = TextEditingController(text: widget.initialText);
    _savedText = widget.initialSavedText ?? widget.initialText;
  }

  /// Whether the editor contains non-empty text that differs from the last
  /// saved or loaded content.
  bool get _hasUnsavedChanges =>
      _textController.text.trim().isNotEmpty &&
      _textController.text != _savedText;

  @override
  void dispose() {
    _nameController.dispose();
    _textController.dispose();
    super.dispose();
  }

  void _setStatus(String message, {bool isError = false}) {
    setState(() {
      _status = message;
      _statusIsError = isError;
    });
  }

  /// Reports the current editor state to the owning page.
  void _notifyChanged() {
    widget.onChanged?.call((
      name: _nameController.text,
      text: _textController.text,
    ));
  }

  /// Handles an edit of the name or text fields.
  void _handleEdited() {
    setState(() {
      _status = null;
      _statusIsError = false;
    });
    _notifyChanged();
  }

  Future<void> _save() async {
    final text = _textController.text;
    if (text.trim().isEmpty) {
      _setStatus('The note is empty; nothing was saved.', isError: true);
      return;
    }
    setState(() => _busy = true);
    try {
      final file = await widget.store.save(
        name: _nameController.text,
        text: text,
      );
      if (!mounted) return;
      final name = file.uri.pathSegments.last;
      _nameController.text = LabNoteFile(
        path: file.path,
        name: name,
        modified: DateTime.now(),
      ).displayName;
      _savedText = text;
      _notifyChanged();
      widget.onSaved?.call((name: _nameController.text, text: text));
      _setStatus('Saved $name');
    } catch (e) {
      if (!mounted) return;
      _setStatus('Save failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() async {
    setState(() => _busy = true);
    try {
      final files = await widget.store.list();
      if (!mounted) return;
      if (files.isEmpty) {
        _setStatus('No saved lab notes found.', isError: true);
        return;
      }
      final selected = await showDialog<LabNoteFile>(
        context: context,
        builder: (_) =>
            LabNoteFilePickerDialog(files: files, store: widget.store),
      );
      if (selected == null || !mounted) return;
      final text = await widget.store.read(selected);
      if (!mounted) return;
      _nameController.text = selected.displayName;
      _textController.text = text;
      _savedText = text;
      _notifyChanged();
      widget.onSaved?.call((name: _nameController.text, text: text));
      _setStatus('Loaded ${selected.name}');
    } catch (e) {
      if (!mounted) return;
      _setStatus('Load failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clear() {
    _nameController.clear();
    _textController.clear();
    setState(() {
      _status = null;
      _statusIsError = false;
    });
    _notifyChanged();
  }

  void _close() {
    Navigator.of(
      context,
    ).pop((name: _nameController.text.trim(), text: _textController.text));
  }

  @override
  Widget build(BuildContext context) {
    final hasContent = _textController.text.trim().isNotEmpty;
    return AlertDialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF475569)),
      ),
      title: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                const Text(
                  'Lab Notes',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (_hasUnsavedChanges) ...[
                  const SizedBox(width: 8),
                  const Text(
                    'Unsaved changes',
                    key: ValueKey('lab-note-unsaved'),
                    style: TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const Text(
            'Preview',
            style: TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(width: 6),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              key: const ValueKey('lab-note-preview'),
              value: _preview,
              onChanged: (value) => setState(() => _preview = value),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 640,
        height: 430,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Text(
                  'File name',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _field(
                    controller: _nameController,
                    key: const ValueKey('lab-note-name'),
                    hint: LabNoteStore.defaultBaseName,
                    onChanged: (_) => _handleEdited(),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  '.md',
                  style: TextStyle(color: Colors.white38, fontSize: 11),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _preview
                  ? _buildPreview()
                  : _field(
                      controller: _textController,
                      key: const ValueKey('lab-note-text'),
                      hint:
                          '# Measurement\n\n'
                          'Describe the setup, the signal and what you observed.',
                      expands: true,
                      maxLines: null,
                      onChanged: (_) => _handleEdited(),
                    ),
            ),
            if (_status != null) ...[
              const SizedBox(height: 8),
              Text(
                _status!,
                style: TextStyle(
                  color: _statusIsError ? Colors.redAccent : Colors.greenAccent,
                  fontSize: 11,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        _actionButton(
          key: const ValueKey('lab-note-load'),
          label: 'Load...',
          onPressed: _busy ? null : _load,
        ),
        _actionButton(
          key: const ValueKey('lab-note-save'),
          label: 'Save',
          onPressed: _busy || !hasContent ? null : _save,
        ),
        _actionButton(
          key: const ValueKey('lab-note-clear'),
          label: 'Clear',
          onPressed: _busy || (!hasContent && _nameController.text.isEmpty)
              ? null
              : _clear,
        ),
        FilledButton(
          key: const ValueKey('lab-note-close'),
          onPressed: _busy ? null : _close,
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildPreview() {
    final sheet = MarkdownStyleSheet.fromTheme(Theme.of(context)).copyWith(
      p: const TextStyle(color: Colors.white70, fontSize: 12),
      h1: const TextStyle(
        color: Colors.white,
        fontSize: 18,
        fontWeight: FontWeight.bold,
      ),
      h2: const TextStyle(
        color: Colors.white,
        fontSize: 16,
        fontWeight: FontWeight.bold,
      ),
      h3: const TextStyle(
        color: Colors.white,
        fontSize: 14,
        fontWeight: FontWeight.bold,
      ),
      listBullet: const TextStyle(color: Colors.white70, fontSize: 12),
      code: const TextStyle(
        color: Colors.cyanAccent,
        fontFamily: 'monospace',
        fontSize: 11,
      ),
      a: const TextStyle(color: Colors.cyanAccent),
      blockquote: const TextStyle(color: Colors.white54, fontSize: 12),
      blockquoteDecoration: const BoxDecoration(
        border: Border(left: BorderSide(color: Color(0xFF475569), width: 3)),
      ),
      codeblockDecoration: BoxDecoration(
        color: const Color(0xFF172A45),
        borderRadius: BorderRadius.circular(6),
      ),
    );
    return Container(
      key: const ValueKey('lab-note-preview-body'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF475569)),
      ),
      child: SingleChildScrollView(
        child: MarkdownBody(
          data: _textController.text,
          selectable: true,
          styleSheet: sheet,
        ),
      ),
    );
  }

  Widget _field({
    required TextEditingController controller,
    required Key key,
    required String hint,
    required ValueChanged<String> onChanged,
    bool expands = false,
    int? maxLines = 1,
  }) {
    return TextField(
      key: key,
      controller: controller,
      expands: expands,
      maxLines: expands ? null : maxLines,
      minLines: expands ? null : 1,
      textAlignVertical: expands
          ? TextAlignVertical.top
          : TextAlignVertical.center,
      style: TextStyle(
        color: Colors.white,
        fontSize: expands ? 13 : 12,
        fontFamily: expands ? 'monospace' : null,
      ),
      onChanged: onChanged,
      decoration: InputDecoration(
        isDense: true,
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white30, fontSize: 11),
        filled: true,
        fillColor: const Color(0xFF172A45),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 10,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: Color(0xFF475569)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: Color(0xFF475569)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: Colors.cyanAccent),
        ),
      ),
    );
  }

  Widget _actionButton({
    required Key key,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return TextButton(
      key: key,
      onPressed: onPressed,
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70,
        backgroundColor: const Color(0xFF172A45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: Color(0xFF475569)),
        ),
      ),
      child: Text(label),
    );
  }
}
