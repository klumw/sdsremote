part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeAcquisition on _OsciHomePageState {
  bool get _isAcquiring => _acquisitionController.isAcquiring;

  bool get _isAcquiringWaveform => _acquisitionController.isAcquiringWaveform;

  Uint8List? get _screenshot => _acquisitionController.screenshot;

  DateTime? get _screenshotCapturedAt =>
      _acquisitionController.screenshotCapturedAt;

  WaveformData? get _waveformCh1 => _acquisitionController.ch1;
  WaveformData? get _waveformCh2 => _acquisitionController.ch2;
  WaveformData? get _waveformCh3 => _acquisitionController.ch3;
  WaveformData? get _waveformCh4 => _acquisitionController.ch4;

  WaveformRawData? get _lastRawData => _acquisitionController.lastRawData;

  int get _acquisitionGeneration =>
      _acquisitionController.acquisitionGeneration;

  Future<ScopeJobResult> _acquireScreenshot({bool keepPanels = false}) {
    _exitHistoryPlayback(restoreLive: false);
    return _acquisitionOrchestrator.acquireScreenshot(keepPanels: keepPanels);
  }

  /// Queues a new waveform acquisition and updates the analysis view.
  ///
  /// [keepPanels] keeps the currently open panel (for example the main AI
  /// chat) instead of switching to the waveform view. Background refreshes
  /// triggered by an AI scope command use it so the acquisition never
  /// navigates the user away from the conversation.
  ///
  /// [fullMemory] overrides the full-memory switch for this acquisition.
  /// Setting controls that refresh the view (for example the timebase step
  /// buttons) pass `false` so they stay responsive.
  Future<ScopeJobResult> _acquireWaveform({
    bool keepPanels = false,
    bool? fullMemory,
  }) async {
    _exitHistoryPlayback(restoreLive: false);
    _dismissTimelapsePlayback();
    final result = await _acquisitionOrchestrator.acquireWaveform(
      keepPanels: keepPanels,
      fullMemory: fullMemory,
    );
    if (mounted) _recomputePhaseDelays();
    return result;
  }

  /// Enables or disables the full-memory transfer for explicit waveform
  /// acquisitions and persists the choice.
  void _setFullMemoryTransfer(bool enabled) {
    if (_acquisitionController.fullMemoryTransfer == enabled) return;
    _setState(() => _acquisitionController.fullMemoryTransfer = enabled);
    unawaited(AppPreferences.setBool('waveform_full_memory', enabled));
  }

  /// Cancels a running full-memory transfer and any queued waveform job.
  void _cancelWaveformTransfer() {
    _acquisitionController.cancelWaveformTransfer();
    _scopeWorkerQueue.cancelActive(kind: ScopeJobKind.waveform);
    _setState(() {});
  }

  /// Progress of the running full-memory transfer, or `null` when no such
  /// transfer is active.
  ({int done, int total, DateTime startedAt, bool cancelled})?
  get _waveformTransferProgress {
    final controller = _acquisitionController;
    final startedAt = controller.waveformTransferStartedAt;
    if (!controller.waveformTransferRunning || startedAt == null) return null;
    return (
      done: controller.waveformTransferDone,
      total: controller.waveformTransferTotal,
      startedAt: startedAt,
      cancelled: controller.waveformCancelRequested,
    );
  }

  /// Measurements of the channels currently enabled for display.
  Map<String, WaveformMeasurements> _currentMeasurements() =>
      _acquisitionController.currentMeasurements();

  /// All acquired measurements, regardless of the display channel toggles.
  Map<String, WaveformMeasurements> _acquiredMeasurements() =>
      _acquisitionController.acquiredMeasurements;

  /// Serializes one channel's measurements for [_waveformSummaryForAi].
  Map<String, dynamic> _measurementSummaryForAi(
    WaveformMeasurements measurement,
    DeviceParams? params, {
    double? verticalScaleVoltsPerDiv,
    double? offsetVolts,
  }) => _acquisitionController.measurementSummaryForAi(
    measurement,
    params,
    verticalScaleVoltsPerDiv: verticalScaleVoltsPerDiv,
    offsetVolts: offsetVolts,
  );

  /// Statistics over the stored measurement history.
  Map<String, WaveformChannelStatistics> _measurementStatistics() =>
      _acquisitionController.measurementStatistics();

  /// Stored previous acquisitions per channel, newest first.
  Map<String, List<WaveformMeasurements>> _measurementHistory() =>
      _acquisitionController.measurementHistory;

  /// Clears the per-channel measurement history shown in the channel cards.
  void _clearChannelMeasurementHistory() {
    if (!mounted) return;
    _setState(() => _acquisitionController.clearHistory());
  }

  /// Enabled live channels that can serve as a reference.
  Map<String, WaveformData> _enabledLiveChannels() =>
      _acquisitionController.enabledLiveChannels();

  bool _hasCurrentWaveform() => _acquisitionController.hasCurrentWaveform;

  /// Clears the waveform measurement panel history, which is also the source
  /// of the `read_waveform_history` tool.
  void _clearMeasurementHistory() => _clearChannelMeasurementHistory();
}
