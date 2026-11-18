import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_formula.dart';
import 'package:sdsremote/src/signal_generator/arbitrary_waveform.dart';
import 'package:sdsremote/src/signal_generator/models.dart';

void main() {
  const capabilities = SiggenArbCapabilities.jds6600;

  ArbDesignRequest request({
    String formula = 'sin(2*pi*f*t)',
    double frequencyHz = 1000,
    double amplitudeVpp = 3,
    double offsetV = 0,
    ArbDcMode dcMode = ArbDcMode.remove,
    ArbNormalization normalization = ArbNormalization.peak,
  }) {
    return ArbDesignRequest(
      channel: 1,
      slot: 1,
      formula: formula,
      frequencyHz: frequencyHz,
      amplitudeVpp: amplitudeVpp,
      offsetV: offsetV,
      dcMode: dcMode,
      normalization: normalization,
    );
  }

  group('ArbWaveformSynthesizer', () {
    test('normalizes a sine and reports its statistics', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(),
        capabilities: capabilities,
      );

      expect(result.normalizedSamples.length, capabilities.pointsPerSlot);
      expect(result.stats.peak, closeTo(1, 1e-9));
      expect(result.stats.rms, closeTo(1 / math.sqrt2, 1e-3));
      expect(result.stats.crestFactor, closeTo(math.sqrt2, 1e-3));
      expect(result.stats.fundamentalVpp, closeTo(3, 1e-3));
      expect(result.stats.thdPercent, closeTo(0, 1e-3));
      expect(result.stats.wrapDiscontinuity, isFalse);
      expect(result.warnings, isEmpty);
    });

    test('removes DC before peak normalization', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(formula: '1 + 0.5*sin(2*pi*f*t)'),
        capabilities: capabilities,
      );

      expect(result.stats.mean, closeTo(0, 1e-6));
      expect(result.stats.peak, closeTo(1, 1e-9));
    });

    test('keeps DC when requested', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(formula: '1 + 0.5*sin(2*pi*f*t)', dcMode: ArbDcMode.keep),
        capabilities: capabilities,
      );

      expect(result.stats.mean, greaterThan(0.5));
      expect(result.stats.peak, closeTo(1, 1e-9));
    });

    test('clips and warns when normalization is off', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(
          formula: '2*sin(2*pi*f*t)',
          normalization: ArbNormalization.none,
        ),
        capabilities: capabilities,
      );

      expect(result.stats.clippedSamples, greaterThan(0));
      expect(result.warnings.join(' '), contains('clipped'));
    });

    test('rejects a constant-zero waveform', () {
      expect(
        () => const ArbWaveformSynthesizer().synthesize(
          request(formula: '0*t'),
          capabilities: capabilities,
        ),
        throwsA(isA<ArbWaveformException>()),
      );
    });

    test('detects a period-boundary discontinuity', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(formula: 'x'),
        capabilities: capabilities,
      );

      expect(result.stats.wrapDiscontinuity, isTrue);
      expect(result.warnings.join(' '), contains('discontinuous'));
    });

    test('warns above the table repetition rate', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(frequencyHz: 1e6),
        capabilities: capabilities,
      );

      expect(result.warnings.join(' '), contains('skips table points'));
    });

    test('reports the third-harmonic content', () {
      final result = const ArbWaveformSynthesizer().synthesize(
        request(formula: 'sin(2*pi*f*t) + 0.2*sin(6*pi*f*t)'),
        capabilities: capabilities,
      );

      expect(result.stats.thdPercent, closeTo(20, 1));
      expect(result.stats.fundamentalVpp, greaterThan(3));
    });

    test('passes a compiled formula to the synthesizer', () {
      final compiled = ArbFormula.compile('sin(2*pi*f*t)');
      final result = const ArbWaveformSynthesizer().synthesize(
        request(),
        capabilities: capabilities,
        compiled: compiled,
      );

      expect(result.stats.peak, closeTo(1, 1e-9));
    });
    test('synthesizes a hand-drawn waveform without a formula', () {
      final design = request(
        formula: '',
      ).copyWith(drawnSamples: const [0.0, 1.0, 0.0, -1.0]);
      final result = const ArbWaveformSynthesizer().synthesize(
        design,
        capabilities: capabilities,
      );

      expect(result.normalizedSamples.length, capabilities.pointsPerSlot);
      expect(result.stats.peak, closeTo(1, 1e-9));
      expect(result.stats.fundamentalVpp, greaterThan(0));
      expect(result.stats.thdPercent, greaterThan(0));
    });

    test('round-trips drawn samples and includes them in the signature', () {
      final first = request(
        formula: '',
      ).copyWith(drawnSamples: const [0.0, 1.0, 0.0, -1.0]);
      final second = request(
        formula: '',
      ).copyWith(drawnSamples: const [0.0, 1.0, 0.0, 1.0]);

      expect(first.isDrawn, isTrue);
      expect(ArbDesignRequest.fromJson(first.toJson()).drawnSamples, [
        0.0,
        1.0,
        0.0,
        -1.0,
      ]);
      expect(first.signature, isNot(second.signature));
      expect(
        first.copyWith(formula: 'sin(2*pi*f*t)').signature,
        first.signature,
      );
    });

    test('smooths a hand-drawn waveform when requested', () {
      final drawing = List<double>.generate(
        256,
        (index) =>
            math.sin(2 * math.pi * index / 256) + (index.isEven ? 0.05 : -0.05),
      );
      final rawRequest = request(formula: '').copyWith(drawnSamples: drawing);
      final smoothRequest = rawRequest.copyWith(smoothDrawing: true);
      final raw = const ArbWaveformSynthesizer().synthesize(
        rawRequest,
        capabilities: capabilities,
      );
      final smooth = const ArbWaveformSynthesizer().synthesize(
        smoothRequest,
        capabilities: capabilities,
      );

      expect(smoothRequest.signature, isNot(rawRequest.signature));
      expect(smooth.stats.peak, closeTo(1, 1e-9));
      expect(
        _roughness(smooth.normalizedSamples),
        lessThan(_roughness(raw.normalizedSamples)),
      );
      expect(
        ArbDesignRequest.fromJson(smoothRequest.toJson()).smoothDrawing,
        isTrue,
      );
    });
  });

  group('smoothArbDrawing', () {
    test('removes a single-sample spike and keeps the length', () {
      final raw = List<double>.filled(256, 0.0);
      raw[10] = 1.0;

      final smoothed = smoothArbDrawing(raw);

      expect(smoothed.length, raw.length);
      expect(smoothed[10].abs(), lessThan(0.5));
    });

    test('reduces sample-to-sample roughness', () {
      final raw = List<double>.generate(
        256,
        (index) =>
            math.sin(2 * math.pi * index / 256) + (index.isEven ? 0.04 : -0.04),
      );

      final smoothed = smoothArbDrawing(raw);

      expect(_roughness(smoothed), lessThan(_roughness(raw)));
    });

    test('treats the drawing as one periodic table', () {
      final raw = List<double>.generate(
        256,
        (index) => math.sin(2 * math.pi * index / 256),
      );

      final smoothed = smoothArbDrawing(raw);

      expect((smoothed.last - smoothed.first).abs(), lessThan(0.05));
      expect(smoothed.first, closeTo(raw.first, 0.05));
    });
  });

  group('quantizeArbSample', () {
    test('maps the normalized range to 12-bit codes', () {
      expect(quantizeArbSample(-1, 4095), 0);
      expect(quantizeArbSample(1, 4095), 4095);
      expect(quantizeArbSample(0, 4095), 2048);
    });

    test('maps the normalized range to 14-bit codes', () {
      expect(quantizeArbSample(-1, 16383), 0);
      expect(quantizeArbSample(1, 16383), 16383);
      expect(quantizeArbSample(0, 16383), 8192);
    });

    test('clamps out-of-range values', () {
      expect(quantizeArbSample(-2, 4095), 0);
      expect(quantizeArbSample(2, 4095), 4095);
    });
  });
}

double _roughness(List<double> samples) {
  var sum = 0.0;
  for (var index = 0; index < samples.length; index++) {
    final delta = samples[(index + 1) % samples.length] - samples[index];
    sum += delta * delta;
  }
  return sum;
}
