part of 'home_page.dart';

/// Live waveform state saved when playback of a stored capture starts.
///
/// Exiting playback restores these fields so the chart returns exactly to the
/// last live acquisition.
class _HistoryLiveSnapshot {
  const _HistoryLiveSnapshot({
    required this.ch1,
    required this.ch2,
    required this.ch3,
    required this.ch4,
    required this.measurementsCh1,
    required this.measurementsCh2,
    required this.measurementsCh3,
    required this.measurementsCh4,
    required this.raw,
    required this.params,
    required this.gate,
    required this.triggerSourceChannel,
    required this.waveformAcquired,
  });

  final WaveformData? ch1;
  final WaveformData? ch2;
  final WaveformData? ch3;
  final WaveformData? ch4;
  final WaveformMeasurements? measurementsCh1;
  final WaveformMeasurements? measurementsCh2;
  final WaveformMeasurements? measurementsCh3;
  final WaveformMeasurements? measurementsCh4;
  final WaveformRawData? raw;
  final DeviceParams? params;
  final MeasurementGate gate;
  final String? triggerSourceChannel;
  final bool waveformAcquired;
}

/// State of the history playback in the main waveform view.
class _HistoryPlayback {
  _HistoryPlayback({required this.entry, required this.playing});

  final WaveformHistoryEntry entry;
  bool playing;
}

extension _HomeHistory on _OsciHomePageState {
  /// Statistics over the measurements of all captures in the history browser.
  ///
  /// The mean, min and max entries of the channel cards are computed from the
  /// same captures the history browser lists, not from a separate per-channel
  /// measurement history.
  Map<String, WaveformChannelStatistics> _browserMeasurementStatistics() =>
      historyMeasurementStatistics(_waveformHistory.entries);

  /// Label of the displayed measurement set in the channel cards.
  ///
  /// Shows `current` for the live capture and the 1-based history index while
  /// the history browser displays a stored capture.
  String get _measurementCurrentLabel {
    final playback = _historyPlayback;
    if (playback == null) return 'current';
    final index = _waveformHistory.indexOf(playback.entry.id);
    return index < 0 ? 'current' : '${index + 1}';
  }

  /// Rebuilds the page and ends playback when the stored entry disappears or
  /// a new live capture replaces the displayed history entry.
  void _onWaveformHistoryChanged() {
    final lastAdded = _waveformHistory.lastAddedId;
    final added = lastAdded != null && lastAdded != _lastObservedHistoryAddId;
    _lastObservedHistoryAddId = lastAdded;
    final playback = _historyPlayback;
    if (playback != null) {
      final stillStored = _waveformHistory.entryById(playback.entry.id) != null;
      if (added) {
        // A live capture was stored and is already displayed in the chart;
        // the played history entry is stale. Do not restore the older live
        // snapshot: the new capture is the current live state.
        _exitHistoryPlayback(restoreLive: false);
      } else if (!stillStored) {
        _exitHistoryPlayback(restoreLive: true);
      }
    }
    if (mounted) _setState(() {});
  }

  /// Opens the history browser. The selected capture starts playback.
  Future<void> _openWaveformHistory() async {
    if (!mounted) return;
    final selectedId = await showDialog<int>(
      context: context,
      builder: (_) => WaveformHistoryDialog(
        history: _waveformHistory,
        activeEntryId: _historyPlayback?.entry.id,
        onExport: _exportHistoryEntryCsv,
      ),
    );
    if (selectedId == null || !mounted) return;
    final entry = _waveformHistory.entryById(selectedId);
    if (entry == null) return;
    _playHistoryEntry(entry);
  }

  /// Shows a stored capture and remembers the live state for the return.
  void _playHistoryEntry(WaveformHistoryEntry entry) {
    if (_historyPlayback == null) {
      _historyLiveSnapshot = _captureHistoryLiveSnapshot();
    }
    _dismissTimelapsePlayback();
    _showHistoryEntry(entry);
  }

