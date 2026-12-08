import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../app/app_theme.dart';
import '../waveform/clock_detection.dart';
import '../waveform/waveform_history.dart';

/// Callback that writes one capture to CSV and returns a user-facing message.
typedef WaveformHistoryExport =
    Future<String> Function(WaveformHistoryEntry entry);

/// Browser for the in-memory waveform history.
///
/// The dialog returns the id of the capture the user wants to display, or
/// null when it is closed without a selection. Export and delete actions are
/// handled inside the dialog; the export itself is delegated to the home page
/// because it writes files and may ask for confirmation first.
class WaveformHistoryDialog extends StatefulWidget {
  const WaveformHistoryDialog({
    super.key,
    required this.history,
    required this.onExport,
    this.activeEntryId,
  });

  final WaveformHistoryController history;
  final WaveformHistoryExport onExport;

  /// Capture currently shown in playback mode, highlighted in the list.
  final int? activeEntryId;

  @override
  State<WaveformHistoryDialog> createState() => _WaveformHistoryDialogState();
}

class _WaveformHistoryDialogState extends State<WaveformHistoryDialog> {
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  int? _exportingEntryId;
  String? _message;
  bool _messageIsError = false;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF172A45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: AppColors.border, width: 1.2),
      ),
      child: SizedBox(
        width: 780,
        height: 600,
        child: ListenableBuilder(
          listenable: widget.history,
          builder: (context, _) {
            final entries = widget.history.entries;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildHeader(entries.length),
                const Divider(color: Color(0xFF475569), height: 1),
                Expanded(
                  child: entries.isEmpty
                      ? _buildEmptyState()
                      : ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          itemCount: entries.length,
                          itemBuilder: (context, index) =>
                              _buildEntryRow(entries[index], index: index),
                        ),
                ),
                if (_message != null) ...[
                  const Divider(color: Color(0xFF475569), height: 1),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                    child: Text(
                      _message!,
                      style: TextStyle(
                        color: _messageIsError
                            ? Colors.redAccent
                            : Colors.greenAccent,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
                const Divider(color: Color(0xFF475569), height: 1),
                _buildFooter(entries.isNotEmpty),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildHeader(int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
      child: Row(
        children: [
          const Icon(Icons.history, color: Colors.cyanAccent, size: 24),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Waveform History',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _summary(count),
                  style: const TextStyle(color: Colors.white54, fontSize: 12),
                ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('history-close'),
            icon: const Icon(Icons.close, color: Colors.white70),
            tooltip: 'Close',
            onPressed: () => Navigator.pop(context),
          ),
        ],
      ),
    );
  }

  String _summary(int count) {
    if (count == 0) return 'No captures are stored.';
    final captures = count == 1 ? '1 capture' : '$count captures';
    return '$captures · ${_formatBytes(widget.history.totalBytes)} · '
        'keeps the newest ${widget.history.maxEntries} captures up to '
        '${_formatBytes(widget.history.maxBytes)}';
  }

  Widget _buildEmptyState() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.history_toggle_off, color: Colors.white24, size: 48),
          const SizedBox(height: 12),
          const Text(
            'No waveform captures yet.',
            style: TextStyle(color: Colors.white70, fontSize: 14),
          ),
          const SizedBox(height: 4),
          const Text(
            'Acquire a waveform with the Waveform button to fill the history.',
            style: TextStyle(color: Colors.white38, fontSize: 12),
          ),
        ],
      ),
    );
  }

  Widget _buildEntryRow(WaveformHistoryEntry entry, {required int index}) {
    final active = entry.id == widget.activeEntryId;
    final exporting = entry.id == _exportingEntryId;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF1E3A8A) : const Color(0xFF12233D),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: active ? Colors.amberAccent : const Color(0xFF334155),
          width: active ? 1.2 : 0.8,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Row(
          children: [
            Container(
              width: 4,
              height: 44,
              decoration: BoxDecoration(
                color: entry.fullMemory
                    ? Colors.amberAccent
                    : Colors.cyanAccent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Text(
                        _dateFormat.format(entry.capturedAt),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(width: 8),
                      _chip(
                        entry.sourceLabel,
                        entry.fullMemory
                            ? Colors.amberAccent
                            : Colors.cyanAccent,
                      ),
                      if (active) ...[
                        const SizedBox(width: 6),
                        _chip('Playing', Colors.amberAccent),
                      ],
                      const Spacer(),
                      Text(
                        '${index + 1} of ${widget.history.count}',
                        style: const TextStyle(
                          color: Colors.white38,
                          fontSize: 11,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _entryDetails(entry),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                ],
              ),
            ),
            IconButton(
              key: ValueKey('history-show-${entry.id}'),
              icon: const Icon(Icons.play_arrow, size: 20),
              color: Colors.cyanAccent,
              tooltip: 'Show this capture in the chart',
              onPressed: () => Navigator.pop(context, entry.id),
            ),
            IconButton(
              key: ValueKey('history-export-${entry.id}'),
              icon: exporting
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.file_download_outlined, size: 20),
              color: Colors.white70,
              tooltip: 'Export this capture as CSV',
              onPressed: exporting ? null : () => _export(entry),
            ),
            IconButton(
              key: ValueKey('history-delete-${entry.id}'),
              icon: const Icon(Icons.delete_outline, size: 20),
              color: Colors.redAccent,
              tooltip: 'Delete this capture from the history',
              onPressed: () => widget.history.remove(entry.id),
            ),
          ],
        ),
      ),
    );
  }

  String _entryDetails(WaveformHistoryEntry entry) {
    final parts = <String>[];
    final channels = entry.activeChannels;
    if (channels.isNotEmpty) {
      parts.add(channels.map((channel) => 'CH$channel').join(', '));
    }
    final points = NumberFormat.decimalPattern().format(
      entry.maxTransferredPoints,
    );
    parts.add('$points pts');
    parts.add(formatTimebase(entry.params.timebase));
    final measurement =
        entry.measurementsCh1 ??
        entry.measurementsCh2 ??
        entry.measurementsCh3 ??
        entry.measurementsCh4;
    if (measurement != null) {
      final values = <String>[];
      if (measurement.frequencyHz != null) {
        values.add(_formatHz(measurement.frequencyHz!));
      }
      if (measurement.vPp != null) {
        values.add('${_formatVolts(measurement.vPp!)} Vpp');
      }
      if (values.isNotEmpty) {
        parts.add('${measurement.channel.toUpperCase()} ${values.join(' · ')}');
      }
    }
    parts.add(_formatBytes(entry.memoryBytes));
    return parts.join(' · ');
  }

  Widget _buildFooter(bool hasEntries) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: Row(
        children: [
          if (hasEntries)
            TextButton.icon(
              key: const ValueKey('history-clear-all'),
              onPressed: _confirmClear,
              icon: const Icon(Icons.delete_sweep_outlined, size: 18),
              label: const Text('Clear all'),
              style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            ),
          const Spacer(),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Future<void> _confirmClear() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF172A45),
        title: const Text(
          'Clear waveform history?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'All ${widget.history.count} captures are removed from memory. '
          'CSV files that were already saved are not deleted.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            key: const ValueKey('history-clear-confirm'),
            onPressed: () => Navigator.pop(context, true),
            style: TextButton.styleFrom(foregroundColor: Colors.redAccent),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      widget.history.clear();
    }
  }

  Future<void> _export(WaveformHistoryEntry entry) async {
    setState(() {
      _exportingEntryId = entry.id;
      _message = null;
    });
    try {
      final message = await widget.onExport(entry);
      if (!mounted) return;
      setState(() {
        _message = message;
        _messageIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _message = 'Export failed: $e';
        _messageIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _exportingEntryId = null);
      }
    }
  }

  Widget _chip(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 10,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  String _formatBytes(int bytes) {
    const int kib = 1024;
    const int mib = 1024 * 1024;
    const int gib = 1024 * 1024 * 1024;
    if (bytes >= gib) return '${(bytes / gib).toStringAsFixed(1)} GB';
    if (bytes >= mib) return '${(bytes / mib).toStringAsFixed(1)} MB';
    if (bytes >= kib) return '${(bytes / kib).toStringAsFixed(0)} KB';
    return '$bytes B';
  }

  String _formatHz(double hertz) {
    if (hertz >= 1e6) return '${_trim(hertz / 1e6)} MHz';
    if (hertz >= 1e3) return '${_trim(hertz / 1e3)} kHz';
    return '${_trim(hertz)} Hz';
  }

  String _trim(double value) {
    if (value >= 100) return value.toStringAsFixed(1);
    if (value >= 10) return value.toStringAsFixed(2);
    return value.toStringAsFixed(3);
  }

  String _formatVolts(double value) {
    if (value.abs() >= 100) return value.toStringAsFixed(1);
    if (value.abs() >= 10) return value.toStringAsFixed(2);
    return value.toStringAsFixed(3);
  }
}
