import 'dart:typed_data';

import '../waveform/waveform_converter.dart';
import '../waveform/waveform_models.dart' show WaveformData;
import 'digital_data_block.dart';
import 'digital_models.dart';

/// Builds render-ready digital traces and their time base from raw data.
class DigitalConverter {
  static const int horizontalDivisions = 14;

  /// Maximum number of points kept per analog lane.
  ///
  /// The analog lanes are a compressed overview; 20k points already exceed
  /// the horizontal pixel resolution of the chart.
  static const int maxAnalogDisplayPoints = 20000;

  /// Builds the time base shared by the digital and analog lanes.
  ///
  /// `SANU?` does not report a trigger position, so the record is centred
  /// on `TRDL` — the same fallback the analog converter uses when no trigger
  /// position is known. When the record length equals the 14-division display
  /// span (the normal case), this matches the oscilloscope screen.
  ///
  /// A record without digital payloads (for example when every digital line
  /// is hidden but the analog lanes are read) falls back to the analog point
  /// count and sample rate so the lanes still share one time axis.
  static DigitalTimebase buildTimebase(DigitalRawData raw) {
    final bool hasDigitalPoints = raw.maxPointCount > 0;
    final int analogPoints = raw.maxAnalogPointCount;
    final int count = hasDigitalPoints
        ? raw.maxPointCount
        : (analogPoints > 0 ? analogPoints : 1);
    var sampleRate = hasDigitalPoints ? raw.sampleRate : raw.analogSampleRate;
    if (sampleRate <= 0) {
      sampleRate = hasDigitalPoints ? raw.analogSampleRate : raw.sampleRate;
    }
    if (sampleRate <= 0 && raw.timebase > 0 && raw.recordPoints > 0) {
      sampleRate = raw.recordPoints / (raw.timebase * horizontalDivisions);
    }
    final (startTime, sampleInterval) = WaveformConverter.computeTimeAxisOrigin(
      count,
      raw.trdl,
      raw.timebase,
      sampleRate,
      triggerPosition: 0,
      sparsing: hasDigitalPoints ? raw.sparsing : raw.analogSparsing,
    );
    return DigitalTimebase(
      timebase: raw.timebase,
      trdl: raw.trdl,
      startTime: startTime,
      sampleInterval: sampleInterval,
      pointCount: count,
    );
  }

  /// Decodes all present payloads once; absent channels stay `null`.
  static List<DigitalTrace?> buildTraces(DigitalRawData raw) {
    final traces = List<DigitalTrace?>.filled(16, null);
    for (var channel = 0; channel < 16; channel++) {
      final payload = raw.packedChannels[channel];
      if (payload == null || payload.isEmpty) continue;
      final declared = raw.pointCounts[channel];
      final points = declared > 0 ? declared : payload.length * 8;
      traces[channel] = decodeDigitalTrace(channel, payload, points);
    }
    return traces;
  }

  /// Maximum number of samples used for the logic conversion of one analog
  /// lane. Matches the digital trace decoder's cap.
  static const int maxAnalogLogicPoints = 250000;

