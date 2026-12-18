import 'dart:math' as math;

import '../bode/bode_math.dart';
import '../bode/waveform_phase.dart';
import '../instrument/dart_vxi11.dart';
import '../waveform/analysis/sweep_point_measurements.dart';
import '../waveform/waveform_acquisition.dart';
import 'macro_measurement.dart';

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

/// Acquires the output and reference channels in one acquisition and computes
/// the AC-RMS gain and phase between them.
///
/// The gain is `20*log10(output.acRms / reference.acRms)`, the same value the
/// Bode sweep reports. The phase uses the same sign convention as the Bode
/// sweep (positive = output leads). Both traces must be enabled before the
/// acquisition.
Future<MacroGainMetrics?> measureMacroGain({
  required Vxi11Instrument instrument,
  required int outputChannel,
  required int referenceChannel,
  required double expectedFundamentalHz,
}) async {
  if (outputChannel < 1 ||
      outputChannel > 4 ||
      referenceChannel < 1 ||
      referenceChannel > 4 ||
      outputChannel == referenceChannel ||
      !expectedFundamentalHz.isFinite ||
      expectedFundamentalHz <= 0) {
    return null;
  }
  final raw = await WaveformAcquisition('').acquire(
    ch1: outputChannel == 1 || referenceChannel == 1,
    ch2: outputChannel == 2 || referenceChannel == 2,
    ch3: outputChannel == 3 || referenceChannel == 3,
    ch4: outputChannel == 4 || referenceChannel == 4,
    instr: instrument,
    maxTransferPoints: 250000,
  );
  final output = measureSweepWaveformFromRaw(
    raw: raw,
    channel: outputChannel,
    expectedFundamentalHz: expectedFundamentalHz,
  );
  final reference = measureSweepWaveformFromRaw(
    raw: raw,
    channel: referenceChannel,
    expectedFundamentalHz: expectedFundamentalHz,
  );
  if (output == null || reference == null) return null;
  final gainDb = bodeGainDb(reference.acRms, output.acRms);
  final gainRatio = gainDb == null
      ? null
      : math.pow(10, gainDb / 20).toDouble();
  final phaseDeg = estimatePhaseFromRaw(
    raw: raw,
    frequencyHz: expectedFundamentalHz,
    vinChannel: referenceChannel,
    voutChannel: outputChannel,
  );
  return MacroGainMetrics(
    output: output,
    reference: reference,
    gainDb: gainDb,
    gainRatio: gainRatio,
    phaseDeg: phaseDeg,
  );
}
