part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeMath on _OsciHomePageState {
  /// Resolves one Math operand.
  ///
  /// The reference is shifted by the manual alignment here, exactly like the
  /// REF ghost, the difference trace and the mask, so a Math trace using REF
  /// follows what is visible on the graticule.
  WaveformData? _mathOperand(MathSource source) {
    switch (source) {
      case MathSource.ch1:
        return _waveformCh1;
      case MathSource.ch2:
        return _waveformCh2;
      case MathSource.ch3:
        return _waveformCh3;
      case MathSource.ch4:
        return _waveformCh4;
      case MathSource.ref:
        final reference = _refWaveform;
        if (reference == null || reference.points.isEmpty) return null;
        return WaveformData(
          points: shiftReference(
            reference.points,
            offset: _refOffset,
            timebase: _deviceParams?.timebase ?? 0,
            referenceVdiv: _deviceParams?.vdivFor(_refChannelOrigin) ?? 1.0,
          ),
        );
    }
  }

  /// Status lines for the Math section of the Wave Tools panel.
  List<MathTraceStatus> _mathStatuses() => _mathTraceController.statuses;

  /// Quick visibility toggle from the Wave Tools panel.
  void _onMathTraceToggled(int index, bool visible) {
    _mathTraceController.setVisible(index, visible);
  }

  /// Recomputes the drawn Math traces after an acquisition.
  void _recomputeMathTraces() {
    _mathTraceController.recomputeAll();
    _recomputeHistogram();
  }

  /// Recomputes only REF-using traces while the reference is being moved.
  void _recomputeMathForReferenceDrag() {
    _mathTraceController.recomputeUsingReference();
  }

  /// Drops Math samples while the channel data is cleared.
  void _clearMathResults() {
    _mathTraceController.clearResults();
    _clearHistogram();
  }

  /// Opens the Math popup and refreshes it in place.
  Future<void> _openMathDialog() async {
    _mathTraceController.recomputeAll(includeHidden: true);
    await showDialog<void>(
      context: context,
      builder: (_) => MathTraceDialog(
        controller: _mathTraceController,
        onSettingsChanged: _mathTraceController.updateSlot,
      ),
    );
    if (mounted) _setState(() {});
  }
}
