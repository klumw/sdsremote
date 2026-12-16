import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show compute;

import '../core/logger.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/scpi_parser.dart';
import '../instrument/scope_worker_queue.dart';
import '../waveform/measurement_gate.dart';
import '../waveform/waveform_acquisition.dart';
import '../waveform/waveform_acquisition_controller.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_models.dart';
import '../waveform/waveform_processing.dart';
import 'acquisition_store.dart';
import 'device_operation_manager.dart';
import 'device_service.dart';
import 'service_exceptions.dart';

/// Display decimation used for full-memory records, matching the UI.
const int fullMemoryDisplayPoints = 200000;

/// Converted waveforms and stored record produced by one acquisition.
class AcquisitionCapture {
  const AcquisitionCapture({
    required this.record,
    required this.ch1,
    required this.ch2,
    required this.ch3,
    required this.ch4,
  });

  final AcquisitionRecord record;
  final WaveformData? ch1;
  final WaveformData? ch2;
  final WaveformData? ch3;
  final WaveformData? ch4;

  WaveformMeasurements? get measurementsCh1 => record.measurementsCh1;
  WaveformMeasurements? get measurementsCh2 => record.measurementsCh2;
  WaveformMeasurements? get measurementsCh3 => record.measurementsCh3;
  WaveformMeasurements? get measurementsCh4 => record.measurementsCh4;
  DeviceParams get params => record.params;
}

/// Captures waveforms through the shared instrument and stores the results.
class AcquisitionService {
  AcquisitionService({
    required this.device,
    required this.operations,
    required this.store,
  });

  final DeviceService device;
  final DeviceOperationManager operations;
  final AcquisitionStore store;

  final Random _random = Random.secure();
  final Map<String, bool> _cancelRequested = {};
  final Map<String, String> _jobIds = {};
  final Set<String> _running = {};
  String? _activeAcquisitionId;

  String? get activeAcquisitionId => _activeAcquisitionId;

  bool isRunning(String acquisitionId) => _running.contains(acquisitionId);

