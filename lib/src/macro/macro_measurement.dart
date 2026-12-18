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

/// The metrics of both channels used by a `GAIN` measurement.
///
/// [gainDb] is the AC-RMS gain `20*log10(output.acRms / reference.acRms)`.
/// It is null when the reference level is below the app's minimum usable
/// input (1 mV RMS, see `bodeGainDb`).
///
/// [phaseDeg] is the phase of the output relative to the reference in
/// degrees, estimated from the same acquisition; positive means the output
/// leads.
class MacroGainMetrics {
  const MacroGainMetrics({
    required this.output,
    required this.reference,
    required this.gainDb,
    required this.gainRatio,
    this.phaseDeg,
  });

  final SweepWaveformMetrics output;
  final SweepWaveformMetrics reference;
  final double? gainDb;
  final double? gainRatio;
  final double? phaseDeg;
}

/// Acquires both channels once and computes the gain between them.
///
/// The host application injects the connector; without one the `GAIN` metric
/// reports that waveform measurements are unavailable.
typedef MacroGainMeasurementConnector =
    Future<MacroGainMetrics?> Function({
      required Vxi11Instrument instrument,
      required int outputChannel,
      required int referenceChannel,
      required double expectedFundamentalHz,
    });

/// Connector used when the host did not provide a gain measurement.
Future<MacroGainMetrics?> unavailableMacroGainMeasurementConnector({
  required Vxi11Instrument instrument,
  required int outputChannel,
  required int referenceChannel,
  required double expectedFundamentalHz,
}) => throw const MacroMeasurementException(
  'Gain measurements are not available in this context.',
);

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

/// One read-only audio analysis session bound to a single acquisition
/// snapshot.
abstract class MacroAudioAnalysisSession {
  /// Runs one single-acquisition audio tool on the shared snapshot.
  Future<Map<String, dynamic>> analyze(
    String tool,
    Map<String, dynamic> arguments,
  );

  /// Releases any resources held by the session.
  Future<void> close();
}

/// Opens a read-only audio analysis session for `analyze(...)`.
typedef MacroAudioAnalysisConnector =
    Future<MacroAudioAnalysisSession> Function({
      required Vxi11Instrument instrument,
    });

/// Connector used when the host did not provide one.
Future<MacroAudioAnalysisSession> unavailableMacroAudioAnalysisConnector({
  required Vxi11Instrument instrument,
}) => throw const MacroMeasurementException(
  'Audio analysis is not available in this context.',
);
