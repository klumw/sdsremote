import 'dart:async';

import '../core/logger.dart';

/// Kinds of one-shot work that drives the oscilloscope.
enum ScopeJobKind {
  screenshot,
  waveform,
  digital,
  digitalChannels,
  configuration,
}

/// Which part of the application requested a queued job.
enum ScopeJobOrigin { ui, mcp, system }

/// Priority of a queued job.
///
/// User-initiated acquisitions run before background refreshes (AI tools,
/// auto capture, the live screen) and may take the instrument away from a
/// Data Logger recording or a Bode sweep.
enum ScopeJobPriority { background, user }

/// Long-running flows that own the instrument for more than one SCPI
/// transaction.
enum ScopeSessionKind { macroPlayback, macroDebug, dataLogger, bode, timelapse }

/// What happens to queued acquisition jobs while a session owns the
/// instrument.
enum ScopeSessionPolicy {
  /// Stop the session before the job starts (Data Logger, Bode sweep).
  preempt,

  /// Keep the job queued until the session ends (macro playback/debug).
  wait,

  /// Reject the job with a message (timelapse capture).
  reject,
}

/// Final state of a queued job.
enum ScopeJobState { completed, cancelled, rejected, failed }

/// Outcome of one queued job.
///
/// [rejected] means the job never started, for example because a timelapse
/// capture or a macro owned the instrument. [cancelled] means the job was
/// stopped by the user, either before it started or while it was running.
class ScopeJobResult {
  const ScopeJobResult.completed([this.message])
    : state = ScopeJobState.completed,
      error = null;

  const ScopeJobResult.cancelled([this.message])
    : state = ScopeJobState.cancelled,
      error = null;

  const ScopeJobResult.rejected(this.message)
    : state = ScopeJobState.rejected,
      error = null;

  const ScopeJobResult.failed(this.error, [this.message])
    : state = ScopeJobState.failed;

  final ScopeJobState state;
  final Object? error;
  final String? message;

  bool get isSuccess => state == ScopeJobState.completed;

  bool get isCancelled => state == ScopeJobState.cancelled;

  bool get isRejected => state == ScopeJobState.rejected;
}

/// Progress of the running job, reported through [ScopeJobContext].
class ScopeJobProgress {
  const ScopeJobProgress({this.done, this.total, this.message});

  /// Completed units, for example transferred bytes or channels.
  final int? done;

  /// Total units when known.
  final int? total;

  /// Short user-facing phase description.
  final String? message;

  /// Fraction between 0 and 1, or null while the total is unknown.
  double? get fraction {
    final totalValue = total;
    final doneValue = done;
    if (totalValue == null || doneValue == null || totalValue <= 0) return null;
    return (doneValue / totalValue).clamp(0.0, 1.0).toDouble();
  }
}

/// Snapshot of the queue for the status bar.
class ScopeWorkerQueueStatus {
  const ScopeWorkerQueueStatus({
    this.activeKind,
    this.activeLabel,
    this.pendingCount = 0,
    this.sessionKind,
    this.sessionLabel,
    this.waitingForSession = false,
    this.progress,
    this.cancellationRequested = false,
  });

  /// Kind of the job currently running.
  final ScopeJobKind? activeKind;

  /// User-facing label of the job currently running.
  final String? activeLabel;

  /// Number of jobs waiting behind the active job or a session.
  final int pendingCount;

  /// Kind of the session currently owning the instrument.
  final ScopeSessionKind? sessionKind;

  /// User-facing label of the session currently owning the instrument.
  final String? sessionLabel;

  /// Whether at least one user-initiated job is waiting for a session to end.
  final bool waitingForSession;

  /// Progress of the running job.
  final ScopeJobProgress? progress;

  /// Whether the running job has been asked to stop.
  final bool cancellationRequested;

  bool get isIdle =>
      activeLabel == null && pendingCount == 0 && sessionLabel == null;
}

/// One unit of instrument work.
class ScopeWorkRequest {
  const ScopeWorkRequest({
    required this.kind,
    required this.label,
    required this.run,
    this.priority = ScopeJobPriority.user,
    this.coalesceKey,
    this.jobId,
    this.origin = ScopeJobOrigin.ui,
  });

  final ScopeJobKind kind;

  /// User-facing description shown in the status bar and the log.
  final String label;

  /// Runs the work once the queue grants the instrument.
  final ScopeJobRunner run;

  final ScopeJobPriority priority;

