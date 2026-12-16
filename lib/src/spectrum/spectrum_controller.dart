import 'package:flutter/foundation.dart';

import '../app/app_preferences.dart';
import '../core/logger.dart';
import '../services/spectrum_service.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_models.dart';
import 'spectrum_models.dart';
import 'windows.dart';

/// Owns the spectrum settings, the cached FFT result, and the view state.
///
/// The FFT runs in an isolate; the controller invalidates in-flight
/// computations with a generation counter and notifies the home page when the
/// result changes.
class SpectrumController extends ChangeNotifier {
  SpectrumController({
    required this.spectrumService,
    required this.readRawData,
    required this.readMeasurements,
    required this.isChannelEnabled,
    required this.channelCount,
    required this.onShowError,
    required this.onChanged,
  });

  /// Headless service that builds the request and runs the FFT in an isolate.
  final SpectrumService spectrumService;

  /// Returns the raw samples of the last acquisition.
  final WaveformRawData? Function() readRawData;

  /// Returns all acquired measurements, regardless of channel toggles.
  final Map<String, WaveformMeasurements> Function() readMeasurements;

  /// Whether the given 1-based channel is enabled for display.
  final bool Function(int channel) isChannelEnabled;

  /// Number of analog channels of the connected instrument.
  final int Function() channelCount;

  /// Reports a computation error to the user.
  final void Function(String message) onShowError;

  /// Called after the controller's state changed.
  final void Function() onChanged;

  SpectrumSettings _settings = const SpectrumSettings();
  SpectrumResult? _result;
  bool _loading = false;
  int _generation = 0;
  bool _disposed = false;

  /// Power spectrum of the previous computations, per channel.
  ///
  /// Only used by the average, peak-hold and min-hold modes; cleared whenever
  /// the settings change so a new configuration starts with a clean trace.
  final Map<String, SpectrumPowerState> _powerStates =
      <String, SpectrumPowerState>{};

  /// Channel selected in the spectrum view.
  String channel = 'ch1';

  /// Whether the spectrum view shows all channels instead of one.
  bool showAll = true;
  bool logFrequency = false;

  SpectrumSettings get settings => _settings;

  /// Cached spectrum of the last acquisition.
  SpectrumResult? get result => _result;

  bool get loading => _loading;

  /// Whether the last acquisition has enough usable samples and at least one
  /// channel with enough full periods for a useful spectrum.
  bool get hasEnoughData => spectrumService.hasEnoughData(
    raw: readRawData(),
    measurements: readMeasurements(),
    settings: _settings,
  );

  /// Enabled channels that cannot produce a spectrum trace.
  ///
  /// The spectrum view renders these reasons at its bottom so the user knows
  /// why a channel is missing and how to make its data visible.
  List<SpectrumChannelNotice> channelNotices() =>
      spectrumService.channelNotices(
        raw: readRawData(),
        measurements: readMeasurements(),
        settings: _settings,
        isChannelEnabled: isChannelEnabled,
        channelCount: channelCount(),
      );

  /// Computes (or returns the cached) spectrum of the last acquisition.
  ///
  /// The result feeds the PDF report and the spectrum view.
  Future<SpectrumResult?> spectrumForReport() async {
    if (!hasEnoughData) return null;
    final cached = _result;
    if (cached != null) return cached;
    final result = await _computeNow();
    _result = result;
    return result;
  }

  /// Recomputes the spectrum for the current acquisition and settings.
  Future<void> recompute() async {
    final generation = ++_generation;
    if (readRawData() == null || !hasEnoughData) {
      _result = null;
      _loading = false;
      _notify();
      return;
    }
    _loading = true;
    _notify();

    SpectrumResult? result;
    try {
      result = await _computeNow();
    } catch (e) {
      AppLogger().error('Spectrum computation failed: $e');
      onShowError('Spectrum computation failed: $e');
    }

    if (_disposed || generation != _generation) return;
    _result = result;
    if (result != null) _updatePowerStates(result);
    if (result == null) _powerStates.clear();
    _loading = false;
    if (result != null &&
        result.traceFor(channel) == null &&
        result.traces.isNotEmpty) {
      channel = result.traces.first.channel;
    }
    _notify();
  }

