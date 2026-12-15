import 'dart:collection';
import 'dart:math';

import '../digital/digital_acquisition.dart';
import '../digital/digital_converter.dart';
import '../digital/digital_edge_analysis.dart';
import '../digital/digital_models.dart';
import '../digital/protocols/can_fd_protocol.dart';
import '../digital/protocols/can_protocol.dart';
import '../digital/protocols/i2c_protocol.dart';
import '../digital/protocols/i2s_protocol.dart';
import '../digital/protocols/protocol_detector.dart';
import '../digital/protocols/protocol_display.dart';
import '../digital/protocols/protocol_models.dart';
import '../digital/protocols/spi_protocol.dart';
import '../digital/protocols/uart_protocol.dart';
import '../instrument/scpi_parser.dart';
import '../instrument/scope_worker_queue.dart';
import 'acquisition_service.dart';
import 'device_operation_manager.dart';
import 'device_service.dart';
import 'service_exceptions.dart';

/// One stored digital acquisition.
class DigitalRecord {
  DigitalRecord({
    required this.id,
    required this.capturedAt,
    required this.raw,
    required this.capture,
  });

  final String id;
  final DateTime capturedAt;
  final DigitalRawData raw;
  final DigitalCapture capture;

  int get byteSize {
    var total = 0;
    for (final payload in raw.packedChannels) {
      if (payload != null) total += payload.length;
    }
    for (final payload in raw.analogPackedChannels) {
      if (payload != null) total += payload.length;
    }
    return total;
  }

  Iterable<int> get activeDigitalChannels sync* {
    for (var channel = 0; channel < digitalChannelCount; channel++) {
      final payload = raw.packedChannels[channel];
      if (payload != null && payload.isNotEmpty) yield channel;
    }
  }

  Map<String, dynamic> metadataJson() => {
    'digital_id': id,
    'captured_at': capturedAt.toUtc().toIso8601String(),
    'digital_enabled': raw.digitalEnabled,
    'sample_rate': raw.sampleRate,
    'timebase_seconds_per_div': raw.timebase,
    'trigger_delay_seconds': raw.trdl,
    'record_points': raw.recordPoints,
    'sparsing': raw.sparsing,
    'thresholds': {
      'low': raw.lowThreshold == null
          ? null
          : {
              'family': raw.lowThreshold!.family.scpiValue,
              'custom_volts': raw.lowThreshold!.customVolts,
            },
      'high': raw.highThreshold == null
          ? null
          : {
              'family': raw.highThreshold!.family.scpiValue,
              'custom_volts': raw.highThreshold!.customVolts,
            },
    },
    'channels': [
      for (final channel in activeDigitalChannels)
        {
          'channel': digitalChannelName(channel),
          'point_count': raw.pointCounts[channel],
          'packed_bytes': raw.packedChannels[channel]?.length,
        },
    ],
    'byte_size': byteSize,
  };
}

/// Result of one digital acquisition, with a stored record when digital data
/// was present.
class DigitalCaptureResult {
  const DigitalCaptureResult({required this.raw, this.record});

  final DigitalRawData raw;
  final DigitalRecord? record;
}

class _DigitalDecodeEntry {
  const _DigitalDecodeEntry({required this.result, this.detection});

  final ProtocolDecodeResult result;
  final ProtocolDetection? detection;
}

/// Digital acquisition, protocol decoding and timing analysis on top of the
/// existing digital acquisition and protocol engine code.
class DigitalService {
  DigitalService({
    required this.device,
    required this.operations,
    this.maxRecords = 8,
    this.maxBytes = 64 * 1024 * 1024,
  });

  final DeviceService device;
  final DeviceOperationManager operations;
  final int maxRecords;
  final int maxBytes;

  final Random _random = Random.secure();
  final LinkedHashMap<String, DigitalRecord> _records =
      LinkedHashMap<String, DigitalRecord>();
  final Map<String, _DigitalDecodeEntry> _decodes = {};
  int _totalBytes = 0;
  String? _latestId;

  DigitalProtocolEngine _createEngine() => DigitalProtocolEngine(
    detectors: <DigitalProtocolDetector>[
      const I2sProtocolDetector(),
      const I2cProtocolDetector(),
      const SpiProtocolDetector(),
      const UartProtocolDetector(),
      const CanProtocolDetector(),
      const CanFdProtocolDetector(),
    ],
  );

