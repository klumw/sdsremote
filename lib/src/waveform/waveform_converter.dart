import 'dart:typed_data';

/// Converts raw oscilloscope data bytes into physical units (voltage and time).
/// All methods are pure functions with no side effects.
class WaveformConverter {
  /// Converts a raw data byte to a signed code_wert.
  /// The upper half is 8-bit two's complement: code_wert = byte - 256.
  /// (`byte - 255` would add a constant +1 LSB offset to every negative sample.)
  static int toCodeWert(int byte) => byte <= 127 ? byte : byte - 256;

  /// Calculates voltage: voltage = code_wert * (vdiv / 25) - voffset
  /// (Siglent convention: OFST is the offset of the zero level from the
  /// screen center, so the displayed center corresponds to -OFST volts).
  static double toVoltage(int byte, double vdiv, double voffset) =>
      toCodeWert(byte) * (vdiv / 25) - voffset;

  /// Converts an entire byte array to voltage values.
  static List<double> convertVoltages(
    Uint8List raw,
    double vdiv,
    double voffset,
  ) => raw.map((b) => toVoltage(b, vdiv, voffset)).toList();

  /// Calculates the time axis for [count] data points.
  ///
  /// Time values are relative to the trigger event (t = 0 at trigger).
  /// With WFSU FP=0, data starts from acquisition memory index 0, so the
  /// trigger position within that memory is needed to compute the correct
  /// offset:
  ///
  ///   T(n) = (n * sparsing - triggerPosition) / sampleRate + trdl
  ///
  /// [sparsing] is the WFSU SP factor: the transferred record contains only
  /// every `sparsing`-th acquisition sample, so the effective sample interval
  /// is `sparsing / sampleRate`. When no trigger position is known, the
  /// transferred record is centred around the trigger delay instead of being
  /// stretched over the full display.
  static List<double> computeTimeAxis(
    int count,
    double trdl,
    double timebase,
    double sampleRate, {
    int triggerPosition = 0,
    int sparsing = 1,
  }) {
    final (tStart, dt) = computeTimeAxisOrigin(
      count,
      trdl,
      timebase,
      sampleRate,
      triggerPosition: triggerPosition,
      sparsing: sparsing,
    );
    return List.generate(count, (n) => tStart + n * dt);
  }

  /// Returns the start time of the first transferred sample and the interval
  /// between consecutive transferred samples.
  ///
  /// This is the non-allocating form of [computeTimeAxis]; the digital view
  /// uses it to map screen pixels to packed sample bits without materialising
  /// a time value for every sample.
  static (double startTime, double sampleInterval) computeTimeAxisOrigin(
    int count,
    double trdl,
    double timebase,
    double sampleRate, {
    int triggerPosition = 0,
    int sparsing = 1,
  }) {
    final int effectiveSparsing = sparsing > 0 ? sparsing : 1;
    final double dt = sampleRate > 0 ? effectiveSparsing / sampleRate : 0.0;

    if (triggerPosition > 0 && sampleRate > 0) {
      final double tStart = -(triggerPosition) / sampleRate + trdl;
      return (tStart, dt);
    }

    // No trigger position: the transferred record covers only
    // `(count - 1) * dt` seconds, which can be shorter than the display when
    // the scope sparses the transfer. Centre it around the trigger delay
    // instead of stretching it over the full screen.
    final double recordSpan = (count > 1 ? count - 1 : 1) * dt;
    return (trdl - recordSpan / 2.0, dt);
  }

  /// Combines time and voltage values into a list of (time, voltage) pairs.
  static List<(double time, double voltage)> combine(
    List<double> times,
    List<double> voltages,
  ) {
    final len = times.length < voltages.length ? times.length : voltages.length;
    return List.generate(len, (i) => (times[i], voltages[i]));
  }
}
