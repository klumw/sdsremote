import 'dart:math' as math;
import 'dart:typed_data';

import 'math_equation.dart';
import 'math_filters.dart';
import 'waveform_compare.dart' show resampleAtTimes;
import 'waveform_interpolation.dart';
import 'waveform_models.dart';

/// Operations available to a Math trace.
enum MathOperation {
  add,
  subtract,
  multiply,
  divide,
  derivative,
  integral,
  squareRoot,
  filter,
  power,
  equation;

  /// Whether the operation combines two operands.
  bool get isBinary =>
      this == add ||
      this == subtract ||
      this == multiply ||
      this == divide ||
      this == power;

  /// Short English label used by the popup.
  String get label => switch (this) {
    MathOperation.add => 'Add',
    MathOperation.subtract => 'Subtract',
    MathOperation.multiply => 'Multiply',
    MathOperation.divide => 'Divide',
    MathOperation.derivative => 'Derivative',
    MathOperation.integral => 'Integral',
    MathOperation.squareRoot => 'Square root',
    MathOperation.filter => 'Digital filter',
    MathOperation.power => 'Power',
    MathOperation.equation => 'Equation',
  };

  /// Unit of the computed samples.
  String get unit => switch (this) {
    MathOperation.derivative => 'V/s',
    MathOperation.integral => 'V·s',
    MathOperation.squareRoot => '√V',
    MathOperation.power => 'W',
    _ => 'V',
  };
}

/// Operand of a Math trace: an acquired analog channel or the loaded reference.
enum MathSource {
  ch1,
  ch2,
  ch3,
  ch4,
  ref;

  /// English label used by the popup and the Wave Tools summary.
  String get label => switch (this) {
    MathSource.ch1 => 'CH1',
    MathSource.ch2 => 'CH2',
    MathSource.ch3 => 'CH3',
    MathSource.ch4 => 'CH4',
    MathSource.ref => 'REF',
  };
}

/// Handling of negative input samples in a square-root trace.
enum MathSqrtNegativeMode {
  /// Produce NaN, so the trace breaks at the negative region.
  nan,

  /// Clamp negative samples to zero.
  clampToZero,
}

/// Where an integral trace starts accumulating.
enum MathIntegralReset {
  /// Start at the first sample of the record.
  recordStart,

  /// Start at the first sample at or after the trigger (t = 0).
  trigger,
}

/// Settings of one Math slot.
class MathTraceSettings {
  /// Whether the trace is drawn (and recomputed after an acquisition).
  final bool visible;

  final MathOperation operation;
  final MathSource sourceA;
  final MathSource sourceB;

  /// Negate the result.
  final bool invert;

  /// Apply a light moving average before differentiating.
  final bool smoothDerivative;

  final MathSqrtNegativeMode sqrtNegativeMode;

  /// Subtract the input mean before integrating.
  final bool removeIntegralDc;

  final MathIntegralReset integralReset;

  /// Digital-filter design (used by [MathOperation.filter]).
  final MathFilterType filterType;
  final double filterCutoffHz;
  final double filterHighCutoffHz;
  final int filterOrder;
  final bool zeroPhase;

  /// Sandboxed expression (used by [MathOperation.equation]).
  final String equation;

  /// Fit the vertical scale to the result.
  final bool autoScale;

  /// Manual result units per division when [autoScale] is false.
  final double? manualVdiv;

  /// Manual vertical offset when [autoScale] is false. The Siglent convention
  /// applies: the displayed center corresponds to `-voffset`.
  final double? manualVoffset;

  const MathTraceSettings({
    this.visible = false,
    this.operation = MathOperation.add,
    this.sourceA = MathSource.ch1,
    this.sourceB = MathSource.ch2,
    this.invert = false,
    this.smoothDerivative = false,
    this.sqrtNegativeMode = MathSqrtNegativeMode.nan,
    this.removeIntegralDc = false,
    this.integralReset = MathIntegralReset.recordStart,
    this.filterType = MathFilterType.lowPass,
    this.filterCutoffHz = 1000,
    this.filterHighCutoffHz = 5000,
    this.filterOrder = 4,
    this.zeroPhase = false,
    this.equation = 'CH1 - CH2',
    this.autoScale = true,
    this.manualVdiv,
    this.manualVoffset,
  });