  String _newId() {
    final buffer = StringBuffer('dig_');
    for (var i = 0; i < 8; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  void _store(DigitalRecord record) {
    final previous = _records.remove(record.id);
    if (previous != null) _totalBytes -= previous.byteSize;
    _records[record.id] = record;
    _totalBytes += record.byteSize;
    _latestId = record.id;
    while (_records.length > maxRecords && _records.length > 1) {
      _removeOldest();
    }
    while (_totalBytes > maxBytes && _records.length > 1) {
      _removeOldest();
    }
    _decodes.removeWhere((id, _) => !_records.containsKey(id));
  }

  void _removeOldest() {
    final key = _records.keys.first;
    final removed = _records.remove(key);
    if (removed != null) _totalBytes -= removed.byteSize;
    _decodes.remove(key);
    if (_latestId == key) _latestId = _records.keys.lastOrNull;
  }

  DigitalRecord requireRecord(String? digitalId) {
    if (digitalId != null) {
      final record = _records[digitalId];
      if (record == null) {
        throw AcquisitionNotFoundException(
          'Digital acquisition "$digitalId" is not available. It may have '
          'been evicted or the server may have restarted.',
        );
      }
      return record;
    }
    final latest = _latestId == null ? null : _records[_latestId];
    if (latest == null) {
      throw const AcquisitionNotFoundException(
        'No digital acquisition is available.',
      );
    }
    return latest;
  }

  Map<String, dynamic> latestMetadata() {
    final latest = _latestId == null ? null : _records[_latestId];
    if (latest == null) {
      return {'available': false, 'digital_id': null};
    }
    return {'available': true, ...latest.metadataJson()};
  }

  Map<String, dynamic> metadataJson(String? digitalId) =>
      requireRecord(digitalId).metadataJson();

  static int parseDigitalChannel(Object? raw) {
    if (raw is int && raw >= 0 && raw < digitalChannelCount) return raw;
    if (raw is String) {
      final match = RegExp(
        r'^(?:D)?\s*(\d{1,2})$',
        caseSensitive: false,
      ).firstMatch(raw.trim());
      if (match != null) {
        final value = int.parse(match.group(1)!);
        if (value >= 0 && value < digitalChannelCount) return value;
      }
    }
    throw const ServiceValidationException(
      'Digital channel must be one of D0 to D15.',
    );
  }

  /// Acquires digital channels as a queued MCP operation. Digital mode and
  /// the selected line traces are enabled first, mirroring the UI workflow.
  Future<Map<String, dynamic>> acquire({
    List<int>? channels,
    ScopeJobOrigin origin = ScopeJobOrigin.mcp,
    Duration timeout = const Duration(seconds: 120),
  }) async {
    operations.requireNoExclusiveSession();
    final digitalId = _newId();
    final jobId = 'mcp_$digitalId';
    final selected =
        channels == null
              ? List<int>.generate(digitalChannelCount, (index) => index)
              : channels.toSet().toList()
          ..sort();
    if (selected.isEmpty) {
      throw const ServiceValidationException(
        'Select at least one digital channel.',
      );
    }
    for (final channel in selected) {
      if (channel < 0 || channel >= digitalChannelCount) {
        throw ServiceValidationException(
          'Digital channel $channel is outside D0 to D15.',
        );
      }
    }
    try {
      final future = operations.run<DigitalRecord>(
        kind: ScopeJobKind.digital,
        label: 'MCP digital acquisition',
        priority: ScopeJobPriority.user,
        origin: origin,
        jobId: jobId,
        allowDuringSession: false,
        action: (context) async {
          final instrument = await device.getInstrument();
          if (instrument == null) throw const DeviceOfflineException();
          final channelCount =
              device.identity?.channelCount ??
              await instrument.queryChannelCount() ??
              2;
          if (channelCount < 4) {
            throw const NotSupportedException(
              'The connected instrument has no digital channels.',
            );
          }
          final acquisition = DigitalAcquisition(device.host);
          try {
            await acquisition.setDigitalOn(instrument, true);
            final state = await instrument.queryString('DI:SW?');
            if (ScpiParser.tryParseStatus(state) != true) {
              throw const NotSupportedException(
                'Digital mode is not available on the connected instrument '
                '(DI:SW ON was not accepted).',
              );
            }
            for (final channel in selected) {
              await acquisition.setChannelVisible(instrument, channel, true);
            }
          } on DigitalUnsupportedException catch (error) {
            throw NotSupportedException(error.reason);
          }
          final DigitalCaptureResult capture;
          try {
            capture = await acquireNow(
              context,
              acquisitionId: digitalId,
              channels: selected,
              digitalChannelsAvailable: true,
              onProgress: (done, total) => context.reportProgress(
                done: done,
                total: total,
                message: 'Reading the digital channels',
              ),
            );
          } on DigitalUnsupportedException catch (error) {
            throw NotSupportedException(error.reason);
          }
          final record = capture.record;
          if (record == null) {
            throw const DeviceOperationException(
              'No digital acquisition data was returned.',
            );
          }
          return record;
        },
      );
      final record = await future.timeout(
        timeout,
        onTimeout: () {
          operations.queue.cancelJob(jobId);
          throw const DeviceOperationException(
            'The digital acquisition timed out and was cancelled.',
          );
        },
      );
      return record.metadataJson();
    } on AcquisitionCancelledException {
      throw const DeviceOperationException(
        'The digital acquisition was cancelled.',
      );
    }
  }

  /// Performs the digital transfer inside an existing queue job.
  ///
  /// The caller is responsible for enabling digital mode/channel traces when
  /// needed. The UI calls this from its queue job; MCP uses [acquire].
  Future<DigitalCaptureResult> acquireNow(
    ScopeJobContext context, {
    String? acquisitionId,
    required List<int> channels,
    List<bool>? analogChannels,
    required bool digitalChannelsAvailable,
    bool storeResult = true,
    bool Function()? isCancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final instrument = await device.getInstrument();
    if (instrument == null) throw const DeviceOfflineException();
    final requested = List<bool>.filled(digitalChannelCount, false);
    for (final channel in channels) {
      if (channel >= 0 && channel < digitalChannelCount) {
        requested[channel] = true;
      }
    }
    DigitalRawData raw;
    try {
      raw = await DigitalAcquisition(device.host).acquire(
        instr: instrument,
        channels: digitalChannelsAvailable ? requested : null,
        analogChannels: analogChannels,
        digitalChannelsAvailable: digitalChannelsAvailable,
        isCancelled: () =>
            context.isCancelled || (isCancelled?.call() ?? false),
        onProgress: onProgress,
      );
    } on DigitalAcquisitionCancelled {
      throw const AcquisitionCancelledException();
    }

    DigitalRecord? record;
    if (storeResult && digitalChannelsAvailable && raw.digitalEnabled) {
      final id = acquisitionId ?? _newId();
      final traces = DigitalConverter.buildTraces(raw);
      final timebase = DigitalConverter.buildTimebase(raw);
      final capture = DigitalCapture(
        traces: List<DigitalTrace?>.unmodifiable(traces),
        timebase: timebase,
        sampleRate: raw.sampleRate,
        analogChannelCount: 0,
        raw: raw,
      );
      record = DigitalRecord(
        id: id,
        capturedAt: raw.acquiredAt,
        raw: raw,
        capture: capture,
      );
      _store(record);
    }
    return DigitalCaptureResult(raw: raw, record: record);
  }

  DigitalProtocol _parseProtocol(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll(
      RegExp(r'[_\-\s]'),
      '',
    );
    for (final protocol in decodableDigitalProtocols) {
      if (protocol.name.toLowerCase() == normalized ||
          protocol.label.toLowerCase().replaceAll(' ', '') == normalized) {
        return protocol;
      }
    }
    throw ServiceValidationException(
      'Unknown protocol "$raw". Supported: '
      '${decodableDigitalProtocols.map((p) => p.name).join(', ')}.',
    );
  }

  ProtocolRole _parseRole(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll(
      RegExp(r'[_\-\s]'),
      '',
    );
    for (final role in ProtocolRole.values) {
      if (role.name.toLowerCase() == normalized) return role;
    }
    throw ServiceValidationException(
      'Unknown protocol role "$raw". Supported: '
      '${ProtocolRole.values.map((role) => role.name).join(', ')}.',
    );
  }

  ProtocolAssignment _parseAssignment(
    DigitalProtocol protocol,
    Map<String, dynamic> channels,
    Map<String, dynamic> settings,
  ) {
    if (channels.isEmpty) {
      throw const ServiceValidationException(
        'A manual decode needs a channels map of role names to D0..D15.',
      );
    }
    final roles = <ProtocolRole, int>{};
    for (final entry in channels.entries) {
      roles[_parseRole(entry.key)] = parseDigitalChannel(entry.value);
    }
    return ProtocolAssignment(
      protocol: protocol,
      channels: roles,
      settings: Map<String, Object?>.from(settings),
    );
  }

  Future<Map<String, dynamic>> decodeProtocol({
    String? digitalId,
    String? protocol,
    Map<String, dynamic>? channels,
    Map<String, dynamic>? settings,
    int maxItems = 100,
  }) async {
    if (maxItems < 1 || maxItems > 500) {
      throw const ServiceValidationException(
        'max_items must be between 1 and 500.',
      );
    }
    final record = requireRecord(digitalId);
    final engine = _createEngine();
    ProtocolDecodeResult? result;
    ProtocolDetection? detection;

    if (protocol == null) {
      final candidates = engine.detect(
        record.capture,
        protocols: decodableDigitalProtocols.toSet(),
        minConfidence: 0.3,
      );
      if (candidates.isEmpty) {
        throw const ServiceValidationException(
          'No protocol was detected in the digital acquisition. Provide a '
          'protocol name and a channels assignment.',
        );
      }
      detection = candidates.first;
      result =
          detection.decode ??
          engine.decode(record.capture, detection.assignment);
    } else {
      final parsed = _parseProtocol(protocol);
      if (channels != null && channels.isNotEmpty) {
        final assignment = _parseAssignment(
          parsed,
          channels,
          settings ?? const <String, dynamic>{},
        );
        result = engine.decode(record.capture, assignment);
        if (result == null) {
          throw ServiceValidationException(
            'The ${parsed.label} decoder rejected the assignment. Check the '
            'role names and settings.',
          );
        }
      } else {
        final candidates = engine.detect(record.capture, protocols: {parsed});
        if (candidates.isEmpty) {
          throw ServiceValidationException(
            'No ${parsed.label} signal was detected. Provide an explicit '
            'channels mapping for a manual decode.',
          );
        }
        detection = candidates.first;
        result =
            detection.decode ??
            engine.decode(record.capture, detection.assignment);
      }
    }
    if (result == null) {
      throw const ServiceValidationException(
        'The protocol could not be decoded for this acquisition.',
      );
    }
    _decodes[record.id] = _DigitalDecodeEntry(
      result: result,
      detection: detection,
    );
    return _decodeJson(record, result, detection, 0, maxItems);
  }

  Future<Map<String, dynamic>> getDecodedFrames({
    String? digitalId,
    int startIndex = 0,
    int? count,
  }) async {
    final record = requireRecord(digitalId);
    var entry = _decodes[record.id];
    if (entry == null) {
      await decodeProtocol(digitalId: record.id);
      entry = _decodes[record.id]!;
    }
    final total = entry.result.items.length;
    if (startIndex < 0) {
      throw const ServiceValidationException(
        'start_index must not be negative.',
      );
    }
    if (total > 0 && startIndex >= total) {
      throw RangeOutOfBoundsException(
        'start_index $startIndex is outside the $total decoded frames.',
      );
    }
    final requested = count ?? 100;
    if (requested < 1 || requested > 1000) {
      throw const ServiceValidationException(
        'count must be between 1 and 1000.',
      );
    }
    return _decodeJson(
      record,
      entry.result,
      entry.detection,
      startIndex,
      requested,
    );
  }

  Map<String, dynamic> _decodeJson(
    DigitalRecord record,
    ProtocolDecodeResult decode,
    ProtocolDetection? detection,
    int startIndex,
    int count,
  ) {
    final assignment = decode.assignment;
    final items = decode.items;
    final itemsTotal = items.length;
    final start = itemsTotal == 0 ? 0 : startIndex.clamp(0, itemsTotal).toInt();
    final end = (start + count).clamp(0, itemsTotal).toInt();
    final returned = end - start;
    final next = end < itemsTotal ? end : null;
    return {
      'digital_id': record.id,
      'protocol': assignment.protocol.name,
      'protocol_label': assignment.protocol.label,
      'roles': [
        for (final entry in assignment.channels.entries)
          {
            'role': entry.key.name,
            'role_label': protocolRoleDisplayLabel(entry.key, assignment),
            'channel': digitalChannelName(entry.value),
          },
      ],
      'settings': _jsonSafe(assignment.settings),
      'frame_count': decode.frameCount,
      'frames_per_second': decode.framesPerSecond,
      'word_length': decode.wordLength,
      'warnings': decode.warnings,
      'total_items': itemsTotal,
      'start_index': start,
      'returned_count': returned,
      'next_start_index': next,
      'items': [
        for (var index = start; index < end; index++)
          _itemJson(items[index], index, assignment),
      ],
      if (detection != null)
        'detection': {
          'confidence': detection.confidence,
          'evidence': detection.evidence,
          'warnings': detection.warnings,
        },
    };
  }

  Map<String, dynamic> _itemJson(
    DecodedItem item,
    int index,
    ProtocolAssignment assignment,
  ) => {
    'index': index + 1,
    'channel': digitalChannelName(item.channel),
    'role': item.role.name,
    'role_label': protocolRoleDisplayLabel(item.role, assignment),
    'start_seconds': item.startSeconds,
    'end_seconds': item.endSeconds,
    'duration_seconds': item.durationSeconds,
    'label': item.label,
    'value': item.value,
    'bit_count': item.bitCount,
    'metadata': _jsonSafe(item.metadata),
  };

  Map<String, dynamic> analyzeTiming({
    String? digitalId,
    Object? channel,
    String edge = 'rising',
    double? startSeconds,
    double? endSeconds,
  }) {
    final record = requireRecord(digitalId);
    final channelNumber = parseDigitalChannel(channel);
    if (!record.capture.isChannelPresent(channelNumber)) {
      throw ServiceValidationException(
        'Channel ${digitalChannelName(channelNumber)} has no data in this '
        'digital acquisition.',
      );
    }
    final normalizedEdge = edge.trim().toLowerCase();
    if (!const {'rising', 'falling', 'both'}.contains(normalizedEdge)) {
      throw const ServiceValidationException(
        'edge must be rising, falling or both.',
      );
    }
    _validateWindow(startSeconds, endSeconds);
    final capture = record.capture;
    final edges = digitalEdges(
      capture,
      channelNumber,
      edge: normalizedEdge,
      startSeconds: startSeconds,
      endSeconds: endSeconds,
      maxEdges: 50,
    );
    return {
      'digital_id': record.id,
      'channel': digitalChannelName(channelNumber),
      'edge': normalizedEdge,
      'signal': digitalSignalStatistics(capture, channelNumber),
      'period': analyzerPeriodStatistics(
        capture,
        channelNumber,
        edge: normalizedEdge == 'both' ? 'rising' : normalizedEdge,
        startSeconds: startSeconds,
        endSeconds: endSeconds,
      ),
      'pulse_width': analyzerPulseWidthStatistics(
        capture,
        channelNumber,
        startSeconds: startSeconds,
        endSeconds: endSeconds,
      ),
      'edges': {
        'total_count': edges.totalCount,
        'returned_count': edges.edges.length,
        'resolution_seconds': edges.resolutionSeconds,
        'full_resolution': edges.fullResolution,
        'capped': edges.capped,
        'items': [for (final item in edges.edges) item.toJson()],
      },
    };
  }

  Map<String, dynamic> measureEdgeDelay({
    String? digitalId,
    required Object? channelA,
    required Object? channelB,
    String edgeA = 'rising',
    String edgeB = 'rising',
    double? startSeconds,
    double? endSeconds,
    int maxEdges = 100,
    int? edgeIndex,
  }) {
    final record = requireRecord(digitalId);
    final a = parseDigitalChannel(channelA);
    final b = parseDigitalChannel(channelB);
    _validateWindow(startSeconds, endSeconds);
    final map = edgeIndex == null
        ? analyzerEdgeDelayStatistics(
            record.capture,
            channelA: a,
            channelB: b,
            edgeA: edgeA,
            edgeB: edgeB,
            startSeconds: startSeconds,
            endSeconds: endSeconds,
            maxEdges: maxEdges,
          )
        : analyzerEdgeDelta(
            record.capture,
            channelA: a,
            channelB: b,
            edgeA: edgeA,
            edgeB: edgeB,
            edgeIndex: edgeIndex,
            startSeconds: startSeconds,
            endSeconds: endSeconds,
          );
    final error = map['error'];
    if (error != null) {
      throw ServiceValidationException('$error');
    }
    return {'digital_id': record.id, ...map};
  }

  void _validateWindow(double? startSeconds, double? endSeconds) {
    if (startSeconds != null && !startSeconds.isFinite) {
      throw const ServiceValidationException('start_seconds must be finite.');
    }
    if (endSeconds != null && !endSeconds.isFinite) {
      throw const ServiceValidationException('end_seconds must be finite.');
    }
    if (startSeconds != null &&
        endSeconds != null &&
        endSeconds <= startSeconds) {
      throw const ServiceValidationException(
        'end_seconds must be greater than start_seconds.',
      );
    }
  }

  Future<Map<String, dynamic>> latestDecodedFramesResource() async {
    final record = requireRecord(null);
    var entry = _decodes[record.id];
    if (entry == null) {
      await decodeProtocol(digitalId: record.id);
      entry = _decodes[record.id]!;
    }
    return _decodeJson(record, entry.result, entry.detection, 0, 200);
  }
}

Object? _jsonSafe(Object? value) {
  if (value == null || value is num || value is String || value is bool) {
    return value;
  }
  if (value is List) return [for (final item in value) _jsonSafe(item)];
  if (value is Map) {
    return {
      for (final entry in value.entries)
        entry.key.toString(): _jsonSafe(entry.value),
    };
  }
  return value.toString();
}
