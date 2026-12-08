import 'package:flutter/material.dart';

import '../waveform/waveform_export.dart';

export '../waveform/waveform_export.dart' show WaveformExportRequest;

/// Dialog for exporting the current waveform in an external format.
class WaveformExportDialog extends StatefulWidget {
  /// Channels that have waveform data.
  final List<String> channels;

  /// WFSU sparsing factor of the current acquisition (1 = every sample).
  final int transferSparsing;

  /// Number of transferred samples per channel. Large full-memory records
  /// (millions of points) produce very large CSV files, so the dialog warns
  /// before the conversion starts.
  final int transferPoints;

  const WaveformExportDialog({
    super.key,
    required this.channels,
    this.transferSparsing = 1,
    this.transferPoints = 0,
  });

  @override
  State<WaveformExportDialog> createState() => _WaveformExportDialogState();
}

class _WaveformExportDialogState extends State<WaveformExportDialog> {
  WaveformExportFormat _format = WaveformExportFormat.ltspicePwl;
  late String _channel;
  late final TextEditingController _fileName;
  late final TextEditingController _threshold;
  bool _wrapPwl = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _channel = widget.channels.isEmpty ? 'ch1' : widget.channels.first;
    _fileName = TextEditingController(text: 'waveform_export');
    _threshold = TextEditingController(text: '2.5');
  }

  @override
  void dispose() {
    _fileName.dispose();
    _threshold.dispose();
    super.dispose();
  }

  void _submit() {
    final fileName = _fileName.text.trim();
    if (_format != WaveformExportFormat.clipboard && fileName.isEmpty) {
      setState(() => _error = 'Enter a file name.');
      return;
    }
    double threshold = 0;
    if (_format == WaveformExportFormat.vcd) {
      final parsed = double.tryParse(
        _threshold.text.trim().replaceAll(',', '.'),
      );
      if (parsed == null || !parsed.isFinite) {
        setState(() => _error = 'Enter a valid threshold voltage.');
        return;
      }
      threshold = parsed;
    }
    Navigator.pop(
      context,
      WaveformExportRequest(
        format: _format,
        channel: _channel,
        thresholdVolts: threshold,
        wrapPwl: _wrapPwl,
        fileName: fileName,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final needsFile = _format != WaveformExportFormat.clipboard;
    final needsChannel =
        _format == WaveformExportFormat.ltspicePwl ||
        _format == WaveformExportFormat.wav;

    return AlertDialog(
      backgroundColor: const Color(0xFF172A45),
      title: const Text(
        'Export Waveform',
        style: TextStyle(color: Colors.white),
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            DropdownButtonFormField<WaveformExportFormat>(
              initialValue: _format,
              isExpanded: true,
              dropdownColor: const Color(0xFF172A45),
              decoration: _decoration('Format'),
              items: [
                for (final format in WaveformExportFormat.values)
                  DropdownMenuItem(value: format, child: Text(_label(format))),
              ],
              onChanged: (value) {
                if (value == null) return;
                setState(() {
                  _format = value;
                  _error = null;
                });
              },
            ),
            if (needsChannel) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _channel,
                isExpanded: true,
                dropdownColor: const Color(0xFF172A45),
                decoration: _decoration('Channel'),
                items: [
                  for (final channel in widget.channels)
                    DropdownMenuItem(
                      value: channel,
                      child: Text(channel.toUpperCase()),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _channel = value);
                },
              ),
            ],
            if (_format == WaveformExportFormat.vcd) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _threshold,
                style: const TextStyle(color: Colors.white),
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                ),
                decoration: _decoration('High threshold (V)'),
              ),
            ],
            if (_format == WaveformExportFormat.waveformCsv) ...[
              const SizedBox(height: 8),
              Text(
                widget.transferSparsing > 1
                    ? 'Exports all transferred points. The scope sparsed the '
                          'transfer 1:${widget.transferSparsing}; samples '
                          'between them were not captured.'
                    : 'Exports all transferred points of the current '
                          'acquisition, one row per sample.',
                style: TextStyle(
                  color: widget.transferSparsing > 1
                      ? Colors.orangeAccent
                      : Colors.white54,
                  fontSize: 12,
                ),
              ),
              if (widget.transferPoints > 2000000) ...[
                const SizedBox(height: 6),
                Text(
                  'This full-memory record has '
                  '${(widget.transferPoints / 1000000).toStringAsFixed(1)} M '
                  'points per channel. The CSV can be several hundred '
                  'megabytes and take a while to write.',
                  style: const TextStyle(
                    color: Colors.orangeAccent,
                    fontSize: 12,
                  ),
                ),
              ],
            ],
            if (_format == WaveformExportFormat.ltspicePwl) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Checkbox(
                    value: _wrapPwl,
                    activeColor: Colors.cyanAccent,
                    onChanged: (value) =>
                        setState(() => _wrapPwl = value ?? false),
                  ),
                  const Text(
                    'Wrap in PWL(...) expression',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                ],
              ),
            ],
            if (needsFile) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _fileName,
                style: const TextStyle(color: Colors.white),
                decoration: _decoration('File name (without extension)'),
              ),
            ],
            if (_format == WaveformExportFormat.clipboard) ...[
              const SizedBox(height: 8),
              const Text(
                'Copies the measurement table of all acquired channels as '
                'tab-separated text.',
                style: TextStyle(color: Colors.white54, fontSize: 12),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: Text(
            _format == WaveformExportFormat.clipboard ? 'Copy' : 'Export',
          ),
        ),
      ],
    );
  }

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
    enabledBorder: const OutlineInputBorder(
      borderSide: BorderSide(color: Colors.white24),
    ),
    focusedBorder: const OutlineInputBorder(
      borderSide: BorderSide(color: Colors.cyanAccent),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
  );

  String _label(WaveformExportFormat format) => switch (format) {
    WaveformExportFormat.ltspicePwl => 'LTspice PWL',
    WaveformExportFormat.wav => 'WAV (16-bit PCM)',
    WaveformExportFormat.vcd => 'VCD',
    WaveformExportFormat.waveformCsv => 'CSV (full transferred record)',
    WaveformExportFormat.clipboard => 'Clipboard (TSV)',
  };
}
