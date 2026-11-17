import 'package:flutter/material.dart';

import '../timelapse/timelapse_playback_controller.dart';

/// Control overlay shown at the bottom edge of the timelapse image in the
/// Control Panel.
///
/// The first row navigates the frames, the second row starts playback and
/// controls the total playback duration.
class TimelapsePlayerOverlay extends StatelessWidget {
  const TimelapsePlayerOverlay({super.key, required this.controller});

  final TimelapsePlaybackController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.isActive) return const SizedBox.shrink();
        return Container(
          key: const ValueKey('timelapse_player_overlay'),
          decoration: BoxDecoration(
            color: Colors.black.withValues(alpha: 0.72),
            border: const Border(top: BorderSide(color: Colors.white24)),
          ),
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [_buildTimelineRow(context), _buildPlaybackRow(context)],
          ),
        );
      },
    );
  }

  Widget _buildTimelineRow(BuildContext context) {
    final int frameCount = controller.frameCount;
    final int maxIndex = frameCount > 1 ? frameCount - 1 : 1;
    final int index = controller.frameIndex.clamp(0, maxIndex).toInt();
    return Row(
      children: [
        _iconButton(
          Icons.first_page,
          'First frame',
          controller.canPlay ? controller.first : null,
        ),
        _iconButton(
          Icons.navigate_before,
          'Previous frame',
          controller.canPlay ? controller.previous : null,
        ),
        Expanded(
          child: SliderTheme(
            data: _sliderTheme(context),
            child: Slider(
              key: const ValueKey('timelapse_player_timeline'),
              value: index.toDouble(),
              min: 0,
              max: maxIndex.toDouble(),
              onChanged: controller.canPlay
                  ? (value) => controller.seek(value.round())
                  : null,
            ),
          ),
        ),
        Text(
          '${controller.frameIndex + 1} / $frameCount',
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
        _iconButton(
          Icons.navigate_next,
          'Next frame',
          controller.canPlay ? controller.next : null,
        ),
        _iconButton(
          Icons.last_page,
          'Last frame',
          controller.canPlay ? controller.last : null,
        ),
      ],
    );
  }

  Widget _buildPlaybackRow(BuildContext context) {
    final bool playing = controller.isPlaying;
    final String playTooltip;
    if (playing) {
      playTooltip = 'Pause timelapse';
    } else if (controller.isAtEnd) {
      playTooltip = 'Replay timelapse';
    } else {
      playTooltip = 'Play timelapse';
    }
    final int requestedSeconds = controller.totalDuration.inSeconds
        .clamp(2, 60)
        .toInt();
    final String fps = controller.effectiveFps.toStringAsFixed(1);
    final String duration = _formatDuration(controller.actualDuration);
    final String readout = controller.isDurationCapped
        ? '$fps fps · $duration (capped)'
        : '$fps fps · $duration';
    return Row(
      children: [
        IconButton(
          key: const ValueKey('timelapse_player_play_button'),
          tooltip: playTooltip,
          onPressed: controller.canPlay ? controller.togglePlay : null,
          icon: Icon(playing ? Icons.pause : Icons.play_arrow, size: 22),
          color: Colors.cyanAccent,
          disabledColor: Colors.white24,
          visualDensity: VisualDensity.compact,
          padding: EdgeInsets.zero,
          constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
        ),
        const SizedBox(width: 8),
        const Text(
          'Speed',
          style: TextStyle(color: Colors.white70, fontSize: 11),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: SliderTheme(
            data: _sliderTheme(context),
            child: Slider(
              key: const ValueKey('timelapse_player_speed'),
              value: requestedSeconds.toDouble(),
              min: 2,
              max: 60,
              divisions: 58,
              label: '$requestedSeconds s',
              onChanged: controller.isActive
                  ? (value) => controller.setTotalDuration(
                      Duration(seconds: value.round()),
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          readout,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
        const SizedBox(width: 8),
        TextButton(
          key: const ValueKey('timelapse_player_dismiss_button'),
          onPressed: controller.dismiss,
          child: const Text('Dismiss'),
        ),
      ],
    );
  }

  Widget _iconButton(IconData icon, String tooltip, VoidCallback? onPressed) {
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 20),
      color: Colors.white70,
      disabledColor: Colors.white24,
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
    );
  }

  SliderThemeData _sliderTheme(BuildContext context) =>
      SliderTheme.of(context).copyWith(
        activeTrackColor: Colors.cyanAccent,
        inactiveTrackColor: Colors.white24,
        thumbColor: Colors.cyanAccent,
        overlayColor: Colors.cyanAccent.withValues(alpha: 0.15),
        trackHeight: 4,
      );

  String _formatDuration(Duration duration) {
    if (duration.inMinutes > 0) {
      final seconds = duration.inSeconds.remainder(60);
      return '${duration.inMinutes} min $seconds s';
    }
    final seconds = duration.inMilliseconds / 1000;
    return seconds == seconds.roundToDouble()
        ? '${seconds.round()} s'
        : '${seconds.toStringAsFixed(1)} s';
  }
}
