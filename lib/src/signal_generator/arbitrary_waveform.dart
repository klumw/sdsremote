/// Domain model and synthesis of arbitrary waveform tables.
///
/// A [ArbDesignRequest] describes one formula and the generator settings that
/// accompany it. [ArbWaveformSynthesizer] evaluates the formula, removes DC if
/// requested, normalizes the shape to peak ±1 and computes statistics for the
/// preview and the AI tools. Device-specific quantization is deliberately
/// left to the protocol classes.
library;

import 'dart:math' as math;

import 'arbitrary_formula.dart';
import 'models.dart';

/// Whether the waveform keeps its DC component or has it removed.
enum ArbDcMode { keep, remove }

/// How the shape is scaled to the device's normalized range.
enum ArbNormalization { peak, none }

/// A request to design and apply one arbitrary waveform.
class ArbDesignRequest {
  const ArbDesignRequest({
    required this.channel,
    required this.slot,
    required this.formula,
    required this.frequencyHz,
    required this.amplitudeVpp,
    required this.offsetV,
    this.phaseDeg = 0.0,
    this.dcMode = ArbDcMode.remove,
    this.normalization = ArbNormalization.peak,
    this.drawnSamples,
    this.smoothDrawing = false,
  });

  factory ArbDesignRequest.fromJson(Map<String, dynamic> json) {
    return ArbDesignRequest(
      channel: _asInt(json['channel'], 1),
      slot: _asInt(json['slot'], 1),
      formula: '${json['formula'] ?? ''}',
      frequencyHz: _asDouble(json['frequencyHz'], 1000.0),
      amplitudeVpp: _asDouble(json['amplitudeVpp'], 1.0),
      offsetV: _asDouble(json['offsetV'], 0.0),
      phaseDeg: _asDouble(json['phaseDeg'], 0.0),
      dcMode: _enumByName(ArbDcMode.values, json['dcMode'], ArbDcMode.remove),
      normalization: _enumByName(
        ArbNormalization.values,
        json['normalization'],
        ArbNormalization.peak,
      ),
      drawnSamples: parseArbDrawnSamples(json['drawnSamples']),
      smoothDrawing: json['smoothDrawing'] == true,
    );
  }

  final int channel;
  final int slot;
  final String formula;
  final double frequencyHz;
  final double amplitudeVpp;
  final double offsetV;
  final double phaseDeg;
  final ArbDcMode dcMode;
  final ArbNormalization normalization;

  /// Hand-drawn normalized samples over one period, or null for a formula.
  final List<double>? drawnSamples;

  /// Whether a hand-drawn waveform is cleaned before it is uploaded.
  ///
  /// Smoothing uses a periodic filter: hand jitter is removed and the end of
  /// the period joins the beginning as one continuous curve.
  final bool smoothDrawing;

  bool get isDrawn => drawnSamples != null && drawnSamples!.length >= 2;

  /// Deterministic fingerprint used to require a preview before applying.
  ///
  /// A hand-drawn design ignores its formula: only the drawing and the
  /// generator settings define the uploaded waveform.
  String get signature => [
    channel,
    slot,
    isDrawn ? '' : formula.trim(),
    frequencyHz.toStringAsFixed(9),
    amplitudeVpp.toStringAsFixed(6),
    offsetV.toStringAsFixed(6),
    phaseDeg.toStringAsFixed(6),
    dcMode.name,
    normalization.name,
    smoothDrawing ? 'smooth' : 'raw',
    _drawingSignature(drawnSamples),
  ].join('|');

  Map<String, dynamic> toJson() => {
    'channel': channel,
    'slot': slot,
    'formula': formula,
    'frequencyHz': frequencyHz,
    'amplitudeVpp': amplitudeVpp,
    'offsetV': offsetV,
    'phaseDeg': phaseDeg,
    'dcMode': dcMode.name,
    'normalization': normalization.name,
    'smoothDrawing': smoothDrawing,
    if (drawnSamples != null) 'drawnSamples': drawnSamples,
  };