  /// Converts the analog payloads into logic traces for protocol decoding and
  /// the analyzer measurements.
  ///
  /// The level is derived with a Schmitt trigger at 45 %/55 % of the channel's
  /// voltage swing, so a clean digital signal becomes a stable square wave.
  /// The samples are placed on the shared [timebase] grid, keeping the analog
  /// and digital channels aligned for timing measurements. Channels without
  /// payload or scaling information stay `null`.
  static List<DigitalTrace?> buildAnalogLogicTraces(
    DigitalRawData raw,
    DigitalTimebase timebase,
  ) {
    final traces = List<DigitalTrace?>.filled(4, null);
    if (timebase.pointCount <= 1 || timebase.sampleInterval <= 0) {
      return traces;
    }
    if (raw.analogSampleRate <= 0) return traces;
    final int count = raw.analogPackedChannels.length < 4
        ? raw.analogPackedChannels.length
        : 4;
    final int stride = timebase.pointCount > maxAnalogLogicPoints
        ? (timebase.pointCount / maxAnalogLogicPoints).ceil()
        : 1;
    final int generated = (timebase.pointCount + stride - 1) ~/ stride;

    for (var analogIndex = 0; analogIndex < count; analogIndex++) {
      final payload = raw.analogPackedChannels[analogIndex];
      final vdiv = analogIndex < raw.analogVdiv.length
          ? raw.analogVdiv[analogIndex]
          : null;
      final voffset = analogIndex < raw.analogVoffset.length
          ? raw.analogVoffset[analogIndex]
          : null;
      if (payload == null ||
          payload.isEmpty ||
          vdiv == null ||
          voffset == null) {
        continue;
      }
      final (tStart, dt) = WaveformConverter.computeTimeAxisOrigin(
        payload.length,
        raw.trdl,
        raw.timebase,
        raw.analogSampleRate,
        sparsing: raw.analogSparsing,
      );
      if (dt <= 0) continue;

      // Ignore the transient samples at the start of the acquisition memory,
      // like the waveform conversion does.
      final int start = payload.length > 32 ? 8 : 0;
      double voltageAt(int sample) =>
          WaveformConverter.toVoltage(payload[sample], vdiv, voffset);

      var minVoltage = double.infinity;
      var maxVoltage = double.negativeInfinity;
      for (var sample = start; sample < payload.length; sample++) {
        final voltage = voltageAt(sample);
        if (voltage < minVoltage) minVoltage = voltage;
        if (voltage > maxVoltage) maxVoltage = voltage;
      }
      if (!minVoltage.isFinite || !maxVoltage.isFinite) continue;

      final double range = maxVoltage - minVoltage;
      final double midVoltage = (minVoltage + maxVoltage) / 2;
      final double highThreshold = range > 0
          ? minVoltage + range * 0.55
          : midVoltage;
      final double lowThreshold = range > 0
          ? minVoltage + range * 0.45
          : midVoltage;

      final transitions = <int>[];
      var analogPosition = start;
      var currentLevel = false;
      var initialLevel = false;
      var initialized = false;

      for (var index = 0; index < generated; index++) {
        final int sample = index * stride;
        final double time =
            timebase.startTime + sample * timebase.sampleInterval;
        while (analogPosition + 1 < payload.length &&
            tStart + (analogPosition + 1) * dt <= time) {
          analogPosition++;
        }
        double voltage;
        if (analogPosition + 1 < payload.length) {
          final double t0 = tStart + analogPosition * dt;
          final double t1 = tStart + (analogPosition + 1) * dt;
          final double fraction = t1 > t0
              ? ((time - t0) / (t1 - t0)).clamp(0.0, 1.0)
              : 0.0;
          final double v0 = voltageAt(analogPosition);
          final double v1 = voltageAt(analogPosition + 1);
          voltage = v0 + (v1 - v0) * fraction;
        } else {
          voltage = voltageAt(analogPosition);
        }
        if (!initialized) {
          // Start from the hysteresis band so sample 0 never produces a
          // transition that would contradict the stored initial level.
          if (voltage > highThreshold) {
            currentLevel = true;
          } else if (voltage < lowThreshold) {
            currentLevel = false;
          } else {
            currentLevel = voltage >= midVoltage;
          }
          initialLevel = currentLevel;
          initialized = true;
        } else if (currentLevel && voltage < lowThreshold) {
          currentLevel = false;
          transitions.add(index);
        } else if (!currentLevel && voltage > highThreshold) {
          currentLevel = true;
          transitions.add(index);
        }
      }

      traces[analogIndex] = DigitalTrace(
        channel: channelIndexForAnalog(analogIndex),
        pointCount: timebase.pointCount,
        transitionSamples: Uint32List.fromList(transitions),
        initialLevel: initialLevel,
        stride: stride,
      );
    }
    return traces;
  }

  /// Converts the analog payloads of [raw] into lane-ready point lists.
  ///
  /// The time axis is centred on `TRDL` exactly like the digital time base
  /// (no trigger position), so both lane types stay aligned on the same
  /// screen time axis. Channels without payload or scaling information stay
  /// `null`.
  static List<WaveformData?> buildAnalogTraces(DigitalRawData raw) {
    final traces = List<WaveformData?>.filled(4, null);
    if (raw.analogSampleRate <= 0) return traces;
    final int count = raw.analogPackedChannels.length < 4
        ? raw.analogPackedChannels.length
        : 4;
    for (var index = 0; index < count; index++) {
      final payload = raw.analogPackedChannels[index];
      final vdiv = index < raw.analogVdiv.length ? raw.analogVdiv[index] : null;
      final voffset = index < raw.analogVoffset.length
          ? raw.analogVoffset[index]
          : null;
      if (payload == null ||
          payload.isEmpty ||
          vdiv == null ||
          voffset == null) {
        continue;
      }
      final (tStart, dt) = WaveformConverter.computeTimeAxisOrigin(
        payload.length,
        raw.trdl,
        raw.timebase,
        raw.analogSampleRate,
        sparsing: raw.analogSparsing,
      );
      final int step = payload.length > maxAnalogDisplayPoints
          ? (payload.length / maxAnalogDisplayPoints).ceil()
          : 1;
      // The first samples of the acquisition memory can contain a transient
      // artifact; drop them while keeping the time axis aligned, like the
      // waveform view does.
      final int start = payload.length > 32 ? 8 : 0;
      final points = <(double, double)>[];
      for (var sample = start; sample < payload.length; sample += step) {
        points.add((
          tStart + sample * dt,
          WaveformConverter.toVoltage(payload[sample], vdiv, voffset),
        ));
      }
      traces[index] = WaveformData(points: points);
    }
    return traces;
  }
}
