import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../timelapse/timelapse_playback_controller.dart';

/// Control overlay shown at the bottom edge of the timelapse image in the
/// Control Panel.
///
/// The first row navigates the frames, the second row starts playback and
/// controls the total playback duration. A chevron handle at the bottom edge
/// slides the controls out of view so the complete screen becomes visible.
class TimelapsePlayerOverlay extends StatefulWidget {
  const TimelapsePlayerOverlay({super.key, required this.controller});

  final TimelapsePlaybackController controller;

  @override
  State<TimelapsePlayerOverlay> createState() => _TimelapsePlayerOverlayState();
}

class _TimelapsePlayerOverlayState extends State<TimelapsePlayerOverlay> {
  static const Duration _slideDuration = Duration(milliseconds: 250);
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  bool _expanded = true;

  void _toggleExpanded() {
    setState(() => _expanded = !_expanded);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        if (!widget.controller.isActive) return const SizedBox.shrink();
        return Column(
          key: const ValueKey('timelapse_player_overlay'),
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AnimatedSlide(
              offset: _expanded ? Offset.zero : const Offset(0, 1),
              duration: _slideDuration,
              curve: Curves.easeInOut,
              child: AnimatedOpacity(
                opacity: _expanded ? 1 : 0,
                duration: _slideDuration,
                curve: Curves.easeInOut,
                child: IgnorePointer(
                  ignoring: !_expanded,
                  child: _buildControls(context),
                ),
              ),
            ),
            _buildHandle(),
          ],
        );
      },
    );
  }

  Widget _buildControls(BuildContext context) {
    return Container(
      key: const ValueKey('timelapse_player_controls'),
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
  }

  /// Always-visible full-width handle that slides the controls in and out.
  Widget _buildHandle() {
    return Tooltip(
      message: _expanded ? 'Hide controls' : 'Show controls',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: _toggleExpanded,
          child: Ink(
            key: const ValueKey('timelapse_player_handle'),
            height: 20,
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.72),
              border: _expanded
                  ? null
                  : const Border(top: BorderSide(color: Colors.white24)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: Text(
                      _handleLabel(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_down
                      : Icons.keyboard_arrow_up,
                  size: 16,
                  color: Colors.white70,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      'Timelapse playback',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        color: Colors.white54,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Run identification matching the saved-run list in the dialog.
  String _handleLabel() {
    final run = widget.controller.run;
    if (run == null) return '';
    final frameLabel = run.frameCount == 1 ? 'frame' : 'frames';
    return '${_dateFormat.format(run.startedAt)} · ${run.prefix} · '
        '${run.frameCount} $frameLabel';
  }

  Widget _buildTimelineRow(BuildContext context) {
    final int frameCount = widget.controller.frameCount;
    final int maxIndex = frameCount > 1 ? frameCount - 1 : 1;
    final int index = widget.controller.frameIndex.clamp(0, maxIndex).toInt();
    return Row(
      children: [
        _iconButton(
          Icons.first_page,
          'First frame',
          widget.controller.canPlay ? widget.controller.first : null,
        ),
        _iconButton(
          Icons.navigate_before,
          'Previous frame',
          widget.controller.canPlay ? widget.controller.previous : null,
        ),
        Expanded(
          child: SliderTheme(
            data: _sliderTheme(context),
            child: Slider(
              key: const ValueKey('timelapse_player_timeline'),
              value: index.toDouble(),
              min: 0,
              max: maxIndex.toDouble(),
              onChanged: widget.controller.canPlay
                  ? (value) => widget.controller.seek(value.round())
                  : null,
            ),
          ),
        ),
        Text(
          '${widget.controller.frameIndex + 1} / $frameCount',
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
        _iconButton(
          Icons.navigate_next,
          'Next frame',
          widget.controller.canPlay ? widget.controller.next : null,
        ),
        _iconButton(
          Icons.last_page,
          'Last frame',
          widget.controller.canPlay ? widget.controller.last : null,
        ),
      ],
    );
  }

  Widget _buildPlaybackRow(BuildContext context) {
    final bool playing = widget.controller.isPlaying;
    final String playTooltip;
    if (playing) {
      playTooltip = 'Pause timelapse';
    } else if (widget.controller.isAtEnd) {
      playTooltip = 'Replay timelapse';
    } else {
      playTooltip = 'Play timelapse';
    }
    final int requestedSeconds = widget.controller.totalDuration.inSeconds
        .clamp(2, 60)
        .toInt();
    final String fps = widget.controller.effectiveFps.toStringAsFixed(1);
    final String duration = _formatDuration(widget.controller.actualDuration);
    final String readout = widget.controller.isDurationCapped
        ? '$fps fps · $duration (capped)'
        : '$fps fps · $duration';
    return Row(
      children: [
        IconButton(
          key: const ValueKey('timelapse_player_play_button'),
          tooltip: playTooltip,
          onPressed: widget.controller.canPlay
              ? widget.controller.togglePlay
              : null,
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
              onChanged: widget.controller.isActive
                  ? (value) => widget.controller.setTotalDuration(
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
          onPressed: widget.controller.dismiss,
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
