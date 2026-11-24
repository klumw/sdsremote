import 'package:flutter/material.dart';

/// Small AI assistant toggle button.
///
/// State and size follow the assistant button in the Wave Tools panel: a
/// translucent black frame with a light-blue border and a light-blue sparkle.
/// An open assistant tints the frame, an unavailable one is dimmed.
class AiAssistantButton extends StatelessWidget {
  const AiAssistantButton({
    super.key,
    this.frameKey,
    this.buttonKey,
    required this.tooltip,
    this.onPressed,
    this.enabled = true,
    this.open = false,
  });

  /// Key attached to the bordered frame around the icon.
  final Key? frameKey;

  /// Key attached to the inner icon button.
  final Key? buttonKey;

  final String tooltip;
  final VoidCallback? onPressed;

  /// Whether the assistant can be opened. A disabled button stays visible but
  /// is dimmed, matching the panels' "configure AI settings first" state.
  final bool enabled;

  /// Whether the assistant is currently open.
  final bool open;

  @override
  Widget build(BuildContext context) {
    final Color color = enabled ? Colors.lightBlueAccent : Colors.white24;
    return Container(
      key: frameKey,
      decoration: BoxDecoration(
        color: open
            ? Colors.lightBlueAccent.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.2),
        border: Border.all(color: color, width: 1),
        borderRadius: BorderRadius.circular(6),
      ),
      child: IconButton(
        key: buttonKey,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(Icons.auto_awesome, size: 20, color: color),
        padding: const EdgeInsets.all(4),
        constraints: const BoxConstraints(),
        visualDensity: VisualDensity.compact,
      ),
    );
  }
}
