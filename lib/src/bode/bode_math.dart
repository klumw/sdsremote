/// Pure math and validation for the Bode Plot.
library;

import 'dart:async';
import 'dart:math' as math;

import '../data_logger/data_logger_models.dart' show computeGainDb;
import '../signal_generator/fy6900_protocol.dart';
import '../signal_generator/jds6600_protocol.dart';
import '../signal_generator/models.dart';
import 'bode_models.dart';

/// Below this input RMS voltage the gain ratio is dominated by the scope's
/// noise floor and quantisation.
const double bodeMinVinRms = 0.001;

/// Below this RMS voltage on either channel no measurement point is plotted.
const double bodeMinPlotVoltageRms = 0.005;

/// Smallest peak-to-peak voltage on either channel that yields an
/// amplitude-sweep gain point.
///
/// Below 100 mVpp the measured levels are too close to the fixed input
/// scale's noise and quantisation floor for a stable ratio, especially when
/// the output channel runs on a finer V/div than the input.
const double bodeMinAmplitudeSweepVpp = 0.1;

/// Smallest generator amplitude that may start an amplitude sweep.
///
/// The measured input can still be below [bodeMinAmplitudeSweepVpp]; such
/// points then carry no gain but stay in the sweep.
const double bodeMinAmplitudeStartVpp = 0.1;

/// Smallest generator amplitude allowed for a frequency sweep.
///
/// Below 50 mVpp the measured transfer function is dominated by the scope's
/// noise floor; the configuration is rejected with an error instead.
const double bodeMinFrequencySweepAmplitudeVpp = 0.05;

/// Returns a note when Vin or Vout is below [bodeMinPlotVoltageRms], or null
/// when both channels carry a usable voltage.
///
/// Missing values are not treated as "below"; they are already handled as
/// invalid measurements elsewhere.
String? bodeBelowThresholdNote(double? vinRms, double? voutRms) {
  final vinLow = vinRms != null && vinRms < bodeMinPlotVoltageRms;
  final voutLow = voutRms != null && voutRms < bodeMinPlotVoltageRms;
  if (vinLow && voutLow) return 'Vin and Vout below 5 mV';
  if (vinLow) return 'Vin below 5 mV';
  if (voutLow) return 'Vout below 5 mV';
  return null;
}

/// Returns a note when an amplitude-sweep point's Vin or Vout is below
/// [bodeMinAmplitudeSweepVpp], or null when both clear the limit.
///
/// Such a point carries no gain. Missing values are handled as invalid
/// measurements elsewhere and do not produce this note.
String? bodeBelowAmplitudeSweepVppNote(double? vinVpp, double? voutVpp) {
  final vinLow = vinVpp != null && vinVpp < bodeMinAmplitudeSweepVpp;
  final voutLow = voutVpp != null && voutVpp < bodeMinAmplitudeSweepVpp;
  if (!vinLow && !voutLow) return null;
  final minimum = formatAmplitudeVpp(bodeMinAmplitudeSweepVpp);
  if (vinLow && voutLow) return 'Vin and Vout below $minimum';
  if (vinLow) return 'Vin below $minimum';
  return 'Vout below $minimum';
}

/// Builds the amplitude points for an amplitude sweep in Vpp.
///
/// Throws [ArgumentError] for invalid start/stop/count combinations; the UI
/// should call [validateBodeConfig] first to show a friendly message.
List<double> buildAmplitudePoints(BodeConfig config) {
  _validatePointCount(config.pointCount);
  final start = config.startAmplitudeVpp;
  final stop = config.stopAmplitudeVpp;
  if (!start.isFinite || start < bodeMinAmplitudeStartVpp) {
    throw ArgumentError.value(
      start,
      'startAmplitudeVpp',
      'Must be at least ${formatAmplitudeVpp(bodeMinAmplitudeStartVpp)}',
    );
  }
  if (!stop.isFinite || stop <= start) {
    throw ArgumentError.value(
      stop,
      'stopAmplitudeVpp',
      'Must be greater than startAmplitudeVpp',
    );
  }
  return _buildPoints(config.pointCount, start, stop, config.amplitudeSpacing);
}

/// Removes an additive peak-to-peak noise floor from a measured Vpp value.
///
/// Peak-detect measurements extend both signal peaks by the one-sided noise
/// peak, so a small sine reads a constant amount too high. The measured noise
/// peak-to-peak covers both sides; half of it is the bias added to the
/// signal's peak-to-peak value.
double noiseCorrectedVpp(double measuredVpp, double? noiseVpp) {
  if (!measuredVpp.isFinite) return measuredVpp;
  if (noiseVpp == null || noiseVpp <= 0) return measuredVpp;
  return math.max(measuredVpp - noiseVpp / 2, 0);
}

