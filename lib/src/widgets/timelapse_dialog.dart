import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../timelapse/timelapse.dart';
import '../timelapse/timelapse_library.dart';
import 'confirm_dialog.dart';

/// Result returned by [TimelapseDialog].
sealed class TimelapseDialogResult {
  const TimelapseDialogResult();
}

/// Starts a new recording with [plan].
final class TimelapseStartRequest extends TimelapseDialogResult {
  const TimelapseStartRequest(this.plan);

  final TimelapsePlan plan;
}

/// Plays the selected [run] in the Control Panel.
final class TimelapsePlayRequest extends TimelapseDialogResult {
  const TimelapsePlayRequest(this.run);

  final TimelapseRun run;
}

/// Dialog that collects timelapse settings and lists saved runs.
///
/// It returns a [TimelapseDialogResult] through `Navigator.pop`. The capture
/// loop and file writing live in the home page; playback is driven by the
/// Control Panel controller.
class TimelapseDialog extends StatefulWidget {
  /// Supplies the saved runs and the base folder shown in the dialog.
  final TimelapseLibrary library;

  const TimelapseDialog({super.key, required this.library});

  @override
  State<TimelapseDialog> createState() => _TimelapseDialogState();
}

class _TimelapseDialogState extends State<TimelapseDialog> {
  static final DateFormat _dateFormat = DateFormat('yyyy-MM-dd HH:mm:ss');

  late final TextEditingController _interval;
  late final TextEditingController _frames;
  late final TextEditingController _prefix;
  String? _error;

  List<TimelapseRun> _runs = const [];
  bool _loadingRuns = true;
  String? _listError;
  String? _deletingFolder;

  @override
  void initState() {
    super.initState();
    _interval = TextEditingController(text: '10');
    _frames = TextEditingController(text: '60');
    _prefix = TextEditingController(text: 'timelapse');
    _loadRuns();
  }

  @override
  void dispose() {
    _interval.dispose();
    _frames.dispose();
    _prefix.dispose();
    super.dispose();
  }

  /// Smallest accepted interval, in seconds.
  static final int _minIntervalSeconds = minTimelapseInterval.inSeconds;

  /// Largest accepted interval (5 minutes), in seconds.
  static final int _maxIntervalSeconds = maxTimelapseInterval.inSeconds;

  Future<void> _loadRuns() async {
    if (!mounted) return;
    if (!_loadingRuns) {
      setState(() {
        _loadingRuns = true;
        _listError = null;
      });
    }
    try {
      final runs = await widget.library.listRuns();
      if (!mounted) return;
      setState(() {
        _runs = runs;
        _loadingRuns = false;
        _deletingFolder = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _listError = 'Loading timelapses failed: $e';
        _loadingRuns = false;
        _deletingFolder = null;
      });
    }
  }