  MathTraceSettings copyWith({
    bool? visible,
    MathOperation? operation,
    MathSource? sourceA,
    MathSource? sourceB,
    bool? invert,
    bool? smoothDerivative,
    MathSqrtNegativeMode? sqrtNegativeMode,
    bool? removeIntegralDc,
    MathIntegralReset? integralReset,
    MathFilterType? filterType,
    double? filterCutoffHz,
    double? filterHighCutoffHz,
    int? filterOrder,
    bool? zeroPhase,
    String? equation,
    bool? autoScale,
    double? manualVdiv,
    double? manualVoffset,
  }) {
    return MathTraceSettings(
      visible: visible ?? this.visible,
      operation: operation ?? this.operation,
      sourceA: sourceA ?? this.sourceA,
      sourceB: sourceB ?? this.sourceB,
      invert: invert ?? this.invert,
      smoothDerivative: smoothDerivative ?? this.smoothDerivative,
      sqrtNegativeMode: sqrtNegativeMode ?? this.sqrtNegativeMode,
      removeIntegralDc: removeIntegralDc ?? this.removeIntegralDc,
      integralReset: integralReset ?? this.integralReset,
      filterType: filterType ?? this.filterType,
      filterCutoffHz: filterCutoffHz ?? this.filterCutoffHz,
      filterHighCutoffHz: filterHighCutoffHz ?? this.filterHighCutoffHz,
      filterOrder: filterOrder ?? this.filterOrder,
      zeroPhase: zeroPhase ?? this.zeroPhase,
      equation: equation ?? this.equation,
      autoScale: autoScale ?? this.autoScale,
      manualVdiv: manualVdiv ?? this.manualVdiv,
      manualVoffset: manualVoffset ?? this.manualVoffset,
    );
  }

  /// Whether both settings produce the same sample values. Visibility and the
  /// vertical scale are deliberately excluded: changing them only re-scales an
  /// existing result instead of recomputing the samples.
  bool sameDataInputs(MathTraceSettings other) =>
      operation == other.operation &&
      sourceA == other.sourceA &&
      sourceB == other.sourceB &&
      invert == other.invert &&
      smoothDerivative == other.smoothDerivative &&
      sqrtNegativeMode == other.sqrtNegativeMode &&
      removeIntegralDc == other.removeIntegralDc &&
      integralReset == other.integralReset &&
      filterType == other.filterType &&
      filterCutoffHz == other.filterCutoffHz &&
      filterHighCutoffHz == other.filterHighCutoffHz &&
      filterOrder == other.filterOrder &&
      zeroPhase == other.zeroPhase &&
      equation == other.equation;

  /// Short expression shown in the Wave Tools panel, e.g. `CH1 − CH2`.
  String get operationSummary {
    final a = sourceA.label;
    final b = sourceB.label;
    return switch (operation) {
      MathOperation.add => '$a + $b',
      MathOperation.subtract => '$a − $b',
      MathOperation.multiply => '$a × $b',
      MathOperation.divide => '$a ÷ $b',
      MathOperation.derivative => 'd/dt $a',
      MathOperation.integral => '∫ $a dt',
      MathOperation.squareRoot => '√$a',
      MathOperation.filter =>
        '${filterType.shortLabel} '
            '${filterType.isBand ? '${_formatFrequency(filterCutoffHz)}–${_formatFrequency(filterHighCutoffHz)}' : _formatFrequency(filterCutoffHz)} '
            '$a',
      MathOperation.power => '$a × $b (P)',
      MathOperation.equation => equation.trim().isEmpty ? 'Equation' : equation,
    };
  }

