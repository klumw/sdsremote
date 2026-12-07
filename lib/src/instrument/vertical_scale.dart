/// Vertical-scale fitting for the SDS1000X-E analog channels.
///
/// The 8-bit acquisition stores 25 ADC codes per vertical division. The
/// transferred codes run from -125 to +124, so the ADC spans 10 divisions,
/// while the display shows eight divisions. The fit uses two stages: a coarse
/// move to the nearest 1-2-5 step of the exact target V/div, which may
/// overshoot the optimum to either side, followed by a fine exact-value step
/// that sets the target. The default fit accepts 50-90 % of the visible
/// eight-division range and targets 90 %; the ADC range is always used for
/// clipping detection. The AI waveform tool fits against the full ADC range
/// instead by passing [adcFullScaleDivisions] as `verticalDivisions`.
///
/// Every phase measures several times and uses the median, so noise and single
/// outliers do not change the scale. The oscilloscope is accessed through
/// injected query and write callbacks, so the routine is testable without a
/// device.
library;

import 'dart:math' as math;

/// ADC codes per vertical division in the SDS1000X-E waveform transfer.
const double adcCodesPerDivision = 25;

/// Number of ADC codes from the mid-scale code to one ADC rail.
///
/// The transferred waveform data saturates at +124 and -125 codes, so the
/// usable span is 250 codes = 10 divisions. A nominal 128-code rail would sit
/// three to four codes beyond the real saturation, and the clipping check
/// would never detect an overdriven trace.
const double adcFullScaleCodes = 125;

/// ADC-code margin below the rail that still counts as clipped.
///
/// The waveform data saturates at +124/-125 codes, so a peak within this
/// margin of the [adcFullScaleCodes] rail is an overdriven trace. The margin
/// absorbs one-code measurement noise.
const double adcClipMarginCodes = 1.5;

/// Peak-to-peak full scale of the ADC in divisions.
const double adcFullScaleDivisions =
    2 * adcFullScaleCodes / adcCodesPerDivision;

/// Lowest ADC usage that still gives a reliable waveform-shape conclusion.
///
/// "Usage" is Vpp divided by the peak-to-peak full scale. Below this value the
/// 8-bit quantisation dominates the shape, and a sine can look like a square
/// wave.
const double minimumShapeAdcUsage = 0.5;

/// Default upper limit for a fit against the full ADC range.
///
/// The AI waveform tool uses this as its target so the waveform uses most of
/// the ADC range while keeping a small headroom to both rails.
const double maximumFitAdcUsage = 0.98;

/// Lower utilization bound for a fit against the full ADC range.
///
/// The AI waveform tool refines signals that use less than this share of the
/// ADC range; a waveform at 90 % or more already uses the 8-bit resolution
/// well.
const double minimumFitAdcUsage = 0.90;

/// Number of vertical divisions on the SDS1000X-E display.
///
/// The ADC range (10 divisions) is larger than the visible range; clipping is
/// therefore checked against the ADC range, not against this value.
const double fitVerticalDivisions = 8;

/// Share of the display range a fitted waveform should use.
const double fitTargetUtilization = 0.90;

/// Lower edge of the accepted utilization band.
const double fitLowerThreshold = 0.50;

/// Utilization below which the fit moves to a finer vertical scale.
const double fitMinimumUtilization = 0.50;

/// Utilization above which the fit moves to a coarser vertical scale.
const double fitUpperThreshold = 0.90;

/// Tolerance above [fitUpperThreshold] that absorbs measurement noise.
///
/// The fine step targets the upper edge of the accepted band, so a strict
/// comparison would coarsen a correctly fitted 90 % signal after tiny noise.
const double fitUtilizationTolerance = 0.005;

/// Relative V/div difference below which the fine step leaves the scale alone.
///
/// The coarse step already lands within one 1-2-5 step of the exact target; a
/// remaining difference below this bound changes the utilization by less than
/// [fitUtilizationTolerance] and is not worth another instrument write.
const double fitFineStepTolerance = 0.005;

/// Measurement repetitions per fitting phase; the median rejects outliers.
const int fitMeasurementCount = 5;

/// Maximum number of scale changes in one fit run.
const int fitMaxScaleChanges = 3;

/// Maximum peak voltage at the 1 MΩ input of the SDS1000X-E.
const double maximumScopeInputVolts = 400;

/// Smallest allowed vertical scale in volts per division.
const double minimumVdiv = 0.0005;

/// Largest allowed vertical scale in volts per division.
const double maximumVdiv = 10.0;

/// Peak voltage from the mid-scale code to one ADC rail for [vdiv].
double adcPeakVolts(double vdiv) =>
    adcFullScaleCodes * vdiv / adcCodesPerDivision;

/// Peak-to-peak voltage of the complete ADC range for [vdiv].
double adcPeakToPeakVolts(double vdiv) => 2 * adcPeakVolts(vdiv);

/// Largest peak-to-peak voltage that stays clear of both ADC rails at [vdiv].
///
/// A peak within [adcClipMarginCodes] of a rail counts as clipped, so the
/// usable span is smaller than [adcPeakToPeakVolts]. The coarse fit step uses
/// this bound to avoid a needless overdrive when the nearest 1-2-5 step is
/// finer than the exact target.
double adcSafePeakToPeakVolts(double vdiv) =>
    adcPeakToPeakVolts(vdiv) -
    2 * adcClipMarginCodes * vdiv / adcCodesPerDivision;

