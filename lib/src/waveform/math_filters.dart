import 'dart:math' as math;
import 'dart:typed_data';

/// Digital filter types offered by the Math popup.
enum MathFilterType {
  lowPass,
  highPass,
  bandPass,
  bandStop;

  String get label => switch (this) {
    MathFilterType.lowPass => 'Low-pass',
    MathFilterType.highPass => 'High-pass',
    MathFilterType.bandPass => 'Band-pass',
    MathFilterType.bandStop => 'Band-stop',
  };

  String get shortLabel => switch (this) {
    MathFilterType.lowPass => 'LP',
    MathFilterType.highPass => 'HP',
    MathFilterType.bandPass => 'BP',
    MathFilterType.bandStop => 'BS',
  };

  bool get isBand =>
      this == MathFilterType.bandPass || this == MathFilterType.bandStop;
}

/// Request for one Butterworth IIR filter.
class MathFilterRequest {
  final MathFilterType type;

  /// Cutoff for low-/high-pass, lower band edge for band-pass/band-stop.
  final double cutoffHz;

  /// Upper band edge for band-pass/band-stop.
  final double highCutoffHz;

  /// Filter order (rounded up to an even number in 2…8).
  final int order;

  /// Apply the filter forward and backward (zero phase, doubled order).
  final bool zeroPhase;

  const MathFilterRequest({
    required this.type,
    required this.cutoffHz,
    this.highCutoffHz = 0,
    this.order = 4,
    this.zeroPhase = false,
  });
}

/// Result of [applyMathFilter]; exactly one of [values] and [error] is set.
class MathFilterResult {
  final Float64List? values;
  final String? error;

  const MathFilterResult.ok(this.values) : error = null;
  const MathFilterResult.failure(this.error) : values = null;

  bool get ok => values != null;
}

/// Applies a Butterworth filter to [input] sampled at the intervals in
/// [times].
///
/// The design uses cascaded RBJ biquads: `order / 2` sections with the
/// Butterworth Q values, so the passband is maximally flat. Band filters map
/// the same Q values to the band centre and width. Non-finite input samples
/// stay non-finite in the output; the recursion continues with zero.
MathFilterResult applyMathFilter(
  Float64List times,
  Float64List input,
  MathFilterRequest request,
) {
  if (times.length < 3 || input.length != times.length) {
    return const MathFilterResult.failure('Not enough samples for a filter.');
  }
  final sampleRate = _sampleRate(times);
  if (!sampleRate.isFinite || sampleRate <= 0) {
    return const MathFilterResult.failure('The sample rate is not available.');
  }
  final nyquist = sampleRate / 2;

  final order = _evenOrder(request.order);
  final qs = _butterworthQs(order);
  final sections = <_Biquad>[];

  if (request.type.isBand) {
    final low = request.cutoffHz;
    final high = request.highCutoffHz;
    if (!low.isFinite || !high.isFinite || low <= 0 || high <= low) {
      return const MathFilterResult.failure(
        'Band edges must satisfy 0 < low < high.',
      );
    }
    if (high >= nyquist) {
      return const MathFilterResult.failure(
        'Band edges must stay below the Nyquist frequency.',
      );
    }
    final centre = math.sqrt(low * high);
    final bandwidth = high - low;
    final bandQ = centre / bandwidth;
    for (final q in qs) {
      sections.add(
        _designBand(
          request.type,
          centre: centre,
          q: (q * bandQ).clamp(1e-6, 1000.0),
          sampleRate: sampleRate,
        ),
      );
    }
  } else {
    final cutoff = request.cutoffHz;
    if (!cutoff.isFinite || cutoff <= 0) {
      return const MathFilterResult.failure(
        'The cutoff frequency must be positive.',
      );
    }
    if (cutoff >= nyquist) {
      return const MathFilterResult.failure(
        'The cutoff frequency must stay below the Nyquist frequency.',
      );
    }
    for (final q in qs) {
      sections.add(
        _designLowHigh(
          request.type,
          cutoff: cutoff,
          q: q,
          sampleRate: sampleRate,
        ),
      );
    }
  }

  var output = _runCascade(input, sections);
  if (request.zeroPhase) {
    output = _reverse(output);
    output = _runCascade(output, sections);
    output = _reverse(output);
  }
  return MathFilterResult.ok(output);
}

