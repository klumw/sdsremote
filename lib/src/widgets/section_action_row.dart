import 'package:flutter/material.dart';

import 'section_frame.dart';

/// A full-width row that acts as a button, used by the waveform and digital
/// side panels.
///
/// A null [onTap] greys the row out instead of hiding it. [accentColor]
/// overrides the icon and label colour, for example while an offset is
/// active and the reset action needs attention.
class SectionActionRow extends StatelessWidget {
  const SectionActionRow({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
    this.accentColor,
    this.tooltip,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;
  final Color? accentColor;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final bool enabled = onTap != null;
    final Color contentColor =
        accentColor ?? (enabled ? Colors.white70 : Colors.white38);
    final Widget row = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color:
                    accentColor ?? Colors.white.withAlpha(enabled ? 180 : 60),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: contentColor,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? row : Tooltip(message: tooltip!, child: row);
  }
}

/// Section with the "Add Time Marker" action shared by the waveform and
/// digital panels.
///
/// The markers themselves are drawn in the chart; the panel only offers the
/// add action.
class MarkerAddSection extends StatelessWidget {
  const MarkerAddSection({
    super.key,
    required this.actionKey,
    required this.canAdd,
    required this.onAdd,
  });

  /// Key of the action row, used by the panels' widget tests.
  final Key actionKey;
  final bool canAdd;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    return SectionFrame(
      title: 'Markers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          SectionActionRow(
            key: actionKey,
            icon: Icons.bookmark_add,
            label: 'Add Time Marker',
            tooltip: canAdd
                ? 'Add a named time marker.'
                : 'Up to four markers.',
            onTap: canAdd ? onAdd : null,
          ),
        ],
      ),
    );
  }
}