  ArbDesignRequest copyWith({
    int? channel,
    int? slot,
    String? formula,
    double? frequencyHz,
    double? amplitudeVpp,
    double? offsetV,
    double? phaseDeg,
    ArbDcMode? dcMode,
    ArbNormalization? normalization,
    List<double>? drawnSamples,
    bool clearDrawnSamples = false,
    bool? smoothDrawing,
  }) {
    return ArbDesignRequest(
      channel: channel ?? this.channel,
      slot: slot ?? this.slot,
      formula: formula ?? this.formula,
      frequencyHz: frequencyHz ?? this.frequencyHz,
      amplitudeVpp: amplitudeVpp ?? this.amplitudeVpp,
      offsetV: offsetV ?? this.offsetV,
      phaseDeg: phaseDeg ?? this.phaseDeg,
      dcMode: dcMode ?? this.dcMode,
      normalization: normalization ?? this.normalization,
      drawnSamples: clearDrawnSamples
          ? null
          : (drawnSamples ?? this.drawnSamples),
      smoothDrawing: smoothDrawing ?? this.smoothDrawing,
    );
  }
}

/// A synthesis or waveform-validation failure.
class ArbWaveformException implements Exception {
  const ArbWaveformException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Display statistics of a synthesized waveform.
class ArbWaveformStats {
  const ArbWaveformStats({
    required this.sampleCount,
    required this.periodSeconds,
    required this.peak,
    required this.rms,
    required this.crestFactor,
    required this.mean,
    required this.min,
    required this.max,
    required this.wrapStep,
    required this.wrapDiscontinuity,
    required this.clippedSamples,
    required this.fundamentalVpp,
    required this.thdPercent,
  });

  final int sampleCount;
  final double periodSeconds;
  final double peak;
  final double rms;
  final double crestFactor;
  final double mean;
  final double min;
  final double max;
  final double wrapStep;
  final bool wrapDiscontinuity;
  final int clippedSamples;

  /// Peak-to-peak voltage of the fundamental component at the requested
  /// generator amplitude.
  final double fundamentalVpp;

  /// Total harmonic distortion relative to the fundamental, in percent.
  final double thdPercent;

  Map<String, dynamic> toJson() => {
    'sampleCount': sampleCount,
    'periodSeconds': periodSeconds,
    'peak': peak,
    'rms': rms,
    'crestFactor': crestFactor,
    'mean': mean,
    'min': min,
    'max': max,
    'wrapStep': wrapStep,
    'wrapDiscontinuity': wrapDiscontinuity,
    'clippedSamples': clippedSamples,
    'fundamentalVpp': fundamentalVpp,
    'thdPercent': thdPercent,
  };
}

/// The normalized samples and display information for one design request.
class ArbWaveformResult {
  const ArbWaveformResult({
    required this.request,
    required this.normalizedSamples,
    required this.stats,
    required this.warnings,
  });

  final ArbDesignRequest request;

  /// Normalized shape in `-1..1`, length equals the device point count.
  final List<double> normalizedSamples;

  final ArbWaveformStats stats;
  final List<String> warnings;

  /// A reduced preview suitable for IPC, chat cards and small plots.
  List<double> preview({int maxPoints = 128}) {
    if (normalizedSamples.length <= maxPoints) {
      return List.unmodifiable(normalizedSamples);
    }
    final result = <double>[];
    final step = normalizedSamples.length / maxPoints;
    for (var index = 0; index < maxPoints; index++) {
      final start = (index * step).floor();
      final end = ((index + 1) * step).ceil().clamp(
        start + 1,
        normalizedSamples.length,
      );
      var minValue = normalizedSamples[start];
      var maxValue = normalizedSamples[start];
      for (var sample = start + 1; sample < end; sample++) {
        final value = normalizedSamples[sample];
        if (value < minValue) minValue = value;
        if (value > maxValue) maxValue = value;
      }
      result.add((minValue + maxValue) / 2);
    }
    return List.unmodifiable(result);
  }

