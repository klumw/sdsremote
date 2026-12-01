import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/bode/bode_math.dart';
import 'package:sdsremote/src/bode/bode_models.dart';
import 'package:sdsremote/src/signal_generator/models.dart';

void main() {
  group('frequency points', () {
    test('logarithmic endpoints and midpoint', () {
      const config = BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 10000,
        pointCount: 3,
      );
      final points = buildFrequencyPoints(config);
      expect(points.length, 3);
      expect(points.first, closeTo(100, 1e-9));
      expect(points[1], closeTo(1000, 1e-6));
      expect(points.last, closeTo(10000, 1e-6));
    });

    test('linear endpoints and midpoint', () {
      const config = BodeConfig(
        startFrequencyHz: 100,
        stopFrequencyHz: 10000,
        pointCount: 3,
        spacing: BodeSpacing.linear,
      );
      final points = buildFrequencyPoints(config);
      expect(points, [100, 5050, 10000]);
    });

    test('rejects invalid ranges', () {
      expect(
        () => buildFrequencyPoints(
          const BodeConfig(startFrequencyHz: 0, stopFrequencyHz: 100),
        ),
        throwsArgumentError,
      );
      expect(
        () => buildFrequencyPoints(
          const BodeConfig(startFrequencyHz: 100, stopFrequencyHz: 100),
        ),
        throwsArgumentError,
      );
      expect(
        () => buildFrequencyPoints(const BodeConfig(pointCount: 51)),
        throwsArgumentError,
      );
    });
  });

  group('amplitude points', () {
    test('linear endpoints and midpoint', () {
      const config = BodeConfig(
        mode: BodeMode.amplitudeSweep,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 5,
        pointCount: 3,
        amplitudeSpacing: BodeSpacing.linear,
      );
      expect(buildAmplitudePoints(config), [1, 3, 5]);
    });

    test('logarithmic endpoints and midpoint', () {
      const config = BodeConfig(
        mode: BodeMode.amplitudeSweep,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 100,
        pointCount: 3,
        amplitudeSpacing: BodeSpacing.logarithmic,
      );
      final points = buildAmplitudePoints(config);
      expect(points.length, 3);
      expect(points.first, closeTo(1, 1e-9));
      expect(points[1], closeTo(10, 1e-6));
      expect(points.last, closeTo(100, 1e-6));
    });

    test('accepts the minimum start amplitude', () {
      final points = buildAmplitudePoints(
        const BodeConfig(
          mode: BodeMode.amplitudeSweep,
          startAmplitudeVpp: 0.1,
          stopAmplitudeVpp: 1,
          pointCount: 2,
          amplitudeSpacing: BodeSpacing.linear,
        ),
      );
      expect(points, [0.1, 1.0]);
    });

    test('rejects invalid ranges', () {
      expect(
        () => buildAmplitudePoints(
          const BodeConfig(
            mode: BodeMode.amplitudeSweep,
            startAmplitudeVpp: 5,
            stopAmplitudeVpp: 5,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => buildAmplitudePoints(
          const BodeConfig(
            mode: BodeMode.amplitudeSweep,
            startAmplitudeVpp: 0,
            stopAmplitudeVpp: 5,
            amplitudeSpacing: BodeSpacing.logarithmic,
          ),
        ),
        throwsArgumentError,
      );
      expect(
        () => buildAmplitudePoints(
          const BodeConfig(mode: BodeMode.amplitudeSweep, pointCount: 51),
        ),
        throwsArgumentError,
      );
    });
  });

  group('phase', () {
    test('wraps into (-180, 180]', () {
      expect(wrapPhaseDeg(0), 0);
      expect(wrapPhaseDeg(180), 180);
      expect(wrapPhaseDeg(-180), 180);
      expect(wrapPhaseDeg(190), closeTo(-170, 1e-9));
      expect(wrapPhaseDeg(-190), closeTo(170, 1e-9));
      expect(wrapPhaseDeg(540), closeTo(180, 1e-9));
    });

    test('phase from delay follows -360 f dt', () {
      expect(phaseFromDelay(1000, 0), 0);
      expect(phaseFromDelay(1000, 0.000125), closeTo(-45, 1e-9));
      expect(phaseFromDelay(1000, -0.000125), closeTo(45, 1e-9));
    });
  });

  group('gain', () {
    test('computes the plain dB ratio', () {
      expect(bodeGainDb(1, 0.5), closeTo(-6.0206, 1e-3));
      expect(bodeGainDb(1, 2), closeTo(6.0206, 1e-3));
    });

    test('rejects missing or too-small input', () {
      expect(bodeGainDb(null, 1), isNull);
      expect(bodeGainDb(0, 1), isNull);
      expect(bodeGainDb(bodeMinVinRms / 2, 1), isNull);
    });

    test('allows a very small output (deep stopband)', () {
      expect(bodeGainDb(1, 1e-5), closeTo(-100, 1e-6));
    });
  });

  group('validation', () {
    const lite = Jds6600DeviceInfo(modelMHz: 15, serialNumber: 1);

    test('default config is valid for a Lite', () {
      expect(validateBodeConfig(const BodeConfig(), lite), isNull);
    });

    test('rejects invalid ranges, counts and channels', () {
      expect(
        validateBodeConfig(const BodeConfig(startFrequencyHz: 0), lite),
        contains('Start frequency'),
      );
      expect(
        validateBodeConfig(
          const BodeConfig(startFrequencyHz: 1000, stopFrequencyHz: 100),
          lite,
        ),
        contains('Stop frequency'),
      );
      expect(
        validateBodeConfig(const BodeConfig(pointCount: 1), lite),
        contains('Point count'),
      );
      expect(
        validateBodeConfig(const BodeConfig(pointCount: 51), lite),
        contains('between 2 and 50'),
      );
      expect(
        validateBodeConfig(
          const BodeConfig(vinChannel: 1, voutChannel: 1),
          lite,
        ),
        contains('different'),
      );
      expect(
        validateBodeConfig(
          const BodeConfig(vinChannel: 3, voutChannel: 2),
          lite,
        ),
        contains('Input channel'),
      );
    });

    test('rejects frequencies and amplitudes outside the generator limits', () {
      expect(
        validateBodeConfig(const BodeConfig(stopFrequencyHz: 20e6), lite),
        contains('exceeds'),
      );
      expect(
        validateBodeConfig(const BodeConfig(amplitudeVpp: 25), lite),
        contains('Amplitude'),
      );
      expect(
        validateBodeConfig(const BodeConfig(amplitudeVpp: 0.04), lite),
        contains('at least 0.05 Vpp'),
      );
      expect(
        validateBodeConfig(const BodeConfig(amplitudeVpp: 0.05), lite),
        isNull,
      );
    });

    test('validates amplitude sweeps against generator limits', () {
      const valid = BodeConfig(
        mode: BodeMode.amplitudeSweep,
        sweepFrequencyHz: 1000,
        startAmplitudeVpp: 1,
        stopAmplitudeVpp: 10,
      );
      expect(validateBodeConfig(valid, lite), isNull);
      expect(
        validateBodeConfig(valid.copyWith(sweepFrequencyHz: 0), lite),
        contains('Sweep frequency'),
      );
      expect(
        validateBodeConfig(valid.copyWith(stopAmplitudeVpp: 0.05), lite),
        contains('Stop amplitude'),
      );
      expect(
        validateBodeConfig(valid.copyWith(stopAmplitudeVpp: 20.1), lite),
        contains('Amplitude'),
      );
      expect(
        validateBodeConfig(valid.copyWith(sweepFrequencyHz: 20e6), lite),
        contains('exceeds'),
      );
      expect(
        validateBodeConfig(valid.copyWith(startAmplitudeVpp: 0.1), lite),
        isNull,
      );
      expect(
        validateBodeConfig(valid.copyWith(startAmplitudeVpp: 0.05), lite),
        contains('at least 0.1 Vpp'),
      );
      expect(
        validateBodeConfig(
          valid.copyWith(
            startAmplitudeVpp: 0,
            stopAmplitudeVpp: 5,
            amplitudeSpacing: BodeSpacing.logarithmic,
          ),
          lite,
        ),
        contains('at least 0.1 Vpp'),
      );
    });
  });

  group('FY6900 validation', () {
    const fy60 = Jds6600DeviceInfo(
      modelMHz: 60,
      serialNumber: 1,
      family: SiggenFamily.fy6900,
      modelNameOverride: 'FY6900-60M',
    );
    const fy30 = Jds6600DeviceInfo(
      modelMHz: 30,
      serialNumber: 1,
      family: SiggenFamily.fy6900,
      modelNameOverride: 'FY6900-30M',
    );

    test('sine frequency limit follows the identified model', () {
      expect(
        validateBodeConfig(const BodeConfig(stopFrequencyHz: 60e6), fy60),
        isNull,
      );
      expect(
        validateBodeConfig(const BodeConfig(stopFrequencyHz: 60.1e6), fy60),
        contains('FY6900-60M'),
      );
      expect(
        validateBodeConfig(const BodeConfig(stopFrequencyHz: 30e6), fy30),
        isNull,
      );
      expect(
        validateBodeConfig(const BodeConfig(stopFrequencyHz: 30.1e6), fy30),
        contains('FY6900-30M'),
      );
    });

    test('square and triangle use their own limits', () {
      expect(
        validateBodeConfig(
          const BodeConfig(
            stopFrequencyHz: 25e6,
            waveform: Jds6600Waveform.square,
          ),
          fy60,
        ),
        isNull,
      );
      expect(
        validateBodeConfig(
          const BodeConfig(
            stopFrequencyHz: 25.1e6,
            waveform: Jds6600Waveform.square,
          ),
          fy60,
        ),
        contains('exceeds'),
      );
      expect(
        validateBodeConfig(
          const BodeConfig(
            stopFrequencyHz: 10e6,
            waveform: Jds6600Waveform.triangle,
          ),
          fy60,
        ),
        isNull,
      );
      expect(
        validateBodeConfig(
          const BodeConfig(
            stopFrequencyHz: 10.1e6,
            waveform: Jds6600Waveform.triangle,
          ),
          fy60,
        ),
        contains('exceeds'),
      );
    });

    test('amplitude bands and offset limits follow the model', () {
      expect(
        validateBodeConfig(
          const BodeConfig(stopFrequencyHz: 1e6, amplitudeVpp: 24),
          fy60,
        ),
        isNull,
      );
      expect(
        validateBodeConfig(
          const BodeConfig(stopFrequencyHz: 1e6, amplitudeVpp: 24.1),
          fy60,
        ),
        contains('Amplitude'),
      );
      expect(
        validateBodeConfig(
          const BodeConfig(stopFrequencyHz: 1e6, offsetV: 12),
          fy60,
        ),
        isNull,
      );
      expect(
        validateBodeConfig(
          const BodeConfig(stopFrequencyHz: 1e6, offsetV: 12.1),
          fy60,
        ),
        contains('Offset'),
      );
      // Above 20 MHz the FY6900 offset range drops to ±2.5 V.
      expect(
        validateBodeConfig(
          const BodeConfig(stopFrequencyHz: 21e6, offsetV: 3),
          fy60,
        ),
        contains('Offset'),
      );
    });
  });

  test('effective settling uses at least three periods and 800 ms', () {
    const config = BodeConfig(settling: Duration.zero);
    expect(effectiveSettling(config, 2).inMilliseconds, 1500);
    expect(effectiveSettling(config, 1000).inMilliseconds, 800);
    expect(
      effectiveSettling(
        const BodeConfig(settling: Duration(seconds: 1)),
        1000,
      ).inMilliseconds,
      1000,
    );
    expect(effectiveSettling(config, 0.1).inMilliseconds, 5000);
  });

  test('parses the last number from scope responses', () {
    expect(parseLastNumber('C1:PAVA RMS,1.234E-01V'), closeTo(0.1234, 1e-9));
    expect(parseLastNumber('C1-C2:MEAD PHA,-45.0'), -45);
    expect(parseLastNumber('***'), isNull);
  });

  test('parses PAVA peak-to-peak responses', () {
    expect(
      parsePavaValue('C2:PAVA PKPK,3.000000E+00V', 2, 'PKPK'),
      closeTo(3, 1e-9),
    );
    expect(parsePavaValue('C1:PAVA RMS,1.234E-01V', 1, 'PKPK'), isNull);
    expect(parsePavaRms('C1:PAVA RMS,1.234E-01V', 1), closeTo(0.1234, 1e-9));
  });

  test('parses the AC RMS and DC mean PAVA responses', () {
    expect(
      parsePavaAcRms('C1:PAVA STDEV,3.536000E-01V', 1),
      closeTo(0.3536, 1e-9),
    );
    expect(parsePavaAcRms('C1:PAVA RMS,1.234E-01V', 1), isNull);
    expect(parsePavaMean('C2:PAVA MEAN,3.000000E+00V', 2), closeTo(3, 1e-9));
  });

  group('minimumVdivForOffset', () {
    test('allows fine scales while the offset fits within 2 V', () {
      expect(minimumVdivForOffset(0), 0.0005);
      expect(minimumVdivForOffset(2), 0.0005);
      expect(minimumVdivForOffset(-2), 0.0005);
    });

    test('requires at least 200 mV/div above 2 V', () {
      expect(minimumVdivForOffset(2.1), 0.2);
      expect(minimumVdivForOffset(-3), 0.2);
      expect(minimumVdivForOffset(12), 0.2);
      expect(minimumVdivForOffset(20), 0.2);
    });

    test('requires coarser scales for very large offsets', () {
      expect(minimumVdivForOffset(20.1), 2.0);
      expect(minimumVdivForOffset(200), 2.0);
      expect(minimumVdivForOffset(200.1), 10.0);
    });

    test('falls back to the coarsest scale for non-finite values', () {
      expect(minimumVdivForOffset(double.infinity), 10.0);
      expect(minimumVdivForOffset(double.nan), 10.0);
    });
  });

  test('formats frequency labels', () {
    expect(formatFrequencyHz(100), '100 Hz');
    expect(formatFrequencyHz(1000), '1 kHz');
    expect(formatFrequencyHz(1.5e6), '1.5 MHz');
  });

  group('noiseCorrectedVpp', () {
    test('subtracts half the measured noise peak-to-peak value', () {
      expect(noiseCorrectedVpp(0.56, 0.20), closeTo(0.46, 1e-9));
      expect(noiseCorrectedVpp(4.48, 0.20), closeTo(4.38, 1e-9));
    });

    test('never returns a negative amplitude', () {
      expect(noiseCorrectedVpp(0.1, 0.3), 0);
    });

    test('keeps the value when no noise floor is known', () {
      expect(noiseCorrectedVpp(1.2, null), 1.2);
      expect(noiseCorrectedVpp(1.2, 0), 1.2);
    });
  });

  group('bodeBelowAmplitudeSweepVppNote', () {
    test('flags each channel below 0.1 Vpp', () {
      expect(bodeBelowAmplitudeSweepVppNote(2, 2), isNull);
      expect(bodeBelowAmplitudeSweepVppNote(0.1, 0.1), isNull);
      expect(bodeBelowAmplitudeSweepVppNote(0.05, 2), 'Vin below 0.1 Vpp');
      expect(bodeBelowAmplitudeSweepVppNote(2, 0.05), 'Vout below 0.1 Vpp');
      expect(
        bodeBelowAmplitudeSweepVppNote(0.05, 0.02),
        'Vin and Vout below 0.1 Vpp',
      );
    });

    test('does not flag missing values', () {
      expect(bodeBelowAmplitudeSweepVppNote(null, 2), isNull);
      expect(bodeBelowAmplitudeSweepVppNote(2, null), isNull);
      expect(bodeBelowAmplitudeSweepVppNote(null, null), isNull);
    });
  });
}