  /// Jobs with the same key are merged while pending, so repeated refresh
  /// requests never pile up. A user request upgrades a pending background
  /// job of the same key.
  final String? coalesceKey;

  /// Optional caller-supplied identifier for targeted cancellation.
  final String? jobId;

  /// Which application layer requested the job.
  final ScopeJobOrigin origin;
}

typedef ScopeJobRunner =
    Future<ScopeJobResult> Function(ScopeJobContext context);

/// Context handed to a running job.
///
/// The runner must poll [isCancelled] at safe points and return
/// [ScopeJobResult.cancelled] once it stopped. A queued job that never
/// started is completed by the queue itself.
class ScopeJobContext {
  ScopeJobContext._(this._queue, this._job);

  final ScopeWorkerQueue _queue;
  final _QueuedJob _job;

  bool get isCancelled => _job.cancelRequested;

  /// Publishes progress for the status bar.
  void reportProgress({int? done, int? total, String? message}) {
    _queue._reportProgress(
      this,
      ScopeJobProgress(done: done, total: total, message: message),
    );
  }
}

/// Exclusive access to the instrument held by a long-running flow.
///
/// The calling subsystem must call [release] when it no longer drives the
/// instrument. A preemptible session is also released after the queue asked
/// it to stop through its revoke callback.
class ScopeWorkSession {
  ScopeWorkSession._(
    this.kind,
    this.label,
    this.policy,
    this._queue,
    this.onRevoke,
  ) : _released = false;

  ScopeWorkSession._released(this.kind, this.label, this.policy)
    : _queue = null,
      onRevoke = null,
      _released = true;

  final ScopeSessionKind kind;
  final String label;
  final ScopeSessionPolicy policy;
  final ScopeWorkerQueue? _queue;

  /// Stops the underlying flow. The session stays granted until [release] is
  /// called, so an acquisition never starts next to a half-stopped sample.
  final FutureOr<void> Function(ScopeWorkSession session)? onRevoke;

  bool _released;

  /// Set by the queue when it asked the flow to stop.
  bool revokeRequested = false;

  bool get isReleased => _released;

  void release() {
    if (_released) return;
    _released = true;
    _queue?._releaseSession(this);
  }
}

/// Serialises all acquisition work and shields it from long-running sessions.
///
/// Only one job runs at a time, so the multi-step SCPI sequences of the
/// waveform, digital and screenshot acquisitions never interleave with each
/// other. Macro playback, the Data Logger, a Bode sweep and a timelapse
/// capture register an exclusive session:
///
/// * A user acquisition waits for a macro to finish, and stops a Data Logger
///   recording or a Bode sweep before it runs.
/// * A background refresh (AI tools, auto capture, live screen) is skipped
///   while a session owns the instrument.
/// * A timelapse capture rejects new acquisitions until it ends.
///
/// This queue complements the per-transaction SCPI lock: the lock keeps
/// individual SCPI transactions atomic, the queue keeps whole acquisition
/// sequences apart from other instrument users.
class ScopeWorkerQueue {
  ScopeWorkerQueue();

  final List<void Function()> _listeners = <void Function()>[];
  final List<_QueuedJob> _pending = <_QueuedJob>[];
  final List<_SessionRequest> _sessionRequests = <_SessionRequest>[];

  _QueuedJob? _active;
  ScopeWorkSession? _session;
  bool _disposed = false;
  bool _pumpScheduled = false;

  void addListener(void Function() listener) => _listeners.add(listener);

  void removeListener(void Function() listener) => _listeners.remove(listener);

  bool get isIdle => status.isIdle;

  /// Current state for the status bar.
  ScopeWorkerQueueStatus get status {
    final active = _active;
    final session = _session;
    var waitingForSession = false;
    if (session != null && session.policy != ScopeSessionPolicy.reject) {
      for (final job in _pending) {
        if (job.priority == ScopeJobPriority.user) {
          waitingForSession = true;
          break;
        }
      }
    }
    return ScopeWorkerQueueStatus(
      activeKind: active?.request.kind,
      activeLabel: active?.request.label,
      pendingCount: _pending.length,
      sessionKind: session?.kind,
      sessionLabel: session?.label,
      waitingForSession: waitingForSession,
      progress: active?.progress,
      cancellationRequested: active?.cancelRequested ?? false,
    );
  }