/// Builds the frequency points for a sweep.
///
/// Throws [ArgumentError] for invalid start/stop/count combinations; the UI
/// should call [validateBodeConfig] first to show a friendly message.
List<double> buildFrequencyPoints(BodeConfig config) {
  _validatePointCount(config.pointCount);
  final start = config.startFrequencyHz;
  final stop = config.stopFrequencyHz;
  if (!start.isFinite || start <= 0) {
    throw ArgumentError.value(start, 'startFrequencyHz', 'Must be > 0');
  }
  if (!stop.isFinite || stop <= start) {
    throw ArgumentError.value(
      stop,
      'stopFrequencyHz',
      'Must be greater than startFrequencyHz',
    );
  }
  return _buildPoints(config.pointCount, start, stop, config.spacing);
}

void _validatePointCount(int pointCount) {
  if (pointCount < 2) {
    throw ArgumentError.value(pointCount, 'pointCount', 'Must be at least 2');
  }
  if (pointCount > 50) {
    throw ArgumentError.value(pointCount, 'pointCount', 'Must be at most 50');
  }
}

/// Log- or linear-spaced values from [start] to [stop] in [pointCount] steps.
List<double> _buildPoints(
  int pointCount,
  double start,
  double stop,
  BodeSpacing spacing,
) {
  final points = <double>[];
  for (var index = 0; index < pointCount; index++) {
    final t = index / (pointCount - 1);
    final value = spacing == BodeSpacing.logarithmic
        ? start * math.pow(stop / start, t)
        : start + (stop - start) * t;
    points.add(value.toDouble());
  }
  return points;
}

/// Wraps an angle into (-180, 180].
double wrapPhaseDeg(double degrees) {
  if (!degrees.isFinite) return 0;
  var wrapped = degrees % 360.0;
  if (wrapped > 180.0) wrapped -= 360.0;
  return wrapped;
}

/// Phase from a time delay: positive [delaySeconds] means the measured
/// signal (Vout) lags the reference (Vin).
double phaseFromDelay(double frequencyHz, double delaySeconds) {
  if (!frequencyHz.isFinite || !delaySeconds.isFinite) return 0;
  return wrapPhaseDeg(-360.0 * frequencyHz * delaySeconds);
}

/// Gain in dB using the Data Logger's plain ratio helper.
///
/// Only Vin must clear [bodeMinVinRms]; Vout may be small in a stopband.
double? bodeGainDb(double? vinRms, double? voutRms) {
  if (vinRms == null || voutRms == null) return null;
  if (!vinRms.isFinite || !voutRms.isFinite) return null;
  if (vinRms < bodeMinVinRms) return null;
  return computeGainDb(voutRms, vinRms);
}

/// Returns a human-readable validation error, or null when the config is valid.
String? validateBodeConfig(BodeConfig config, Jds6600DeviceInfo? info) {
  if (config.pointCount < 2 || config.pointCount > 50) {
    return 'Point count must be between 2 and 50.';
  }
  if (config.settling.isNegative) {
    return 'Settling time must not be negative.';
  }
  if (config.waveform == Jds6600Waveform.arbitrary) {
    return 'Arbitrary waveforms are not supported for a Bode sweep.';
  }
  if (info != null &&
      !Jds6600Waveform.selectableFor(
        info.family,
        channel: config.generatorChannel,
      ).contains(config.waveform)) {
    return 'The selected waveform is not supported by ${info.modelName}.';
  }
  if (config.vinChannel != 1 && config.vinChannel != 2) {
    return 'Input channel must be CH1 or CH2.';
  }
  if (config.voutChannel != 1 && config.voutChannel != 2) {
    return 'Output channel must be CH1 or CH2.';
  }
  if (config.vinChannel == config.voutChannel) {
    return 'Input and output channels must be different.';
  }
  if (config.generatorChannel != 1 && config.generatorChannel != 2) {
    return 'Generator channel must be CH1 or CH2.';
  }

  if (config.mode == BodeMode.amplitudeSweep) {
    return _validateAmplitudeSweepConfig(config, info);
  }
  return _validateFrequencySweepConfig(config, info);
}

