/// Complete set of waveform measurements for one sweep point.
///
/// The Bode sweep uses this module to derive every supported per-point value
/// from a single acquisition of the channel. The metrics are all computed from
/// the same record and the same Hann-windowed amplitude spectrum, so THD,
/// THD+N, SNR and SINAD describe the identical signal.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../waveform_converter.dart';
import '../waveform_models.dart';
import 'waveform_math.dart';

/// Predefined measurements of one acquired channel.
class SweepWaveformMetrics {
  const SweepWaveformMetrics({
    this.vpp,
    this.acRms,
    this.dcV,
    this.crestFactor,
    this.fundamentalHz,
    this.fundamentalVpk,
    this.thdPercent,
    this.thdPlusNoisePercent,
    this.snrDb,
    this.sinadDb,
  });

  final double? vpp;
  final double? acRms;
  final double? dcV;
  final double? crestFactor;
  final double? fundamentalHz;
  final double? fundamentalVpk;
  final double? thdPercent;
  final double? thdPlusNoisePercent;
  final double? snrDb;
  final double? sinadDb;
}

/// Measures all predefined metrics from [samples].
///
/// [expectedFundamentalHz] is the generator frequency for this sweep point.
/// The spectrum peak nearest to it supplies the fundamental; harmonics 2 to
/// [harmonicCount] supply the distortion power. Returns null when the record,
/// sample rate or fundamental frequency is unusable.
SweepWaveformMetrics? measureSweepWaveform({
  required List<double> samples,
  required double sampleRate,
  required double expectedFundamentalHz,
  int harmonicCount = 10,
}) {
  if (samples.length < 16 || sampleRate <= 0 || expectedFundamentalHz <= 0) {
    return null;
  }

  var sum = 0.0;
  var minimum = double.infinity;
  var maximum = -double.infinity;
  for (final value in samples) {
    sum += value;
    if (value < minimum) minimum = value;
    if (value > maximum) maximum = value;
  }
  final dcV = sum / samples.length;

  final centered = Float64List(samples.length);
  var sumSquares = 0.0;
  var peak = 0.0;
  for (var index = 0; index < samples.length; index++) {
    final value = samples[index] - dcV;
    centered[index] = value;
    sumSquares += value * value;
    final absolute = value.abs();
    if (absolute > peak) peak = absolute;
  }
  final acRms = math.sqrt(sumSquares / samples.length);
  final vpp = minimum.isFinite && maximum.isFinite ? maximum - minimum : null;
  final crestFactor = acRms > 1e-12 ? peak / acRms : null;

  final spectrum = computeSpectrum(centered, sampleRate);
  final resolution = spectrum.resolutionHz;
  if (resolution <= 0 || spectrum.amplitudes.length < 3) {
    return SweepWaveformMetrics(
      vpp: vpp,
      acRms: acRms,
      dcV: dcV,
      crestFactor: crestFactor,
    );
  }

  final expectedBin = (expectedFundamentalHz / resolution).round();
  var fundamentalBin = -1;
  var fundamentalVpk = 0.0;
  for (
    var bin = math.max(1, expectedBin - 2);
    bin <= math.min(spectrum.amplitudes.length - 1, expectedBin + 2);
    bin++
  ) {
    if (spectrum.amplitudes[bin] > fundamentalVpk) {
      fundamentalVpk = spectrum.amplitudes[bin];
      fundamentalBin = bin;
    }
  }
  if (fundamentalBin <= 0 || fundamentalVpk <= 1e-12) {
    return SweepWaveformMetrics(
      vpp: vpp,
      acRms: acRms,
      dcV: dcV,
      crestFactor: crestFactor,
    );
  }

  final estimatedFundamentalHz =
      spectrum.interpolatedPeakFrequency(fundamentalBin) ??
      expectedFundamentalHz;
  // The amplitude spectrum peak is attenuated when a tone falls between bins.
  // A least-squares fit at the estimated frequency gives the true amplitude
  // for the fundamental and every harmonic, which THD, THD+N, SNR and SINAD
  // depend on.
  double fittedAmplitude(double frequencyHz) {
    final omega = 2 * math.pi * frequencyHz / sampleRate;
    var cosineSum = 0.0;
    var sineSum = 0.0;
    for (var index = 0; index < centered.length; index++) {
      final phase = omega * index;
      cosineSum += centered[index] * math.cos(phase);
      sineSum += centered[index] * math.sin(phase);
    }
    return 2 *
        math.sqrt(cosineSum * cosineSum + sineSum * sineSum) /
        centered.length;
  }

  final fittedVpk = fittedAmplitude(expectedFundamentalHz);
  final fundamentalPower = fittedVpk > 1e-12
      ? fittedVpk * fittedVpk / 2
      : fundamentalVpk * fundamentalVpk / 2;
  final totalRmsSquared = acRms * acRms;
  final harmonicRmsSquared = <double>[];
  final count = harmonicCount.clamp(1, 20);
  for (var harmonic = 2; harmonic <= count; harmonic++) {
    final amplitude = fittedAmplitude(harmonic * expectedFundamentalHz);
    harmonicRmsSquared.add(amplitude * amplitude / 2);
  }
  final harmonicPower = harmonicRmsSquared.fold<double>(
    0.0,
    (total, value) => total + value,
  );
  final noiseDistortionPower = math.max(
    0.0,
    totalRmsSquared - fundamentalPower,
  );
  final noisePower = math.max(
    0.0,
    totalRmsSquared - fundamentalPower - harmonicPower,
  );

  double? ratioToPercent(double power) =>
      fundamentalPower > 0 ? 100 * math.sqrt(power / fundamentalPower) : null;
  double? ratioToDb(double numerator, double denominator) =>
      numerator > 0 && denominator > 0
      ? 10 * math.log(numerator / denominator) / math.ln10
      : null;

  return SweepWaveformMetrics(
    vpp: vpp,
    acRms: acRms,
    dcV: dcV,
    crestFactor: crestFactor,
    fundamentalHz: estimatedFundamentalHz,
    fundamentalVpk: fittedVpk > 1e-12 ? fittedVpk : fundamentalVpk,
    thdPercent: ratioToPercent(harmonicPower),
    thdPlusNoisePercent: ratioToPercent(noiseDistortionPower),
    snrDb: ratioToDb(fundamentalPower, noisePower),
    sinadDb: ratioToDb(fundamentalPower, noiseDistortionPower),
  );
}

/// Measures all predefined metrics from the raw record of [channel].
///
/// The channel bytes are converted with the recorded V/div and offset, and the
/// sparsing-aware effective sample rate is used for the frequency axis.
SweepWaveformMetrics? measureSweepWaveformFromRaw({
  required WaveformRawData raw,
  required int channel,
  required double expectedFundamentalHz,
  int harmonicCount = 10,
}) {
  final (bytes, vdiv, voffset) = switch (channel) {
    1 => (raw.ch1Raw, raw.vdivCh1, raw.voffsetCh1),
    2 => (raw.ch2Raw, raw.vdivCh2, raw.voffsetCh2),
    3 => (raw.ch3Raw, raw.vdivCh3, raw.voffsetCh3),
    4 => (raw.ch4Raw, raw.vdivCh4, raw.voffsetCh4),
    _ => (null, null, null),
  };
  if (bytes == null || vdiv == null || voffset == null || bytes.length < 16) {
    return null;
  }
  final voltages = WaveformConverter.convertVoltages(bytes, vdiv, voffset);
  return measureSweepWaveform(
    samples: voltages,
    sampleRate: raw.effectiveSampleRate,
    expectedFundamentalHz: expectedFundamentalHz,
    harmonicCount: harmonicCount,
  );
}
