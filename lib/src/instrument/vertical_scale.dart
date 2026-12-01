/// Vertical-scale fitting for the SDS1000X-E analog channels.
///
/// The 8-bit acquisition stores 25 ADC codes per vertical division and 256
/// codes in total, so the ADC spans 10.24 divisions. This library contains the
/// pure scale arithmetic and the stepwise fit routine that moves a channel's
/// V/div (and, when necessary, its offset) until the captured waveform uses
/// most of that range without touching both ADC rails. The oscilloscope is
/// accessed through injected query and write callbacks, so the routine is
/// testable without a device.
library;

import 'dart:math' as math;

/// ADC codes per vertical division in the SDS1000X-E waveform transfer.
const double adcCodesPerDivision = 25;

/// Number of ADC codes from the mid-scale code to one rail.
const double adcFullScaleCodes = 128;

/// Peak-to-peak full scale of the ADC in divisions.
const double adcFullScaleDivisions =
    2 * adcFullScaleCodes / adcCodesPerDivision;

/// Lowest ADC usage that still gives a reliable waveform-shape conclusion.
///
/// "Usage" is Vpp divided by the peak-to-peak full scale. Below this value the
/// 8-bit quantisation dominates the shape, and a sine can look like a square
/// wave.
const double minimumShapeAdcUsage = 0.5;

/// Default upper limit for the fitted ADC usage.
///
/// The stepwise fit chooses the finest 1-2-5 V/div step whose expected usage
/// stays at or below this value, so the waveform uses as much of the ADC range
/// as the scale grid allows while keeping a small headroom to both rails.
const double maximumFitAdcUsage = 0.98;

/// Smallest allowed vertical scale in volts per division.
const double minimumVdiv = 0.0005;

/// Largest allowed vertical scale in volts per division.
const double maximumVdiv = 10.0;

/// Peak voltage from the mid-scale code to one ADC rail for [vdiv].
double adcPeakVolts(double vdiv) =>
    adcFullScaleCodes * vdiv / adcCodesPerDivision;

/// Peak-to-peak voltage of the complete ADC range for [vdiv].
double adcPeakToPeakVolts(double vdiv) => 2 * adcPeakVolts(vdiv);

/// Fraction of the ADC range used by a waveform with [vpp] at [vdiv].
double adcUsageFraction({required double vpp, required double vdiv}) {
  if (!vpp.isFinite || !vdiv.isFinite || vpp <= 0 || vdiv <= 0) return 0;
  return vpp / adcPeakToPeakVolts(vdiv);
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

  /// Why the step was applied: `finer`, `coarser`, `adc_clipping`,
  /// `offset_range` or `center_offset`.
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

  /// Whether no finer 1-2-5 V/div step keeps the signal inside the ADC range.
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
    if (steps.isNotEmpty) 'steps': [for (final step in steps) step.toMap()],
    if (warnings.isNotEmpty) 'warnings': warnings,
    if (error != null) 'error': error,
  };
}

/// Settle time after a V/div or offset write before the next measurement.
const Duration _scaleSettle = Duration(milliseconds: 400);