String? _validateFrequencySweepConfig(
  BodeConfig config,
  Jds6600DeviceInfo? info,
) {
  final start = config.startFrequencyHz;
  final stop = config.stopFrequencyHz;

  if (!start.isFinite || start <= 0) {
    return 'Start frequency must be greater than 0 Hz.';
  }
  if (!stop.isFinite || stop <= start) {
    return 'Stop frequency must be greater than the start frequency.';
  }
  if (!config.amplitudeVpp.isFinite ||
      config.amplitudeVpp < bodeMinFrequencySweepAmplitudeVpp) {
    return 'Amplitude must be at least '
        '${formatAmplitudeVpp(bodeMinFrequencySweepAmplitudeVpp)}.';
  }
  final offsetError = _validateOffset(config, info);
  if (offsetError != null) return offsetError;

  if (info != null) {
    if (start < info.limits.minFrequencyHz) {
      return 'Start frequency (${formatFrequencyHz(start)}) is below the '
          '${info.modelName} minimum of '
          '${info.limits.minFrequencyHz.toStringAsFixed(6)} Hz.';
    }
    final maxFrequency = info.maxFrequencyHz(config.waveform);
    if (stop > maxFrequency) {
      return 'Stop frequency (${formatFrequencyHz(stop)}) exceeds the '
          '${config.waveform.displayNameFor(info.family)} limit of '
          '${formatFrequencyHz(maxFrequency)} for ${info.modelName}.';
    }
    return _validateGeneratorLevels(
      info: info,
      frequencyHz: stop,
      amplitudesVpp: [config.amplitudeVpp],
      offsetV: config.offsetV,
    );
  }
  return null;
}

String? _validateAmplitudeSweepConfig(
  BodeConfig config,
  Jds6600DeviceInfo? info,
) {
  final frequency = config.sweepFrequencyHz;
  final start = config.startAmplitudeVpp;
  final stop = config.stopAmplitudeVpp;

  if (!frequency.isFinite || frequency <= 0) {
    return 'Sweep frequency must be greater than 0 Hz.';
  }
  if (!start.isFinite || start < bodeMinAmplitudeStartVpp) {
    return 'Start amplitude must be at least '
        '${formatAmplitudeVpp(bodeMinAmplitudeStartVpp)}.';
  }
  if (!stop.isFinite || stop <= start) {
    return 'Stop amplitude must be greater than the start amplitude.';
  }
  final offsetError = _validateOffset(config, info);
  if (offsetError != null) return offsetError;

  if (info != null) {
    if (frequency < info.limits.minFrequencyHz) {
      return 'Sweep frequency (${formatFrequencyHz(frequency)}) is below the '
          '${info.modelName} minimum of '
          '${info.limits.minFrequencyHz.toStringAsFixed(6)} Hz.';
    }
    final maxFrequency = info.maxFrequencyHz(config.waveform);
    if (frequency > maxFrequency) {
      return 'Sweep frequency (${formatFrequencyHz(frequency)}) exceeds the '
          '${config.waveform.displayNameFor(info.family)} limit of '
          '${formatFrequencyHz(maxFrequency)} for ${info.modelName}.';
    }
    return _validateGeneratorLevels(
      info: info,
      frequencyHz: frequency,
      amplitudesVpp: [start, stop],
      offsetV: config.offsetV,
    );
  }
  return null;
}

/// Returns an error when [config.offsetV] is outside the generator limits.
String? _validateOffset(BodeConfig config, Jds6600DeviceInfo? info) {
  final limits = info?.limits ?? SiggenLimits.jds6600;
  if (!config.offsetV.isFinite ||
      config.offsetV < limits.minOffsetV ||
      config.offsetV > limits.maxOffsetV) {
    return 'Offset must be between '
        '${limits.minOffsetV} and ${limits.maxOffsetV} V.';
  }
  return null;
}

/// Validates the generator level limits at [frequencyHz] for every entry in
/// [amplitudesVpp].
String? _validateGeneratorLevels({
  required Jds6600DeviceInfo info,
  required double frequencyHz,
  required List<double> amplitudesVpp,
  required double offsetV,
}) {
  try {
    if (info.family == SiggenFamily.fy6900) {
      for (final amplitudeVpp in amplitudesVpp) {
        Fy6900Protocol.validateAmplitude(info, frequencyHz, amplitudeVpp);
      }
      Fy6900Protocol.validateOffsetAtFrequency(info, frequencyHz, offsetV);
    } else {
      for (final amplitudeVpp in amplitudesVpp) {
        Jds6600Protocol.validateAmplitude(info, frequencyHz, amplitudeVpp);
      }
      Jds6600Protocol.validateOffset(offsetV);
    }
  } on Jds6600RangeException catch (e) {
    return e.message;
  }
  return null;
}