  _HistoryLiveSnapshot _captureHistoryLiveSnapshot() {
    final controller = _acquisitionController;
    return _HistoryLiveSnapshot(
      ch1: controller.ch1,
      ch2: controller.ch2,
      ch3: controller.ch3,
      ch4: controller.ch4,
      measurementsCh1: controller.measurementsCh1,
      measurementsCh2: controller.measurementsCh2,
      measurementsCh3: controller.measurementsCh3,
      measurementsCh4: controller.measurementsCh4,
      raw: controller.lastRawData,
      params: _deviceParams,
      gate: _measurementGate,
      triggerSourceChannel: _triggerSourceChannel,
      waveformAcquired: _waveformAcquired,
    );
  }

  /// Applies one history entry to the waveform view.
  void _showHistoryEntry(WaveformHistoryEntry entry) {
    final controller = _acquisitionController;
    final playing = _historyPlayback?.playing ?? false;
    controller.ch1 = entry.ch1;
    controller.ch2 = entry.ch2;
    controller.ch3 = entry.ch3;
    controller.ch4 = entry.ch4;
    controller.measurementsCh1 = entry.measurementsCh1;
    controller.measurementsCh2 = entry.measurementsCh2;
    controller.measurementsCh3 = entry.measurementsCh3;
    controller.measurementsCh4 = entry.measurementsCh4;
    controller.lastRawData = entry.raw;
    controller.screenshot = null;
    controller.screenshotCapturedAt = null;
    _deviceParams = entry.params;
    _measurementGate = entry.gate;
    _triggerSourceChannel = entry.triggerSourceChannel;
    _waveformAcquired = true;
    _digitalAcquired = false;
    _historyPlayback = _HistoryPlayback(entry: entry, playing: playing);
    _spectrumController.invalidateSilently();
    _clearMathResults();
    _recomputeReferenceAnalysis();
    _recomputeMathTraces();
    _recomputePhaseDelays();
    controller.acquisitionGeneration++;
    _zoomState = const ZoomState();
    if (_effectiveWaveformViewMode == _WaveformViewMode.spectrum) {
      unawaited(_spectrumController.recompute());
    }
    if (mounted) _setState(() {});
  }

  /// Leaves playback and optionally restores the last live acquisition.
  void _exitHistoryPlayback({required bool restoreLive}) {
    _historyPlaybackTimer?.cancel();
    _historyPlaybackTimer = null;
    final snapshot = _historyLiveSnapshot;
    _historyLiveSnapshot = null;
    final hadPlayback = _historyPlayback != null;
    _historyPlayback = null;
    if (restoreLive && snapshot != null) {
      final controller = _acquisitionController;
      controller.ch1 = snapshot.ch1;
      controller.ch2 = snapshot.ch2;
      controller.ch3 = snapshot.ch3;
      controller.ch4 = snapshot.ch4;
      controller.measurementsCh1 = snapshot.measurementsCh1;
      controller.measurementsCh2 = snapshot.measurementsCh2;
      controller.measurementsCh3 = snapshot.measurementsCh3;
      controller.measurementsCh4 = snapshot.measurementsCh4;
      controller.lastRawData = snapshot.raw;
      _deviceParams = snapshot.params;
      _measurementGate = snapshot.gate;
      _triggerSourceChannel = snapshot.triggerSourceChannel;
      _waveformAcquired = snapshot.waveformAcquired;
      controller.acquisitionGeneration++;
      _spectrumController.invalidateSilently();
      _clearMathResults();
      _recomputeReferenceAnalysis();
      _recomputeMathTraces();
      _recomputePhaseDelays();
      if (_effectiveWaveformViewMode == _WaveformViewMode.spectrum) {
        unawaited(_spectrumController.recompute());
      }
    }
    if (hadPlayback && mounted) _setState(() {});
  }

  void _historyOlder() {
    final playback = _historyPlayback;
    if (playback == null) return;
    final index = _waveformHistory.indexOf(playback.entry.id);
    if (index < 0 || index + 1 >= _waveformHistory.count) return;
    _showHistoryEntry(_waveformHistory.entries[index + 1]);
  }

