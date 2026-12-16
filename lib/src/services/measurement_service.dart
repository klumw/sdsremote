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
    final filter = channel == null
        ? null
        : WaveformService.parseChannel(channel);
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
      'mean' => (data.vMean, 'V'),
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
    'pulse_width_min_seconds': m.pulseWidthMinSeconds,
    'pulse_width_max_seconds': m.pulseWidthMaxSeconds,
    'pulse_width_stddev_seconds': m.pulseWidthStdDevSeconds,
    'rise_time_seconds': m.riseTimeSeconds,
    'fall_time_seconds': m.fallTimeSeconds,
    'overshoot_percent': m.overshootPercent,
    'undershoot_percent': m.undershootPercent,
    'area_volt_seconds': m.areaVoltSeconds,
    'positive_area_volt_seconds': m.positiveAreaVoltSeconds,
    'negative_area_volt_seconds': m.negativeAreaVoltSeconds,
    'cycle_mean_volts': m.cycleMeanVolts,
    'cycle_rms_volts': m.cycleRmsVolts,
    'cycle_area_volt_seconds': m.cycleAreaVoltSeconds,
    'rising_edge_count': m.risingEdgeCount,
    'falling_edge_count': m.fallingEdgeCount,
    'notes': m.notes,
  };

  /// Computes cursor readouts for a stored acquisition.
  ///
  /// Cursor positions use the same relative coordinates as the waveform view
  /// (`0` = left/bottom edge, `1` = right/top edge of the 14 × 8 division
  /// display at default zoom). X cursors use the horizontal timebase and
  /// trigger delay; Y cursors use the vertical scale and offset of [channel].
  Map<String, dynamic> measureCursors({
    String? acquisitionId,
    Object? channel,
    bool cursorsX = true,
    bool cursorsY = true,
    double cursorX1 = 0.25,
    double cursorX2 = 0.75,
    double cursorY1 = 0.25,
    double cursorY2 = 0.75,
  }) {
    final record = waveforms.requireRecord(acquisitionId);
    final channelNumber = channel == null
        ? 1
        : WaveformService.parseChannel(channel);
    final data = record.rawForChannel(channelNumber);
    if (data == null) {
      throw ServiceValidationException(
        'Channel CH$channelNumber was not acquired.',
      );
    }
    void validatePosition(String name, double value) {
      if (!value.isFinite || value < 0 || value > 1) {
        throw ServiceValidationException(
          '$name must be a finite number between 0 and 1.',
        );
      }
    }

    validatePosition('cursor_x1', cursorX1);
    validatePosition('cursor_x2', cursorX2);
    validatePosition('cursor_y1', cursorY1);
    validatePosition('cursor_y2', cursorY2);

    Map<String, dynamic>? xCursors;
    if (cursorsX) {
      const double horizontalDivisions = 14;
      final double span = record.raw.timebase * horizontalDivisions;
      final double center = record.raw.trdl;
      final double t1 = center + (cursorX1 - 0.5) * span;
      final double t2 = center + (cursorX2 - 0.5) * span;
      final double delta = (t2 - t1).abs();
      xCursors = {
        'cursor_x1': cursorX1,
        'cursor_x2': cursorX2,
        'time_1_seconds': t1,
        'time_2_seconds': t2,
        'delta_seconds': delta,
        'frequency_hz': delta > 0 ? 1.0 / delta : null,
      };
    }

    Map<String, dynamic>? yCursors;
    if (cursorsY) {
      const double verticalDivisions = 8;
      final double vdiv = data.vdiv;
      final double offset = data.offset;
      final double vTop = -offset + verticalDivisions / 2 * vdiv;
      final double vRange = verticalDivisions * vdiv;
      final double v1 = vTop - cursorY1 * vRange;
      final double v2 = vTop - cursorY2 * vRange;
      yCursors = {
        'cursor_y1': cursorY1,
        'cursor_y2': cursorY2,
        'voltage_1_volts': v1,
        'voltage_2_volts': v2,
        'delta_volts': (v1 - v2).abs(),
      };
    }

    return {
      'acquisition_id': record.id,
      'channel': 'CH$channelNumber',
      'cursors_x_enabled': cursorsX,
      'cursors_y_enabled': cursorsY,
      'cursors_x': xCursors,
      'cursors_y': yCursors,
    };
  }
}
