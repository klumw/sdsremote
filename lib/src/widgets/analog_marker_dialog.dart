import 'package:flutter/material.dart';

import '../waveform/waveform_marker.dart';

/// Time unit of the marker time field.
enum MarkerTimeUnit {
  nanoseconds('ns', 1e-9),
  microseconds('µs', 1e-6),
  milliseconds('ms', 1e-3),
  seconds('s', 1);

  const MarkerTimeUnit(this.label, this.factor);

  final String label;
  final double factor;
}

/// Opens the dialog for adding or editing a named analog marker.
Future<WaveformMarker?> showAnalogMarkerDialog(
  BuildContext context, {
  required WaveformMarker initial,
  required String title,
}) {
  return showDialog<WaveformMarker>(
    context: context,
    builder: (_) => AnalogMarkerDialog(initial: initial, title: title),
  );
}

/// Name and time editor of one analog marker.
class AnalogMarkerDialog extends StatefulWidget {
  const AnalogMarkerDialog({
    super.key,
    required this.initial,
    required this.title,
  });

  final WaveformMarker initial;
  final String title;

  @override
  State<AnalogMarkerDialog> createState() => _AnalogMarkerDialogState();
}

class _AnalogMarkerDialogState extends State<AnalogMarkerDialog> {
  late final TextEditingController _nameController;
  late final TextEditingController _timeController;
  late MarkerTimeUnit _unit;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initial.label ?? '');
    _unit = _bestUnit(widget.initial.timeSeconds);
    _timeController = TextEditingController(
      text: _format(widget.initial.timeSeconds / _unit.factor),
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _timeController.dispose();
    super.dispose();
  }

  static MarkerTimeUnit _bestUnit(double seconds) {
    final magnitude = seconds.abs();
    if (magnitude >= 1) return MarkerTimeUnit.seconds;
    if (magnitude >= 1e-3) return MarkerTimeUnit.milliseconds;
    if (magnitude >= 1e-6) return MarkerTimeUnit.microseconds;
    return MarkerTimeUnit.nanoseconds;
  }

  static String _format(double value) {
    if (value == 0) return '0';
    var text = value.toStringAsFixed(6);
    text = text.replaceFirst(RegExp(r'0+$'), '');
    if (text.endsWith('.')) text = text.substring(0, text.length - 1);
    return text;
  }

  void _changeUnit(MarkerTimeUnit? unit) {
    if (unit == null || unit == _unit) return;
    final value = double.tryParse(
      _timeController.text.trim().replaceAll(',', '.'),
    );
    final seconds = value == null || !value.isFinite
        ? widget.initial.timeSeconds
        : value * _unit.factor;
    setState(() {
      _unit = unit;
      _timeController.text = _format(seconds / unit.factor);
      _error = null;
    });
  }

  void _submit() {
    final value = double.tryParse(
      _timeController.text.trim().replaceAll(',', '.'),
    );
    if (value == null || !value.isFinite) {
      setState(() => _error = 'Enter a valid marker time.');
      return;
    }
    final name = _nameController.text.trim();
    Navigator.of(context).pop(
      WaveformMarker(
        timeSeconds: value * _unit.factor,
        label: name.isEmpty ? null : name,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF475569)),
      ),
      title: Text(
        widget.title,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SizedBox(
        width: 380,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'The time is relative to the trigger event.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            const SizedBox(height: 10),
            _label('Name'),
            _textField(_nameController, 'e.g. rising edge'),
            const SizedBox(height: 10),
            _label('Time'),
            Row(
              children: [
                Expanded(child: _textField(_timeController, 'time')),
                const SizedBox(width: 8),
                SizedBox(
                  width: 86,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF172A45),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF475569)),
                    ),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<MarkerTimeUnit>(
                        value: _unit,
                        isExpanded: true,
                        dropdownColor: const Color(0xFF1E293B),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                        ),
                        items: <DropdownMenuItem<MarkerTimeUnit>>[
                          for (final unit in MarkerTimeUnit.values)
                            DropdownMenuItem<MarkerTimeUnit>(
                              value: unit,
                              child: Text(unit.label),
                            ),
                        ],
                        onChanged: _changeUnit,
                      ),
                    ),
                  ),
                ),
              ],
            ),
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const ValueKey('analog-marker-save'),
          onPressed: _submit,
          child: const Text('Save'),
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

  Widget _textField(TextEditingController controller, String hint) {
    return TextField(
      controller: controller,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      keyboardType: const TextInputType.numberWithOptions(
        decimal: true,
        signed: true,
      ),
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
}