/// Stepwise fit of the channel's vertical scale to the ADC range.
///
/// The routine:
/// 1. reads the current V/div, offset and the channel's MAX, MIN and PKPK,
/// 2. centers the signal with the channel offset when the offset limits the
///    usable range,
/// 3. steps the V/div one 1-2-5 step at a time; a finer step is applied while
///    the expected ADC usage would stay at or below [maximumUsage], and a
///    coarser step is applied when the signal touches both ADC rails.
///
/// It never writes TDIV, so the timebase stays unchanged. A signal that uses
/// less than [minimumUsage] of the ADC range at the finest reachable scale is
/// reported in [VerticalScaleFitResult.warnings].
Future<VerticalScaleFitResult> fitVerticalScaleToAdcRange({
  required String channel,
  required Future<String> Function(String command) query,
  required Future<void> Function(String command) write,
  Future<void> Function(Duration duration)? delay,
  double maximumUsage = maximumFitAdcUsage,
  double minimumUsage = minimumShapeAdcUsage,
  int maxAdjustments = 20,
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
  final number = int.parse(normalized.substring(2));
  final wait = delay ?? (Duration duration) => Future<void>.delayed(duration);
  final steps = <VerticalScaleFitStep>[];
  final warnings = <String>[];

  Future<void> pause() => wait(_scaleSettle);

  Future<_PavaSnapshot?> readPava() async {
    try {
      final maxRaw = await query('C$number:PAVA? MAX');
      final minRaw = await query('C$number:PAVA? MIN');
      final ppRaw = await query('C$number:PAVA? PKPK');
      final max = _lastNumber(maxRaw);
      final min = _lastNumber(minRaw);
      final pkpk = _lastNumber(ppRaw);
      if (max == null && min == null && pkpk == null) return null;
      return _PavaSnapshot(max: max, min: min, pkpk: pkpk);
    } on Object {
      return null;
    }
  }

  double? previousVdiv;
  double? previousOffset;
  try {
    previousVdiv = _lastNumber(await query('C$number:VDIV?'));
    previousOffset = _lastNumber(await query('C$number:OFST?'));
  } on Object catch (error) {
    return VerticalScaleFitResult(
      channel: normalized,
      changed: false,
      signalDetected: false,
      adcUsageReliable: false,
      error:
          'The vertical settings of $normalized could not be read '
          '($error).',
    );
  }
  if (previousVdiv == null || !previousVdiv.isFinite || previousVdiv <= 0) {
    return VerticalScaleFitResult(
      channel: normalized,
      changed: false,
      signalDetected: false,
      adcUsageReliable: false,
      error:
          'The oscilloscope did not report a valid vertical scale for '
          '$normalized.',
    );
  }

  var vdiv = previousVdiv.clamp(minimumVdiv, maximumVdiv).toDouble();
  var offset = previousOffset != null && previousOffset.isFinite
      ? previousOffset
      : 0.0;
  var changed = false;
  var signalDetected = false;

  var snapshot = await readPava();
  if (snapshot == null) {
    return VerticalScaleFitResult(
      channel: normalized,
      changed: false,
      signalDetected: false,
      adcUsageReliable: false,
      previousVdiv: previousVdiv,
      vdiv: vdiv,
      previousOffsetVolts: previousOffset,
      offsetVolts: offset,
      error:
          'The oscilloscope did not return a measurement for $normalized. '
          'Check that the channel is displayed and the acquisition is '
          'running.',
    );
  }

  for (var adjustment = 0; adjustment < maxAdjustments; adjustment++) {
    snapshot = await readPava();
    if (snapshot == null) {
      warnings.add(
        'The oscilloscope stopped returning measurements for $normalized.',
      );
      break;
    }
    final maxVolts = snapshot.max;
    final minVolts = snapshot.min;
    final vpp = snapshot.pkpk;
    signalDetected = vpp != null && vpp > 0;

    final touchesBothRails = _touchesBothAdcRails(
      maxVolts,
      minVolts,
      vdiv,
      offset,
    );
    if (touchesBothRails) {
      final coarser = nextCoarserVdiv(vdiv);
      if (coarser == null) {
        warnings.add(
          'The signal still touches both ADC rails at the coarsest '
          'vertical scale.',
        );
        break;
      }
      await write('C$number:VDIV ${_formatScpiNumber(coarser)}V');
      steps.add(
        VerticalScaleFitStep(
          kind: 'vdiv',
          from: vdiv,
          to: coarser,
          reason: 'adc_clipping',
        ),
      );
      vdiv = coarser;
      changed = true;
      await pause();
      continue;
    }

    // Center the signal when the DC offset would push one side near a rail.
    double center = 0;
    if (maxVolts != null && minVolts != null && maxVolts >= minVolts) {
      center = (maxVolts + minVolts) / 2;
      final desiredOffset = -center;
      final allowedVdiv = minimumVdivForOffset(center);
      if (vdiv < allowedVdiv) {
        final coarser = nextCoarserVdiv(vdiv);
        if (coarser == null) {
          warnings.add(
            'The DC offset of ${_formatVolts(center)} limits the vertical '
            'scale to ${_formatVdiv(allowedVdiv)} V/div.',
          );
        } else {
          await write('C$number:VDIV ${_formatScpiNumber(coarser)}V');
          steps.add(
            VerticalScaleFitStep(
              kind: 'vdiv',
              from: vdiv,
              to: coarser,
              reason: 'offset_range',
            ),
          );
          vdiv = coarser;
          changed = true;
          await pause();
          continue;
        }
      } else if ((desiredOffset - offset).abs() > 0.2 * vdiv) {
        await write('C$number:OFST ${_formatScpiNumber(desiredOffset)}V');
        steps.add(
          VerticalScaleFitStep(
            kind: 'offset',
            from: offset,
            to: desiredOffset,
            reason: 'center_offset',
          ),
        );
        offset = desiredOffset;
        changed = true;
        await pause();
        continue;
      }
    }

    if (vpp == null || vpp <= 0) {
      // The signal may be too small for the current scale. Step down until it
      // becomes measurable or the finest scale is reached.
      final finer = nextFinerVdiv(vdiv);
      if (finer == null) {
        warnings.add(
          'No measurable signal was found on $normalized, even at the finest '
          'vertical scale.',
        );
        break;
      }
      await write('C$number:VDIV ${_formatScpiNumber(finer)}V');
      steps.add(
        VerticalScaleFitStep(
          kind: 'vdiv',
          from: vdiv,
          to: finer,
          reason: 'finer',
        ),
      );
      vdiv = finer;
      changed = true;
      await pause();
      continue;
    }

    final usage = adcUsageFraction(vpp: vpp, vdiv: vdiv);
    if (usage > maximumUsage) {
      final coarser = nextCoarserVdiv(vdiv);
      if (coarser == null) {
        warnings.add(
          'The signal uses ${(usage * 100).toStringAsFixed(1)} % of the ADC '
          'range even at the coarsest vertical scale.',
        );
        break;
      }
      await write('C$number:VDIV ${_formatScpiNumber(coarser)}V');
      steps.add(
        VerticalScaleFitStep(
          kind: 'vdiv',
          from: vdiv,
          to: coarser,
          reason: 'coarser',
        ),
      );
      vdiv = coarser;
      changed = true;
      await pause();
      continue;
    }

    final finer = nextFinerVdiv(vdiv);
    if (finer != null) {
      final predictedUsage = adcUsageFraction(vpp: vpp, vdiv: finer);
      final allowedFiner = finer >= minimumVdivForOffset(center);
      if (predictedUsage <= maximumUsage && allowedFiner) {
        await write('C$number:VDIV ${_formatScpiNumber(finer)}V');
        steps.add(
          VerticalScaleFitStep(
            kind: 'vdiv',
            from: vdiv,
            to: finer,
            reason: 'finer',
          ),
        );
        vdiv = finer;
        changed = true;
        await pause();
        continue;
      }
      if (!allowedFiner) {
        warnings.add(
          'The DC offset limits the vertical scale to '
          '${_formatVdiv(minimumVdivForOffset(center))} V/div.',
        );
      }
    }
    break;
  }

  // Read back the actual settings; the scope may round a written value.
  try {
    vdiv = _lastNumber(await query('C$number:VDIV?')) ?? vdiv;
    offset = _lastNumber(await query('C$number:OFST?')) ?? offset;
  } on Object {
    // Keep the values the routine last set.
  }
  final finalSnapshot = await readPava();
  final finalVpp = finalSnapshot?.pkpk;
  final finalUsage = finalVpp != null && finalVpp > 0
      ? adcUsageFraction(vpp: finalVpp, vdiv: vdiv)
      : 0.0;
  final reliable = finalUsage >= minimumUsage;

  final finerAfter = nextFinerVdiv(vdiv);
  final nextFinerUsage = finalVpp != null && finalVpp > 0 && finerAfter != null
      ? adcUsageFraction(vpp: finalVpp, vdiv: finerAfter)
      : null;
  final finalCenter = finalSnapshot?.max != null && finalSnapshot?.min != null
      ? (finalSnapshot!.max! + finalSnapshot.min!) / 2
      : 0.0;
  final offsetBlocked =
      finerAfter != null && finerAfter < minimumVdivForOffset(finalCenter);
  final atFinestSafeScale =
      finerAfter == null ||
      nextFinerUsage == null ||
      nextFinerUsage > maximumUsage ||
      offsetBlocked;

  if (reliable && atFinestSafeScale) {
    warnings.add(
      'The fitted V/div is the finest 1-2-5 step that keeps the signal inside '
      'the ADC range; a finer step would exceed the range or the offset '
      'limit.',
    );
  }

  if (!reliable && finalVpp != null && finalVpp > 0) {
    final message =
        'The waveform uses only ${(finalUsage * 100).toStringAsFixed(1)} % of '
        'the ADC range at ${_formatVdiv(vdiv)} V/div; a shape conclusion is '
        'not reliable.';
    if (!warnings.contains(message)) warnings.add(message);
  }
  if (changed && !reliable) {
    warnings.add(
      'The vertical scale was adjusted but the ADC usage is still below the '
      'reliable threshold.',
    );
  }

  return VerticalScaleFitResult(
    channel: normalized,
    changed: changed,
    signalDetected: signalDetected,
    adcUsageReliable: reliable,
    previousVdiv: previousVdiv,
    vdiv: vdiv,
    previousOffsetVolts: previousOffset,
    offsetVolts: offset,
    vppVolts: finalVpp,
    adcUsagePercent: finalVpp != null ? finalUsage * 100 : null,
    atFinestSafeScale: atFinestSafeScale,
    steps: List<VerticalScaleFitStep>.unmodifiable(steps),
    warnings: List<String>.unmodifiable(warnings),
  );
}

class _PavaSnapshot {
  const _PavaSnapshot({this.max, this.min, this.pkpk});

  final double? max;
  final double? min;
  final double? pkpk;
}

/// Whether the waveform touches the upper and the lower ADC rail.
///
/// A real capture cannot exceed the rails; the one-code tolerance accounts for
/// the code-to-volt conversion at the upper rail (code 127 versus the nominal
/// 128-code full scale).
bool _touchesBothAdcRails(
  double? maxVolts,
  double? minVolts,
  double vdiv,
  double offset,
) {
  if (maxVolts == null || minVolts == null) return false;
  final codeVolts = vdiv / adcCodesPerDivision;
  final upperRail = adcFullScaleCodes * codeVolts - offset;
  final lowerRail = -adcFullScaleCodes * codeVolts - offset;
  return maxVolts >= upperRail - 1.5 * codeVolts &&
      minVolts <= lowerRail + 1.5 * codeVolts;
}

String? _normalizeChannel(String channel) {
  final value = channel.trim().toLowerCase();
  return const {'ch1', 'ch2', 'ch3', 'ch4'}.contains(value) ? value : null;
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
