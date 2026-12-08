import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../waveform/lab_note.dart';

/// Lists saved lab notes and returns the selected [LabNoteFile].
///
/// Each row also offers a delete icon that removes the note after a
/// confirmation dialog. The list updates in place, so the picker stays open
/// and the user can select another note afterwards.
class LabNoteFilePickerDialog extends StatefulWidget {
  const LabNoteFilePickerDialog({
    super.key,
    required this.files,
    required this.store,
  });

  final List<LabNoteFile> files;
  final LabNoteStore store;

  @override
  State<LabNoteFilePickerDialog> createState() =>
      _LabNoteFilePickerDialogState();
}

class _LabNoteFilePickerDialogState extends State<LabNoteFilePickerDialog> {
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm');

  late List<LabNoteFile> _files;
  String? _error;

  @override
  void initState() {
    super.initState();
    _files = List<LabNoteFile>.of(widget.files);
  }

  Future<void> _delete(LabNoteFile file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF475569)),
        ),
        title: const Text(
          'Delete lab note?',
          style: TextStyle(color: Colors.white, fontSize: 18),
        ),
        content: Text(
          'Delete "${file.displayName}"? This cannot be undone.',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        actions: [
          TextButton(
            key: const ValueKey('lab-note-delete-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('lab-note-delete-confirm'),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.store.delete(file);
      if (!mounted) return;
      setState(() {
        _files = [
          for (final entry in _files)
            if (entry.path != file.path) entry,
        ];
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'Delete failed: $e');
    }
  }

  @override
  Widget build(BuildContext context) {
    return SimpleDialog(
      title: const Text('Open Lab Note'),
      children: [
        if (_files.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Text('No saved lab notes found.'),
          )
        else
          for (final file in _files)
            SimpleDialogOption(
              key: ValueKey('lab-note-pick-${file.name}'),
              onPressed: () => Navigator.pop(context, file),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      file.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    _dateFormat.format(file.modified),
                    style: const TextStyle(fontSize: 11, color: Colors.white54),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: ValueKey('lab-note-delete-${file.name}'),
                    tooltip: 'Delete lab note',
                    onPressed: () => _delete(file),
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    color: Colors.white54,
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 11),
            ),
          ),
      ],
    );
  }
}
