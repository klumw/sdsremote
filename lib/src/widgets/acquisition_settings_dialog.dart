import 'package:flutter/material.dart';

import '../instrument/acquisition_settings.dart';
import '../instrument/acquisition_settings_driver.dart';

/// Opens the native acquisition-settings dialog.
///
/// Returns the last snapshot shown in the dialog so the caller can refresh a
/// compact summary. [fullMemoryTransfer] is the app-side switch for explicit
/// waveform captures; changing it calls [onFullMemoryTransferChanged].
Future<AcquisitionSnapshot?> showAcquisitionSettingsDialog(
  BuildContext context, {
  required AcquisitionSettingsGateway gateway,
  bool fullMemoryTransfer = false,
  ValueChanged<bool>? onFullMemoryTransferChanged,
}) {
  return showDialog<AcquisitionSnapshot>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AcquisitionSettingsDialog(
      gateway: gateway,
      fullMemoryTransfer: fullMemoryTransfer,
      onFullMemoryTransferChanged: onFullMemoryTransferChanged,
    ),
  );
}

/// Dialog for mode, average count, memory depth, interpolation and the
/// app-side full-memory transfer.
class AcquisitionSettingsDialog extends StatefulWidget {
  const AcquisitionSettingsDialog({
    super.key,
    required this.gateway,
    this.fullMemoryTransfer = false,
    this.onFullMemoryTransferChanged,
  });

  final AcquisitionSettingsGateway gateway;

  /// Current state of the app-side full-memory transfer switch.
  final bool fullMemoryTransfer;

  /// Applies a changed full-memory switch. Null hides the switch.
  final ValueChanged<bool>? onFullMemoryTransferChanged;

  @override
  State<AcquisitionSettingsDialog> createState() =>
      _AcquisitionSettingsDialogState();
}

class _AcquisitionSettingsDialogState extends State<AcquisitionSettingsDialog> {
  bool _loading = true;
  bool _applying = false;
  String? _loadError;
  String? _message;
  Color _messageColor = Colors.greenAccent;
  AcquisitionSnapshot? _snapshot;

  AcquisitionMode _mode = AcquisitionMode.sampling;
  int _averageCount = 16;
  String _memoryDepth = '1.4M';
  AcquisitionInterpolation _interpolation = AcquisitionInterpolation.linear;
  late bool _fullMemoryTransfer;

