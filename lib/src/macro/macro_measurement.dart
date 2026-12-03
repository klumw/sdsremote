/// Connection seam for app-computed waveform measurements in macros.
///
/// `measure("C1", "THD", f)` needs a full waveform acquisition and the
/// application's FFT engine: the SDS1000X-E has no native THD/SINAD SCPI
/// parameter. The evaluator only depends on this narrow interface;
/// `measureMacroWaveform` in `macro_measurement_app.dart` binds it to the
/// existing waveform acquisition and sweep measurement code.
library;

import '../instrument/dart_vxi11.dart';
import '../waveform/analysis/sweep_point_measurements.dart';

export '../waveform/analysis/sweep_point_measurements.dart'
    show SweepWaveformMetrics;

/// Acquires [channel] once and computes all sweep metrics for the waveform.
///
/// Returns `null` when the record or the expected fundamental frequency is
/// unusable.
typedef MacroMeasurementConnector =
    Future<SweepWaveformMetrics?> Function({
      required Vxi11Instrument instrument,
      required int channel,
      required double expectedFundamentalHz,
    });

/// A waveform-measurement error that stops macro playback.
class MacroMeasurementException implements Exception {
  const MacroMeasurementException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Connector used when the host did not provide one.
Future<SweepWaveformMetrics?> unavailableMacroMeasurementConnector({
  required Vxi11Instrument instrument,
  required int channel,
  required double expectedFundamentalHz,
}) => throw const MacroMeasurementException(
  'Waveform measurements are not available in this context.',
);