  Future<void> _confirmDelete(TimelapseRun run) async {
    if (_deletingFolder != null) return;
    final frameLabel = run.frameCount == 1 ? 'frame' : 'frames';
    final confirmed = await showConfirmDialog(
      context,
      title: 'Delete timelapse?',
      message:
          'Delete the timelapse from ${_dateFormat.format(run.startedAt)} '
          'with ${run.frameCount} $frameLabel? This cannot be undone.',
      confirmLabel: 'Delete',
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _deletingFolder = run.folderName;
      _listError = null;
    });
    try {
      await widget.library.deleteRun(run);
      if (!mounted) return;
      _deletingFolder = null;
      await _loadRuns();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _listError = 'Delete failed: $e';
        _deletingFolder = null;
      });
    }
  }

  void _playRun(TimelapseRun run) {
    if (!run.hasFrames) return;
    Navigator.pop(context, TimelapsePlayRequest(run));
  }

  void _submit() {
    final seconds = int.tryParse(_interval.text.trim());
    final frames = int.tryParse(_frames.text.trim());
    if (seconds == null ||
        seconds < _minIntervalSeconds ||
        seconds > _maxIntervalSeconds) {
      setState(
        () => _error =
            'Enter an interval between '
            '$_minIntervalSeconds and $_maxIntervalSeconds s.',
      );
      return;
    }
    if (frames == null || frames < 1 || frames > maxTimelapseFrames) {
      setState(
        () => _error =
            'Enter a positive whole number of frames (1–$maxTimelapseFrames).',
      );
      return;
    }
    final total = Duration(seconds: seconds * frames);
    if (total > maxTimelapseDuration) {
      setState(
        () => _error =
            'The total recording time must not exceed '
            '${maxTimelapseDuration.inHours} h.',
      );
      return;
    }
    final interval = Duration(seconds: seconds);
    final plan = buildTimelapsePlan(
      interval: interval,
      duration: total,
      prefix: _prefix.text,
      maxFrames: maxTimelapseFrames,
    );
    if (plan == null || plan.frameCount != frames) {
      setState(
        () => _error =
            'Enter an interval between '
            '$_minIntervalSeconds and $_maxIntervalSeconds s.',
      );
      return;
    }
    Navigator.pop(context, TimelapseStartRequest(plan));
  }

  /// Requested total recording time, or null when a field is invalid.
  Duration? get _requestedTotal {
    final seconds = int.tryParse(_interval.text.trim());
    final frames = int.tryParse(_frames.text.trim());
    if (seconds == null ||
        seconds < _minIntervalSeconds ||
        seconds > _maxIntervalSeconds ||
        frames == null ||
        frames < 1 ||
        frames > maxTimelapseFrames) {
      return null;
    }
    return Duration(seconds: seconds * frames);
  }

  String get _summary {
    final total = _requestedTotal;
    if (total == null) return '';
    final seconds = int.parse(_interval.text.trim());
    final frames = int.parse(_frames.text.trim());
    return '$frames frames every ${_formatDuration(Duration(seconds: seconds))} '
        '(${_formatDuration(total)} total)';
  }

  /// Explains a configured limit that disables the Start button.
  String? get _limitWarning {
    final seconds = int.tryParse(_interval.text.trim());
    final frames = int.tryParse(_frames.text.trim());
    if (seconds != null &&
        (seconds < _minIntervalSeconds || seconds > _maxIntervalSeconds)) {
      return 'Interval must be between '
          '$_minIntervalSeconds and $_maxIntervalSeconds s.';
    }
    if (frames != null && frames > maxTimelapseFrames) {
      return 'Frames exceed the $maxTimelapseFrames-frame limit.';
    }
    if (seconds == null || frames == null || frames < 1) {
      return null;
    }
    final total = Duration(seconds: seconds * frames);
    if (total > maxTimelapseDuration) {
      return 'Total recording time exceeds the '
          '${maxTimelapseDuration.inHours} h limit.';
    }
    return null;
  }

  String _formatDuration(Duration duration) {
    if (duration.inHours > 0) {
      final minutes = duration.inMinutes.remainder(60);
      return '${duration.inHours} h $minutes min';
    }
    if (duration.inMinutes > 0) {
      final seconds = duration.inSeconds.remainder(60);
      return '${duration.inMinutes} min $seconds s';
    }
    return '${duration.inSeconds} s';
  }

  @override
  Widget build(BuildContext context) {
    final limitWarning = _limitWarning;
    final bool fieldsFilled =
        _prefix.text.trim().isNotEmpty &&
        _interval.text.trim().isNotEmpty &&
        _frames.text.trim().isNotEmpty;
    final bool startEnabled = fieldsFilled && limitWarning == null;
    return AlertDialog(
      scrollable: true,
      backgroundColor: const Color(0xFF172A45),
      title: const Text('Timelapse', style: TextStyle(color: Colors.white)),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Captures the oscilloscope screen at a fixed interval and writes '
              'the frames as PNG files. Auto capture and the live screen are '
              'stopped while the timelapse runs. The interval is limited to '
              '$_minIntervalSeconds–$_maxIntervalSeconds seconds, the total '
              'recording time to ${maxTimelapseDuration.inHours} hours and '
              'each run to $maxTimelapseFrames frames.',
              style: const TextStyle(color: Colors.white54, fontSize: 12),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: const ValueKey('timelapse_interval'),
                    controller: _interval,
                    style: const TextStyle(color: Colors.white),
                    keyboardType: TextInputType.number,
                    inputFormatters: [const _PositiveIntegerFormatter()],
                    onChanged: (_) => setState(() => _error = null),
                    decoration: _decoration('Interval (s)'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    key: const ValueKey('timelapse_frames'),
                    controller: _frames,
                    style: const TextStyle(color: Colors.white),
                    keyboardType: TextInputType.number,
                    inputFormatters: [const _PositiveIntegerFormatter()],
                    onChanged: (_) => setState(() => _error = null),
                    decoration: _decoration('Frames'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextField(
              key: const ValueKey('timelapse_prefix'),
              controller: _prefix,
              style: const TextStyle(color: Colors.white),
              inputFormatters: [
                LengthLimitingTextInputFormatter(maxTimelapsePrefixLength),
              ],
              onChanged: (_) => setState(() => _error = null),
              decoration: _decoration('File name prefix'),
            ),
            const SizedBox(height: 12),
            Text(
              _summary,
              style: const TextStyle(color: Colors.cyanAccent, fontSize: 12),
            ),
            if (limitWarning != null) ...[
              const SizedBox(height: 4),
              Text(
                limitWarning,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ],
            const SizedBox(height: 8),
            Text(
              'Folder: ${widget.library.directory.path}',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
            ],
            const SizedBox(height: 16),
            const Divider(height: 1, color: Colors.white24),
            const SizedBox(height: 12),
            Row(
              children: [
                const Icon(
                  Icons.video_library_outlined,
                  size: 16,
                  color: Colors.cyanAccent,
                ),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Saved timelapses',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                if (_deletingFolder != null)
                  const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            _buildSavedRuns(),
            if (_listError != null) ...[
              const SizedBox(height: 8),
              Text(
                _listError!,
                style: const TextStyle(color: Colors.redAccent, fontSize: 12),
              ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(
                  onPressed: _loadingRuns ? null : _loadRuns,
                  child: const Text('Retry'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: startEnabled ? _submit : null,
          child: const Text('Start'),
        ),
      ],
    );
  }

  Widget _buildSavedRuns() {
    if (_loadingRuns) {
      return const SizedBox(
        height: 80,
        child: Center(
          child: SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ),
      );
    }
    if (_runs.isEmpty) {
      if (_listError != null) return const SizedBox.shrink();
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Text(
          'No saved timelapses yet.',
          style: TextStyle(color: Colors.white54, fontSize: 12),
        ),
      );
    }
    return SizedBox(
      height: 180,
      child: ListView.separated(
        shrinkWrap: true,
        itemCount: _runs.length,
        separatorBuilder: (_, _) =>
            const Divider(height: 1, color: Colors.white12),
        itemBuilder: (context, index) => _buildRunRow(_runs[index]),
      ),
    );
  }

  Widget _buildRunRow(TimelapseRun run) {
    final bool deleting = _deletingFolder == run.folderName;
    final bool canPlay = run.hasFrames && !deleting;
    final String frameLabel = run.frameCount == 1 ? 'frame' : 'frames';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          const Icon(Icons.movie_outlined, size: 18, color: Colors.cyanAccent),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _dateFormat.format(run.startedAt),
                  style: const TextStyle(color: Colors.white, fontSize: 12),
                ),
                const SizedBox(height: 2),
                Text(
                  '${run.prefix} · ${run.frameCount} $frameLabel',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('timelapse_play_${run.folderName}'),
            tooltip: run.hasFrames
                ? 'Play timelapse'
                : 'No frames in this timelapse',
            onPressed: canPlay ? () => _playRun(run) : null,
            icon: const Icon(Icons.play_arrow, size: 20),
            color: Colors.cyanAccent,
            visualDensity: VisualDensity.compact,
          ),
          IconButton(
            key: ValueKey('timelapse_delete_${run.folderName}'),
            tooltip: 'Delete timelapse',
            onPressed: deleting ? null : () => _confirmDelete(run),
            icon: const Icon(Icons.delete_outline, size: 18),
            color: Colors.redAccent,
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );
  }

  InputDecoration _decoration(String label) => InputDecoration(
    labelText: label,
    labelStyle: const TextStyle(color: Colors.white54, fontSize: 12),
    enabledBorder: const OutlineInputBorder(
      borderSide: BorderSide(color: Colors.white24),
    ),
    focusedBorder: const OutlineInputBorder(
      borderSide: BorderSide(color: Colors.cyanAccent),
    ),
    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
  );
}

/// Accepts empty input while editing and positive whole numbers without
/// leading zeros.
class _PositiveIntegerFormatter extends TextInputFormatter {
  const _PositiveIntegerFormatter();

  static final RegExp _pattern = RegExp(r'^[1-9][0-9]*$');

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty || _pattern.hasMatch(newValue.text)) {
      return newValue;
    }
    return oldValue;
  }
}