  String _newAcquisitionId() {
    final buffer = StringBuffer('acq_');
    for (var i = 0; i < 8; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  /// Requests cancellation of a running acquisition.
  bool cancel(String acquisitionId) {
    final jobId = _jobIds[acquisitionId];
    final running = _running.contains(acquisitionId);
    if (!running && jobId == null) return false;
    _cancelRequested[acquisitionId] = true;
    if (jobId != null) operations.queue.cancelJob(jobId);
    return true;
  }

  /// Runs an acquisition as a queued job. Used by MCP.
  Future<AcquisitionCapture> acquire({
    List<int>? channels,
    bool fullMemory = false,
    ScopeJobOrigin origin = ScopeJobOrigin.mcp,
    Duration timeout = const Duration(seconds: 90),
  }) async {
    operations.requireNoExclusiveSession();
    final acquisitionId = _newAcquisitionId();
    final jobId = 'mcp_$acquisitionId';
    _cancelRequested[acquisitionId] = false;
    _jobIds[acquisitionId] = jobId;
    try {
      final future = operations.run<AcquisitionCapture>(
        kind: ScopeJobKind.waveform,
        label: 'MCP waveform acquisition',
        priority: ScopeJobPriority.user,
        origin: origin,
        jobId: jobId,
        allowDuringSession: false,
        action: (context) => acquireNow(
          context,
          acquisitionId: acquisitionId,
          channels: channels,
          fullMemory: fullMemory,
          onProgress: (done, total) => context.reportProgress(
            done: done,
            total: total,
            message: 'Reading the acquisition memory',
          ),
        ),
      );
      return await future.timeout(
        timeout,
        onTimeout: () {
          _cancelRequested[acquisitionId] = true;
          operations.queue.cancelJob(jobId);
          throw const DeviceOperationException(
            'The acquisition timed out and was cancelled.',
          );
        },
      );
    } on AcquisitionCancelledException {
      throw const DeviceOperationException('The acquisition was cancelled.');
    } finally {
      _jobIds.remove(acquisitionId);
      _cancelRequested.remove(acquisitionId);
    }
  }

  /// Performs the capture inside an already running queue job.
  ///
  /// The UI's [AcquisitionOrchestrator] calls this from its own job; MCP uses
  /// [acquire], which wraps this method in a queue job.
  Future<AcquisitionCapture> acquireNow(
    ScopeJobContext context, {
    String? acquisitionId,
    List<int>? channels,
    bool fullMemory = false,
    MeasurementGate gate = const MeasurementGate(),
    bool Function()? isCancelled,
    void Function(int done, int total)? onProgress,
  }) async {
    final id = acquisitionId ?? _newAcquisitionId();
    _running.add(id);
    _cancelRequested.putIfAbsent(id, () => false);
    _activeAcquisitionId = id;
    try {
      if (context.isCancelled || _cancelRequested[id] == true) {
        throw const AcquisitionCancelledException();
      }
      final instrument = await device.getInstrument();
      if (instrument == null) throw const DeviceOfflineException();

      final channelCount =
          device.identity?.channelCount ??
          await instrument.queryChannelCount() ??
          2;

      final selectedChannels =
          channels == null
                ? await _readActiveChannels(instrument, channelCount)
                : channels.toSet().toList()
            ..sort();
      if (selectedChannels.isEmpty) {
        throw const AcquisitionRequestException(
          'No analog channel is enabled for acquisition.',
        );
      }
      for (final channel in selectedChannels) {
        if (channel < 1 || channel > channelCount) {
          throw ServiceValidationException(
            'Channel CH$channel is not available on this instrument.',
          );
        }
      }

      bool selected(int channel) => selectedChannels.contains(channel);
      final fourChannel = channelCount >= 4;

      context.reportProgress(message: 'Transferring the waveform');
      final WaveformRawData raw;
      try {
        raw = await WaveformAcquisition(device.host).acquire(
          ch1: selected(1),
          ch2: selected(2),
          ch3: fourChannel && selected(3),
          ch4: fourChannel && selected(4),
          channelCount: channelCount,
          instr: instrument,
          fullMemory: fullMemory,
          onProgress: onProgress,
          isCancelled: () =>
              context.isCancelled ||
              (_cancelRequested[id] ?? false) ||
              (isCancelled?.call() ?? false),
        );
      } on WaveformAcquisitionCancelled {
        throw const AcquisitionCancelledException();
      }

      String? triggerSourceChannel;
      try {
        final response = await instrument.queryString('TRSE?');
        triggerSourceChannel = ScpiParser.parseTriggerSourceChannel(response);
      } catch (error) {
        AppLogger().warning('Failed to query trigger source: $error');
      }

      context.reportProgress(message: 'Computing measurements');
      final converted = fullMemory
          ? convertRawData(raw, maxDisplayPoints: fullMemoryDisplayPoints)
          : convertRawData(raw);
      final measurements = fullMemory
          ? await compute(
              measureRawChannelsForIsolate,
              RawMeasurementRequest(raw: raw, gate: gate),
            )
          : measureRawChannelsOf(raw, gate: gate);

      if (context.isCancelled || (_cancelRequested[id] ?? false)) {
        throw const AcquisitionCancelledException();
      }

      final capturedAt = DateTime.now();
      final record = AcquisitionRecord(
        id: id,
        capturedAt: capturedAt,
        raw: raw,
        measurementsCh1: measurements.$1,
        measurementsCh2: measurements.$2,
        measurementsCh3: measurements.$3,
        measurementsCh4: measurements.$4,
        params: converted.$5,
        fullMemory: fullMemory,
        connectionType: device.connectionType,
        deviceModel: device.identity?.model,
        triggerSourceChannel: triggerSourceChannel,
      );
      store.add(record);
      return AcquisitionCapture(
        record: record,
        ch1: converted.$1,
        ch2: converted.$2,
        ch3: converted.$3,
        ch4: converted.$4,
      );
    } finally {
      _running.remove(id);
      if (_activeAcquisitionId == id) _activeAcquisitionId = null;
    }
  }

  Future<List<int>> _readActiveChannels(
    Vxi11Instrument instrument,
    int channelCount,
  ) async {
    final active = <int>[];
    for (var channel = 1; channel <= channelCount; channel++) {
      try {
        final raw = await instrument.queryString('C$channel:TRACE?');
        if (ScpiParser.tryParseStatus(raw) ?? false) active.add(channel);
      } catch (_) {
        // An unreadable channel is treated as inactive.
      }
    }
    return active;
  }
}

/// Signals that a running acquisition observed a cancellation request.
class AcquisitionCancelledException implements Exception {
  const AcquisitionCancelledException();

  @override
  String toString() => 'AcquisitionCancelledException';
}