/// Fraction of the ADC range used by a waveform with [vpp] at [vdiv].
double adcUsageFraction({required double vpp, required double vdiv}) {
  if (!vpp.isFinite || !vdiv.isFinite || vpp <= 0 || vdiv <= 0) return 0;
  return vpp / adcPeakToPeakVolts(vdiv);
}

/// Fraction of the vertical display range used by [vpp] at [vdiv].
double verticalUsageFraction({
  required double vpp,
  required double vdiv,
  double verticalDivisions = fitVerticalDivisions,
}) {
  if (!vpp.isFinite ||
      !vdiv.isFinite ||
      vpp <= 0 ||
      vdiv <= 0 ||
      !verticalDivisions.isFinite ||
      verticalDivisions <= 0) {
    return 0;
  }
  return vpp / (verticalDivisions * vdiv);
}

/// ADC range assessment for one captured channel.
class AdcRangeAssessment {
  const AdcRangeAssessment({
    required this.fullScaleVppVolts,
    required this.usageFraction,
  });

  /// Peak-to-peak voltage that the ADC can capture at the channel's V/div.
  final double fullScaleVppVolts;

  /// Fraction of [fullScaleVppVolts] used by the captured waveform.
  final double usageFraction;

  /// Whether the capture uses enough of the ADC range for a shape conclusion.
  bool get shapeReliable => usageFraction >= minimumShapeAdcUsage;

  /// JSON-safe representation for the AI summary.
  Map<String, dynamic> toMap() => <String, dynamic>{
    'fullScaleVppVolts': fullScaleVppVolts,
    'usagePercent': usageFraction * 100,
    'shapeReliable': shapeReliable,
  };
}

/// Assesses how much of the ADC range a capture with [vpp] uses at [vdiv].
AdcRangeAssessment assessAdcRange({required double vpp, required double vdiv}) {
  return AdcRangeAssessment(
    fullScaleVppVolts: adcPeakToPeakVolts(vdiv),
    usageFraction: adcUsageFraction(vpp: vpp, vdiv: vdiv),
  );
}

/// The 1-2-5 vertical-scale grid of the SDS1000X-E (500 µV to 10 V/div).
final List<double> verticalScaleGrid = _buildVerticalScaleGrid();

List<double> _buildVerticalScaleGrid() {
  final values = <double>[];
  for (var exponent = -4; exponent <= 1; exponent++) {
    final magnitude = math.pow(10, exponent).toDouble();
    for (final multiplier in const [1.0, 2.0, 5.0]) {
      final value = multiplier * magnitude;
      if (value >= minimumVdiv - 1e-12 && value <= maximumVdiv + 1e-12) {
        values.add(value);
      }
    }
  }
  values.sort();
  return List<double>.unmodifiable(values);
}

/// Smallest 1-2-5 V/div step at or above [value], clamped to the scope range.
double niceVdivStep(double value) {
  if (!value.isFinite || value <= minimumVdiv) return minimumVdiv;
  for (final step in verticalScaleGrid) {
    if (step >= value - 1e-12) return step;
  }
  return maximumVdiv;
}

/// 1-2-5 V/div step nearest to [value], clamped to the scope range.
///
/// A tie goes to the coarser step. The coarse fit move uses this step, so it
/// may overshoot the exact target towards either side; the fine step then
/// corrects the remaining difference.
double nearestVdivStep(double value) {
  if (!value.isFinite || value <= minimumVdiv) return minimumVdiv;
  if (value >= maximumVdiv) return maximumVdiv;
  double? finer;
  for (final step in verticalScaleGrid) {
    if (step >= value - 1e-12) {
      if (finer != null && value - finer < step - value - 1e-12) {
        return finer;
      }
      return step;
    }
    finer = step;
  }
  return maximumVdiv;
}

/// Next finer 1-2-5 V/div step below [current], or null at the lower limit.
double? nextFinerVdiv(double current) {
  if (!current.isFinite || current <= minimumVdiv) return null;
  double? result;
  for (final step in verticalScaleGrid) {
    if (step < current * (1 - 1e-9)) {
      result = step;
    } else {
      break;
    }
  }
  return result;
}

/// Next coarser 1-2-5 V/div step above [current], or null at the upper limit.
double? nextCoarserVdiv(double current) {
  if (!current.isFinite || current >= maximumVdiv) return null;
  for (final step in verticalScaleGrid) {
    if (step > current * (1 + 1e-9)) return step;
  }
  return null;
}

/// Smallest 1-2-5 V/div value that is coarser than [current] and at least
/// [minimum], or null at the upper limit.
double? coarserVdivAtLeast(double current, double minimum) {
  for (final step in verticalScaleGrid) {
    if (step > current * (1 + 1e-9) && step >= minimum - 1e-12) return step;
  }
  return null;
}

/// 1-2-5 V/div values from [from] (exclusive) to [to] (inclusive).
///
/// The returned steps are ordered in the direction of the move, so a coarser
/// target returns values in ascending order and a finer target in descending
/// order.
List<double> verticalScaleSteps(double from, double to) {
  if (!from.isFinite || !to.isFinite || from <= 0 || to <= 0) {
    return const <double>[];
  }
  if ((from - to).abs() <= 1e-12) return const <double>[];
  final steps = <double>[];
  if (to > from) {
    for (final step in verticalScaleGrid) {
      if (step > from + 1e-12 && step <= to + 1e-12) steps.add(step);
    }
  } else {
    for (final step in verticalScaleGrid.reversed) {
      if (step < from - 1e-12 && step >= to - 1e-12) steps.add(step);
    }
  }
  return steps;
}

