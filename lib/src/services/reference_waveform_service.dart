import 'dart:math';

import '../waveform/reference_timing.dart';
import '../waveform/waveform_compare.dart';
import '../waveform/waveform_converter.dart';
import '../waveform/waveform_csv_parser.dart';
import '../waveform/waveform_mask.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_models.dart';
import 'acquisition_store.dart';
import 'measurement_service.dart';
import 'service_exceptions.dart';
import 'waveform_service.dart';

/// One loaded reference waveform held by [ReferenceWaveformService].
class ReferenceWaveformRecord {
  const ReferenceWaveformRecord({
    required this.id,
    required this.label,
    required this.source,
    required this.points,
    required this.measurements,
    required this.metadata,
    required this.vdivVolts,
    required this.offsetVolts,
    required this.stride,
    required this.sampleCount,
    required this.alignToLive,
    this.sourceAcquisitionId,
    this.sourceChannel,
  });

  final String id;
  final String label;

  /// `acquisition` or `csv`.
  final String source;
  final String? sourceAcquisitionId;
  final String? sourceChannel;
  final List<(double time, double voltage)> points;
  final WaveformMeasurements measurements;
  final WaveformCsvMetadata? metadata;
  final double? vdivVolts;
  final double? offsetVolts;
  final int stride;
  final int sampleCount;

  /// CSV files start at t=0; align them to the live acquisition time axis the
  /// same way the UI does when loading a reference file.
  final bool alignToLive;

  bool get downsampled => stride > 1;
  double get durationSeconds =>
      points.length < 2 ? 0 : points.last.$1 - points.first.$1;
  double get vppVolts {
    final measured = measurements.vPp;
    if (measured != null) return measured;
    if (points.isEmpty) return 0;
    var minV = double.infinity;
    var maxV = -double.infinity;
    for (final point in points) {
      if (point.$2 < minV) minV = point.$2;
      if (point.$2 > maxV) maxV = point.$2;
    }
    return maxV - minV;
  }
}

/// Headless reference-waveform storage and comparison for MCP and services.
///
/// It reuses the pure comparison, mask and CSV modules of the waveform
/// feature so the results match the UI's reference analysis.
class ReferenceWaveformService {
  ReferenceWaveformService({
    required this.waveforms,
    this.maxPoints = 200000,
    this.defaultSamples = 1000,
    this.maxSamplesPerRequest = 4096,
  });

  final WaveformService waveforms;
  final int maxPoints;
  final int defaultSamples;
  final int maxSamplesPerRequest;

  final Random _random = Random.secure();
  ReferenceWaveformRecord? _reference;

  bool get hasReference => _reference != null;

  ReferenceWaveformRecord? get reference => _reference;

