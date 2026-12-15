import '../waveform/waveform_measurements.dart';
import 'acquisition_store.dart';
import 'service_exceptions.dart';
import 'waveform_service.dart';

/// Read-only access to measurements computed for stored acquisitions.
class MeasurementService {
  MeasurementService({required this.store, required this.waveforms});

  final AcquisitionStore store;
  final WaveformService waveforms;

  Map<String, dynamic> getMeasurements({
    String? acquisitionId,
    Object? channel,
  }) {
    final record = waveforms.requireRecord(acquisitionId);
    final filter = channel == null ? null : WaveformService.parseChannel(channel);
    final measurements = <Map<String, dynamic>>[];
    for (final channelNumber in record.acquiredChannels) {
      if (filter != null && filter != channelNumber) continue;
      final measurement = record.measurementFor(channelNumber);
      if (measurement == null) continue;
      measurements.add(measurementToJson(measurement));
    }
    return {
      'acquisition_id': record.id,
      'captured_at': record.capturedAt.toUtc().toIso8601String(),
      'measurements': measurements,
    };
  }

  Map<String, dynamic> singleMeasurement({
    String? acquisitionId,
    Object? channel,
    required String measurement,
  }) {
    final record = waveforms.requireRecord(acquisitionId);
    final channelNumber = channel == null
        ? 1
        : WaveformService.parseChannel(channel);
    final data = record.measurementFor(channelNumber);
    if (data == null) {
      throw ServiceValidationException(
        'No measurements are available for CH$channelNumber.',
      );
    }
    final (double? value, String unit) = switch (measurement) {
      'frequency' => (data.frequencyHz, 'Hz'),
      'period' => (data.periodSeconds, 's'),
      'vpp' => (data.vPp, 'V'),
      'rms' => (data.vRms, 'V'),
      'rise_time' => (data.riseTimeSeconds, 's'),
      'fall_time' => (data.fallTimeSeconds, 's'),
      _ => throw ServiceValidationException(
        'Unknown measurement "$measurement".',
      ),
    };
    return {
      'acquisition_id': record.id,
      'channel': 'CH$channelNumber',
      'measurement': measurement,
      'available': value != null,
      'value': value,
      'unit': unit,
      'notes': data.notes,
    };
  }

  static Map<String, dynamic> measurementToJson(WaveformMeasurements m) => {
    'channel': 'CH${m.channel.replaceFirst('ch', '')}',
    'sample_count': m.sampleCount,
    'sample_interval_seconds': m.sampleIntervalSeconds,
    'vmax_volts': m.vMax,
    'vmin_volts': m.vMin,
    'vpp_volts': m.vPp,
    'mean_volts': m.vMean,
    'rms_volts': m.vRms,
    'top_volts': m.vTop,
    'base_volts': m.vBase,
    'frequency_hz': m.frequencyHz,
    'period_seconds': m.periodSeconds,
    'period_stddev_seconds': m.periodStdDevSeconds,
    'period_count': m.periodCount,
    'duty_percent': m.dutyPercent,
    'pulse_width_seconds': m.pulseWidthSeconds,
    'rise_time_seconds': m.riseTimeSeconds,
    'fall_time_seconds': m.fallTimeSeconds,
    'overshoot_percent': m.overshootPercent,
    'undershoot_percent': m.undershootPercent,
    'rising_edge_count': m.risingEdgeCount,
    'falling_edge_count': m.fallingEdgeCount,
    'notes': m.notes,
  };
}