/// Smallest vertical scale that can still display an [offsetVolts] DC level.
///
/// The SDS1000X-E vertical position control covers ±2 V at scales up to
/// 100 mV/div, ±20 V up to 1 V/div and ±200 V up to 10 V/div. Fitting a
/// channel below this limit would move the trace off-screen. Kept in sync with
/// the equivalent helper in `bode/bode_math.dart`; the instrument layer does
/// not import the Bode math module.
double minimumVdivForOffset(double offsetVolts) {
  if (!offsetVolts.isFinite) return maximumVdiv;
  final offset = offsetVolts.abs();
  if (offset <= 2.0) return minimumVdiv;
  if (offset <= 20.0) return 0.2;
  if (offset <= 200.0) return 2.0;
  return maximumVdiv;
}

/// Largest vertical-position offset the SDS1000X-E accepts for [vdiv].
double maximumOffsetForVdiv(double vdiv) {
  if (!vdiv.isFinite || vdiv <= 0.1) return 2.0;
  if (vdiv <= 1.0) return 20.0;
  return 200.0;
}

/// One applied vertical-scale or offset correction.
class VerticalScaleFitStep {
  const VerticalScaleFitStep({
    required this.kind,
    required this.from,
    required this.to,
    required this.reason,
  });

  /// `vdiv` or `offset`.
  final String kind;

  final double? from;
  final double? to;

  /// Why the step was applied: `finer`, `coarser`, `fine_target`,
  /// `fine_target_grid`, `adc_clipping`, `offset_range` or `center_offset`.
  final String reason;

  Map<String, dynamic> toMap() => <String, dynamic>{
    'kind': kind,
    'from': from,
    'to': to,
    'reason': reason,
  };
}

/// Outcome of a vertical-scale fit run.
class VerticalScaleFitResult {
  const VerticalScaleFitResult({
    required this.channel,
    required this.changed,
    required this.signalDetected,
    required this.adcUsageReliable,
    this.previousVdiv,
    this.vdiv,
    this.previousOffsetVolts,
    this.offsetVolts,
    this.vppVolts,
    this.adcUsagePercent,
    this.verticalUsagePercent,
    this.targetUtilizationPercent,
    this.utilizationOptimal = false,
    this.clipped = false,
    this.scaleChanges = 0,
    this.atFinestSafeScale = false,
    this.steps = const <VerticalScaleFitStep>[],
    this.warnings = const <String>[],
    this.error,
  });

  final String channel;
  final bool changed;
  final bool signalDetected;
  final bool adcUsageReliable;
  final double? previousVdiv;
  final double? vdiv;
  final double? previousOffsetVolts;
  final double? offsetVolts;
  final double? vppVolts;
  final double? adcUsagePercent;

  /// Share of the configured vertical range used by the fitted waveform.
  final double? verticalUsagePercent;

  /// Target share of the configured vertical range (90 % by default).
  final double? targetUtilizationPercent;

  /// Whether the fitted utilization is inside the optimal band.
  final bool utilizationOptimal;

  /// Whether the final capture still touches an ADC rail.
  final bool clipped;

  /// Number of V/div writes performed by the fit.
  final int scaleChanges;

  /// Whether no finer 1-2-5 V/div step keeps the signal inside the target.
  final bool atFinestSafeScale;

  final List<VerticalScaleFitStep> steps;
  final List<String> warnings;
  final String? error;

  bool get succeeded => error == null;

  /// JSON-safe representation for the `fit_vertical_scale` tool.
  ///
  /// `timebaseChanged` is always false: the routine only writes VDIV and OFST.
  Map<String, dynamic> toMap() => <String, dynamic>{
    'channel': channel,
    'changed': changed,
    'signalDetected': signalDetected,
    'adcUsageReliable': adcUsageReliable,
    'atFinestSafeScale': atFinestSafeScale,
    'timebaseChanged': false,
    'previousVerticalScaleVoltsPerDiv': previousVdiv,
    'verticalScaleVoltsPerDiv': vdiv,
    'previousOffsetVolts': previousOffsetVolts,
    'offsetVolts': offsetVolts,
    'vppVolts': vppVolts,
    'adcUsagePercent': adcUsagePercent,
    'verticalUsagePercent': verticalUsagePercent,
    'targetUtilizationPercent': targetUtilizationPercent,
    'utilizationOptimal': utilizationOptimal,
    'clipped': clipped,
    'scaleChanges': scaleChanges,
    if (steps.isNotEmpty) 'steps': [for (final step in steps) step.toMap()],
    if (warnings.isNotEmpty) 'warnings': warnings,
    if (error != null) 'error': error,
  };
}

/// Settle time after a V/div or offset write before the next measurement.
const Duration _scaleSettle = Duration(milliseconds: 400);

/// Largest number of clipping/centering rounds in one stabilization pass.
///
/// A clipped trace is coarsened one 1-2-5 step per round. The grid spans 13
/// steps from 500 µV/div to 10 V/div, so the limit covers the whole range plus
/// room for a few offset-centering rounds.
const int _stabilizeRounds = 20;

