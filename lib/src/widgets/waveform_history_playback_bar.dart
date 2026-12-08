import 'package:flutter/material.dart';

/// Playback controls of the waveform history.
///
/// Shown above the waveform chart while a stored capture is displayed. The
/// bar reports the capture and its position, steps through the history and
/// returns to the live capture.
class WaveformHistoryPlaybackBar extends StatelessWidget {
  const WaveformHistoryPlaybackBar({
    super.key,
    required this.entryLabel,
    required this.positionLabel,
    required this.playing,
    required this.canGoOlder,
    required this.canGoNewer,
    required this.onOlder,
    required this.onNewer,
    required this.onTogglePlay,
    required this.onExit,
  });

  /// Timestamp and source of the displayed capture.
  final String entryLabel;

  /// Position in the history, for example `3 of 12`.
  final String positionLabel;

  /// Whether the history advances automatically.
  final bool playing;

  /// Whether an older capture exists behind the current one.
  final bool canGoOlder;

  /// Whether a newer capture exists before the current one.
  final bool canGoNewer;

  final VoidCallback onOlder;
  final VoidCallback onNewer;
  final VoidCallback onTogglePlay;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF14243D),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(
          color: Colors.amberAccent.withValues(alpha: 0.55),
          width: 0.9,
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.history, color: Colors.amberAccent, size: 18),
          const SizedBox(width: 8),
          const Text(
            'History playback',
            style: TextStyle(
              color: Colors.amberAccent,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '$entryLabel · $positionLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ),
          IconButton(
            key: const ValueKey('history-playback-older'),
            icon: const Icon(Icons.skip_previous, size: 20),
            color: Colors.white70,
            disabledColor: Colors.white24,
            tooltip: 'Older capture',
            onPressed: canGoOlder ? onOlder : null,
          ),
          IconButton(
            key: const ValueKey('history-playback-play'),
            icon: Icon(playing ? Icons.pause : Icons.play_arrow, size: 20),
            color: Colors.amberAccent,
            tooltip: playing ? 'Pause playback' : 'Play the history',
            onPressed: onTogglePlay,
          ),
          IconButton(
            key: const ValueKey('history-playback-newer'),
            icon: const Icon(Icons.skip_next, size: 20),
            color: Colors.white70,
            disabledColor: Colors.white24,
            tooltip: 'Newer capture',
            onPressed: canGoNewer ? onNewer : null,
          ),
          const SizedBox(width: 4),
          TextButton.icon(
            key: const ValueKey('history-playback-exit'),
            onPressed: onExit,
            icon: const Icon(Icons.close, size: 16),
            label: const Text('Back to live'),
            style: TextButton.styleFrom(
              foregroundColor: Colors.white70,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              minimumSize: const Size(0, 32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
          ),
        ],
      ),
    );
  }
}