  Map<String, dynamic> toJson() => {
    'request': request.toJson(),
    'stats': stats.toJson(),
    'warnings': warnings,
    'preview': preview(),
  };
}

/// Evaluates a formula and produces a normalized waveform table.
class ArbWaveformSynthesizer {
  const ArbWaveformSynthesizer();

  ArbWaveformResult synthesize(
    ArbDesignRequest request, {
    required SiggenArbCapabilities capabilities,
    ArbFormula? compiled,
  }) {
    if (!request.frequencyHz.isFinite || request.frequencyHz <= 0) {
      throw const ArbWaveformException('Frequency must be a positive number');
    }

    final sampleCount = capabilities.pointsPerSlot;
    final List<double> raw;
    ArbFormula? formula;

    if (request.isDrawn) {
      final drawing = request.smoothDrawing
          ? smoothArbDrawing(request.drawnSamples!)
          : request.drawnSamples!;
      raw = _resampleDrawing(drawing, sampleCount);
    } else {
      final compiledFormula = compiled ?? ArbFormula.compile(request.formula);
      formula = compiledFormula;
      raw = List<double>.filled(sampleCount, 0.0);
      for (var index = 0; index < sampleCount; index++) {
        final x = index / sampleCount;
        final t = x / request.frequencyHz;
        try {
          final value = compiledFormula.evaluate(
            t: t,
            x: x,
            frequencyHz: request.frequencyHz,
          );
          if (!value.isFinite) {
            throw ArbWaveformException(
              'The formula produced a non-finite value at sample '
              '$index/$sampleCount',
            );
          }
          raw[index] = value;
        } on ArbFormulaException catch (error) {
          throw ArbFormulaException(
            'Formula evaluation failed at sample $index/$sampleCount: '
            '${error.message}',
            position: error.position,
          );
        }
      }
    }

    var mean = 0.0;
    for (final value in raw) {
      mean += value;
    }
    mean /= sampleCount;

    final values = List<double>.filled(sampleCount, 0.0);
    for (var index = 0; index < sampleCount; index++) {
      values[index] = request.dcMode == ArbDcMode.remove
          ? raw[index] - mean
          : raw[index];
    }

    var peak = 0.0;
    for (final value in values) {
      final absolute = value.abs();
      if (absolute > peak) peak = absolute;
    }

    var clippedSamples = 0;
    if (request.normalization == ArbNormalization.peak) {
      if (peak < 1e-12) {
        throw const ArbWaveformException(
          'The waveform is constant zero after DC removal',
        );
      }
      for (var index = 0; index < sampleCount; index++) {
        values[index] /= peak;
      }
      peak = 1.0;
    } else {
      peak = 0.0;
      for (var index = 0; index < sampleCount; index++) {
        final value = values[index];
        if (value > 1.0) {
          values[index] = 1.0;
          clippedSamples++;
        } else if (value < -1.0) {
          values[index] = -1.0;
          clippedSamples++;
        }
      }
      for (final value in values) {
        final absolute = value.abs();
        if (absolute > peak) peak = absolute;
      }
    }

    final stats = _stats(
      values,
      request: request,
      clippedSamples: clippedSamples,
      peak: peak,
    );

    final warnings = <String>[];
    if (formula != null) {
      if (formula.usesTimeVariable && !formula.usesFrequencyVariable) {
        warnings.add(
          'The formula uses t but not f; t spans 0..1/f seconds, so the shape '
          'depends on the frequency setting.',
        );
      }
      if (!formula.usesTimeVariable && !formula.usesPhaseVariable) {
        warnings.add(
          'The formula does not depend on t or x; the output is constant.',
        );
      }
    }
    if (request.frequencyHz > capabilities.tableRepetitionHz) {
      warnings.add(
        'Above about ${_formatHz(capabilities.tableRepetitionHz)} the '
        'generator skips table points; the effective shape resolution drops.',
      );
    }
    if (clippedSamples > 0) {
      warnings.add(
        '$clippedSamples sample(s) exceeded the normalized range and were '
        'clipped; the amplitude setting no longer equals the total Vpp.',
      );
    }
    if (stats.wrapDiscontinuity) {
      warnings.add(
        'The waveform is discontinuous at the period boundary; integer '
        'harmonic multipliers give a seamless period.',
      );
    }

    return ArbWaveformResult(
      request: request,
      normalizedSamples: List.unmodifiable(values),
      stats: stats,
      warnings: List.unmodifiable(warnings),
    );
  }

