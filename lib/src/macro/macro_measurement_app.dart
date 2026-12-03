import '../instrument/dart_vxi11.dart';
import '../waveform/analysis/sweep_point_measurements.dart';
import '../waveform/waveform_acquisition.dart';

/// Acquires one waveform from [instrument] and computes THD, SINAD and the
/// other sweep metrics for [channel].
///
/// This mirrors the per-point extras acquisition of the Bode plot; the
/// acquisition temporarily changes the trigger mode and restores it.
Future<SweepWaveformMetrics?> measureMacroWaveform({
  required Vxi11Instrument instrument,
  required int channel,
  required double expectedFundamentalHz,
}) async {
  if (channel < 1 ||
      channel > 4 ||
      !expectedFundamentalHz.isFinite ||
      expectedFundamentalHz <= 0) {
    return null;
  }
  final raw = await WaveformAcquisition('').acquire(
    ch1: channel == 1,
    ch2: channel == 2,
    ch3: channel == 3,
    ch4: channel == 4,
    instr: instrument,
    maxTransferPoints: 250000,
  );
  return measureSweepWaveformFromRaw(
    raw: raw,
    channel: channel,
    expectedFundamentalHz: expectedFundamentalHz,
  );
}
