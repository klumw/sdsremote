import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'timelapse_library.dart';

/// Default playback duration: about 10 frames per second, clamped to the
/// range of the speed slider.
Duration timelapseDefaultPlaybackDuration(int frameCount) {
  final seconds = (frameCount / 10).round().clamp(2, 60).toInt();
  return Duration(seconds: seconds);
}

/// Drives playback of one saved timelapse run.
///
/// The controller only reads [TimelapseRun.frames]; frames are rendered from
/// disk by the Control Panel. The speed slider selects the requested total
/// playback duration, and the effective frame rate is derived from the frame
/// count and capped at [maxFps].
class TimelapsePlaybackController extends ChangeNotifier {
  static const Duration minDuration = Duration(seconds: 2);
  static const Duration maxDuration = Duration(seconds: 60);
  static const double minFps = 1 / 60;
  static const double maxFps = 30.0;

  TimelapseRun? _run;
  int _frameIndex = 0;
  bool _isPlaying = false;
  Duration _totalDuration = minDuration;
  Timer? _timer;
  bool _disposed = false;

  TimelapseRun? get run => _run;

  bool get isActive => _run?.hasFrames ?? false;

  bool get isPlaying => _isPlaying;

  /// Playback needs at least two frames to animate.
  bool get canPlay => frameCount >= 2;

  int get frameIndex => _frameIndex;

  int get frameCount => _run?.frameCount ?? 0;

  File? get currentFrame {
    final run = _run;
    if (run == null || run.frames.isEmpty) return null;
    final index = _frameIndex.clamp(0, run.frames.length - 1).toInt();
    return run.frames[index];
  }

  bool get isAtEnd => frameCount > 0 && _frameIndex >= frameCount - 1;

  Duration get totalDuration => _totalDuration;

  double get requestedFps {
    if (frameCount == 0) return 0;
    return frameCount / (_totalDuration.inMilliseconds / 1000);
  }

  double get effectiveFps {
    if (frameCount == 0) return 0;
    return requestedFps.clamp(minFps, maxFps).toDouble();
  }

  /// Whether [maxFps] changes the requested duration.
  bool get isDurationCapped => requestedFps > maxFps;

  Duration get frameInterval {
    if (frameCount < 2) return const Duration(milliseconds: 500);
    final micros = (1000000 / effectiveFps).round();
    return Duration(microseconds: micros < 1000 ? 1000 : micros);
  }

  Duration get actualDuration {
    if (frameCount == 0) return Duration.zero;
    return Duration(milliseconds: (frameCount / effectiveFps * 1000).round());
  }

  /// Shows the first frame of [run] without starting playback.
  void start(TimelapseRun run) {
    if (!run.hasFrames) return;
    _timer?.cancel();
    _timer = null;
    _run = run;
    _frameIndex = 0;
    _isPlaying = false;
    _totalDuration = timelapseDefaultPlaybackDuration(run.frameCount);
    _notify();
  }

  /// Leaves playback and restores the normal display.
  void dismiss() {
    if (_run == null && _timer == null) return;
    _timer?.cancel();
    _timer = null;
    _run = null;
    _frameIndex = 0;
    _isPlaying = false;
    _notify();
  }

  /// Starts or pauses playback. At the last frame, playback restarts from the
  /// first frame instead of looping.
  void togglePlay() {
    if (!isActive || !canPlay) return;
    if (_isPlaying) {
      _pause();
      return;
    }
    if (isAtEnd) _frameIndex = 0;
    _isPlaying = true;
    _startTimer();
    _notify();
  }

  void next() => _stepTo(_frameIndex + 1);

  void previous() => _stepTo(_frameIndex - 1);

  void first() => _stepTo(0);

  void last() => _stepTo(frameCount - 1);

  /// Jumps to [index] and pauses playback.
  void seek(int index) => _stepTo(index);

  /// Sets the requested total playback duration (clamped to 2–60 s).
  void setTotalDuration(Duration duration) {
    final clamped = _clampDuration(duration);
    if (clamped == _totalDuration) return;
    _totalDuration = clamped;
    if (_isPlaying) _startTimer();
    _notify();
  }

  void _stepTo(int index) {
    if (!isActive) return;
    final clamped = index.clamp(0, frameCount - 1).toInt();
    _timer?.cancel();
    _timer = null;
    _isPlaying = false;
    if (clamped != _frameIndex) _frameIndex = clamped;
    _notify();
  }

  void _pause() {
    _timer?.cancel();
    _timer = null;
    _isPlaying = false;
    _notify();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(frameInterval, (_) {
      if (!_isPlaying || !isActive) return;
      if (_frameIndex < frameCount - 1) {
        _frameIndex++;
        _notify();
        return;
      }
      // The last frame stayed visible for one full interval; stop there.
      _timer?.cancel();
      _timer = null;
      _isPlaying = false;
      _notify();
    });
  }

  Duration _clampDuration(Duration duration) {
    if (duration < minDuration) return minDuration;
    if (duration > maxDuration) return maxDuration;
    return duration;
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