  ArbWaveformStats _stats(
    List<double> samples, {
    required ArbDesignRequest request,
    required int clippedSamples,
    required double peak,
  }) {
    final sampleCount = samples.length;
    var minValue = samples.first;
    var maxValue = samples.first;
    var sum = 0.0;
    var sumSquares = 0.0;
    final steps = List<double>.filled(math.max(0, sampleCount - 1), 0.0);
    for (var index = 0; index < sampleCount; index++) {
      final value = samples[index];
      if (value < minValue) minValue = value;
      if (value > maxValue) maxValue = value;
      sum += value;
      sumSquares += value * value;
      if (index > 0) {
        steps[index - 1] = (value - samples[index - 1]).abs();
      }
    }
    final mean = sum / sampleCount;
    final rms = math.sqrt(sumSquares / sampleCount);
    final crestFactor = rms > 1e-12 ? peak / rms : 0.0;
    final wrapStep = (samples.first - samples.last).abs();
    final sortedSteps = List<double>.of(steps)..sort();
    final medianStep = sortedSteps.isEmpty
        ? 0.0
        : sortedSteps[sortedSteps.length ~/ 2];
    final wrapDiscontinuity = wrapStep > math.max(0.02, 8 * medianStep);

    final fundamental = _harmonicAmplitude(samples, 1);
    var harmonicSquares = 0.0;
    final maxHarmonic = math.min(20, math.max(2, sampleCount ~/ 2 - 1));
    for (var harmonic = 2; harmonic <= maxHarmonic; harmonic++) {
      final amplitude = _harmonicAmplitude(samples, harmonic);
      harmonicSquares += amplitude * amplitude;
    }
    final thdPercent = fundamental > 1e-12
        ? math.sqrt(harmonicSquares) / fundamental * 100.0
        : 0.0;

    return ArbWaveformStats(
      sampleCount: sampleCount,
      periodSeconds: 1.0 / request.frequencyHz,
      peak: peak,
      rms: rms,
      crestFactor: crestFactor,
      mean: mean,
      min: minValue,
      max: maxValue,
      wrapStep: wrapStep,
      wrapDiscontinuity: wrapDiscontinuity,
      clippedSamples: clippedSamples,
      fundamentalVpp: request.amplitudeVpp * fundamental,
      thdPercent: thdPercent,
    );
  }

  static List<double> _resampleDrawing(List<double> samples, int count) {
    if (samples.length == 1) return List<double>.filled(count, samples.first);
    final result = List<double>.filled(count, 0.0);
    for (var index = 0; index < count; index++) {
      final position = index * samples.length / count;
      final low = position.floor().clamp(0, samples.length - 1);
      final high = position.ceil().clamp(0, samples.length - 1);
      final fraction = position - low;
      result[index] = samples[low] * (1 - fraction) + samples[high] * fraction;
    }
    return result;
  }

  static double _harmonicAmplitude(List<double> samples, int harmonic) {
    final sampleCount = samples.length;
    var real = 0.0;
    var imaginary = 0.0;
    for (var index = 0; index < sampleCount; index++) {
      final angle = 2 * math.pi * harmonic * index / sampleCount;
      real += samples[index] * math.cos(angle);
      imaginary -= samples[index] * math.sin(angle);
    }
    return 2 * math.sqrt(real * real + imaginary * imaginary) / sampleCount;
  }