/// Internal controlled failure; converted to a [VerticalScaleFitResult.error].
class _FitFailure implements Exception {
  const _FitFailure(this.message);

  final String message;

  @override
  String toString() => message;
}

/// One multi-sample measurement of the fitted channel.
class _FitMeasurement {
  const _FitMeasurement({
    required this.vpp,
    required this.maxVolts,
    required this.minVolts,
  });

  /// Median of the valid peak-to-peak samples, or null without a signal.
  final double? vpp;

  final double? maxVolts;
  final double? minVolts;

  double? get center =>
      maxVolts != null && minVolts != null ? (maxVolts! + minVolts!) / 2 : null;
}

/// Whether [usage] exceeds the accepted band, allowing for measurement noise.
bool _aboveUpperThreshold(double usage, double upperThreshold) =>
    usage > upperThreshold + fitUtilizationTolerance;

/// Fits one channel's vertical scale to the configured vertical range.
///
/// The routine:
/// 1. reads the current V/div, offset and several MAX, MIN and PKPK
///    measurements,
/// 2. centralizes the signal with the channel offset and clears ADC clipping,
/// 3. if the utilization is outside the hysteresis band, applies the nearest
///    1-2-5 step of `measuredVpp / (verticalDivisions * target)` as a coarse
///    move; the step may overshoot the exact target to either side,
/// 4. re-measures and applies the exact computed value as the fine step, in
///    either direction; the read-back decides whether the firmware accepted
///    it, otherwise the closest safe 1-2-5 step is kept,
/// 5. validates the result and immediately coarsens a still-clipped signal.
///
/// The routine never writes TDIV. A signal without a usable measurement is
/// left unchanged; SCPI failures produce a controlled [error] result.
///
/// The default configuration accepts 50-90 % of the eight visible divisions
/// and targets 90 %. Pass [adcFullScaleDivisions] and [maximumFitAdcUsage] to
/// fit against the complete ADC range instead (used by the AI waveform tool).
Future<VerticalScaleFitResult> fitVerticalScale({
  required String channel,
  required Future<String> Function(String command) query,
  required Future<void> Function(String command) write,
  Future<void> Function(Duration duration)? delay,
  double verticalDivisions = fitVerticalDivisions,
  double targetUtilization = fitTargetUtilization,
  double lowerThreshold = fitLowerThreshold,
  double minimumUtilization = fitMinimumUtilization,
  double upperThreshold = fitUpperThreshold,
  int measurementCount = fitMeasurementCount,
  int maxScaleChanges = fitMaxScaleChanges,
  double maximumInputVolts = maximumScopeInputVolts,
}) async {
  final normalized = _normalizeChannel(channel);
  if (normalized == null) {
    return VerticalScaleFitResult(
      channel: channel,
      changed: false,
      signalDetected: false,
      adcUsageReliable: false,
      error: 'Choose a channel between ch1 and ch4.',
    );
  }
  final parameterError = _validateParameters(
    verticalDivisions: verticalDivisions,
    targetUtilization: targetUtilization,
    lowerThreshold: lowerThreshold,
    minimumUtilization: minimumUtilization,
    upperThreshold: upperThreshold,
    measurementCount: measurementCount,
    maxScaleChanges: maxScaleChanges,
    maximumInputVolts: maximumInputVolts,
  );
  if (parameterError != null) {
    return VerticalScaleFitResult(
      channel: normalized,
      changed: false,
      signalDetected: false,
      adcUsageReliable: false,
      error: parameterError,
    );
  }

  final number = int.parse(normalized.substring(2));
  final wait = delay ?? (Duration duration) => Future<void>.delayed(duration);
  final steps = <VerticalScaleFitStep>[];
  final warnings = <String>[];

  Future<void> pause() => wait(_scaleSettle);

  double? previousVdiv;
  double? previousOffset;
  var vdiv = 0.0;
  var offset = 0.0;
  var changed = false;
  var signalDetected = false;
  var scaleChanges = 0;
  var adjustments = 0;

  Future<double> readVdiv() async {
    double? value;
    try {
      value = _lastNumber(await query('C$number:VDIV?'));
    } on Object catch (error) {
      throw _FitFailure(
        'The vertical scale of $normalized could not be read ($error).',
      );
    }
    if (value == null || !value.isFinite || value <= 0) {
      throw _FitFailure(
        'The oscilloscope did not report a valid vertical scale for '
        '$normalized.',
      );
    }
    return value;
  }

  Future<void> writeCommand(String command, String action) async {
    try {
      await write(command);
    } on Object catch (error) {
      throw _FitFailure('$action failed ($error).');
    }
  }

  Future<void> applyVdiv(double value, String reason) async {
    final requested = value.clamp(minimumVdiv, maximumVdiv).toDouble();
    final from = vdiv;
    await writeCommand(
      'C$number:VDIV ${_formatScpiNumber(requested)}V',
      'Setting the vertical scale of $normalized',
    );
    await pause();
    final actual = await readVdiv();
    final moved = (actual - from).abs() > from * 1e-9;
    if (moved) {
      steps.add(
        VerticalScaleFitStep(
          kind: 'vdiv',
          from: from,
          to: actual,
          reason: reason,
        ),
      );
      changed = true;
    }
    vdiv = actual;
    scaleChanges++;
  }

  /// Writes the exact target V/div and verifies that the firmware accepted it.
  ///
  /// A read-back within one percent of the request is accepted. Otherwise a
  /// coarser read-back is kept when it is still finer than the next 1-2-5
  /// step, because it is closer to the optimum and cannot clip. A finer or
  /// much coarser read-back is corrected to the next 1-2-5 step at or above
  /// the request, which is always safe.
  Future<void> applyExactVdiv(double value, String reason) async {
    final requested = value.clamp(minimumVdiv, maximumVdiv).toDouble();
    final from = vdiv;
    await writeCommand(
      'C$number:VDIV ${_formatScpiNumber(requested)}V',
      'Setting the vertical scale of $normalized',
    );
    scaleChanges++;
    await pause();
    var actual = await readVdiv();
    final accepted =
        (actual - requested).abs() <= math.max(1e-12, requested.abs() * 0.01);
    var stepReason = reason;
    if (!accepted) {
      final fallback = niceVdivStep(requested);
      final readBackFiner = actual < requested * (1 - 1e-9);
      final readBackMuchCoarser = actual > fallback * (1 + 0.01);
      if (readBackFiner || readBackMuchCoarser) {
        await writeCommand(
          'C$number:VDIV ${_formatScpiNumber(fallback)}V',
          'Setting the vertical scale of $normalized',
        );
        scaleChanges++;
        await pause();
        actual = await readVdiv();
      }
      stepReason = '${reason}_grid';
    }
    final moved = (actual - from).abs() > from * 1e-9;
    if (moved) {
      steps.add(
        VerticalScaleFitStep(
          kind: 'vdiv',
          from: from,
          to: actual,
          reason: stepReason,
        ),
      );
      changed = true;
    }
    vdiv = actual;
  }

  Future<void> applyOffset(double value, String reason) async {
    final from = offset;
    await writeCommand(
      'C$number:OFST ${_formatScpiNumber(value)}V',
      'Setting the vertical position of $normalized',
    );
    await pause();
    double actual;
    try {
      actual = _lastNumber(await query('C$number:OFST?')) ?? value;
    } on Object catch (error) {
      throw _FitFailure(
        'The vertical position of $normalized could not be read back '
        '($error).',
      );
    }
    steps.add(
      VerticalScaleFitStep(
        kind: 'offset',
        from: from,
        to: actual,
        reason: reason,
      ),
    );
    offset = actual;
    changed = true;
  }

  Future<_FitMeasurement> measure() async {
    final vppValues = <double>[];
    var queryFailures = 0;
    for (var sample = 0; sample < measurementCount; sample++) {
      try {
        final raw = await query('C$number:PAVA? PKPK');
        final value = _lastNumber(raw);
        if (value != null && value.isFinite && value > 0) {
          vppValues.add(value);
        }
      } on Object {
        queryFailures++;
      }
    }
    double? maxVolts;
    double? minVolts;
    try {
      maxVolts = _lastNumber(await query('C$number:PAVA? MAX'));
    } on Object {
      queryFailures++;
    }
    try {
      minVolts = _lastNumber(await query('C$number:PAVA? MIN'));
    } on Object {
      queryFailures++;
    }
    if (vppValues.isEmpty && queryFailures > 0) {
      throw _FitFailure(
        'The oscilloscope did not answer the measurement queries for '
        '$normalized.',
      );
    }
    return _FitMeasurement(
      vpp: vppValues.isEmpty ? null : _median(vppValues),
      maxVolts: maxVolts,
      minVolts: minVolts,
    );
  }

  bool atUpperRail(_FitMeasurement measurement) {
    if (measurement.maxVolts == null) return false;
    final codeVolts = vdiv / adcCodesPerDivision;
    final upperRail = adcFullScaleCodes * codeVolts - offset;
    return measurement.maxVolts! >= upperRail - adcClipMarginCodes * codeVolts;
  }

  bool atLowerRail(_FitMeasurement measurement) {
    if (measurement.minVolts == null) return false;
    final codeVolts = vdiv / adcCodesPerDivision;
    final lowerRail = -adcFullScaleCodes * codeVolts - offset;
    return measurement.minVolts! <= lowerRail + adcClipMarginCodes * codeVolts;
  }

  bool isClipped(_FitMeasurement measurement) =>
      atUpperRail(measurement) || atLowerRail(measurement);

  double? utilizationOf(_FitMeasurement measurement) => measurement.vpp == null
      ? null
      : verticalUsageFraction(
          vpp: measurement.vpp!,
          vdiv: vdiv,
          verticalDivisions: verticalDivisions,
        );

  /// Target V/div from the representative amplitude and the offset limit.
  double targetVdivFor(_FitMeasurement measurement) {
    final target = measurement.vpp! / (verticalDivisions * targetUtilization);
    final offsetLimit = minimumVdivForOffset(measurement.center ?? 0);
    return math
        .max(target, offsetLimit)
        .clamp(minimumVdiv, maximumVdiv)
        .toDouble();
  }

  void ensurePlausible(_FitMeasurement measurement) {
    final vpp = measurement.vpp;
    if (vpp == null) return;
    final maxVolts = measurement.maxVolts?.abs();
    final minVolts = measurement.minVolts?.abs();
    if (vpp > maximumInputVolts ||
        (maxVolts != null && maxVolts > maximumInputVolts) ||
        (minVolts != null && minVolts > maximumInputVolts)) {
      throw _FitFailure(
        'The measurement of $normalized is outside the plausible range; the '
        'vertical scale was not changed.',
      );
    }
  }

  /// Clears clipping and centers the signal without ever choosing a finer
  /// scale while a rail is touched.
  Future<_FitMeasurement> stabilize(_FitMeasurement current) async {
    var measurement = current;
    for (var round = 0; round < _stabilizeRounds; round++) {
      if (measurement.vpp == null) return measurement;
      final upper = atUpperRail(measurement);
      final lower = atLowerRail(measurement);
      if (upper || lower) {
        final center = measurement.center;
        final canCenter =
            center != null &&
            !(upper && lower) &&
            vdiv >= minimumVdivForOffset(center) &&
            ((-center - offset).abs() > 0.2 * vdiv);
        if (canCenter) {
          await applyOffset(-center, 'center_offset');
          measurement = await measure();
          continue;
        }
        final coarser = nextCoarserVdiv(vdiv);
        if (coarser == null) {
          warnings.add(
            'The signal still touches an ADC rail at the coarsest vertical '
            'scale.',
          );
          return measurement;
        }
        await applyVdiv(coarser, 'adc_clipping');
        measurement = await measure();
        continue;
      }

      final center = measurement.center;
      if (center == null) return measurement;
      final offsetLimit = minimumVdivForOffset(center);
      if (vdiv < offsetLimit) {
        final coarser = coarserVdivAtLeast(vdiv, offsetLimit);
        if (coarser == null) {
          warnings.add(
            'The DC offset of ${_formatVolts(center)} limits the vertical '
            'scale to ${_formatVdiv(offsetLimit)} V/div.',
          );
          return measurement;
        }
        await applyVdiv(coarser, 'offset_range');
        measurement = await measure();
        continue;
      }
      final desiredOffset = -center;
      if ((desiredOffset - offset).abs() > 0.2 * vdiv &&
          desiredOffset.abs() <= maximumOffsetForVdiv(vdiv) + 1e-9) {
        await applyOffset(desiredOffset, 'center_offset');
        measurement = await measure();
        continue;
      }
      return measurement;
    }
    return measurement;
  }

  try {
    previousVdiv = await readVdiv();
    try {
      previousOffset = _lastNumber(await query('C$number:OFST?'));
    } on Object catch (error) {
      throw _FitFailure(
        'The vertical position of $normalized could not be read ($error).',
      );
    }
    if (previousOffset == null ||
        !previousOffset.isFinite ||
        previousOffset.abs() > maximumScopeInputVolts) {
      throw _FitFailure(
        'The oscilloscope did not report a valid vertical position for '
        '$normalized.',
      );
    }

    vdiv = previousVdiv.clamp(minimumVdiv, maximumVdiv).toDouble();
    offset = previousOffset;

    var measurement = await measure();
    signalDetected = measurement.vpp != null && measurement.vpp! > 0;
    if (!signalDetected) {
      warnings.add(
        'No measurable signal was found on $normalized; the vertical scale '
        'was not changed.',
      );
      return _buildResult(
        channel: normalized,
        changed: changed,
        signalDetected: signalDetected,
        previousVdiv: previousVdiv,
        previousOffset: previousOffset,
        vdiv: vdiv,
        offset: offset,
        measurement: measurement,
        verticalDivisions: verticalDivisions,
        targetUtilization: targetUtilization,
        lowerThreshold: lowerThreshold,
        minimumUtilization: minimumUtilization,
        upperThreshold: upperThreshold,
        steps: steps,
        warnings: warnings,
        scaleChanges: scaleChanges,
        reportMissingMeasurement: false,
      );
    }
    ensurePlausible(measurement);

    // Phase 1: clear clipping and center the signal.
    measurement = await stabilize(measurement);
    ensurePlausible(measurement);

    // Phase 2: coarse approach. The nearest 1-2-5 step is a rough move that
    // may overshoot the exact target to either side. A step finer than the
    // target is only used while it stays clear of the ADC rails; a coarser
    // target is never approached through a step that is finer than the
    // current scale.
    final initialUsage = utilizationOf(measurement);
    if (!isClipped(measurement) &&
        initialUsage != null &&
        (initialUsage < minimumUtilization ||
            _aboveUpperThreshold(initialUsage, upperThreshold))) {
      final target = targetVdivFor(measurement);
      var coarse = nearestVdivStep(target);
      if (coarse < target * (1 - 1e-12) &&
          measurement.vpp! >= adcSafePeakToPeakVolts(coarse) - 1e-12) {
        coarse = niceVdivStep(target);
      }
      if (target > vdiv * (1 + 1e-12) && coarse <= vdiv * (1 + 1e-9)) {
        coarse = vdiv;
      }
      final differs = (coarse - vdiv).abs() > vdiv * 1e-9;
      if (differs && adjustments < maxScaleChanges) {
        await applyVdiv(coarse, coarse < vdiv ? 'finer' : 'coarser');
        adjustments++;
        measurement = await stabilize(await measure());
        ensurePlausible(measurement);
      }

      // Phase 3: fine approach. The exact target is recomputed from the fresh
      // measurement and applied in either direction, so it corrects a coarse
      // overshoot towards finer or coarser scales.
      if (!isClipped(measurement) &&
          measurement.vpp != null &&
          adjustments < maxScaleChanges) {
        final fineTarget = targetVdivFor(measurement);
        final center = measurement.center ?? 0;
        final allowed = fineTarget >= minimumVdivForOffset(center) - 1e-12;
        final moves = (fineTarget - vdiv).abs() > vdiv * fitFineStepTolerance;
        if (moves && allowed) {
          await applyExactVdiv(fineTarget, 'fine_target');
          adjustments++;
          measurement = await stabilize(await measure());
          ensurePlausible(measurement);
        }
      }
    }

    // Phase 4: validate. The amplitude can change between the fine step and
    // its verification; if the result is still outside the band, apply one
    // more fine correction in either direction instead of falling back to a
    // coarse grid step.
    final validationUsage = utilizationOf(measurement);
    if (!isClipped(measurement) &&
        validationUsage != null &&
        (validationUsage < minimumUtilization ||
            _aboveUpperThreshold(validationUsage, upperThreshold)) &&
        adjustments < maxScaleChanges) {
      final target = targetVdivFor(measurement);
      final center = measurement.center ?? 0;
      final allowed = target >= minimumVdivForOffset(center) - 1e-12;
      final moves = (target - vdiv).abs() > vdiv * fitFineStepTolerance;
      if (moves && allowed) {
        await applyExactVdiv(target, 'fine_target');
        adjustments++;
        measurement = await stabilize(await measure());
        ensurePlausible(measurement);
      }
    }

    return _buildResult(
      channel: normalized,
      changed: changed,
      signalDetected: signalDetected,
      previousVdiv: previousVdiv,
      previousOffset: previousOffset,
      vdiv: vdiv,
      offset: offset,
      measurement: measurement,
      verticalDivisions: verticalDivisions,
      targetUtilization: targetUtilization,
      lowerThreshold: lowerThreshold,
      minimumUtilization: minimumUtilization,
      upperThreshold: upperThreshold,
      steps: steps,
      warnings: warnings,
      scaleChanges: scaleChanges,
    );
  } on _FitFailure catch (failure) {
    return VerticalScaleFitResult(
      channel: normalized,
      changed: changed,
      signalDetected: signalDetected,
      adcUsageReliable: false,
      previousVdiv: previousVdiv,
      vdiv: vdiv > 0 ? vdiv : previousVdiv,
      previousOffsetVolts: previousOffset,
      offsetVolts: offset,
      scaleChanges: scaleChanges,
      steps: List<VerticalScaleFitStep>.unmodifiable(steps),
      warnings: List<String>.unmodifiable(warnings),
      error: failure.message,
    );
  } on Object catch (error) {
    return VerticalScaleFitResult(
      channel: normalized,
      changed: changed,
      signalDetected: signalDetected,
      adcUsageReliable: false,
      previousVdiv: previousVdiv,
      vdiv: vdiv > 0 ? vdiv : previousVdiv,
      previousOffsetVolts: previousOffset,
      offsetVolts: offset,
      scaleChanges: scaleChanges,
      steps: List<VerticalScaleFitStep>.unmodifiable(steps),
      warnings: List<String>.unmodifiable(warnings),
      error: 'The vertical-scale fit for $normalized failed ($error).',
    );
  }
}