  @override
  bool operator ==(Object other) =>
      other is MathTraceSettings &&
      other.visible == visible &&
      other.operation == operation &&
      other.sourceA == sourceA &&
      other.sourceB == sourceB &&
      other.invert == invert &&
      other.smoothDerivative == smoothDerivative &&
      other.sqrtNegativeMode == sqrtNegativeMode &&
      other.removeIntegralDc == removeIntegralDc &&
      other.integralReset == integralReset &&
      other.filterType == filterType &&
      other.filterCutoffHz == filterCutoffHz &&
      other.filterHighCutoffHz == filterHighCutoffHz &&
      other.filterOrder == filterOrder &&
      other.zeroPhase == zeroPhase &&
      other.equation == equation &&
      other.autoScale == autoScale &&
      other.manualVdiv == manualVdiv &&
      other.manualVoffset == manualVoffset;

  @override
  int get hashCode => Object.hash(
    visible,
    operation,
    sourceA,
    sourceB,
    invert,
    smoothDerivative,
    sqrtNegativeMode,
    removeIntegralDc,
    integralReset,
    filterType,
    filterCutoffHz,
    filterHighCutoffHz,
    filterOrder,
    zeroPhase,
    equation,
    autoScale,
    manualVdiv,
    manualVoffset,
  );
}

/// One scalar readout shown below a Math trace result (power analysis).
class MathScalarReadout {
  final String label;
  final double value;
  final String unit;

  const MathScalarReadout(this.label, this.value, this.unit);
}

/// Computed samples and display metadata of one Math trace.
class MathTraceResult {
  /// Samples in the signal domain. Non-finite values mark gaps and are kept so
  /// the renderer breaks the trace instead of connecting across them.
  final WaveformData data;

  /// Unit of the samples (`V`, `V/s`, `V·s`, `√V`).
  final String unit;

  /// Result units per division.
  final double vdiv;

  /// Vertical offset; the displayed center corresponds to `-voffset`.
  final double voffset;

  final double? minValue;
  final double? maxValue;
  final double? meanValue;

  /// Number of finite samples in [data].
  final int finiteSamples;

  /// Extra scalar results of the operation (power analysis).
  final List<MathScalarReadout> readouts;

  /// Compile/runtime error of an equation or filter; the trace is empty.
  final String? error;

  const MathTraceResult({
    required this.data,
    required this.unit,
    required this.vdiv,
    required this.voffset,
    required this.minValue,
    required this.maxValue,
    required this.meanValue,
    required this.finiteSamples,
    this.readouts = const [],
    this.error,
  });

  bool get hasData => finiteSamples > 0;

  /// Result without samples, used while a slot is disabled or has no input.
  factory MathTraceResult.empty(String unit, {String? error}) =>
      MathTraceResult(
        data: const WaveformData(points: []),
        unit: unit,
        vdiv: 1,
        voffset: 0,
        minValue: null,
        maxValue: null,
        meanValue: null,
        finiteSamples: 0,
        error: error,
      );
}

