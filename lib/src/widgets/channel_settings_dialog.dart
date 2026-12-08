import 'package:flutter/material.dart';

import '../instrument/channel_settings.dart';
import '../instrument/channel_settings_driver.dart';

/// Opens the native per-channel settings dialog.
Future<ChannelSnapshot?> showChannelSettingsDialog(
  BuildContext context, {
  required ChannelSettingsGateway gateway,
  required int channelCount,
}) {
  return showDialog<ChannelSnapshot>(
    context: context,
    barrierDismissible: false,
    builder: (_) =>
        ChannelSettingsDialog(gateway: gateway, channelCount: channelCount),
  );
}

/// Dialog for coupling, probe, bandwidth limit, invert, unit, skew and V/div.
class ChannelSettingsDialog extends StatefulWidget {
  const ChannelSettingsDialog({
    super.key,
    required this.gateway,
    required this.channelCount,
  });

  final ChannelSettingsGateway gateway;
  final int channelCount;

  @override
  State<ChannelSettingsDialog> createState() => _ChannelSettingsDialogState();
}

class _ChannelSettingsDialogState extends State<ChannelSettingsDialog> {
  final TextEditingController _skewController = TextEditingController();
  final TextEditingController _vdivController = TextEditingController();

  int _channel = 1;
  bool _loading = true;
  bool _applying = false;
  String? _loadError;
  String? _message;
  Color _messageColor = Colors.greenAccent;
  ChannelSnapshot? _snapshot;

  ChannelCoupling _coupling = ChannelCoupling.dc;
  double _probeAttenuation = 1;
  bool _bandwidthLimit = false;
  bool _invert = false;
  ChannelUnit _unit = ChannelUnit.volts;

  @override
  void initState() {
    super.initState();
    _load(_channel);
  }

  @override
  void dispose() {
    _skewController.dispose();
    _vdivController.dispose();
    super.dispose();
  }

  Future<void> _load(int channel) async {
    setState(() {
      _loading = true;
      _loadError = null;
      _message = null;
    });
    try {
      final snapshot = await widget.gateway.read(channel);
      if (!mounted) return;
      setState(() {
        _snapshot = snapshot;
        _channel = channel;
        _applySnapshot(snapshot.settings);
        _loading = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not read channel $channel: $error';
      });
    }
  }

  void _applySnapshot(ChannelSettings settings) {
    _coupling = settings.coupling;
    _probeAttenuation = settings.probeAttenuation;
    _bandwidthLimit = settings.bandwidthLimit;
    _invert = settings.invert;
    _unit = settings.unit;
    _skewController.text = (settings.skewSeconds * 1e9).toStringAsFixed(1);
    _vdivController.text = _formatVdiv(settings.vdiv);
  }

  String _formatVdiv(double vdiv) {
    if (vdiv >= 1) return vdiv.toStringAsFixed(3);
    if (vdiv >= 0.001) return vdiv.toStringAsFixed(4);
    return vdiv.toStringAsExponential(3);
  }

  Future<void> _apply() async {
    final skewNs = double.tryParse(
      _skewController.text.trim().replaceAll(',', '.'),
    );
    final vdiv = double.tryParse(
      _vdivController.text.trim().replaceAll(',', '.'),
    );
    if (skewNs == null || vdiv == null) {
      setState(() {
        _message = 'Enter numeric values for skew (ns) and V/div.';
        _messageColor = Colors.redAccent;
      });
      return;
    }
    final settings = ChannelSettings(
      channel: _channel,
      coupling: _coupling,
      probeAttenuation: _probeAttenuation,
      bandwidthLimit: _bandwidthLimit,
      invert: _invert,
      unit: _unit,
      skewSeconds: skewNs * 1e-9,
      vdiv: vdiv,
    );
    final validation = validateChannelSettings(settings);
    if (validation != null) {
      setState(() {
        _message = validation;
        _messageColor = Colors.redAccent;
      });
      return;
    }

    setState(() {
      _applying = true;
      _message = null;
    });
    try {
      final result = await widget.gateway.apply(settings);
      if (!mounted) return;
      setState(() {
        _snapshot = result.snapshot;
        _applying = false;
        _applySnapshot(result.snapshot.settings);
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
        'Channel Settings',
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
          OutlinedButton(
            onPressed: () => _load(_channel),
            child: const Text('Retry'),
          ),
        ],
      ),
    );
  }

  Widget _buildForm() {
    final snapshot = _snapshot;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _label('Channel'),
        _dropdownBox<int>(
          value: _channel,
          items: <DropdownMenuItem<int>>[
            for (var channel = 1; channel <= widget.channelCount; channel++)
              DropdownMenuItem<int>(value: channel, child: Text('CH$channel')),
          ],
          onChanged: (value) {
            if (value != null && value != _channel) _load(value);
          },
        ),
        const SizedBox(height: 10),
        _label('Coupling'),
        _dropdownBox<ChannelCoupling>(
          value: _coupling,
          items: <DropdownMenuItem<ChannelCoupling>>[
            for (final coupling in ChannelCoupling.values)
              DropdownMenuItem<ChannelCoupling>(
                value: coupling,
                child: Text(coupling.label),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _coupling = value);
          },
        ),
        const SizedBox(height: 10),
        _label('Probe attenuation'),
        _dropdownBox<double>(
          value: probeAttenuations.contains(_probeAttenuation)
              ? _probeAttenuation
              : 1,
          items: <DropdownMenuItem<double>>[
            for (final attenuation in probeAttenuations)
              DropdownMenuItem<double>(
                value: attenuation,
                child: Text(
                  attenuation == attenuation.roundToDouble()
                      ? '${attenuation.toStringAsFixed(0)}X'
                      : '${attenuation}X',
                ),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _probeAttenuation = value);
          },
        ),
        const SizedBox(height: 10),
        _switchRow(
          '20 MHz bandwidth limit',
          _bandwidthLimit,
          (value) => setState(() => _bandwidthLimit = value),
        ),
        const SizedBox(height: 6),
        _switchRow(
          'Invert',
          _invert,
          (value) => setState(() => _invert = value),
        ),
        const SizedBox(height: 10),
        _label('Unit'),
        _dropdownBox<ChannelUnit>(
          value: _unit,
          items: <DropdownMenuItem<ChannelUnit>>[
            for (final unit in ChannelUnit.values)
              DropdownMenuItem<ChannelUnit>(
                value: unit,
                child: Text(unit.label),
              ),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _unit = value);
          },
        ),
        if (_unit == ChannelUnit.amperes) ...<Widget>[
          const SizedBox(height: 6),
          const Text(
            'Current mode changes the scope\'s measurement and scale units. '
            'The waveform analysis and report labels in this app still assume '
            'volts; verify the unit on the oscilloscope display.',
            style: TextStyle(color: Colors.amberAccent, fontSize: 11),
          ),
        ],
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _label('Skew (ns, ±100)'),
                  _textField(_skewController, 'ns'),
                ],
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _label('V/div (fine)'),
                  _textField(_vdivController, 'V/div'),
                ],
              ),
            ),
          ],
        ),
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

  Widget _textField(TextEditingController controller, String suffix) {
    return TextField(
      controller: controller,
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        suffixText: suffix,
        suffixStyle: const TextStyle(color: Colors.white38, fontSize: 11),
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

  Widget _switchRow(String label, bool value, ValueChanged<bool> onChanged) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF475569)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            label,
            style: const TextStyle(color: Colors.white70, fontSize: 13),
          ),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: Colors.cyanAccent,
              activeTrackColor: Colors.cyanAccent.withValues(alpha: 0.4),
            ),
          ),
        ],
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
}