  String _newReferenceId() {
    final buffer = StringBuffer('ref_');
    for (var i = 0; i < 8; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  ReferenceWaveformRecord _requireReference() {
    final reference = _reference;
    if (reference == null) {
      throw const ReferenceNotFoundException(
        'No reference waveform is loaded. Set one with set_reference_waveform '
        'or from an acquisition first.',
      );
    }
    return reference;
  }

  ({
    List<(double, double)> points,
    int stride,
    int sampleCount,
    double vdiv,
    double offset,
  })
  _pointsFromRecord(AcquisitionRecord record, int channel) {
    final data = record.rawForChannel(channel);
    if (data == null) {
      throw ServiceValidationException('Channel CH$channel was not acquired.');
    }
    final bytes = data.bytes;
    final origin = WaveformConverter.computeTimeAxisOrigin(
      bytes.length,
      record.raw.trdl,
      record.raw.timebase,
      record.raw.sampleRate,
      triggerPosition: record.raw.triggerPosition,
      sparsing: record.raw.sparsing,
    );
    final stride = bytes.length > maxPoints
        ? (bytes.length / maxPoints).ceil()
        : 1;
    final points = <(double, double)>[];
    for (var index = 0; index < bytes.length; index += stride) {
      points.add((
        origin.$1 + index * origin.$2,
        WaveformConverter.toVoltage(bytes[index], data.vdiv, data.offset),
      ));
    }
    return (
      points: points,
      stride: stride,
      sampleCount: bytes.length,
      vdiv: data.vdiv,
      offset: data.offset,
    );
  }

  /// Stores a stored-acquisition channel as the active reference waveform.
  Map<String, dynamic> setFromAcquisition({
    String? acquisitionId,
    Object? channel,
    String? label,
  }) {
    final record = waveforms.requireRecord(acquisitionId);
    final int channelNumber;
    if (channel != null) {
      channelNumber = WaveformService.parseChannel(channel);
    } else if (record.acquiredChannels.isNotEmpty) {
      channelNumber = record.acquiredChannels.first;
    } else {
      throw const ServiceValidationException(
        'The acquisition has no waveform data to use as reference.',
      );
    }
    final extracted = _pointsFromRecord(record, channelNumber);
    final channelKey = 'ch$channelNumber';
    final trimmedLabel = label?.trim();
    final reference = ReferenceWaveformRecord(
      id: _newReferenceId(),
      label: (trimmedLabel != null && trimmedLabel.isNotEmpty)
          ? trimmedLabel
          : '$channelKey (${record.id})',
      source: 'acquisition',
      sourceAcquisitionId: record.id,
      sourceChannel: channelKey,
      points: extracted.points,
      measurements: measureWaveform(
        channel: channelKey,
        points: extracted.points,
      ),
      metadata: WaveformCsvMetadata(
        timebaseSecondsPerDiv: record.raw.timebase,
        triggerDelaySeconds: record.raw.trdl,
        sampleRateHz: record.raw.sampleRate,
      ),
      vdivVolts: extracted.vdiv,
      offsetVolts: extracted.offset,
      stride: extracted.stride,
      sampleCount: extracted.sampleCount,
      alignToLive: false,
    );
    _reference = reference;
    return metadataJson();
  }

  /// Parses waveform CSV text and stores one channel as the active reference.
  Map<String, dynamic> setFromCsv({
    required String csvContent,
    String? channel,
    String? label,
  }) {
    if (csvContent.trim().isEmpty) {
      throw const ServiceValidationException('The CSV content is empty.');
    }
    if (csvContent.length > 4 * 1024 * 1024) {
      throw const ServiceValidationException(
        'The CSV content exceeds the 4 MiB limit.',
      );
    }
    final parsed = parseWaveformCsv(csvContent);
    final channels = <String, List<(double, double)>>{
      if (parsed.ch1 != null && parsed.ch1!.isNotEmpty) 'ch1': parsed.ch1!,
      if (parsed.ch2 != null && parsed.ch2!.isNotEmpty) 'ch2': parsed.ch2!,
      if (parsed.ch3 != null && parsed.ch3!.isNotEmpty) 'ch3': parsed.ch3!,
      if (parsed.ch4 != null && parsed.ch4!.isNotEmpty) 'ch4': parsed.ch4!,
    };
    if (channels.isEmpty) {
      throw const ServiceValidationException(
        'Invalid waveform CSV. Expected header: '
        'Time (s),CH1 (V),CH2 (V) or '
        'Time (s),CH1 (V),CH2 (V),CH3 (V),CH4 (V)',
      );
    }
    final String channelKey;
    if (channel == null) {
      channelKey = channels.keys.first;
    } else {
      final number = WaveformService.parseChannel(channel);
      channelKey = 'ch$number';
      if (!channels.containsKey(channelKey)) {
        throw ServiceValidationException(
          'Channel CH$number is not present in the CSV.',
        );
      }
    }
    final rawPoints = channels[channelKey]!;
    final stride = rawPoints.length > maxPoints
        ? (rawPoints.length / maxPoints).ceil()
        : 1;
    final points = <(double, double)>[
      for (var index = 0; index < rawPoints.length; index += stride)
        rawPoints[index],
    ];
    final settings = parsed.metadata?.channels[channelKey];
    final trimmedLabel = label?.trim();
    final reference = ReferenceWaveformRecord(
      id: _newReferenceId(),
      label: (trimmedLabel != null && trimmedLabel.isNotEmpty)
          ? trimmedLabel
          : 'CSV $channelKey',
      source: 'csv',
      sourceChannel: channelKey,
      points: points,
      measurements: measureWaveform(channel: channelKey, points: points),
      metadata: parsed.metadata,
      vdivVolts: settings?.vdivVolts,
      offsetVolts: settings?.offsetVolts,
      stride: stride,
      sampleCount: rawPoints.length,
      alignToLive: true,
    );
    _reference = reference;
    return metadataJson();
  }

  /// Removes the loaded reference waveform. Returns whether one existed.
  bool clear() {
    final existed = _reference != null;
    _reference = null;
    return existed;
  }

  Map<String, dynamic> latestMetadata() {
    final reference = _reference;
    if (reference == null) {
      return {'available': false, 'reference_id': null};
    }
    return {'available': true, ..._metadataJson(reference)};
  }

  Map<String, dynamic> metadataJson() => _metadataJson(_requireReference());

  Map<String, dynamic> _metadataJson(ReferenceWaveformRecord reference) => {
    'available': true,
    'reference_id': reference.id,
    'label': reference.label,
    'source': reference.source,
    'source_acquisition_id': reference.sourceAcquisitionId,
    'source_channel': reference.sourceChannel,
    'sample_count': reference.points.length,
    'source_sample_count': reference.sampleCount,
    'stride': reference.stride,
    'downsampled': reference.downsampled,
    'duration_seconds': reference.durationSeconds,
    'vpp_volts': reference.vppVolts,
    'vdiv_volts_per_div': reference.vdivVolts,
    'offset_volts': reference.offsetVolts,
    'timebase_seconds_per_div': reference.metadata?.timebaseSecondsPerDiv,
    'trigger_delay_seconds': reference.metadata?.triggerDelaySeconds,
    'sample_rate': reference.metadata?.sampleRateHz,
    'measurements': MeasurementService.measurementToJson(
      reference.measurements,
    ),
  };

  Map<String, dynamic> waveformData({
    int startIndex = 0,
    int? count,
    int stride = 1,
  }) {
    final reference = _requireReference();
    final points = reference.points;
    final total = points.length;
    if (startIndex < 0) {
      throw const ServiceValidationException(
        'start_index must not be negative.',
      );
    }
    if (startIndex >= total) {
      throw RangeOutOfBoundsException(
        'start_index $startIndex is outside the reference record '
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
    final times = <double>[];
    final voltages = <double>[];
    for (
      var index = startIndex;
      index < startIndex + requestedCount;
      index += stride
    ) {
      times.add(points[index].$1);
      voltages.add(points[index].$2);
    }
    final interval = points.length > 1
        ? (points.last.$1 - points.first.$1) / (points.length - 1)
        : 0.0;
    final nextStart = startIndex + requestedCount;
    return {
      'reference_id': reference.id,
      'label': reference.label,
      'start_index': startIndex,
      'requested_count': requestedCount,
      'returned_count': voltages.length,
      'stride': stride,
      'next_start_index': nextStart < total ? nextStart : null,
      'total_samples': total,
      'sample_interval_seconds': interval * stride,
      'time_seconds': times,
      'voltage_volts': voltages,
    };
  }

  /// Compares a stored acquisition channel with the active reference.
  Map<String, dynamic> compare({
    String? acquisitionId,
    Object? channel,
    double offsetXDivisions = 0,
    double offsetYDivisions = 0,
    bool maskEnabled = false,
    bool maskUsePercent = true,
    double maskToleranceValue = 5,
    double maskTimeToleranceSeconds = 0,
  }) {
    final reference = _requireReference();
    if (!offsetXDivisions.isFinite || !offsetYDivisions.isFinite) {
      throw const ServiceValidationException(
        'The reference offsets must be finite numbers.',
      );
    }
    if (!maskToleranceValue.isFinite || maskToleranceValue < 0) {
      throw const ServiceValidationException(
        'mask_tolerance_value must be a finite number >= 0.',
      );
    }
    if (!maskTimeToleranceSeconds.isFinite || maskTimeToleranceSeconds < 0) {
      throw const ServiceValidationException(
        'mask_time_tolerance_seconds must be a finite number >= 0.',
      );
    }
    final record = waveforms.requireRecord(acquisitionId);
    final int channelNumber;
    if (channel != null) {
      channelNumber = WaveformService.parseChannel(channel);
    } else {
      final referenceChannel = reference.sourceChannel;
      final parsed = referenceChannel != null
          ? int.tryParse(referenceChannel.replaceFirst('ch', ''))
          : null;
      if (parsed != null && record.rawForChannel(parsed) != null) {
        channelNumber = parsed;
      } else if (record.acquiredChannels.isNotEmpty) {
        channelNumber = record.acquiredChannels.first;
      } else {
        throw const ServiceValidationException(
          'The acquisition has no waveform data to compare.',
        );
      }
    }
    final live = _pointsFromRecord(record, channelNumber);
    var alignedReference = reference.points;
    if (reference.alignToLive &&
        reference.points.isNotEmpty &&
        live.points.isNotEmpty) {
      final shift = live.points.first.$1 - reference.points.first.$1;
      if (shift != 0) {
        alignedReference = [
          for (final point in reference.points) (point.$1 + shift, point.$2),
        ];
      }
    }
    final referenceChannel = reference.sourceChannel;
    final referenceChannelNumber = referenceChannel != null
        ? int.tryParse(referenceChannel.replaceFirst('ch', ''))
        : null;
    final referenceVdiv =
        (referenceChannelNumber != null
            ? record.rawForChannel(referenceChannelNumber)?.vdiv
            : null) ??
        reference.vdivVolts ??
        1.0;
    final offset = ReferenceOffset(
      dxDiv: offsetXDivisions,
      dyDiv: offsetYDivisions,
    );
    final metrics = comparisonMetrics(
      live: live.points,
      reference: alignedReference,
      offset: offset,
      timebase: record.raw.timebase,
      referenceVdiv: referenceVdiv,
    );
    final referenceVpp = reference.vppVolts;
    final mismatches = compareReferenceTiming(
      reference: reference.metadata ?? const WaveformCsvMetadata(),
      currentTimebase: record.raw.timebase,
      currentTriggerDelay: record.raw.trdl,
      currentSampleRate: record.raw.sampleRate,
    );

    Map<String, dynamic>? maskJson;
    if (maskEnabled) {
      final shifted = shiftReference(
        alignedReference,
        offset: offset,
        timebase: record.raw.timebase,
        referenceVdiv: referenceVdiv,
      );
      final toleranceVolts = maskUsePercent
          ? referenceVpp * maskToleranceValue / 100
          : maskToleranceValue;
      final band = buildMaskBand(
        shifted,
        toleranceVolts: toleranceVolts,
        toleranceTime: maskTimeToleranceSeconds > 0
            ? maskTimeToleranceSeconds
            : null,
      );
      final result = evaluateMask(live.points, band);
      maskJson = {
        'enabled': true,
        'passed': result.passed,
        'violations': result.violations,
        'checked_points': result.checkedPoints,
        'first_violation_time': result.firstViolationTime,
        'last_violation_time': result.lastViolationTime,
        'max_violation_volts': result.maxViolationVolts,
        'use_percent': maskUsePercent,
        'tolerance_value': maskToleranceValue,
        'tolerance_volts': toleranceVolts,
        'time_tolerance_seconds': maskTimeToleranceSeconds,
      };
    }

    return {
      'reference_id': reference.id,
      'reference_label': reference.label,
      'acquisition_id': record.id,
      'channel': 'CH$channelNumber',
      'offset': {
        'x_divisions': offsetXDivisions,
        'y_divisions': offsetYDivisions,
        'time_shift_seconds': offset.timeShiftSeconds(record.raw.timebase),
        'voltage_shift_volts': offset.voltageShiftVolts(referenceVdiv),
      },
      'reference': {
        'vpp_volts': referenceVpp,
        'duration_seconds': reference.durationSeconds,
        'vdiv_volts_per_div': referenceVdiv,
        'source_channel': reference.sourceChannel,
        'source': reference.source,
      },
      'comparison': {
        'live_points': metrics.livePoints,
        'compared_points': metrics.comparedPoints,
        'coverage_percent': metrics.coveragePercent,
        'rms_error_volts': metrics.rmsErrorVolts,
        'max_abs_deviation_volts': metrics.maxAbsDeviationVolts,
        'mean_error_volts': metrics.meanErrorVolts,
        'has_data': metrics.hasData,
      },
      'timing_mismatches': [
        for (final mismatch in mismatches)
          {
            'field': mismatch.field.name,
            'reference_value': mismatch.referenceValue,
            'current_value': mismatch.currentValue,
          },
      ],
      'mask': maskJson,
    };
  }
}