  /// Queues one job.
  ///
  /// The returned future completes with the job's outcome. A job with a
  /// matching [ScopeWorkRequest.coalesceKey] already pending is shared
  /// instead of queued twice; a background duplicate of a running job is
  /// rejected immediately.
  Future<ScopeJobResult> enqueue(ScopeWorkRequest request) {
    if (_disposed) {
      return Future<ScopeJobResult>.value(
        const ScopeJobResult.rejected('The worker queue is shut down.'),
      );
    }

    final key = request.coalesceKey;
    if (key != null) {
      final active = _active;
      if (active != null && active.request.coalesceKey == key) {
        if (request.priority == active.priority) {
          if (request.priority == ScopeJobPriority.background) {
            return Future<ScopeJobResult>.value(
              const ScopeJobResult.rejected(
                'The same work is already running.',
              ),
            );
          }
          return active.completer.future;
        }
        if (request.priority == ScopeJobPriority.background) {
          return Future<ScopeJobResult>.value(
            const ScopeJobResult.rejected(
              'A matching user acquisition is running.',
            ),
          );
        }
        // A user acquisition behind a background refresh queues separately,
        // so it keeps its own panel behaviour.
      }

      final samePriority = _pending.indexWhere(
        (job) =>
            job.request.coalesceKey == key && job.priority == request.priority,
      );
      if (samePriority >= 0) {
        return _pending[samePriority].completer.future;
      }
      final backgroundIndex = _pending.indexWhere(
        (job) => job.request.coalesceKey == key && !job.isUser,
      );
      if (request.priority == ScopeJobPriority.background) {
        final anyPending = _pending.any(
          (job) => job.request.coalesceKey == key,
        );
        if (anyPending) {
          return Future<ScopeJobResult>.value(
            const ScopeJobResult.rejected('Matching work is already queued.'),
          );
        }
      } else if (backgroundIndex >= 0) {
        // The user action supersedes the queued background refresh.
        final superseded = _pending.removeAt(backgroundIndex);
        _complete(
          superseded,
          const ScopeJobResult.rejected('Superseded by a user acquisition.'),
        );
      }
    }

    final job = _QueuedJob(request, this);
    _insert(job);
    AppLogger(agentName: 'ScopeQueue', toolName: 'enqueue').log(
      'Queued ${request.kind.name} "${request.label}" '
      '(priority=${request.priority.name}, pending=${_pending.length})',
    );
    _notify();
    _schedule();
    return job.completer.future;
  }

  /// Registers a long-running flow and returns its lease once the queue
  /// granted exclusive access.
  ///
  /// A session request waits until the active job and all queued user jobs
  /// have finished. While it owns the instrument, queued jobs follow
  /// [policy]: [ScopeSessionPolicy.preempt] calls [onRevoke] and waits for
  /// the release, [ScopeSessionPolicy.wait] keeps user jobs pending, and
  /// [ScopeSessionPolicy.reject] rejects them.
  Future<ScopeWorkSession> acquireSession({
    required ScopeSessionKind kind,
    required String label,
    ScopeSessionPolicy policy = ScopeSessionPolicy.wait,
    FutureOr<void> Function(ScopeWorkSession session)? onRevoke,
  }) {
    if (_disposed) {
      return Future<ScopeWorkSession>.value(
        ScopeWorkSession._released(kind, label, policy),
      );
    }
    assert(
      policy != ScopeSessionPolicy.preempt || onRevoke != null,
      'A preemptible session needs an onRevoke callback.',
    );
    final request = _SessionRequest(kind, label, policy, onRevoke);
    _sessionRequests.add(request);
    AppLogger(
      agentName: 'ScopeQueue',
      toolName: 'session',
    ).log('Requested ${kind.name} session "$label" (policy=${policy.name})');
    _notify();
    _schedule();
    return request.completer.future;
  }

  /// Cancels every pending job, optionally restricted to [kind].
  ///
  /// Returns the number of jobs that never started.
  int cancelPending({ScopeJobKind? kind}) {
    final removed = <_QueuedJob>[];
    for (final job in List<_QueuedJob>.of(_pending)) {
      if (kind != null && job.request.kind != kind) continue;
      _pending.remove(job);
      removed.add(job);
    }
    for (final job in removed) {
      if (!job.completer.isCompleted) {
        job.completer.complete(
          const ScopeJobResult.cancelled('Cancelled before it started.'),
        );
      }
    }
    if (removed.isNotEmpty) {
      AppLogger(
        agentName: 'ScopeQueue',
        toolName: 'cancel',
      ).log('Cancelled ${removed.length} queued job(s)');
      _notify();
      _schedule();
    }
    return removed.length;
  }

