import 'package:flutter/material.dart';

import '../app/app_config.dart';

/// A dialog shown when the user tries to close the app while a macro, a lab
/// note, or both have unsaved changes.
class UnsavedChangesDialog extends StatelessWidget {
  const UnsavedChangesDialog({
    super.key,
    this.macroModified = false,
    this.labNoteUnsaved = false,
  });

  /// Whether the current macro has unsaved changes.
  final bool macroModified;

  /// Whether the current lab note has unsaved changes.
  final bool labNoteUnsaved;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Unsaved Changes'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('The following changes are not saved:'),
          if (macroModified) const Text('• Macro'),
          if (labNoteUnsaved) const Text('• Lab Note'),
          const SizedBox(height: 8),
          const Text('Save them before closing?'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, UnsavedChangesAction.discard),
          child: const Text('Exit without saving'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.pop(context, UnsavedChangesAction.save),
          child: const Text('Save'),
        ),
      ],
    );
  }
}
