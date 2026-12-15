import 'dart:collection';
import 'package:flutter/foundation.dart';

import '../waveform/waveform_converter.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_models.dart';
import 'device_service.dart';

/// One completed waveform acquisition kept for MCP resources and tools.
class AcquisitionRecord {
  AcquisitionRecord({
    required this.id,
    required this.capturedAt,
    required this.raw,
    required this.measurementsCh1,
    required this.measurementsCh2,
    required this.measurementsCh3,
    required this.measurementsCh4,
    required this.params,
    required this.fullMemory,
    required this.connectionType,
    required this.deviceModel,
    this.triggerSourceChannel,
  });

  final String id;
  final DateTime capturedAt;
  final WaveformRawData raw;
  final WaveformMeasurements? measurementsCh1;
  final WaveformMeasurements? measurementsCh2;
  final WaveformMeasurements? measurementsCh3;
  final WaveformMeasurements? measurementsCh4;
  final DeviceParams params;
  final bool fullMemory;
  final ScopeConnectionType connectionType;
  final String? deviceModel;
  final String? triggerSourceChannel;

  int get byteSize {
    var total = 0;
    for (final bytes in [raw.ch1Raw, raw.ch2Raw, raw.ch3Raw, raw.ch4Raw]) {
      if (bytes != null) total += bytes.length;
    }
    return total;
  }

  WaveformMeasurements? measurementFor(int channel) => switch (channel) {
    1 => measurementsCh1,
    2 => measurementsCh2,
    3 => measurementsCh3,
    4 => measurementsCh4,
    _ => null,
  };

  /// Raw sample bytes of [channel] (1-based), or null when not acquired.
  ({Uint8List bytes, double vdiv, double offset})? rawForChannel(int channel) {
    final Uint8List? bytes = switch (channel) {
      1 => raw.ch1Raw,
      2 => raw.ch2Raw,
      3 => raw.ch3Raw,
      4 => raw.ch4Raw,
      _ => null,
    };
    final double? vdiv = switch (channel) {
      1 => raw.vdivCh1,
      2 => raw.vdivCh2,
      3 => raw.vdivCh3,
      4 => raw.vdivCh4,
      _ => null,
    };
    final double? offset = switch (channel) {
      1 => raw.voffsetCh1,
      2 => raw.voffsetCh2,
      3 => raw.voffsetCh3,
      4 => raw.voffsetCh4,
      _ => null,
    };
    if (bytes == null || vdiv == null || offset == null) return null;
    return (bytes: bytes, vdiv: vdiv, offset: offset);
  }

  Iterable<int> get acquiredChannels sync* {
    for (var channel = 1; channel <= 4; channel++) {
      if (rawForChannel(channel) != null) yield channel;
    }
  }

  Map<String, dynamic> channelMetadata(int channel) {
    final data = rawForChannel(channel);
    if (data == null) return const {};
    final count = data.bytes.length;
    final origin = WaveformConverter.computeTimeAxisOrigin(
      count,
      raw.trdl,
      raw.timebase,
      raw.sampleRate,
      triggerPosition: raw.triggerPosition,
      sparsing: raw.sparsing,
    );
    return {
      'channel': 'CH$channel',
      'sample_count': count,
      'vdiv_volts_per_div': data.vdiv,
      'offset_volts': data.offset,
      'sample_rate': raw.sampleRate,
      'effective_sample_rate': raw.effectiveSampleRate,
      'sparsing': raw.sparsing,
      'time_start_seconds': origin.$1,
      'sample_interval_seconds': origin.$2,
    };
  }

  Map<String, dynamic> metadataJson() => {
    'acquisition_id': id,
    'captured_at': capturedAt.toUtc().toIso8601String(),
    'full_memory': fullMemory,
    'sparse': !fullMemory,
    'timebase_seconds_per_div': raw.timebase,
    'sample_rate': raw.sampleRate,
    'effective_sample_rate': raw.effectiveSampleRate,
    'sparsing': raw.sparsing,
    'trigger_position': raw.triggerPosition,
    'trigger_delay_seconds': raw.trdl,
    'trigger_source_channel': triggerSourceChannel,
    'connection_type': connectionType.wireName,
    'device_model': deviceModel,
    'channels': [
      for (final channel in acquiredChannels) channelMetadata(channel),
    ],
    'byte_size': byteSize,
  };
}

/// Bounded in-memory store of completed acquisitions, keyed by acquisition
/// ID. Records are evicted oldest-first when the count or byte limit is
/// exceeded.
class AcquisitionStore extends ChangeNotifier {
  AcquisitionStore({this.maxRecords = 16, this.maxBytes = 128 * 1024 * 1024});

  final int maxRecords;
  final int maxBytes;

  final LinkedHashMap<String, AcquisitionRecord> _records =
      LinkedHashMap<String, AcquisitionRecord>();
  int _totalBytes = 0;
  String? _latestId;

  int get length => _records.length;
  int get totalBytes => _totalBytes;
  String? get latestId => _latestId;

  AcquisitionRecord? get latest =>
      _latestId == null ? null : _records[_latestId];

  AcquisitionRecord? get(String id) => _records[id];

  List<String> get ids => _records.keys.toList(growable: false);

  void add(AcquisitionRecord record) {
    final previous = _records.remove(record.id);
    if (previous != null) _totalBytes -= previous.byteSize;
    _records[record.id] = record;
    _totalBytes += record.byteSize;
    _latestId = record.id;
    _evict();
    notifyListeners();
  }

  void _evict() {
    while (_records.length > maxRecords && _records.length > 1) {
      _removeOldest();
    }
    while (_totalBytes > maxBytes && _records.length > 1) {
      _removeOldest();
    }
  }

  void _removeOldest() {
    final oldestKey = _records.keys.first;
    final removed = _records.remove(oldestKey);
    if (removed != null) _totalBytes -= removed.byteSize;
    if (_latestId == oldestKey) _latestId = _records.keys.lastOrNull;
  }

  void clear() {
    _records.clear();
    _totalBytes = 0;
    _latestId = null;
    notifyListeners();
  }
}
