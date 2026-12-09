import 'package:flutter/material.dart';

/// Prompts for a marker label.
///
/// Returns the trimmed label, or null when the dialog was cancelled. An empty
/// result means the caller should delete the label. Used by the marker context
/// menus of the analog waveform chart and the digital chart.
Future<String?> showMarkerLabelDialog(
  BuildContext context, {
  required String title,
  String? initial,
}) async {
  final String? result = await showDialog<String>(
    context: context,
    builder: (context) =>
        _MarkerLabelDialog(title: title, initial: initial ?? ''),
  );
  return result?.trim();
}

class _MarkerLabelDialog extends StatefulWidget {
  const _MarkerLabelDialog({required this.title, required this.initial});

  final String title;
  final String initial;

  @override
  State<_MarkerLabelDialog> createState() => _MarkerLabelDialogState();
}

class _MarkerLabelDialogState extends State<_MarkerLabelDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() => Navigator.of(context).pop(_controller.text);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: TextField(
        controller: _controller,
        autofocus: true,
        maxLength: 24,
        decoration: const InputDecoration(
          hintText: 'Label text',
          counterText: '',
        ),
        onSubmitted: (_) => _submit(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('OK')),
      ],
    );
  }
}
