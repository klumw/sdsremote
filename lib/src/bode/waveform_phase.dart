/// Phase estimation from two acquired waveforms.
///
/// Uses the full-resolution raw samples (not the display path, which skips
/// samples and downsamples). The sign convention matches the Bode sweep:
/// `phase = -360 * f * (tVout - tVin)`, so a lagging output gives a negative
/// phase and a leading output a positive one.
library;

import '../waveform/waveform_converter.dart';
import '../waveform/waveform_models.dart';
import 'bode_math.dart';

/// Estimates the phase between Vin and Vout from raw JDS/Siglent waveform
/// data, or returns null when the record does not contain enough information.
double? estimatePhaseFromRaw({
  required WaveformRawData raw,
  required double frequencyHz,
  required int vinChannel,
  required int voutChannel,
}) {
  final vin = _channelPoints(raw, vinChannel);
  final vout = _channelPoints(raw, voutChannel);
  if (vin.length < 3 || vout.length < 3) return null;

  final times = vin.map((point) => point.$1).toList(growable: false);
  final vinVolts = vin.map((point) => point.$2).toList(growable: false);
  final voutVolts = vout.map((point) => point.$2).toList(growable: false);
  return estimatePhaseFromSamples(
    frequencyHz: frequencyHz,
    times: times,
    vin: vinVolts,
    vout: voutVolts,
  );
}

/// Pure phase estimator for tests and the raw-data adapter.
double? estimatePhaseFromSamples({
  required double frequencyHz,
  required List<double> times,
  required List<double> vin,
  required List<double> vout,
}) {
  if (!frequencyHz.isFinite || frequencyHz <= 0) return null;
  if (times.length != vin.length ||
      times.length != vout.length ||
      times.length < 3) {
    return null;
  }

  final span = times.last - times.first;
  if (!span.isFinite || span < 1.0 / frequencyHz) return null;

  final vinLevel = _midLevel(vin);
  final voutLevel = _midLevel(vout);
  // Quantised or noisy small signals chatter across the mid level near a zero
  // crossing. Requiring the signal to move 10 % of its peak-to-peak range past
  // the level before accepting the edge rejects those spurious crossings;
  // the edge time is still interpolated at the exact mid-level crossing.
  final vinCrossings = _risingCrossings(
    times,
    vin,
    vinLevel,
    hysteresis: _range(vin) * 0.1,
  );
  final voutCrossings = _risingCrossings(
    times,
    vout,
    voutLevel,
    hysteresis: _range(vout) * 0.1,
  );
  if (vinCrossings.isEmpty || voutCrossings.isEmpty) return null;

  // Pair each Vout rising edge with the nearest Vin rising edge within half a
  // period. This also handles a leading output whose matching crossing lies
  // before the first Vin crossing in the record. The phase uses the median
  // delay over all cycles so one remaining outlier crossing cannot decide it.
  final period = 1.0 / frequencyHz;
  final delays = <double>[];
  for (final voutCrossing in voutCrossings) {
    double? nearestVin;
    var nearestDistance = double.infinity;
    for (final vinCrossing in vinCrossings) {
      final distance = (voutCrossing - vinCrossing).abs();
      if (distance <= period * 0.5 && distance < nearestDistance) {
        nearestDistance = distance;
        nearestVin = vinCrossing;
      }
    }
    if (nearestVin != null) delays.add(voutCrossing - nearestVin);
  }
  if (delays.isEmpty) return null;

  delays.sort();
  final middle = delays.length ~/ 2;
  final delay = delays.length.isOdd
      ? delays[middle]
      : (delays[middle - 1] + delays[middle]) / 2.0;
  return phaseFromDelay(frequencyHz, delay);
}

List<(double, double)> _channelPoints(WaveformRawData raw, int channel) {
  final (bytes, vdiv, voffset) = switch (channel) {
    1 => (raw.ch1Raw, raw.vdivCh1, raw.voffsetCh1),
    2 => (raw.ch2Raw, raw.vdivCh2, raw.voffsetCh2),
    3 => (raw.ch3Raw, raw.vdivCh3, raw.voffsetCh3),
    4 => (raw.ch4Raw, raw.vdivCh4, raw.voffsetCh4),
    _ => (null, null, null),
  };
  if (bytes == null || vdiv == null || voffset == null || bytes.length < 3) {
    return const [];
  }

  final voltages = WaveformConverter.convertVoltages(bytes, vdiv, voffset);
  final times = WaveformConverter.computeTimeAxis(
    bytes.length,
    raw.trdl,
    raw.timebase,
    raw.sampleRate,
    triggerPosition: raw.triggerPosition,
  );
  return [
    for (var index = 0; index < bytes.length; index++)
      (times[index], voltages[index]),
  ];
}

double _midLevel(List<double> values) {
  var min = double.infinity;
  var max = double.negativeInfinity;
  for (final value in values) {
    if (value < min) min = value;
    if (value > max) max = value;
  }
  return (min + max) / 2.0;
}

double _range(List<double> values) {
  var min = double.infinity;
  var max = double.negativeInfinity;
  for (final value in values) {
    if (value < min) min = value;
    if (value > max) max = value;
  }
  final range = max - min;
  return range.isFinite && range > 0 ? range : 0;
}

List<double> _risingCrossings(
  List<double> times,
  List<double> values,
  double level, {
  double hysteresis = 0.0,
}) {
  final crossings = <double>[];
  var armed = values.isNotEmpty && values.first <= level;
  double? candidate;
  for (var index = 1; index < values.length; index++) {
    final previous = values[index - 1];
    final current = values[index];
    if (armed &&
        candidate == null &&
        previous <= level &&
        current > level &&
        current != previous) {
      final fraction = (level - previous) / (current - previous);
      candidate =
          times[index - 1] + fraction * (times[index] - times[index - 1]);
    }
    if (armed && candidate != null && current >= level + hysteresis) {
      crossings.add(candidate);
      armed = false;
      candidate = null;
    } else if (current <= level - hysteresis) {
      armed = true;
      candidate = null;
    } else if (armed && candidate != null && current < level) {
      // The signal fell back below the mid level before confirming the edge:
      // noise chatter, not a rising crossing.
      candidate = null;
    }
  }
  return crossings;
}