  /// Asks the running job to stop, optionally restricted to [kind].
  ///
  /// Returns whether a job was found. The job ends with
  /// [ScopeJobState.cancelled] once its runner observed the request.
  bool cancelActive({ScopeJobKind? kind}) {
    final job = _active;
    if (job == null) return false;
    if (kind != null && job.request.kind != kind) return false;
    if (job.cancelRequested) return true;
    job.cancelRequested = true;
    AppLogger(
      agentName: 'ScopeQueue',
      toolName: 'cancel',
    ).log('Cancellation requested for "${job.request.label}"');
    _notify();
    return true;
  }

  /// Asks one specific job to stop by its [ScopeWorkRequest.jobId].
  ///
  /// Pending jobs are removed immediately; a running job observes the
  /// cancellation through [ScopeJobContext.isCancelled]. Returns whether a
  /// matching job was found.
  bool cancelJob(String jobId) {
    final active = _active;
    if (active != null && active.request.jobId == jobId) {
      if (active.cancelRequested) return true;
      active.cancelRequested = true;
      AppLogger(
        agentName: 'ScopeQueue',
        toolName: 'cancel',
      ).log('Cancellation requested for "${active.request.label}"');
      _notify();
      return true;
    }
    final index = _pending.indexWhere((job) => job.request.jobId == jobId);
    if (index < 0) return false;
    final job = _pending.removeAt(index);
    _complete(
      job,
      const ScopeJobResult.cancelled('Cancelled before it started.'),
    );
    _schedule();
    return true;
  }

