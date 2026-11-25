part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeHistogram on _OsciHomePageState {
  HistogramSettings get _histogramSettings => _histogramController.settings;

  HistogramResult? get _histogramResult => _histogramController.result;

  void _onHistogramSettingsChanged(HistogramSettings settings) {
    _histogramController.setSettings(settings);
  }

  /// Recomputes the bins after an acquisition.
  void _recomputeHistogram() {
    if (_histogramController.settings.enabled) {
      _histogramController.recompute();
    }
  }

  /// Drops the bins together with the channel data.
  void _clearHistogram() {
    _histogramController.clear();
  }

  /// Recomputes a visible-view histogram after a zoom or pan change.
  void _recomputeHistogramAfterViewChange() {
    if (_digitalAcquired) return;
    final settings = _histogramController.settings;
    if (settings.enabled && settings.window == HistogramWindow.visibleView) {
      _histogramController.recompute();
    }
  }
}
