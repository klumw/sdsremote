import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/bode/waveform_phase.dart';
import 'package:sdsremote/src/waveform/waveform_models.dart';

Uint8List _encodeBytes(List<double> volts, double vdiv) => Uint8List.fromList([
  for (final value in volts) ((value * 25 / vdiv).round()) & 0xFF,
]);

void main() {
  const frequency = 1000.0;

  List<double> sine(List<double> times, double phaseRadians) => times
      .map((time) => math.sin(2 * math.pi * frequency * time + phaseRadians))
      .toList(growable: false);

  List<double> makeTimes({int count = 4000}) =>
      List<double>.generate(count, (index) => index / 1e6);

  test('detects a lagging output', () {
    final times = makeTimes();
    final vin = sine(times, 0);
    final vout = sine(times, -math.pi / 4);

    final phase = estimatePhaseFromSamples(
      frequencyHz: frequency,
      times: times,
      vin: vin,
      vout: vout,
    );

    expect(phase, isNotNull);
    expect(phase!, closeTo(-45, 1.5));
  });

  test('estimatePhaseFromRaw supports CH3 and CH4', () {
    const sampleRate = 1e6;
    const count = 4000;
    final times = List<double>.generate(count, (index) => index / sampleRate);
    final vin = sine(times, 0);
    final vout = sine(times, math.pi / 4);
    final raw = WaveformRawData(
      ch3Raw: _encodeBytes(vin, 0.5),
      ch4Raw: _encodeBytes(vout, 0.5),
      vdivCh3: 0.5,
      voffsetCh3: 0,
      vdivCh4: 0.5,
      voffsetCh4: 0,
      timebase: 1e-4,
      trdl: 0,
      sampleRate: sampleRate,
    );

    final phase = estimatePhaseFromRaw(
      raw: raw,
      frequencyHz: frequency,
      vinChannel: 3,
      voutChannel: 4,
    );

    expect(phase, isNotNull);
    expect(phase!, closeTo(45, 3));
  });

  test('detects a leading output', () {
    final times = makeTimes();
    final vin = sine(times, 0);
    final vout = sine(times, math.pi / 4);

    final phase = estimatePhaseFromSamples(
      frequencyHz: frequency,
      times: times,
      vin: vin,
      vout: vout,
    );

    expect(phase, isNotNull);
    expect(phase!, closeTo(45, 1.5));
  });

  test('returns null without crossings', () {
    final times = makeTimes();
    final flat = List<double>.filled(times.length, 1.0);

    expect(
      estimatePhaseFromSamples(
        frequencyHz: frequency,
        times: times,
        vin: flat,
        vout: flat,
      ),
      isNull,
    );
  });

  test('returns null when the record is shorter than one period', () {
    final times = makeTimes(count: 20);
    final vin = sine(times, 0);
    final vout = sine(times, -math.pi / 4);

    expect(
      estimatePhaseFromSamples(
        frequencyHz: frequency,
        times: times,
        vin: vin,
        vout: vout,
      ),
      isNull,
    );
  });

  test('ignores quantisation chatter on the opposite edge near -180°', () {
    const sampleRate = 1e6;
    const count = 5000;
    const lagDegrees = 170.43;
    final lag = lagDegrees * math.pi / 180.0;
    final times = List<double>.generate(count, (i) => i / sampleRate);
    final vin = [for (final t in times) math.sin(2 * math.pi * frequency * t)];
    const lsb = 0.004;
    final vout = [
      for (final t in times)
        ((0.1 * math.sin(2 * math.pi * frequency * t - lag)) / lsb)
                .round()
                .toDouble() *
            lsb,
    ];

    // Reproduce the small CH2 waveform at 0.1 V/div: 25 LSB of amplitude and
    // a short upward bounce while the falling edge crosses the mid level.
    // Without hysteresis the bounce is the closest rising crossing to the
    // next Vin edge and pulls the estimate from -170° to about +9°.
    final fallingOffset =
        ((lag + math.pi) / (2 * math.pi * frequency) * sampleRate).round();
    final cycleSamples = (sampleRate / frequency).round();
    for (var cycle = 0; cycle < 5; cycle++) {
      final index = fallingOffset + cycle * cycleSamples;
      if (index + 2 >= count) break;
      vout[index] = -lsb;
      vout[index + 1] = lsb;
      vout[index + 2] = -2 * lsb;
    }

    final phase = estimatePhaseFromSamples(
      frequencyHz: frequency,
      times: times,
      vin: vin,
      vout: vout,
    );

    expect(phase, isNotNull);
    expect(phase!, closeTo(-lagDegrees, 2.0));
  });

  test('wraps a lag beyond 180° into the lead range', () {
    final times = makeTimes();
    const lagDegrees = 217.41;
    final vin = sine(times, 0);
    final vout = sine(times, -lagDegrees * math.pi / 180.0);

    final phase = estimatePhaseFromSamples(
      frequencyHz: frequency,
      times: times,
      vin: vin,
      vout: vout,
    );

    expect(phase, isNotNull);
    expect(phase!, closeTo(360.0 - lagDegrees, 2.0));
  });

  test('uses the median delay when one spurious edge is confirmed', () {
    const sampleRate = 1e6;
    const count = 5000;
    const lagDegrees = 170.43;
    final lag = lagDegrees * math.pi / 180.0;
    final times = List<double>.generate(count, (i) => i / sampleRate);
    final vin = [for (final t in times) math.sin(2 * math.pi * frequency * t)];
    final vout = [
      for (final t in times) math.sin(2 * math.pi * frequency * t - lag),
    ];

    // One large bounce passes the 10 % hysteresis and produces a confirmed
    // spurious rising edge near the next Vin crossing. The remaining cycles
    // agree, so the median delay ignores this outlier.
    final fallingOffset =
        ((lag + math.pi) / (2 * math.pi * frequency) * sampleRate).round();
    vout[fallingOffset] = -0.3;
    vout[fallingOffset + 1] = 0.3;
    vout[fallingOffset + 2] = -0.3;

    final phase = estimatePhaseFromSamples(
      frequencyHz: frequency,
      times: times,
      vin: vin,
      vout: vout,
    );

    expect(phase, isNotNull);
    expect(phase!, closeTo(-lagDegrees, 2.0));
  });
}