VerticalScaleFitResult _buildResult({
  required String channel,
  required bool changed,
  required bool signalDetected,
  required double? previousVdiv,
  required double? previousOffset,
  required double vdiv,
  required double offset,
  required _FitMeasurement measurement,
  required double verticalDivisions,
  required double targetUtilization,
  required double lowerThreshold,
  required double minimumUtilization,
  required double upperThreshold,
  required List<VerticalScaleFitStep> steps,
  required List<String> warnings,
  required int scaleChanges,
  bool reportMissingMeasurement = true,
}) {
  final usage = measurement.vpp == null
      ? null
      : verticalUsageFraction(
          vpp: measurement.vpp!,
          vdiv: vdiv,
          verticalDivisions: verticalDivisions,
        );
  final adcUsage = measurement.vpp == null
      ? null
      : adcUsageFraction(vpp: measurement.vpp!, vdiv: vdiv);
  final reliable = adcUsage != null && adcUsage >= minimumShapeAdcUsage;
  final optimal =
      usage != null &&
      usage >= lowerThreshold &&
      !_aboveUpperThreshold(usage, upperThreshold);

  final codeVolts = vdiv.isFinite && vdiv > 0
      ? vdiv / adcCodesPerDivision
      : null;
  final upperRail = codeVolts == null
      ? null
      : adcFullScaleCodes * codeVolts - offset;
  final lowerRail = codeVolts == null
      ? null
      : -adcFullScaleCodes * codeVolts - offset;
  final clipped =
      (measurement.maxVolts != null &&
          upperRail != null &&
          measurement.maxVolts! >=
              upperRail - adcClipMarginCodes * codeVolts!) ||
      (measurement.minVolts != null &&
          lowerRail != null &&
          measurement.minVolts! <= lowerRail + adcClipMarginCodes * codeVolts!);

  final finer = nextFinerVdiv(vdiv);
  final nextUsage = finer != null && measurement.vpp != null
      ? verticalUsageFraction(
          vpp: measurement.vpp!,
          vdiv: finer,
          verticalDivisions: verticalDivisions,
        )
      : null;
  final center = measurement.center ?? 0;
  final offsetBlocked = finer != null && finer < minimumVdivForOffset(center);
  final atFinestSafeScale =
      finer == null ||
      nextUsage == null ||
      _aboveUpperThreshold(nextUsage, upperThreshold) ||
      offsetBlocked;

  if (usage == null) {
    if (reportMissingMeasurement) {
      warnings.add(
        'The oscilloscope did not return a usable measurement for $channel.',
      );
    }
  } else {
    if (measurement.maxVolts == null || measurement.minVolts == null) {
      warnings.add(
        'The peak values of $channel could not be read; clipping detection '
        'was limited.',
      );
    }
    if (clipped) {
      warnings.add(
        'The signal still touches an ADC rail at ${_formatVdiv(vdiv)} V/div.',
      );
    }
    if (usage < minimumUtilization) {
      warnings.add(
        'The waveform uses only ${(usage * 100).toStringAsFixed(1)} % of the '
        'vertical display range at ${_formatVdiv(vdiv)} V/div; no finer safe '
        '1-2-5 step was available.',
      );
    } else if (_aboveUpperThreshold(usage, upperThreshold)) {
      warnings.add(
        'The waveform uses ${(usage * 100).toStringAsFixed(1)} % of the '
        'vertical display range at ${_formatVdiv(vdiv)} V/div, above the '
        'target; the vertical scale was not changed further.',
      );
    }
    if (offsetBlocked && usage < targetUtilization) {
      warnings.add(
        'The DC offset of ${_formatVolts(center)} V limits the vertical scale '
        'to ${_formatVdiv(minimumVdivForOffset(center))} V/div.',
      );
    }
    if (!reliable) {
      warnings.add(
        'The waveform uses only ${(adcUsage! * 100).toStringAsFixed(1)} % of '
        'the ADC range; a shape conclusion is not reliable.',
      );
    } else if (atFinestSafeScale) {
      warnings.add(
        'The fitted V/div is the finest 1-2-5 step that keeps the signal '
        'inside the target range; a finer step would exceed the range or the '
        'offset limit.',
      );
    }
  }

  return VerticalScaleFitResult(
    channel: channel,
    changed: changed,
    signalDetected: signalDetected,
    adcUsageReliable: reliable,
    previousVdiv: previousVdiv,
    vdiv: vdiv,
    previousOffsetVolts: previousOffset,
    offsetVolts: offset,
    vppVolts: measurement.vpp,
    adcUsagePercent: adcUsage == null ? null : adcUsage * 100,
    verticalUsagePercent: usage == null ? null : usage * 100,
    targetUtilizationPercent: targetUtilization * 100,
    utilizationOptimal: optimal,
    clipped: clipped,
    scaleChanges: scaleChanges,
    atFinestSafeScale: atFinestSafeScale,
    steps: List<VerticalScaleFitStep>.unmodifiable(steps),
    warnings: List<String>.unmodifiable(warnings),
  );
}