/// Computes one Math trace from the selected operands.
///
/// Returns an empty result (no samples) when a required operand is missing or
/// when the operation produces no finite value. The caller decides whether to
/// draw it. [sources] supplies all operands for [MathOperation.equation];
/// when omitted, the two explicit operands are mapped to their settings.
MathTraceResult computeMathTrace({
  required MathTraceSettings settings,
  required WaveformData? operandA,
  required WaveformData? operandB,
  Map<MathSource, WaveformData?>? sources,
}) {
  final unit = settings.operation.unit;

  if (settings.operation == MathOperation.equation) {
    return _equationResult(
      settings,
      sources ?? {settings.sourceA: operandA, settings.sourceB: operandB},
    );
  }
  if (operandA == null || operandA.points.length < 2) {
    return applyMathTraceScale(MathTraceResult.empty(unit), settings);
  }
  if (settings.operation.isBinary &&
      (operandB == null || operandB.points.length < 2)) {
    return applyMathTraceScale(MathTraceResult.empty(unit), settings);
  }

  if (settings.operation == MathOperation.filter) {
    final sorted = _sortedByTime(operandA.points);
    final times = Float64List.fromList([for (final point in sorted) point.$1]);
    final input = Float64List.fromList([for (final point in sorted) point.$2]);
    final filtered = applyMathFilter(
      times,
      input,
      MathFilterRequest(
        type: settings.filterType,
        cutoffHz: settings.filterCutoffHz,
        highCutoffHz: settings.filterHighCutoffHz,
        order: settings.filterOrder,
        zeroPhase: settings.zeroPhase,
      ),
    );
    if (!filtered.ok) {
      return applyMathTraceScale(
        MathTraceResult.empty(unit, error: filtered.error),
        settings,
      );
    }
    return _finalize(times, filtered.values!, unit, settings);
  }

  if (settings.operation == MathOperation.power) {
    final pair = _alignedPair(operandA, operandB!);
    final power = Float64List(pair.a.length);
    for (var i = 0; i < power.length; i++) {
      final voltage = pair.a[i];
      final current = pair.b[i];
      power[i] = voltage.isFinite && current.isFinite
          ? voltage * current
          : double.nan;
    }
    return _finalize(
      pair.times,
      power,
      'W',
      settings,
      readouts: _powerReadouts(pair.a, pair.b, power),
    );
  }

  final Float64List times;
  final Float64List values;
  if (settings.operation.isBinary) {
    final binary = _binarySamples(settings.operation, operandA, operandB!);
    times = binary.times;
    values = binary.values;
  } else {
    final sorted = _sortedByTime(operandA.points);
    times = Float64List.fromList([for (final point in sorted) point.$1]);
    final input = Float64List.fromList([for (final point in sorted) point.$2]);
    values = switch (settings.operation) {
      MathOperation.derivative => _derivativeSamples(
        times,
        input,
        smooth: settings.smoothDerivative,
      ),
      MathOperation.integral => _integralSamples(
        times,
        input,
        reset: settings.integralReset,
        removeDc: settings.removeIntegralDc,
      ),
      MathOperation.squareRoot => _sqrtSamples(
        input,
        settings.sqrtNegativeMode,
      ),
      _ => Float64List(0),
    };
  }

  return _finalize(times, values, unit, settings);
}

/// Inverts, measures and scales a computed sample array.
MathTraceResult _finalize(
  Float64List times,
  Float64List values,
  String unit,
  MathTraceSettings settings, {
  List<MathScalarReadout> readouts = const [],
}) {
  if (settings.invert) {
    for (var i = 0; i < values.length; i++) {
      if (values[i].isFinite) values[i] = -values[i];
    }
  }

  var minValue = double.infinity;
  var maxValue = -double.infinity;
  var sum = 0.0;
  var finite = 0;
  for (final value in values) {
    if (!value.isFinite) continue;
    if (value < minValue) minValue = value;
    if (value > maxValue) maxValue = value;
    sum += value;
    finite++;
  }

  if (finite == 0) {
    return applyMathTraceScale(MathTraceResult.empty(unit), settings);
  }

  final points = <(double, double)>[
    for (var i = 0; i < times.length; i++) (times[i], values[i]),
  ];
  final (autoVdiv, autoOffset) = _autoScale(minValue, maxValue);
  final result = MathTraceResult(
    data: WaveformData(points: points),
    unit: unit,
    vdiv: autoVdiv,
    voffset: autoOffset,
    minValue: minValue,
    maxValue: maxValue,
    meanValue: sum / finite,
    finiteSamples: finite,
    readouts: readouts,
  );
  return applyMathTraceScale(result, settings);
}

