import 'package:flutter/foundation.dart';

import '../instrument/scope_worker_queue.dart';
import 'service_exceptions.dart';

/// Application-level owner of the single instrument work queue.
///
/// The UI and MCP both submit work through this manager so their SCPI
/// sequences never interleave. The manager also applies the MCP policy:
/// operations from MCP are rejected while an exclusive session (macro
/// playback, Data Logger, Bode sweep, timelapse) owns the instrument.
class DeviceOperationManager extends ChangeNotifier {
  DeviceOperationManager({ScopeWorkerQueue? queue})
    : _queue = queue ?? ScopeWorkerQueue() {
    _queue.addListener(_onQueueChanged);
  }

  final ScopeWorkerQueue _queue;

  ScopeWorkerQueue get queue => _queue;

  ScopeWorkerQueueStatus get status => _queue.status;

  ScopeSessionKind? get activeSessionKind => status.sessionKind;

  String? get activeSessionLabel => status.sessionLabel;

  bool get hasExclusiveSession => status.sessionKind != null;

  void _onQueueChanged() => notifyListeners();

  /// Rejects immediately when an exclusive session owns the instrument.
  void requireNoExclusiveSession() {
    final status = _queue.status;
    final kind = status.sessionKind;
    if (kind == null) return;
    throw DeviceBusyException(
      sessionLabel: status.sessionLabel ?? 'An exclusive device session',
      sessionKind: kind.name,
    );
  }

  /// Runs [action] as a queue job whose result is a value.
  ///
  /// [allowDuringSession] is false for MCP-originated work by default, so an
  /// active macro or Data Logger session yields [DeviceBusyException] rather
  /// than the job waiting behind it.
  Future<T> run<T>({
    required ScopeJobKind kind,
    required String label,
    required Future<T> Function(ScopeJobContext context) action,
    ScopeJobPriority priority = ScopeJobPriority.background,
    ScopeJobOrigin origin = ScopeJobOrigin.system,
    String? coalesceKey,
    String? jobId,
    bool allowDuringSession = true,
  }) async {
    if (!allowDuringSession) requireNoExclusiveSession();

    T? value;
    final result = await _queue.enqueue(
      ScopeWorkRequest(
        kind: kind,
        label: label,
        priority: priority,
        coalesceKey: coalesceKey,
        jobId: jobId,
        origin: origin,
        run: (context) async {
          value = await action(context);
          return const ScopeJobResult.completed();
        },
      ),
    );

    switch (result.state) {
      case ScopeJobState.completed:
        return value as T;
      case ScopeJobState.rejected:
        if (_queue.status.sessionKind != null) {
          throw DeviceBusyException(
            sessionLabel:
                _queue.status.sessionLabel ?? 'An exclusive device session',
            sessionKind: _queue.status.sessionKind?.name,
          );
        }
        throw DeviceOperationException(
          result.message ?? 'The device operation was rejected.',
        );
      case ScopeJobState.cancelled:
        throw DeviceOperationException(
          result.message ?? 'The device operation was cancelled.',
        );
      case ScopeJobState.failed:
        final error = result.error;
        if (error != null) throw error;
        throw DeviceOperationException(
          result.message ?? 'The device operation failed.',
        );
    }
  }

  @override
  void dispose() {
    _queue.removeListener(_onQueueChanged);
    _queue.dispose();
    super.dispose();
  }
}
