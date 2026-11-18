import '../waveform/waveform_converter.dart';
import 'digital_data_block.dart';
import 'digital_models.dart';

/// Builds render-ready digital traces and their time base from raw data.
class DigitalConverter {
  static const int horizontalDivisions = 14;

  /// Builds the time base shared by all digital channels.
  ///
  /// `SANU? D0` does not report a trigger position, so the record is centred
  /// on `TRDL` — the same fallback the analog converter uses when no trigger
  /// position is known. When the record length equals the 14-division display
  /// span (the normal case), this matches the oscilloscope screen.
  static DigitalTimebase buildTimebase(DigitalRawData raw) {
    final int count = raw.maxPointCount > 0 ? raw.maxPointCount : 1;
    var sampleRate = raw.sampleRate;
    if (sampleRate <= 0 && raw.timebase > 0) {
      sampleRate = raw.recordPoints / (raw.timebase * horizontalDivisions);
    }
    final (startTime, sampleInterval) = WaveformConverter.computeTimeAxisOrigin(
      count,
      raw.trdl,
      raw.timebase,
      sampleRate,
      triggerPosition: 0,
      sparsing: raw.sparsing,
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
}
