import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_paths.dart';
import '../instrument/scpi_traffic.dart';
import 'section_frame.dart';

/// Query and write callbacks used by the SCPI console.
class ScpiConsoleTransport {
  const ScpiConsoleTransport({required this.query, required this.write});

  final Future<String> Function(String command) query;
  final Future<void> Function(String command) write;
}

/// Opens the expert SCPI console.
Future<void> showScpiConsoleDialog(
  BuildContext context, {
  required ScpiConsoleTransport transport,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => ScpiConsoleDialog(transport: transport),
  );
}

/// Expert console for direct SCPI commands with traffic capture.
///
/// Nothing in this dialog is called by the AI: commands are only sent after
/// the user typed them and enabled the expert switch.
class ScpiConsoleDialog extends StatefulWidget {
  const ScpiConsoleDialog({super.key, required this.transport});

  final ScpiConsoleTransport transport;

  @override
  State<ScpiConsoleDialog> createState() => _ScpiConsoleDialogState();
}

class _ScpiConsoleDialogState extends State<ScpiConsoleDialog> {
  final TextEditingController _commandController = TextEditingController();
  final FocusNode _commandFocus = FocusNode();
  final ScrollController _trafficScroll = ScrollController();
  final ScpiTrafficRecorder _recorder = ScpiTrafficRecorder.instance;
  final List<String> _history = <String>[];

  bool _expertEnabled = false;
  bool _busy = false;
  String? _status;
  Color _statusColor = Colors.white70;
  String? _lastResponse;

  @override
  void initState() {
    super.initState();
    _recorder.addListener(_onTrafficChanged);
  }

  @override
  void dispose() {
    _recorder.removeListener(_onTrafficChanged);
    _commandController.dispose();
    _commandFocus.dispose();
    _trafficScroll.dispose();
    super.dispose();
  }