  /// Shuts the queue down. Pending jobs are completed as cancelled; the
  /// running job finishes on its own and its result is delivered to the
  /// caller that started it.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final job in _pending) {
      if (!job.completer.isCompleted) {
        job.completer.complete(
          const ScopeJobResult.cancelled('The worker queue was shut down.'),
        );
      }
    }
    _pending.clear();
    for (final request in _sessionRequests) {
      if (!request.completer.isCompleted) {
        request.completer.complete(
          ScopeWorkSession._released(
            request.kind,
            request.label,
            request.policy,
          ),
        );
      }
    }
    _sessionRequests.clear();
    _session = null;
    _listeners.clear();
  }

  void _insert(_QueuedJob job) {
    if (!job.isUser) {
      _pending.add(job);
      return;
    }
    final index = _pending.indexWhere((queued) => !queued.isUser);
    if (index < 0) {
      _pending.add(job);
    } else {
      _pending.insert(index, job);
    }
  }

  void _schedule() {
    if (_disposed || _pumpScheduled) return;
    _pumpScheduled = true;
    scheduleMicrotask(() {
      _pumpScheduled = false;
      _pump();
    });
  }

  void _pump() {
    if (_disposed || _active != null) return;

    final session = _session;
    if (session == null) {
      // Grant a waiting session when no user job is queued. Background work
      // must not starve a Data Logger or Bode start.
      final hasUserJob = _pending.any((job) => job.isUser);
      if (!hasUserJob && _sessionRequests.isNotEmpty) {
        _grantNextSession();
        return;
      }
      if (_pending.isNotEmpty) {
        _start(_pending.removeAt(0));
      }
      return;
    }

    if (_pending.isEmpty) return;
    // Jobs requested by the MCP server never wait for or preempt an exclusive
    // session; the caller gets a clear busy error instead.
    if (_pending.first.request.origin == ScopeJobOrigin.mcp) {
      final job = _pending.removeAt(0);
      _complete(job, ScopeJobResult.rejected('${session.label} is active.'));
      _schedule();
      return;
    }
    final job = _pending.first;
    switch (session.policy) {
      case ScopeSessionPolicy.reject:
        _pending.removeAt(0);
        _complete(job, ScopeJobResult.rejected('${session.label} is running.'));
        _schedule();
      case ScopeSessionPolicy.wait:
        if (job.isUser) return;
        _pending.removeAt(0);
        _complete(job, ScopeJobResult.rejected('${session.label} is active.'));
        _schedule();
      case ScopeSessionPolicy.preempt:
        if (!job.isUser) {
          _pending.removeAt(0);
          _complete(
            job,
            ScopeJobResult.rejected('${session.label} is active.'),
          );
          _schedule();
          return;
        }
        if (!session.revokeRequested) {
          session.revokeRequested = true;
          _notify();
          unawaited(_revokeSession(session));
        }
    }
  }

  Future<void> _revokeSession(ScopeWorkSession session) async {
    AppLogger(agentName: 'ScopeQueue', toolName: 'session').log(
      'Revoking ${session.kind.name} session "${session.label}" '
      'for a queued acquisition',
    );
    final onRevoke = session.onRevoke;
    if (onRevoke == null) {
      // A preemptible session without a stop callback would block the queue
      // forever. Release it so the acquisition can proceed.
      session.release();
      return;
    }
    try {
      await onRevoke(session);
    } catch (e) {
      AppLogger(
        agentName: 'ScopeQueue',
        toolName: 'session',
      ).error('Stopping the ${session.label} failed: $e');
      session.release();
    }
  }

  void _grantNextSession() {
    final request = _sessionRequests.removeAt(0);
    final session = ScopeWorkSession._(
      request.kind,
      request.label,
      request.policy,
      this,
      request.onRevoke,
    );
    _session = session;
    AppLogger(
      agentName: 'ScopeQueue',
      toolName: 'session',
    ).log('Granted ${request.kind.name} session "${request.label}"');
    _notify();
    if (!request.completer.isCompleted) {
      request.completer.complete(session);
    }
    _schedule();
  }

  void _releaseSession(ScopeWorkSession session) {
    if (!identical(_session, session)) return;
    _session = null;
    AppLogger(
      agentName: 'ScopeQueue',
      toolName: 'session',
    ).log('Released ${session.kind.name} session "${session.label}"');
    _notify();
    _schedule();
  }

  void _start(_QueuedJob job) {
    _active = job;
    AppLogger(
      agentName: 'ScopeQueue',
      toolName: 'job',
    ).log('Started ${job.request.kind.name} "${job.request.label}"');
    _notify();
    unawaited(_run(job));
  }

  Future<void> _run(_QueuedJob job) async {
    ScopeJobResult result;
    try {
      result = await job.request.run(job.context);
    } catch (e, stackTrace) {
      AppLogger(
        agentName: 'ScopeQueue',
        toolName: 'job',
      ).error('Job "${job.request.label}" failed: $e\n$stackTrace');
      result = ScopeJobResult.failed(e);
    }
    if (job.cancelRequested && result.state == ScopeJobState.completed) {
      result = const ScopeJobResult.cancelled();
    }
    _active = null;
    AppLogger(agentName: 'ScopeQueue', toolName: 'job').log(
      'Finished ${job.request.kind.name} "${job.request.label}" '
      '(${result.state.name})',
    );
    if (!job.completer.isCompleted) {
      job.completer.complete(result);
    }
    _notify();
    _schedule();
  }

  void _complete(_QueuedJob job, ScopeJobResult result) {
    if (job.completer.isCompleted) return;
    AppLogger(agentName: 'ScopeQueue', toolName: 'job').log(
      'Rejected ${job.request.kind.name} "${job.request.label}" '
      '(${result.message ?? result.state.name})',
    );
    job.completer.complete(result);
    _notify();
  }

  void _reportProgress(ScopeJobContext context, ScopeJobProgress progress) {
    if (!identical(_active, context._job)) return;
    context._job.progress = progress;
    _notify();
  }

  void _notify() {
    for (final listener in List<void Function()>.of(_listeners)) {
      try {
        listener();
      } catch (e) {
        AppLogger(
          agentName: 'ScopeQueue',
          toolName: 'notify',
        ).error('Queue listener failed: $e');
      }
    }
  }
}

class _QueuedJob {
  _QueuedJob(this.request, this._queue) : priority = request.priority;

  final ScopeWorkRequest request;
  final ScopeWorkerQueue _queue;
  final Completer<ScopeJobResult> completer = Completer<ScopeJobResult>();
  late final ScopeJobContext context = ScopeJobContext._(_queue, this);

  ScopeJobPriority priority;
  ScopeJobProgress? progress;
  bool cancelRequested = false;

  bool get isUser => priority == ScopeJobPriority.user;
}

class _SessionRequest {
  _SessionRequest(this.kind, this.label, this.policy, this.onRevoke);

  final ScopeSessionKind kind;
  final String label;
  final ScopeSessionPolicy policy;
  final FutureOr<void> Function(ScopeWorkSession session)? onRevoke;
  final Completer<ScopeWorkSession> completer = Completer<ScopeWorkSession>();
}
