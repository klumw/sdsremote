import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'histogram.dart';
import 'waveform_models.dart';

/// Owns the histogram settings and the last computed bins.
///
/// The controller reads the channel data, the device parameters and the zoom
/// state through callbacks, so it can derive the visible time window itself
/// when the user selects [HistogramWindow.visibleView].
class HistogramController extends ChangeNotifier {
  HistogramController({
    required this.readChannel,
    required this.readParams,
    required this.readZoom,
    this.onChanged,
  });

  final WaveformData? Function(HistogramSource source) readChannel;
  final DeviceParams? Function() readParams;
  final ZoomState Function() readZoom;
  final VoidCallback? onChanged;

  static const int horizontalDivisions = 14;

  HistogramSettings _settings = const HistogramSettings();
  HistogramResult? _result;

  HistogramSettings get settings => _settings;

  HistogramResult? get result => _result;

  bool get isVisible => _settings.enabled && _result != null;

  void setSettings(HistogramSettings settings) {
    if (_settings == settings) return;
    _settings = settings;
    _compute();
    _commit();
  }

  /// Recomputes the bins with the current settings.
  ///
  /// The home page calls this after an acquisition and after every zoom/pan
  /// change while the visible-view window is selected.
  void recompute() {
    _compute();
    _commit();
  }

  /// Drops the bins; used when the channel data is cleared.
  void clear() {
    _result = null;
    _commit();
  }

  void _compute() {
    if (!_settings.enabled) {
      _result = null;
      return;
    }
    final channel = readChannel(_settings.source);
    if (channel == null) {
      _result = null;
      return;
    }
    double? startTime;
    double? endTime;
    if (_settings.window == HistogramWindow.visibleView) {
      final params = readParams();
      if (params != null) {
        final zoom = readZoom();
        final displaySpan = params.timebase * horizontalDivisions;
        final centerTime = params.trdl + (zoom.panX - 0.5) * displaySpan;
        final visibleSpan = displaySpan / math.max(zoom.zoomFactor, 1e-9);
        startTime = centerTime - visibleSpan / 2;
        endTime = centerTime + visibleSpan / 2;
      }
    }
    _result = computeHistogram(
      channel,
      startTime: startTime,
      endTime: endTime,
      bins: _settings.bins,
      gaussianFit: _settings.gaussianFit,
    );
  }

  void _commit() {
    notifyListeners();
    onChanged?.call();
  }
}