/// Evaluates an equation over the union of the referenced operands.
MathTraceResult _equationResult(
  MathTraceSettings settings,
  Map<MathSource, WaveformData?> sources,
) {
  try {
    final equation = MathEquation.compile(settings.equation);
    if (equation.referencedChannels.isEmpty) {
      return applyMathTraceScale(
        MathTraceResult.empty(
          'V',
          error: 'The equation does not reference a channel.',
        ),
        settings,
      );
    }

    final sortedBySource = <MathSource, List<(double, double)>>{};
    for (final key in equation.referencedChannels) {
      final source = _sourceForKey(key);
      final data = sources[source];
      if (data == null || data.points.length < 2) {
        return applyMathTraceScale(
          MathTraceResult.empty(
            equation.unit,
            error: '${source.label} has no data.',
          ),
          settings,
        );
      }
      sortedBySource[source] = _sortedByTime(data.points);
    }

    MathSource? gridSource;
    var bestDensity = -1.0;
    for (final entry in sortedBySource.entries) {
      final density = _density(entry.value);
      if (density > bestDensity) {
        bestDensity = density;
        gridSource = entry.key;
      }
    }
    final gridPoints = sortedBySource[gridSource]!;
    final times = Float64List.fromList([
      for (final point in gridPoints) point.$1,
    ]);
    final channelValues = <String, Float64List>{};
    for (final entry in sortedBySource.entries) {
      if (entry.key == gridSource) {
        channelValues[entry.key.name] = Float64List.fromList([
          for (final point in entry.value) point.$2,
        ]);
      } else {
        final resampled = resampleAtTimes(entry.value, times);
        channelValues[entry.key.name] = Float64List.fromList([
          for (final point in resampled) point == null ? double.nan : point.$2,
        ]);
      }
    }

    final evaluated = equation.evaluate(
      times: times,
      channelValues: channelValues,
    );
    if (evaluated.error != null) {
      return applyMathTraceScale(
        MathTraceResult.empty(equation.unit, error: evaluated.error),
        settings,
      );
    }
    return _finalize(times, evaluated.values, equation.unit, settings);
  } on MathEquationException catch (error) {
    return applyMathTraceScale(
      MathTraceResult.empty('V', error: error.toString()),
      settings,
    );
  }
}

MathSource _sourceForKey(String key) =>
    MathSource.values.firstWhere((source) => source.name == key);

List<MathScalarReadout> _powerReadouts(
  Float64List voltage,
  Float64List current,
  Float64List power,
) {
  var vSum = 0.0;
  var iSum = 0.0;
  var pSum = 0.0;
  var count = 0;
  for (var i = 0; i < power.length; i++) {
    final v = voltage[i];
    final c = current[i];
    final p = power[i];
    if (!v.isFinite || !c.isFinite || !p.isFinite) continue;
    vSum += v * v;
    iSum += c * c;
    pSum += p;
    count++;
  }
  if (count == 0) return const [];
  final vrms = math.sqrt(vSum / count);
  final irms = math.sqrt(iSum / count);
  final pAvg = pSum / count;
  final apparent = vrms * irms;
  final powerFactor = apparent > 0 ? pAvg / apparent : double.nan;
  return [
    MathScalarReadout('P avg', pAvg, 'W'),
    MathScalarReadout('V rms', vrms, 'V'),
    MathScalarReadout('I rms', irms, 'A'),
    MathScalarReadout('Apparent', apparent, 'VA'),
    MathScalarReadout('Power factor', powerFactor, ''),
  ];
}

/// Applies the auto or manual vertical scale of [settings] to [result].
///
/// Used when only the scale changes, so the samples do not have to be
/// recomputed.
MathTraceResult applyMathTraceScale(
  MathTraceResult result,
  MathTraceSettings settings,
) {
  final (autoVdiv, autoOffset) = result.hasData
      ? _autoScale(result.minValue!, result.maxValue!)
      : (1.0, 0.0);

  final manualVdiv = settings.manualVdiv;
  final manualVoffset = settings.manualVoffset;
  final vdiv =
      !settings.autoScale &&
          manualVdiv != null &&
          manualVdiv.isFinite &&
          manualVdiv > 0
      ? manualVdiv
      : autoVdiv;
  final voffset =
      !settings.autoScale && manualVoffset != null && manualVoffset.isFinite
      ? manualVoffset
      : autoOffset;

  return MathTraceResult(
    data: result.data,
    unit: result.unit,
    vdiv: vdiv,
    voffset: voffset,
    minValue: result.minValue,
    maxValue: result.maxValue,
    meanValue: result.meanValue,
    finiteSamples: result.finiteSamples,
    readouts: result.readouts,
    error: result.error,
  );
}

