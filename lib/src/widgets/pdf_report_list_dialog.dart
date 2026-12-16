import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/pdf_report_store.dart';

/// Lists saved PDF reports of one panel and lets the user open or delete them.
///
/// Mirrors `LabNoteFilePickerDialog`: rows are sorted newest first by the
/// store, a tap opens the report with the system PDF viewer and the delete
/// icon removes it after a confirmation dialog. The list updates in place, so
/// the dialog stays open while deleting.
class PdfReportListDialog extends StatefulWidget {
  const PdfReportListDialog({
    super.key,
    required this.files,
    required this.store,
    this.onOpen,
  });

  final List<PdfReportFile> files;
  final PdfReportStore store;

  /// Opens a report; defaults to [PdfReportStore.open]. Tests can inject a
  /// callback to avoid launching an external viewer.
  final Future<bool> Function(PdfReportFile file)? onOpen;

  @override
  State<PdfReportListDialog> createState() => _PdfReportListDialogState();
}

class _PdfReportListDialogState extends State<PdfReportListDialog> {
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm');

  late List<PdfReportFile> _files;
  String? _error;

  @override
  void initState() {
    super.initState();
    _files = List<PdfReportFile>.of(widget.files);
  }

  Future<void> _open(PdfReportFile file) async {
    final opener = widget.onOpen ?? widget.store.open;
    final opened = await opener(file);
    if (!mounted) return;
    if (opened) {
      Navigator.pop(context);
      return;
    }
    setState(
      () => _error = 'Could not open "${file.name}". No PDF viewer found.',
    );
  }

  Future<void> _delete(PdfReportFile file) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: Color(0xFF475569)),
        ),
        title: const Text(
          'Delete report?',
          style: TextStyle(color: Colors.white, fontSize: 18),
        ),
        content: Text(
          'Delete "${file.displayName}"? This cannot be undone.',
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        actions: [
          TextButton(
            key: const ValueKey('report-delete-cancel'),
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey('report-delete-confirm'),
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
    final title = widget.store.category?.reportTitle ?? 'Saved Reports';
    return SimpleDialog(
      title: Text(title),
      children: [
        if (_files.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 24, vertical: 12),
            child: Text('No saved reports found.'),
          )
        else
          for (final file in _files)
            SimpleDialogOption(
              key: ValueKey('report-open-${file.name}'),
              onPressed: () => _open(file),
              child: Row(
                children: [
                  const Icon(
                    Icons.picture_as_pdf_outlined,
                    size: 18,
                    color: Colors.white70,
                  ),
                  const SizedBox(width: 8),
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
                    key: ValueKey('report-delete-${file.name}'),
                    tooltip: 'Delete report',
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