String? _validateParameters({
  required double verticalDivisions,
  required double targetUtilization,
  required double lowerThreshold,
  required double minimumUtilization,
  required double upperThreshold,
  required int measurementCount,
  required int maxScaleChanges,
  required double maximumInputVolts,
}) {
  if (!verticalDivisions.isFinite || verticalDivisions <= 0) {
    return 'The vertical range for the fit must be positive.';
  }
  if (!targetUtilization.isFinite ||
      targetUtilization <= 0 ||
      targetUtilization > 1) {
    return 'The target utilization must be between 0 and 1.';
  }
  if (!upperThreshold.isFinite ||
      upperThreshold <= 0 ||
      upperThreshold > 1 ||
      targetUtilization > upperThreshold) {
    return 'The upper utilization threshold must be at least the target.';
  }
  if (!minimumUtilization.isFinite ||
      minimumUtilization < 0 ||
      minimumUtilization > targetUtilization) {
    return 'The minimum utilization must not exceed the target.';
  }
  if (!lowerThreshold.isFinite ||
      lowerThreshold < 0 ||
      lowerThreshold > targetUtilization) {
    return 'The lower threshold must not exceed the target.';
  }
  if (measurementCount < 1) {
    return 'At least one measurement is required.';
  }
  if (maxScaleChanges < 0) {
    return 'The number of scale changes must not be negative.';
  }
  if (!maximumInputVolts.isFinite || maximumInputVolts <= 0) {
    return 'The maximum input voltage must be positive.';
  }
  return null;
}

String? _normalizeChannel(String channel) {
  final value = channel.trim().toLowerCase();
  return const {'ch1', 'ch2', 'ch3', 'ch4'}.contains(value) ? value : null;
}

/// Median of [values]; rejects single outliers when samples are repeated.
double _median(List<double> values) {
  final sorted = List<double>.of(values)..sort();
  final middle = sorted.length ~/ 2;
  return sorted.length.isOdd
      ? sorted[middle]
      : (sorted[middle - 1] + sorted[middle]) / 2;
}

/// Extracts the last finite number from a scope response.
double? _lastNumber(String raw) {
  final matches = RegExp(r'[-+]?\d*\.?\d+(?:[eE][-+]?\d+)?').allMatches(raw);
  if (matches.isEmpty) return null;
  final value = double.tryParse(matches.last.group(0)!);
  if (value == null || !value.isFinite) return null;
  return value;
}

String _formatScpiNumber(double value) => value.toStringAsExponential(6);

String _formatVdiv(double value) => value.toStringAsPrecision(4);

String _formatVolts(double value) => value.toStringAsPrecision(4);