/// Smallest 1-2-5 step greater than or equal to [raw].
double mathNiceStep(double raw) {
  if (!raw.isFinite || raw <= 0) return 1;
  final exponent = (math.log(raw) / math.ln10).floor();
  final magnitude = math.pow(10.0, exponent).toDouble();
  final normalized = raw / magnitude;
  final step = normalized <= 1
      ? 1.0
      : normalized <= 2
      ? 2.0
      : normalized <= 5
      ? 5.0
      : 10.0;
  return step * magnitude;
}

/// Binary samples on the common time grid.
///
/// The denser operand supplies the grid; the other one is linearly
/// interpolated onto it. Operand order is always preserved, so `A − B` stays
/// `A − B` even when B supplies the grid. Samples outside the resampled range
/// become NaN.
({Float64List times, Float64List values}) _binarySamples(
  MathOperation operation,
  WaveformData operandA,
  WaveformData operandB,
) {
  final pair = _alignedPair(operandA, operandB);
  final values = Float64List(pair.a.length);
  for (var i = 0; i < pair.a.length; i++) {
    values[i] = _applyBinary(operation, pair.a[i], pair.b[i]);
  }
  return (times: pair.times, values: values);
}

/// Aligns two operands on the denser time grid while preserving A/B order.
({Float64List times, Float64List a, Float64List b}) _alignedPair(
  WaveformData operandA,
  WaveformData operandB,
) {
  final a = _sortedByTime(operandA.points);
  final b = _sortedByTime(operandB.points);

  // The normal case: both channels share the acquisition time axis.
  if (a.length == b.length &&
      a.first.$1 == b.first.$1 &&
      a.last.$1 == b.last.$1) {
    return (
      times: Float64List.fromList([for (final point in a) point.$1]),
      a: Float64List.fromList([for (final point in a) point.$2]),
      b: Float64List.fromList([for (final point in b) point.$2]),
    );
  }

  final useA = _density(a) >= _density(b);
  final grid = useA ? a : b;
  final times = Float64List.fromList([for (final point in grid) point.$1]);
  final gridValues = Float64List.fromList([for (final point in grid) point.$2]);
  final resampled = resampleAtTimes(useA ? b : a, times);
  final otherValues = Float64List(grid.length);
  for (var i = 0; i < grid.length; i++) {
    final point = resampled[i];
    otherValues[i] = point == null ? double.nan : point.$2;
  }
  return useA
      ? (times: times, a: gridValues, b: otherValues)
      : (times: times, a: otherValues, b: gridValues);
}

double _applyBinary(MathOperation operation, double a, double b) {
  if (!a.isFinite || !b.isFinite) return double.nan;
  final value = switch (operation) {
    MathOperation.add => a + b,
    MathOperation.subtract => a - b,
    MathOperation.multiply => a * b,
    MathOperation.divide => b == 0 ? double.nan : a / b,
    _ => double.nan,
  };
  return value.isFinite ? value : double.nan;
}