  @override
  void initState() {
    super.initState();
    _fullMemoryTransfer = widget.fullMemoryTransfer;
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final snapshot = await widget.gateway.read();
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _mode = snapshot.settings.mode;
        _averageCount =
            acquisitionAverageCounts.contains(snapshot.settings.averageCount)
            ? snapshot.settings.averageCount
            : 16;
        _memoryDepth = snapshot.settings.memoryDepth;
        _interpolation = snapshot.settings.interpolation;
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not read the acquisition settings: $error';
      });
    }
  }

  Future<void> _apply() async {
    setState(() {
      _applying = true;
      _message = null;
    });
    final settings = AcquisitionSettings(
      mode: _mode,
      averageCount: _averageCount,
      memoryDepth: _memoryDepth,
      interpolation: _interpolation,
    );
    try {
      final result = await widget.gateway.apply(settings);
      if (!mounted) return;
      setState(() {
        _snapshot = result.snapshot;
        _applying = false;
        if (result.errors.isNotEmpty) {
          _message = result.errors.join('\n');
          _messageColor = Colors.redAccent;
        } else if (result.warnings.isNotEmpty) {
          _message =
              'Settings applied with warnings:\n'
              '${result.warnings.join('\n')}';
          _messageColor = Colors.amberAccent;
        } else {
          _message = 'Settings applied.';
          _messageColor = Colors.greenAccent;
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _message = 'Could not apply the settings: $error';
        _messageColor = Colors.redAccent;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF475569)),
      ),
      title: const Text(
        'Acquisition Settings',
        style: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SizedBox(
        width: 520,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : _loadError != null
            ? _buildLoadError()
            : SingleChildScrollView(child: _buildForm()),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: <Widget>[
        TextButton(
          onPressed: _applying
              ? null
              : () => Navigator.of(context).pop(_snapshot),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _loading || _applying ? null : _apply,
          child: _applying
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Apply'),
        ),
      ],
    );
  }

  Widget _buildLoadError() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _loadError!,
            style: const TextStyle(color: Colors.redAccent, fontSize: 13),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildForm() {
    final snapshot = _snapshot;
    final options = snapshot?.memoryDepthOptions ?? interleavedMemoryDepths;
    final selectedDepth = options.contains(_memoryDepth)
        ? _memoryDepth
        : initialMemoryDepth(_memoryDepth, options);
    final running = snapshot?.running ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _label('Mode'),
        _dropdownBox<AcquisitionMode>(
          value: _mode,
          items: <DropdownMenuItem<AcquisitionMode>>[
            for (final mode in AcquisitionMode.values)
              DropdownMenuItem<AcquisitionMode>(
                value: mode,
                child: Text(mode.label),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _mode = value);
          },
        ),
        const SizedBox(height: 10),
        _label('Average count'),
        _dropdownBox<int>(
          value: _averageCount,
          enabled: _mode == AcquisitionMode.average,
          items: <DropdownMenuItem<int>>[
            for (final count in acquisitionAverageCounts)
              DropdownMenuItem<int>(value: count, child: Text('$count')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _averageCount = value);
          },
        ),
        const SizedBox(height: 10),
        _label('Memory depth (maximum)'),
        _dropdownBox<String>(
          value: selectedDepth,
          items: <DropdownMenuItem<String>>[
            for (final depth in options)
              DropdownMenuItem<String>(value: depth, child: Text(depth)),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _memoryDepth = value);
          },
        ),
        const SizedBox(height: 10),
        _label('Interpolation'),
        _dropdownBox<AcquisitionInterpolation>(
          value: _interpolation,
          items: <DropdownMenuItem<AcquisitionInterpolation>>[
            for (final interpolation in AcquisitionInterpolation.values)
              DropdownMenuItem<AcquisitionInterpolation>(
                value: interpolation,
                child: Text(interpolation.label),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _interpolation = value);
          },
        ),
        if (widget.onFullMemoryTransferChanged != null) ...[
          const SizedBox(height: 10),
          _label('Waveform transfer'),
          _buildFullMemoryRow(),
        ],
        const SizedBox(height: 14),
        _buildInfo(snapshot),
        const SizedBox(height: 10),
        Text(
          _modeHelp(_mode),
          style: const TextStyle(color: Colors.white60, fontSize: 12),
        ),
        if (!running) ...<Widget>[
          const SizedBox(height: 10),
          const Text(
            'The acquisition is stopped. Applying the settings briefly '
            'starts it and restores the stopped state afterwards.',
            style: TextStyle(color: Colors.amberAccent, fontSize: 12),
          ),
        ],
        if (snapshot != null && snapshot.warnings.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            snapshot.warnings.join('\n'),
            style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
          ),
        ],
        if (_message != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_message!, style: TextStyle(color: _messageColor, fontSize: 12)),
        ],
      ],
    );
  }

  /// App-side switch for the complete-memory transfer of explicit waveform
  /// captures. It is independent of the instrument settings.
  Widget _buildFullMemoryRow() {
    return Tooltip(
      message: _fullMemoryTransfer
          ? 'The next Waveform capture reads all acquired samples; this can '
                'take several seconds.'
          : 'Transfer the chart-sized excerpt. Enable to read the complete '
                'acquisition memory.',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
        decoration: BoxDecoration(
          color: const Color(0xFF172A45).withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: const Color(0xFF475569)),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Text(
                'Full memory',
                style: TextStyle(color: Colors.white, fontSize: 13),
              ),
            ),
            Transform.scale(
              scale: 0.7,
              child: Switch(
                key: const ValueKey('acquisition-full-memory'),
                value: _fullMemoryTransfer,
                onChanged: (value) {
                  setState(() => _fullMemoryTransfer = value);
                  widget.onFullMemoryTransferChanged?.call(value);
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfo(AcquisitionSnapshot? snapshot) {
    final record = snapshot?.recordPoints;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF475569)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: _infoCell(
              'Effective memory',
              snapshot?.effectiveMemoryDepth ?? '—',
            ),
          ),
          Expanded(
            child: _infoCell(
              'Record length',
              record == null ? '—' : '$record pts',
            ),
          ),
          Expanded(
            child: _infoCell(
              'Acquisition',
              snapshot == null
                  ? '—'
                  : (snapshot.running ? 'running' : 'stopped'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoCell(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          label,
          style: const TextStyle(color: Colors.white38, fontSize: 10),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 13,
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _dropdownBox<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
    bool enabled = true,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: enabled ? 0.9 : 0.4),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF475569)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: const Color(0xFF1E293B),
          style: TextStyle(
            color: enabled ? Colors.white : Colors.white38,
            fontSize: 13,
          ),
          onChanged: enabled ? onChanged : null,
          items: items,
        ),
      ),
    );
  }

  String _modeHelp(AcquisitionMode mode) {
    switch (mode) {
      case AcquisitionMode.sampling:
        return 'Samples the signal at equal intervals. Best all-round mode '
            'for general measurements.';
      case AcquisitionMode.average:
        return 'Averages several triggered acquisitions. Lowers random noise '
            'but requires a stable, repetitive signal; single events vanish.';
      case AcquisitionMode.peakDetect:
        return 'Keeps the minimum and maximum of each sample interval. Finds '
            'narrow glitches at slow timebases; the trace looks wider and '
            'noisier.';
      case AcquisitionMode.highResolution:
        return 'Averages neighbouring samples with a low-pass effect. Lowers '
            'noise on single-shot signals but reduces the usable bandwidth.';
    }
  }
}
