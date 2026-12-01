/// Total harmonic distortion estimated from acquired time-domain samples.
///
/// Used by the Bode sweep to attach an additional value such as THD to each
/// sweep point without a separate audio analysis pass. The estimator works on
/// the raw record of one channel, so a frequency or amplitude sweep can report
/// gain and distortion for the same point.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../waveform_converter.dart';
import '../waveform_models.dart';
import 'waveform_math.dart';

/// Estimates THD in percent from [samples].
///
/// The fundamental amplitude and the amplitudes of harmonics 2 to
/// [harmonicCount] are read from the Hann-windowed amplitude spectrum.
/// Returns null when the record is too short, the sample rate or fundamental
/// is unusable, or no fundamental amplitude is present.
double? estimateThdPercentFromSamples({
  required List<double> samples,
  required double sampleRate,
  required double fundamentalHz,
  int harmonicCount = 10,
}) {
  if (samples.length < 8 || sampleRate <= 0 || fundamentalHz <= 0) {
    return null;
  }
  final spectrum = computeSpectrum(Float64List.fromList(samples), sampleRate);
  final count = harmonicCount.clamp(1, 20);
  final amplitudes = <double>[];
  for (var harmonic = 1; harmonic <= count; harmonic++) {
    amplitudes.add(spectrum.amplitudeNear(harmonic * fundamentalHz) ?? 0.0);
  }
  if (amplitudes.length < 2 || amplitudes.first <= 1e-12) return null;
  var harmonicPower = 0.0;
  for (var index = 1; index < amplitudes.length; index++) {
    harmonicPower += amplitudes[index] * amplitudes[index];
  }
  final percent = math.sqrt(harmonicPower) / amplitudes.first * 100;
  return percent.isFinite ? percent : null;
}

/// Estimates THD in percent from the raw record of [channel].
///
/// The channel bytes are converted with the recorded V/div and offset, and
/// the sparsing-aware effective sample rate is used for the frequency axis.
double? estimateThdPercentFromRaw({
  required WaveformRawData raw,
  required int channel,
  required double fundamentalHz,
  int harmonicCount = 10,
}) {
  final (bytes, vdiv, voffset) = switch (channel) {
    1 => (raw.ch1Raw, raw.vdivCh1, raw.voffsetCh1),
    2 => (raw.ch2Raw, raw.vdivCh2, raw.voffsetCh2),
    3 => (raw.ch3Raw, raw.vdivCh3, raw.voffsetCh3),
    4 => (raw.ch4Raw, raw.vdivCh4, raw.voffsetCh4),
    _ => (null, null, null),
  };
  if (bytes == null || vdiv == null || voffset == null || bytes.length < 8) {
    return null;
  }
  final voltages = WaveformConverter.convertVoltages(bytes, vdiv, voffset);
  return estimateThdPercentFromSamples(
    samples: voltages,
    sampleRate: raw.effectiveSampleRate,
    fundamentalHz: fundamentalHz,
    harmonicCount: harmonicCount,
  );
}