/// Centered difference for interior samples, one-sided at the edges.
Float64List _derivativeSamples(
  Float64List times,
  Float64List values, {
  required bool smooth,
}) {
  final n = values.length;
  final source = smooth ? WaveformInterpolation.meanFilter(values, 2) : values;
  final out = Float64List(n);
  for (var i = 0; i < n; i++) {
    final int left;
    final int right;
    if (i == 0) {
      left = 0;
      right = 1;
    } else if (i == n - 1) {
      left = n - 2;
      right = n - 1;
    } else {
      left = i - 1;
      right = i + 1;
    }
    // Smoothing must not invent a value across a real gap.
    if (!values[left].isFinite || !values[right].isFinite) {
      out[i] = double.nan;
      continue;
    }
    final dt = times[right] - times[left];
    final dv = source[right] - source[left];
    out[i] = dt > 0 && dt.isFinite && dv.isFinite ? dv / dt : double.nan;
  }
  return out;
}

/// Cumulative trapezoid over the actual sample intervals.
Float64List _integralSamples(
  Float64List times,
  Float64List values, {
  required MathIntegralReset reset,
  required bool removeDc,
}) {
  final n = values.length;
  var input = values;
  if (removeDc) {
    var sum = 0.0;
    var count = 0;
    for (final value in values) {
      if (!value.isFinite) continue;
      sum += value;
      count++;
    }
    if (count > 0) {
      final mean = sum / count;
      input = Float64List(n);
      for (var i = 0; i < n; i++) {
        input[i] = values[i].isFinite ? values[i] - mean : double.nan;
      }
    }
  }

  var start = 0;
  if (reset == MathIntegralReset.trigger) {
    final index = times.indexWhere((time) => time >= 0);
    if (index >= 0) start = index;
  }

  final out = Float64List(n)..fillRange(0, n, double.nan);
  var accumulator = 0.0;
  out[start] = 0;
  for (var i = start + 1; i < n; i++) {
    final previous = input[i - 1];
    final current = input[i];
    final dt = times[i] - times[i - 1];
    if (!previous.isFinite || !current.isFinite || dt <= 0 || !dt.isFinite) {
      out[i] = double.nan;
      continue;
    }
    accumulator += 0.5 * (previous + current) * dt;
    out[i] = accumulator.isFinite ? accumulator : double.nan;
  }
  return out;
}

Float64List _sqrtSamples(
  Float64List values,
  MathSqrtNegativeMode negativeMode,
) {
  final out = Float64List(values.length);
  for (var i = 0; i < values.length; i++) {
    final value = values[i];
    if (!value.isFinite) {
      out[i] = double.nan;
    } else if (value < 0) {
      out[i] = negativeMode == MathSqrtNegativeMode.clampToZero
          ? 0
          : double.nan;
    } else {
      out[i] = math.sqrt(value);
    }
  }
  return out;
}

/// Vertical scale that makes the result fill six of the eight divisions.
(double, double) _autoScale(double minValue, double maxValue) {
  final span = maxValue - minValue;
  if (!span.isFinite) return (1, 0);
  if (span > 0) {
    return (mathNiceStep(span / 6), -(minValue + maxValue) / 2);
  }
  final magnitude = math.max(minValue.abs(), maxValue.abs());
  if (!magnitude.isFinite) return (1, 0);
  final vdiv = magnitude == 0 ? 1.0 : mathNiceStep(magnitude / 8);
  return (vdiv, -minValue);
}

double _density(List<(double, double)> points) {
  final span = points.last.$1 - points.first.$1;
  if (span > 0) return (points.length - 1) / span;
  return points.length.toDouble();
}

String _formatFrequency(double hz) {
  if (!hz.isFinite || hz <= 0) return '—';
  if (hz >= 1e6) return '${_trimNumber(hz / 1e6)} MHz';
  if (hz >= 1e3) return '${_trimNumber(hz / 1e3)} kHz';
  return '${_trimNumber(hz)} Hz';
}

String _trimNumber(double value) => value == value.roundToDouble()
    ? value.toStringAsFixed(0)
    : value.toStringAsPrecision(3);

List<(double, double)> _sortedByTime(List<(double, double)> points) {
  for (var i = 1; i < points.length; i++) {
    if (points[i].$1 < points[i - 1].$1) {
      return [...points]..sort((a, b) => a.$1.compareTo(b.$1));
    }
  }
  return points;
}
