import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/pdf_report_store.dart';
import 'pdf_report_list_dialog.dart';

/// Uniform icon button that opens the saved PDF reports of one panel.
///
/// The button stays visible but disabled while no PDF report exists in the
/// panel's report directory. Saving or deleting reports updates the button
/// through [PdfReportStore.revisionOf].
class ReportViewerButton extends StatefulWidget {
  const ReportViewerButton({
    super.key,
    required this.category,
    this.store,
    this.onOpen,
  });

  /// Panel whose reports the button lists.
  final PdfReportCategory category;

  /// Optional store override, mainly for widget tests.
  final PdfReportStore? store;

  /// Optional opener override, mainly for widget tests.
  final Future<bool> Function(PdfReportFile file)? onOpen;

  @override
  State<ReportViewerButton> createState() => _ReportViewerButtonState();
}

class _ReportViewerButtonState extends State<ReportViewerButton> {
  late final PdfReportStore _store;
  late final ValueListenable<int> _revision;
  bool _hasReports = false;

  @override
  void initState() {
    super.initState();
    _store = widget.store ?? PdfReportStore(category: widget.category);
    _revision = PdfReportStore.revisionOf(widget.category);
    _revision.addListener(_refresh);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    _revision.removeListener(_refresh);
    super.dispose();
  }

  Future<void> _refresh() async {
    final files = await _store.list();
    if (!mounted) return;
    final hasReports = files.isNotEmpty;
    if (hasReports != _hasReports) {
      setState(() => _hasReports = hasReports);
    }
  }

  Future<void> _openReports() async {
    final files = await _store.list();
    if (!mounted) return;
    if (files.isEmpty) {
      if (_hasReports) setState(() => _hasReports = false);
      return;
    }
    if (!_hasReports) setState(() => _hasReports = true);
    await showDialog<void>(
      context: context,
      builder: (_) => PdfReportListDialog(
        files: files,
        store: _store,
        onOpen: widget.onOpen,
      ),
    );
    if (mounted) unawaited(_refresh());
  }

  @override
  Widget build(BuildContext context) {
    final enabled = _hasReports;
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF172A45),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(6),
      ),
      child: IconButton(
        key: ValueKey('view-reports-${widget.category.name}'),
        tooltip: 'View Reports',
        onPressed: enabled ? _openReports : null,
        icon: const Icon(Icons.picture_as_pdf_outlined, size: 20),
        color: Colors.white70,
        disabledColor: Colors.white24,
        padding: const EdgeInsets.all(4),
        constraints: const BoxConstraints(),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
