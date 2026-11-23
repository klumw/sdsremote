/// Trigger setup entry point of the digital side panel.
library;

import 'package:flutter/material.dart';

import 'section_frame.dart';
import 'trigger_controls.dart';

/// Opens the trigger setup popup.
///
/// Deliberately shows no trigger state: the popup is the place for that, and
/// the row stays a single, stable button.
class TriggerSection extends StatelessWidget {
  const TriggerSection({
    super.key,
    required this.onOpenSetup,
    this.enabled = true,
  });

  final VoidCallback? onOpenSetup;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return SectionFrame(
      title: 'Trigger',
      child: Row(
        children: [
          const Icon(Icons.bolt, size: 16, color: Colors.white70),
          const Spacer(),
          TriggerActionButton(
            key: const ValueKey('digital-trigger-setup'),
            label: 'Setup',
            onPressed: enabled ? onOpenSetup : null,
          ),
        ],
      ),
    );
  }
}