  void _onTrafficChanged() {
    if (!mounted) return;
    setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_trafficScroll.hasClients) return;
      _trafficScroll.jumpTo(_trafficScroll.position.maxScrollExtent);
    });
  }

  Future<void> _send(String command) async {
    final trimmed = command.trim();
    if (trimmed.isEmpty || !_expertEnabled || _busy) return;
    if (_history.isEmpty || _history.last != trimmed) {
      _history.add(trimmed);
      if (_history.length > 50) _history.removeAt(0);
    }
    _commandController.clear();
    setState(() {
      _busy = true;
      _status = null;
      _lastResponse = null;
    });
    try {
      if (trimmed.endsWith('?')) {
        final response = await widget.transport.query(trimmed);
        if (!mounted) return;
        setState(() {
          _lastResponse = response;
          _status = 'Response received.';
          _statusColor = Colors.greenAccent;
        });
      } else {
        await widget.transport.write(trimmed);
        if (!mounted) return;
        setState(() {
          _status = 'Command sent.';
          _statusColor = Colors.greenAccent;
        });
      }
    } on Object catch (error) {
      ScpiTrafficRecorder.instance.recordError('$trimmed failed: $error');
      if (!mounted) return;
      setState(() {
        _status = 'Failed: $error';
        _statusColor = Colors.redAccent;
      });
    } finally {
      if (mounted) {
        setState(() => _busy = false);
        _commandFocus.requestFocus();
      }
    }
  }

  Future<void> _readErrorQueue() async {
    if (!_expertEnabled || _busy) return;
    setState(() {
      _busy = true;
      _status = 'Reading the error queue…';
      _statusColor = Colors.white70;
      _lastResponse = null;
    });
    final errors = <String>[];
    try {
      for (var attempt = 0; attempt < 32; attempt++) {
        final raw = (await widget.transport.query('SYST:ERR?')).trim();
        if (raw.isEmpty) break;
        final match = RegExp(r'^([+-]?\d+)').firstMatch(raw);
        final code = match == null ? null : int.tryParse(match.group(1)!);
        if (code == 0) break;
        errors.add(raw);
      }
      if (!mounted) return;
      setState(() {
        _status = errors.isEmpty
            ? 'Error queue is empty.'
            : 'Error queue (${errors.length}):\n${errors.join('\n')}';
        _statusColor = errors.isEmpty
            ? Colors.greenAccent
            : Colors.orangeAccent;
      });
    } on Object catch (error) {
      ScpiTrafficRecorder.instance.recordError(
        'Reading SYST:ERR? failed: $error',
      );
      if (!mounted) return;
      setState(() {
        _status = 'Reading the error queue failed: $error';
        _statusColor = Colors.redAccent;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveLog() async {
    try {
      final directory = await AppPaths.getOrCreateScpiLogDir();
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final stamp =
          '${now.year}${two(now.month)}${two(now.day)}_'
          '${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final file = await AppPaths.getUniqueFilePath(
        directory,
        'scpi_traffic_$stamp',
        'log',
      );
      await file.writeAsString(_recorder.buildLog());
      if (!mounted) return;
      setState(() {
        _status = 'Saved ${file.uri.pathSegments.last}.';
        _statusColor = Colors.greenAccent;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _status = 'Saving the traffic log failed: $error';
        _statusColor = Colors.redAccent;
      });
    }
  }

  void _clearTraffic() {
    _recorder.clear();
    setState(() {
      _status = 'Traffic capture cleared.';
      _statusColor = Colors.white70;
    });
  }

  void _useHistoryEntry(String command) {
    _commandController.text = command;
    _commandController.selection = TextSelection.collapsed(
      offset: command.length,
    );
    _commandFocus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final entries = _recorder.entries;
    return AlertDialog(
      insetPadding: const EdgeInsets.all(24),
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF475569)),
      ),
      title: Row(
        children: [
          const Icon(Icons.terminal, color: Colors.cyanAccent, size: 20),
          const SizedBox(width: 8),
          const Text(
            'SCPI Console',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.orangeAccent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: Colors.orangeAccent),
            ),
            child: const Text(
              'EXPERT MODE',
              style: TextStyle(
                color: Colors.orangeAccent,
                fontSize: 9,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
          ),
        ],
      ),
      content: SizedBox(
        width: 900,
        height: 600,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildWarning(),
            const SizedBox(height: 8),
            _buildToolbar(),
            const SizedBox(height: 8),
            Expanded(child: _buildTraffic(entries)),
            const SizedBox(height: 8),
            _buildCommandRow(),
            if (_lastResponse != null) ...[
              const SizedBox(height: 6),
              Container(
                constraints: const BoxConstraints(maxHeight: 90),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: const Color(0xFF172A45),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0xFF475569)),
                ),
                child: SingleChildScrollView(
                  child: Text(
                    _lastResponse!.isEmpty
                        ? '<empty response>'
                        : _lastResponse!,
                    key: const ValueKey('scpi-console-response'),
                    style: const TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: 11,
                      fontFamily: 'monospace',
                    ),
                  ),
                ),
              ),
            ],
            if (_status != null) ...[
              const SizedBox(height: 4),
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 72),
                child: SingleChildScrollView(
                  child: Text(
                    _status!,
                    key: const ValueKey('scpi-console-status'),
                    style: TextStyle(color: _statusColor, fontSize: 11),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: [
        TextButton(
          key: const ValueKey('scpi-console-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }

  Widget _buildWarning() {
    return Container(
      key: const ValueKey('scpi-console-warning'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: Colors.orangeAccent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.6)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.warning_amber_rounded,
            size: 18,
            color: Colors.orangeAccent,
          ),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Expert mode: commands are sent directly to the oscilloscope '
              'and can change settings, stop acquisitions or interfere with a '
              'running macro. Commands from AI answers are never executed '
              'automatically. Use only commands you understand.',
              style: TextStyle(
                color: Colors.orangeAccent,
                fontSize: 11,
                height: 1.3,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildToolbar() {
    return Row(
      children: [
        const Text(
          'Enable expert mode',
          style: TextStyle(color: Colors.white70, fontSize: 11),
        ),
        Transform.scale(
          scale: 0.7,
          child: Switch(
            key: const ValueKey('scpi-console-enable'),
            value: _expertEnabled,
            activeThumbColor: Colors.cyanAccent,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: _busy
                ? null
                : (value) => setState(() => _expertEnabled = value),
          ),
        ),
        const Spacer(),
        _consoleButton(
          key: const ValueKey('scpi-console-errors'),
          label: 'Read errors',
          icon: Icons.error_outline,
          onPressed: _busy || !_expertEnabled
              ? null
              : () => unawaited(_readErrorQueue()),
        ),
        const SizedBox(width: 4),
        _consoleButton(
          key: const ValueKey('scpi-console-save'),
          label: 'Save log',
          icon: Icons.save_alt,
          onPressed: _busy ? null : () => unawaited(_saveLog()),
        ),
        const SizedBox(width: 4),
        _consoleButton(
          key: const ValueKey('scpi-console-clear'),
          label: 'Clear',
          icon: Icons.delete_sweep,
          onPressed: _busy ? null : _clearTraffic,
        ),
      ],
    );
  }

  Widget _consoleButton({
    required Key key,
    required String label,
    required IconData icon,
    required VoidCallback? onPressed,
  }) {
    return TextButton.icon(
      key: key,
      onPressed: onPressed,
      icon: Icon(icon, size: 15),
      label: Text(label, style: const TextStyle(fontSize: 10)),
      style: TextButton.styleFrom(
        foregroundColor: Colors.white70,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 30),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        backgroundColor: const Color(0xFF172A45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: const BorderSide(color: Color(0xFF475569)),
        ),
      ),
    );
  }

  Widget _buildTraffic(List<ScpiTrafficEntry> entries) {
    return SectionFrame(
      title: 'Traffic (${entries.length})',
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFF091423),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF334155)),
        ),
        child: entries.isEmpty
            ? const Center(
                child: Text(
                  'No SCPI traffic captured yet.',
                  style: TextStyle(color: Colors.white38, fontSize: 12),
                ),
              )
            : ListView.builder(
                controller: _trafficScroll,
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: entries.length,
                itemBuilder: (context, index) => _buildEntry(entries[index]),
              ),
      ),
    );
  }

  Widget _buildEntry(ScpiTrafficEntry entry) {
    final color = switch (entry.direction) {
      ScpiTrafficDirection.sent => Colors.cyanAccent,
      ScpiTrafficDirection.received => Colors.white70,
      ScpiTrafficDirection.error => Colors.redAccent,
      ScpiTrafficDirection.info => Colors.white38,
    };
    final prefix = switch (entry.direction) {
      ScpiTrafficDirection.sent => '>>',
      ScpiTrafficDirection.received => '<<',
      ScpiTrafficDirection.error => '!!',
      ScpiTrafficDirection.info => '--',
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 76,
            child: Text(
              _formatTime(entry.timestamp),
              style: const TextStyle(
                color: Colors.white38,
                fontSize: 9,
                fontFamily: 'monospace',
              ),
            ),
          ),
          SizedBox(
            width: 18,
            child: Text(
              prefix,
              style: TextStyle(
                color: color,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                fontFamily: 'monospace',
              ),
            ),
          ),
          Expanded(
            child: Text(
              entry.text,
              maxLines: 6,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: color,
                fontSize: 11,
                fontFamily: 'monospace',
              ),
            ),
          ),
          if (entry.duration != null)
            Text(
              '${entry.duration!.inMilliseconds} ms',
              style: const TextStyle(color: Colors.white24, fontSize: 9),
            ),
        ],
      ),
    );
  }

  Widget _buildCommandRow() {
    return Row(
      children: [
        PopupMenuButton<String>(
          key: const ValueKey('scpi-console-history'),
          tooltip: 'Command history',
          enabled: _history.isNotEmpty && !_busy,
          onSelected: _useHistoryEntry,
          icon: const Icon(Icons.history, size: 18, color: Colors.white70),
          itemBuilder: (context) => <PopupMenuEntry<String>>[
            for (final command in _history.reversed.take(20))
              PopupMenuItem<String>(
                value: command,
                child: Text(
                  command,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
          ],
        ),
        Expanded(
          child: TextField(
            key: const ValueKey('scpi-console-input'),
            controller: _commandController,
            focusNode: _commandFocus,
            enabled: _expertEnabled && !_busy,
            onSubmitted: (value) => unawaited(_send(value)),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 13,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              isDense: true,
              hintText: _expertEnabled
                  ? 'Enter a SCPI command, e.g. *IDN? or C1:VDIV?'
                  : 'Enable expert mode to type a command',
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
              disabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: Colors.white12),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        FilledButton.icon(
          key: const ValueKey('scpi-console-send'),
          onPressed: _expertEnabled && !_busy
              ? () => unawaited(_send(_commandController.text))
              : null,
          icon: _busy
              ? const SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.send, size: 16),
          label: const Text('Send', style: TextStyle(fontSize: 12)),
          style: FilledButton.styleFrom(
            backgroundColor: const Color(0xFF172A45),
            foregroundColor: Colors.cyanAccent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(6),
              side: const BorderSide(color: Color(0xFF475569)),
            ),
          ),
        ),
      ],
    );
  }

  static String _formatTime(DateTime value) {
    String two(int number) => number.toString().padLeft(2, '0');
    String three(int number) => number.toString().padLeft(3, '0');
    return '${two(value.hour)}:${two(value.minute)}:${two(value.second)}.'
        '${three(value.millisecond)}';
  }
}