  void _historyNewer() {
    final playback = _historyPlayback;
    if (playback == null) return;
    final index = _waveformHistory.indexOf(playback.entry.id);
    if (index <= 0) return;
    _showHistoryEntry(_waveformHistory.entries[index - 1]);
  }

  void _toggleHistoryPlayback() {
    final playback = _historyPlayback;
    if (playback == null) return;
    if (playback.playing) {
      _historyPlaybackTimer?.cancel();
      _historyPlaybackTimer = null;
      playback.playing = false;
    } else {
      playback.playing = true;
      _historyPlaybackTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => _advanceHistoryPlayback(),
      );
    }
    _setState(() {});
  }

  void _advanceHistoryPlayback() {
    final playback = _historyPlayback;
    if (playback == null) {
      _historyPlaybackTimer?.cancel();
      _historyPlaybackTimer = null;
      return;
    }
    final index = _waveformHistory.indexOf(playback.entry.id);
    if (index < 0) {
      _exitHistoryPlayback(restoreLive: true);
      return;
    }
    if (index + 1 >= _waveformHistory.count) {
      _historyPlaybackTimer?.cancel();
      _historyPlaybackTimer = null;
      playback.playing = false;
      _setState(() {});
      return;
    }
    _showHistoryEntry(_waveformHistory.entries[index + 1]);
  }

  /// One-line playback state for the Wave Tools panel.
  String? get _historyPlaybackLabel {
    final playback = _historyPlayback;
    if (playback == null) return null;
    final index = _waveformHistory.indexOf(playback.entry.id);
    if (index < 0) return 'Playback';
    final playing = playback.playing ? ' (playing)' : '';
    return 'Playback ${index + 1} of ${_waveformHistory.count}$playing';
  }

  Widget _buildHistoryPlaybackBar() {
    final playback = _historyPlayback;
    if (playback == null) return const SizedBox.shrink();
    final index = _waveformHistory.indexOf(playback.entry.id);
    final count = _waveformHistory.count;
    return WaveformHistoryPlaybackBar(
      entryLabel:
          '${DateFormat('yyyy-MM-dd HH:mm:ss').format(playback.entry.capturedAt)}'
          ' · ${playback.entry.sourceLabel}',
      positionLabel: index < 0 ? 'Playback' : '${index + 1} of $count',
      playing: playback.playing,
      canGoOlder: index >= 0 && index + 1 < count,
      canGoNewer: index > 0,
      onOlder: _historyOlder,
      onNewer: _historyNewer,
      onTogglePlay: _toggleHistoryPlayback,
      onExit: () => _exitHistoryPlayback(restoreLive: true),
    );
  }

  /// Writes the complete transferred record of [entry] as a CSV file.
  ///
  /// Returns a user-facing message for the history dialog.
  Future<String> _exportHistoryEntryCsv(WaveformHistoryEntry entry) async {
    final points = entry.maxTransferredPoints;
    if (points > 2000000) {
      final proceed = await _confirmLargeRecordSave(points);
      if (proceed != true) return 'Export cancelled.';
    }
    final content = buildWaveformCsvFromRaw(
      raw: entry.raw,
      deviceName: _deviceName ?? _ipAddress,
      cursorState: entry.cursorState,
      channelCount: entry.channelCount,
    );
    final directory = await AppPaths.getOrCreateWaveformCsvDir();
    final baseName = 'waveform_history_${_historyFileStamp(entry.capturedAt)}';
    final file = await AppPaths.getUniqueFilePath(directory, baseName, 'csv');
    await file.writeAsString(content);
    final fileName = file.uri.pathSegments.last;
    AppLogger().log('History CSV exported: ${file.path}');
    _showInfoSnackBar('Saved $fileName');
    return 'Saved $fileName';
  }

  static String _historyFileStamp(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${time.year}${two(time.month)}${two(time.day)}_'
        '${two(time.hour)}${two(time.minute)}${two(time.second)}';
  }
}
