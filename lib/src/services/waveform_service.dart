import '../waveform/waveform_converter.dart';
import 'acquisition_store.dart';
import 'service_exceptions.dart';

/// Bounded, read-only access to stored waveform acquisitions.
class WaveformService {
  WaveformService({
    required this.store,
    this.defaultSamples = 1000,
    this.maxSamplesPerRequest = 4096,
  });

  final AcquisitionStore store;
  final int defaultSamples;
  final int maxSamplesPerRequest;

  /// Resolves [acquisitionId] or the latest completed acquisition.
  AcquisitionRecord requireRecord(String? acquisitionId) {
    if (acquisitionId != null) {
      final record = store.get(acquisitionId);
      if (record == null) {
        throw AcquisitionNotFoundException(
          'Acquisition "$acquisitionId" is not available. It may have been '
          'evicted or the server may have restarted.',
        );
      }
      return record;
    }
    final latest = store.latest;
    if (latest == null) {
      throw const AcquisitionNotFoundException(
        'No completed acquisition is available.',
      );
    }
    return latest;
  }

  Map<String, dynamic> metadata({String? acquisitionId}) =>
      requireRecord(acquisitionId).metadataJson();

  Map<String, dynamic> latestMetadata() {
    final latest = store.latest;
    if (latest == null) {
      return {'available': false, 'acquisition_id': null};
    }
    return {'available': true, ...latest.metadataJson()};
  }

  static int parseChannel(Object? raw) {
    if (raw is int) {
      if (raw >= 1 && raw <= 4) return raw;
    }
    if (raw is String) {
      final value = raw.trim().toUpperCase();
      final match = RegExp(r'^(?:CH)?\s*([1-4])$').firstMatch(value);
      if (match != null) return int.parse(match.group(1)!);
    }
    throw ServiceValidationException(
      'Channel must be one of CH1, CH2, CH3 or CH4.',
    );
  }

  /// Returns a bounded data chunk of one channel.
  Map<String, dynamic> waveformData({
    String? acquisitionId,
    required Object? channel,
    int startIndex = 0,
    int? count,
    int stride = 1,
  }) {
    final record = requireRecord(acquisitionId);
    final channelNumber = parseChannel(channel);
    final data = record.rawForChannel(channelNumber);
    if (data == null) {
      throw ServiceValidationException(
        'Channel CH$channelNumber was not acquired.',
      );
    }
    final total = data.bytes.length;
    if (startIndex < 0) {
      throw const ServiceValidationException(
        'start_index must not be negative.',
      );
    }
    if (startIndex >= total) {
      throw RangeOutOfBoundsException(
        'start_index $startIndex is outside the channel record '
        '($total samples).',
      );
    }
    final requestedCount = count ?? defaultSamples;
    if (requestedCount < 1 || requestedCount > maxSamplesPerRequest) {
      throw ServiceValidationException(
        'count must be between 1 and $maxSamplesPerRequest.',
      );
    }
    if (startIndex + requestedCount > total) {
      throw RangeOutOfBoundsException(
        'Requested range $startIndex..${startIndex + requestedCount - 1} '
        'exceeds the $total available samples.',
      );
    }
    if (stride < 1 || stride > 100000) {
      throw const ServiceValidationException(
        'stride must be between 1 and 100000.',
      );
    }

    final origin = WaveformConverter.computeTimeAxisOrigin(
      total,
      record.raw.trdl,
      record.raw.timebase,
      record.raw.sampleRate,
      triggerPosition: record.raw.triggerPosition,
      sparsing: record.raw.sparsing,
    );
    final times = <double>[];
    final voltages = <double>[];
    for (var index = startIndex; index < startIndex + requestedCount; index += stride) {
      times.add(origin.$1 + index * origin.$2);
      voltages.add(
        WaveformConverter.toVoltage(
          data.bytes[index],
          data.vdiv,
          data.offset,
        ),
      );
    }
    final nextStart = startIndex + requestedCount;
    return {
      'acquisition_id': record.id,
      'channel': 'CH$channelNumber',
      'start_index': startIndex,
      'requested_count': requestedCount,
      'returned_count': voltages.length,
      'stride': stride,
      'next_start_index': nextStart < total ? nextStart : null,
      'total_samples': total,
      'sample_interval_seconds': origin.$2 * stride,
      'time_seconds': times,
      'voltage_volts': voltages,
    };
  }
}