/// Average sample interval of a uniformly sampled record.
double _sampleRate(Float64List times) {
  final span = times.last - times.first;
  if (times.length < 2 || span <= 0) return 0;
  return (times.length - 1) / span;
}

int _evenOrder(int requested) {
  var order = requested < 2 ? 2 : (requested > 8 ? 8 : requested);
  if (order.isOdd) order += 1;
  return order;
}

/// Butterworth pole Q values, one per biquad section.
List<double> _butterworthQs(int order) {
  final sections = order ~/ 2;
  return [
    for (var k = 0; k < sections; k++)
      1.0 / (2.0 * math.cos(math.pi * (2 * k + 1) / (2 * order))),
  ];
}

_Biquad _designLowHigh(
  MathFilterType type, {
  required double cutoff,
  required double q,
  required double sampleRate,
}) {
  final w0 = 2 * math.pi * cutoff / sampleRate;
  final cosW = math.cos(w0);
  final alpha = math.sin(w0) / (2 * q);
  final double b0;
  final double b1;
  final double b2;
  if (type == MathFilterType.lowPass) {
    b0 = (1 - cosW) / 2;
    b1 = 1 - cosW;
    b2 = (1 - cosW) / 2;
  } else {
    b0 = (1 + cosW) / 2;
    b1 = -(1 + cosW);
    b2 = (1 + cosW) / 2;
  }
  return _Biquad.normalized(
    b0: b0,
    b1: b1,
    b2: b2,
    a0: 1 + alpha,
    a1: -2 * cosW,
    a2: 1 - alpha,
  );
}

_Biquad _designBand(
  MathFilterType type, {
  required double centre,
  required double q,
  required double sampleRate,
}) {
  final w0 = 2 * math.pi * centre / sampleRate;
  final cosW = math.cos(w0);
  final alpha = math.sin(w0) / (2 * q);
  final double b0;
  final double b1;
  final double b2;
  if (type == MathFilterType.bandPass) {
    // Constant 0 dB peak gain.
    b0 = alpha;
    b1 = 0;
    b2 = -alpha;
  } else {
    b0 = 1;
    b1 = -2 * cosW;
    b2 = 1;
  }
  return _Biquad.normalized(
    b0: b0,
    b1: b1,
    b2: b2,
    a0: 1 + alpha,
    a1: -2 * cosW,
    a2: 1 - alpha,
  );
}

Float64List _runCascade(Float64List input, List<_Biquad> sections) {
  var data = input;
  for (final section in sections) {
    data = section.process(data);
  }
  return data;
}

Float64List _reverse(Float64List input) {
  final out = Float64List(input.length);
  for (var i = 0; i < input.length; i++) {
    out[i] = input[input.length - 1 - i];
  }
  return out;
}

/// One normalized second-order section.
class _Biquad {
  final double b0;
  final double b1;
  final double b2;
  final double a1;
  final double a2;

  const _Biquad({
    required this.b0,
    required this.b1,
    required this.b2,
    required this.a1,
    required this.a2,
  });

  factory _Biquad.normalized({
    required double b0,
    required double b1,
    required double b2,
    required double a0,
    required double a1,
    required double a2,
  }) {
    final scale = a0 == 0 ? 1.0 : 1.0 / a0;
    return _Biquad(
      b0: b0 * scale,
      b1: b1 * scale,
      b2: b2 * scale,
      a1: a1 * scale,
      a2: a2 * scale,
    );
  }

  Float64List process(Float64List input) {
    final out = Float64List(input.length);
    var x1 = 0.0;
    var x2 = 0.0;
    var y1 = 0.0;
    var y2 = 0.0;
    for (var i = 0; i < input.length; i++) {
      final raw = input[i];
      final x = raw.isFinite ? raw : 0.0;
      final y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2;
      x2 = x1;
      x1 = x;
      y2 = y1;
      y1 = y;
      out[i] = raw.isFinite && y.isFinite ? y : double.nan;
    }
    return out;
  }
}