  /// Applies new settings and drops the cached result.
  void applySettings(SpectrumSettings settings) {
    _settings = settings;
    _result = null;
    // A new window, FFT size, unit or averaging mode invalidates the
    // accumulated power spectrum.
    _powerStates.clear();
    _notify();
  }

  /// Clears the accumulated average/hold trace without changing the settings.
  void resetAveraging() {
    _powerStates.clear();
    _result = null;
    _loading = false;
    _generation++;
    _notify();
  }

  /// Persists the current settings in the application preferences.
  Future<void> persistSettings() async {
    await AppPreferences.setAll(preferenceEntries());
  }

  /// Preference entries of the current spectrum settings.
  ///
  /// Shared by the immediate persistence of the spectrum controls and the
  /// configuration dialog so both always write the same keys.
  Map<String, dynamic> preferenceEntries() => {
    'spectrum_window': _settings.window.name,
    'spectrum_unit': _settings.unit.name,
    'spectrum_fft_size': _settings.fftSize,
    'spectrum_max_fft_size': _settings.maxFftSize,
    'spectrum_remove_dc': _settings.removeDc,
    'spectrum_peak_count': _settings.peakCount,
    'spectrum_harmonic_count': _settings.harmonicCount,
    'spectrum_skip_samples': _settings.leadingSamplesToSkip,
    'spectrum_welch': _settings.welch,
    'spectrum_averaging': _settings.averaging.name,
  };

  /// Loads the persisted spectrum settings.
  Future<void> loadSettings() async {
    const defaults = SpectrumSettings();
    final windowName = await AppPreferences.getString('spectrum_window');
    final unitName = await AppPreferences.getString('spectrum_unit');
    final averagingName = await AppPreferences.getString('spectrum_averaging');
    final window = windowName == null
        ? defaults.window
        : SpectrumWindow.values.firstWhere(
            (value) => value.name == windowName,
            orElse: () => defaults.window,
          );
    final unit = unitName == null
        ? defaults.unit
        : SpectrumUnit.values.firstWhere(
            (value) => value.name == unitName,
            orElse: () => defaults.unit,
          );
    final averaging = averagingName == null
        ? defaults.averaging
        : SpectrumAveraging.values.firstWhere(
            (value) => value.name == averagingName,
            orElse: () => defaults.averaging,
          );

    final settings = SpectrumSettings(
      window: window,
      fftSize:
          await AppPreferences.getInt('spectrum_fft_size') ?? defaults.fftSize,
      maxFftSize:
          await AppPreferences.getInt('spectrum_max_fft_size') ??
          defaults.maxFftSize,
      unit: unit,
      removeDc:
          await AppPreferences.getBool('spectrum_remove_dc') ??
          defaults.removeDc,
      peakCount:
          await AppPreferences.getInt('spectrum_peak_count') ??
          defaults.peakCount,
      harmonicCount:
          await AppPreferences.getInt('spectrum_harmonic_count') ??
          defaults.harmonicCount,
      leadingSamplesToSkip:
          await AppPreferences.getInt('spectrum_skip_samples') ??
          defaults.leadingSamplesToSkip,
      welch: await AppPreferences.getBool('spectrum_welch') ?? defaults.welch,
      averaging: averaging,
    );

    _settings = settings;
    _result = null;
    _notify();
  }

  /// Drops the cached result without invalidating in-flight computations.
  void clearResultSilently() {
    _result = null;
    _powerStates.clear();
  }

  /// Invalidates the cached result and any in-flight computation.
  void invalidateSilently() {
    _result = null;
    _loading = false;
    _generation++;
  }

  Future<SpectrumResult?> _computeNow() => spectrumService.computeFromRaw(
    raw: readRawData(),
    measurements: readMeasurements(),
    settings: _settings,
    previousPower: _powerStates,
  );

  /// Stores the power spectrum of [result] for the next average/hold step.
  void _updatePowerStates(SpectrumResult result) {
    if (_settings.averaging == SpectrumAveraging.off) {
      _powerStates.clear();
      return;
    }
    _powerStates
      ..clear()
      ..addAll(spectrumService.powerStatesFromResult(result));
  }

  void _notify() {
    if (_disposed) return;
    onChanged();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