  static String _formatHz(double hz) {
    if (hz >= 1e6) return '${(hz / 1e6).toStringAsFixed(3)} MHz';
    if (hz >= 1e3) return '${(hz / 1e3).toStringAsFixed(3)} kHz';
    return '${hz.toStringAsFixed(3)} Hz';
  }
}

/// Quantizes a normalized sample to a device code in `0..maxCode`.
///
/// The midpoint `0` maps to `maxCode / 2` (rounding the half code up), which
/// matches the documented 2048 = 0 V for the JDS6600 and 8192 for the FY6900.
int quantizeArbSample(double normalized, int maxCode) {
  final clamped = normalized.clamp(-1.0, 1.0);
  return ((clamped + 1) / 2 * maxCode).round().clamp(0, maxCode);
}

int _asInt(Object? value, int fallback) {
  if (value is num) return value.toInt();
  return int.tryParse('$value') ?? fallback;
}

/// Parses normalized hand-drawn samples, or returns null when absent/invalid.
List<double>? parseArbDrawnSamples(Object? value) {
  if (value is! List) return null;
  final samples = <double>[];
  for (final item in value) {
    if (item is num) {
      samples.add(item.toDouble().clamp(-1.0, 1.0));
    }
  }
  if (samples.length < 2) return null;
  return List.unmodifiable(samples);
}

/// Cleans a hand-drawn waveform with a periodic Savitzky-Golay filter.
///
/// The samples describe one period, so both the spike removal and the
/// smoothing wrap around the period boundary. The filter removes hand jitter
/// and stray samples while keeping the overall shape and its peak positions.
List<double> smoothArbDrawing(List<double> samples) {
  final count = samples.length;
  if (count < 3) return List<double>.of(samples);

  // A circular three-point median suppresses single-sample mouse jumps.
  final despiked = List<double>.filled(count, 0.0);
  for (var index = 0; index < count; index++) {
    final previous = samples[(index - 1) % count];
    final current = samples[index];
    final next = samples[(index + 1) % count];
    despiked[index] = _median3(previous, current, next);
  }

  // Seven-point cubic Savitzky-Golay kernel. It preserves peaks better than
  // a moving average while producing one continuous curve across the period.
  const kernel = <double>[-2, 3, 6, 7, 6, 3, -2];
  const divisor = 21.0;
  if (count < kernel.length) return List<double>.unmodifiable(despiked);

  final smoothed = List<double>.filled(count, 0.0);
  const half = 3;
  for (var index = 0; index < count; index++) {
    var value = 0.0;
    for (var offset = -half; offset <= half; offset++) {
      value += despiked[(index + offset) % count] * kernel[offset + half];
    }
    smoothed[index] = (value / divisor).clamp(-1.0, 1.0);
  }
  return List<double>.unmodifiable(smoothed);
}

double _median3(double a, double b, double c) {
  if (a > b) {
    final swap = a;
    a = b;
    b = swap;
  }
  if (b > c) {
    b = c;
  }
  return a > b ? a : b;
}

String _drawingSignature(List<double>? samples) {
  if (samples == null || samples.isEmpty) return '';
  var hash = 2166136261;
  for (final value in samples) {
    final quantized = (value.clamp(-1.0, 1.0) * 1e6).round();
    hash ^= quantized & 0xffffffff;
    hash = (hash * 16777619) & 0xffffffff;
  }
  return '$hash:${samples.length}';
}

double _asDouble(Object? value, double fallback) {
  if (value is num) return value.toDouble();
  return double.tryParse('$value') ?? fallback;
}

T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  final text = '$name';
  for (final value in values) {
    if (value.name == text) return value;
  }
  return fallback;
}