/// Effective per-point settle time: configured value, at least three periods
/// and at least 800 ms, capped at 5 s.
Duration effectiveSettling(BodeConfig config, double frequencyHz) {
  final configured = config.settling.inMilliseconds / 1000.0;
  final cycles = frequencyHz > 0 ? 3.0 / frequencyHz : 0.0;
  final seconds = math.min(5.0, math.max(configured, math.max(cycles, 0.8)));
  return Duration(milliseconds: (seconds * 1000).round());
}

/// Extracts the value belonging to [channel] and [measurement] from a PAVA
/// response.
///
/// The response format is e.g. `C1:PAVA RMS,3.424000E-01V`. Requiring the
/// channel and measurement in the response prevents stale or foreign
/// responses from being interpreted as a voltage.
double? parsePavaValue(String raw, int channel, String measurement) {
  final match = RegExp(
    'C$channel\\s*:\\s*PAVA\\s+${RegExp.escape(measurement)}\\s*,?\\s*'
    r'([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  final value = double.tryParse(match.group(1)!);
  return value != null && value.isFinite ? value : null;
}

/// Extracts the RMS value belonging to [channel] from a PAVA response.
double? parsePavaRms(String raw, int channel) =>
    parsePavaValue(raw, channel, 'RMS');

/// Extracts the AC RMS value belonging to [channel] from a PAVA response.
///
/// The scope's `RMS` parameter includes the DC offset; `STDEV` is the
/// standard deviation of the signal and therefore its RMS with the DC
/// component removed.
double? parsePavaAcRms(String raw, int channel) =>
    parsePavaValue(raw, channel, 'STDEV');

/// Extracts the DC mean value belonging to [channel] from a PAVA response.
double? parsePavaMean(String raw, int channel) =>
    parsePavaValue(raw, channel, 'MEAN');

/// Extracts the phase value from `C1-C2:MEAD? PHA` responses.
///
/// Expected format: `C1-C2:MEAD PHA,5.760000E-03degree`. The MEAD/PHA markers
/// are required so that an IDN string or an SCPI error is never mistaken for
/// a phase value.
double? parseMeadPhase(String raw) {
  final upper = raw.toUpperCase();
  if (!upper.contains('MEAD') || !upper.contains('PHA')) return null;
  final match = RegExp(
    r'([-+]?\d*\.?\d+(?:[eE][-+]?\d+)?)\s*(?:DEGREE|DEG|°)',
    caseSensitive: false,
  ).firstMatch(raw);
  if (match == null) return null;
  final value = double.tryParse(match.group(1)!);
  return value != null && value.isFinite ? value : null;
}

/// Converts a raw `C1-C2:MEAD? PHA` value into the phase shown in the plot.
///
/// The scope reports `phase(C1) - phase(C2)`, i.e. the input relative to the
/// output for the default CH1 = input, CH2 = output wiring. The plot shows the
/// output relative to the input (positive = lead, negative = lag), so the sign
/// is inverted. MEAD can report lags beyond 180° (for example 217.41° at
/// 500 kHz); those readings are valid and are wrapped into (-180, 180]
/// instead of being discarded. Values outside ±360° are treated as a scope
/// measurement glitch.
double? meadPhaseToDisplayDeg(
  double? rawValue, {
  required int vinChannel,
  required int voutChannel,
}) {
  if (rawValue == null || !rawValue.isFinite || rawValue.abs() > 360.0) {
    return null;
  }
  var value = rawValue;
  if (vinChannel == 2 && voutChannel == 1) value = -value;
  return wrapPhaseDeg(-value);
}

/// Unwraps [currentWrappedDeg] so it stays continuous with
/// [previousUnwrappedDeg].
///
/// The scope returns phase values wrapped into (-180, 180]. Each new value is
/// shifted by a multiple of 360° so it differs from the previous unwrapped
/// value by at most 180°. A curve crossing -180° therefore continues at -181°
/// instead of jumping back to +179°.
double unwrapPhaseDeg(double previousUnwrappedDeg, double currentWrappedDeg) {
  final wrappedCurrent = wrapPhaseDeg(currentWrappedDeg);
  final wrappedPrevious = wrapPhaseDeg(previousUnwrappedDeg);
  final delta = wrappedCurrent - wrappedPrevious;
  if (delta > 180.0) {
    return previousUnwrappedDeg + delta - 360.0;
  }
  if (delta < -180.0) {
    return previousUnwrappedDeg + delta + 360.0;
  }
  return previousUnwrappedDeg + delta;
}

/// Unwraps a phase series in point order; missing values stay null.
///
/// Null or non-finite values do not advance the reference phase, so a gap does
/// not introduce an artificial 360° jump in the following points.
List<double?> unwrapPhaseSeries(Iterable<double?> phases) {
  final result = <double?>[];
  double? previous;
  for (final raw in phases) {
    if (raw == null || !raw.isFinite) {
      result.add(null);
      continue;
    }
    final wrapped = wrapPhaseDeg(raw);
    final unwrapped = previous == null
        ? wrapped
        : unwrapPhaseDeg(previous, wrapped);
    result.add(unwrapped);
    previous = unwrapped;
  }
  return result;
}

/// Grid ticks of the phase chart for the finite [values].
///
/// The chart always covers at least -180°…180°. When the unwrapped phase
/// leaves that range, the axis expands in 90° steps. Very wide ranges use a
/// wider step so the chart stays readable.
List<double> phaseAxisTicks(Iterable<double?> values) {
  var minValue = -180.0;
  var maxValue = 180.0;
  for (final value in values) {
    if (value == null || !value.isFinite) continue;
    if (value < minValue) minValue = value;
    if (value > maxValue) maxValue = value;
  }
  var step = 90.0;
  while ((maxValue - minValue) / step > 8.0) {
    step *= 2.0;
  }
  final first = ((minValue / step) + 1e-9).floorToDouble() * step;
  final last = ((maxValue / step) - 1e-9).ceilToDouble() * step;
  final count = ((last - first) / step).round();
  final ticks = <double>[];
  for (var index = 0; index <= count; index++) {
    final value = first + index * step;
    ticks.add(value == 0 ? 0.0 : value);
  }
  return ticks;
}

/// Resolved phase of one sweep point and the source it came from.
class BodePhaseResolution {
  const BodePhaseResolution(this.phaseDeg, this.source);

  final double? phaseDeg;
  final BodePhaseSource source;
}

/// Resolves the phase of one sweep point from the MEAD reading and the
/// waveform-based fallback.
///
/// A valid MEAD value is preferred. Below the output threshold
/// ([useWaveformPhase]) or without MEAD the waveform estimate is used. Near
/// the ±180° wrap the scope can lock onto the opposite edge, so a MEAD value
/// close to ±180° is cross-checked against the waveform estimate; the
/// waveform replaces it only when both disagree by more than 90°.
Future<BodePhaseResolution> resolveBodePhase({
  required double? meadPhaseDeg,
  required bool allowMead,
  required bool useWaveformPhase,
  required Future<double?> Function() measureWaveformPhase,
}) async {
  if (allowMead && !useWaveformPhase && meadPhaseDeg != null) {
    if (meadPhaseDeg.abs() > 170.0) {
      final waveformPhase = await measureWaveformPhase();
      if (waveformPhase != null &&
          wrapPhaseDeg(waveformPhase - meadPhaseDeg).abs() > 90.0) {
        return BodePhaseResolution(waveformPhase, BodePhaseSource.waveform);
      }
    }
    return BodePhaseResolution(meadPhaseDeg, BodePhaseSource.mead);
  }
  final waveformPhase = await measureWaveformPhase();
  if (waveformPhase != null) {
    return BodePhaseResolution(waveformPhase, BodePhaseSource.waveform);
  }
  return const BodePhaseResolution(null, BodePhaseSource.none);
}

/// Compact SI frequency label, e.g. `1.2 kHz`.
String formatFrequencyHz(double hz) {
  if (!hz.isFinite) return '—';
  if (hz >= 1e6) return '${_trim(hz / 1e6)} MHz';
  if (hz >= 1e3) return '${_trim(hz / 1e3)} kHz';
  return '${_trim(hz)} Hz';
}

/// Compact amplitude label in Vpp, e.g. `1.5 Vpp`.
String formatAmplitudeVpp(double vpp) {
  if (!vpp.isFinite) return '—';
  return '${_trim(vpp)} Vpp';
}

final RegExp _trailingZeros = RegExp(r'0+$');
final RegExp _trailingDot = RegExp(r'\.$');

String _trim(double value) {
  var text = value.toStringAsFixed(value.abs() >= 100 ? 0 : 3);
  if (text.contains('.')) {
    text = text.replaceFirst(_trailingZeros, '');
    text = text.replaceFirst(_trailingDot, '');
  }
  return text;
}
