part of 'home_page.dart';

// Instrument leases for the acquisition worker queue. The helpers bridge the
// long-running flows (Data Logger, Bode, macro playback/debug, timelapse) to
// the ScopeWorkerQueue, which keeps their SCPI sequences apart from the
// waveform, digital and screenshot acquisitions.

extension _HomeWorkerQueue on _OsciHomePageState {
  void _onWorkerQueueChanged() {
    if (mounted) _setState(() {});
  }

  /// Tells the user why a newly requested long-running flow has to wait.
  ///
  /// Called before a session request that carries a user action; silent
  /// background synchronisation does not use it. [ownSessionKind] suppresses
  /// the message when the active session belongs to the same flow (for
  /// example a restart while the previous lease is still being released).
  void _explainWorkWait(String label, {ScopeSessionKind? ownSessionKind}) {
    if (!mounted) return;
    final status = _scopeWorkerQueue.status;
    if (status.sessionLabel != null && status.sessionKind != ownSessionKind) {
      _showInfoSnackBar('$label waits until the ${status.sessionLabel} ends.');
    } else if (status.activeLabel != null) {
      _showInfoSnackBar('$label waits for the running capture to finish.');
    }
  }

  // ---------------------------------------------------------------------------
  // Data Logger
  // ---------------------------------------------------------------------------

  /// Acquires the exclusive instrument lease before the Data Logger sends
  /// its first sample.
  ///
  /// Called from the panel's `beforeStart` hook, so the session exists before
  /// the periodic sampling begins. When the session is granted while the
  /// recorder is no longer running (the user stopped it during the wait), the
  /// lease is released immediately.
  Future<void> _ensureDataLoggerWorkSession() async {
    if (_dataLoggerWorkLease != null) return;
    _explainWorkWait(
      'The Data Logger',
      ownSessionKind: ScopeSessionKind.dataLogger,
    );
    final lease = await _scopeWorkerQueue.acquireSession(
      kind: ScopeSessionKind.dataLogger,
      label: 'Data Logger',
      policy: ScopeSessionPolicy.preempt,
      onRevoke: (session) async {
        if (identical(_dataLoggerWorkLease, session)) {
          _dataLoggerWorkLease = null;
        }
        _dataLoggerSession.stop();
        final service = _dataLoggerSession.service;
        if (service != null) await service.waitForIdle();
        session.release();
      },
    );
    if (lease.isReleased || !_dataLoggerSession.isRunning) {
      lease.release();
      return;
    }
    final racing = _dataLoggerWorkLease;
    if (racing != null && !racing.isReleased) {
      lease.release();
      return;
    }
    _dataLoggerWorkLease = lease;
  }

  /// Releases the Data Logger lease once the running sample (if any) has
  /// finished.
  Future<void> _releaseDataLoggerWorkSession() async {
    final lease = _dataLoggerWorkLease;
    if (lease == null) return;
    _dataLoggerWorkLease = null;
    try {
      final service = _dataLoggerSession.service;
      if (service != null) await service.waitForIdle();
    } finally {
      lease.release();
    }
  }

  // ---------------------------------------------------------------------------
  // Bode sweep
  // ---------------------------------------------------------------------------

  /// Acquires the exclusive instrument lease before a Bode sweep starts.
  Future<void> _ensureBodeWorkSession() async {
    if (_bodeWorkLease != null) return;
    _explainWorkWait('The Bode sweep', ownSessionKind: ScopeSessionKind.bode);
    _bodeWorkRequested = true;
    final lease = await _scopeWorkerQueue.acquireSession(
      kind: ScopeSessionKind.bode,
      label: 'Bode sweep',
      policy: ScopeSessionPolicy.preempt,
      onRevoke: (session) async {
        _bodeWorkRequested = false;
        if (identical(_bodeWorkLease, session)) {
          _bodeWorkLease = null;
        }
        _bodeSessionController.stop();
        final service = _bodeSessionController.service;
        if (service != null) await _awaitBodeIdle(service);
        session.release();
      },
    );
    if (lease.isReleased || !_bodeWorkRequested) {
      lease.release();
      return;
    }
    final racing = _bodeWorkLease;
    if (racing != null && !racing.isReleased) {
      lease.release();
      return;
    }
    _bodeWorkLease = lease;
  }

  /// Releases the Bode lease once the sweep loop has actually stopped.
  Future<void> _releaseBodeWorkSession() async {
    _bodeWorkRequested = false;
    final lease = _bodeWorkLease;
    if (lease == null) return;
    _bodeWorkLease = null;
    try {
      final service = _bodeSessionController.service;
      if (service != null) await _awaitBodeIdle(service);
    } finally {
      lease.release();
    }
  }

  /// Completes when [service] is no longer running.
  ///
  /// The panel's `onRunningChanged` callback fires when the sweep loop ends;
  /// `stop()` only requests cancellation, so an acquisition must wait for
  /// the loop to leave the instrument alone.
  Future<void> _awaitBodeIdle(BodePlotService service) {
    if (!service.isRunning) return Future<void>.value();
    final completer = Completer<void>();
    void listener() {
      if (service.isRunning) return;
      service.removeListener(listener);
      if (!completer.isCompleted) completer.complete();
    }

    service.addListener(listener);
    if (!service.isRunning) listener();
    return completer.future;
  }

  // ---------------------------------------------------------------------------
  // Macro playback and debug sessions
  // ---------------------------------------------------------------------------

  /// Acquires the exclusive instrument lease for a macro run.
  ///
  /// Macro playback and debug sessions use [ScopeSessionPolicy.wait]: a
  /// queued acquisition waits until the macro ends instead of stopping it.
  /// The queue grants the lease only after a running acquisition has
  /// finished, so the macro's first command never interleaves with a
  /// waveform or digital transfer.
  Future<ScopeWorkSession> _ensureMacroWorkSession(
    ScopeSessionKind kind,
    String label,
  ) async {
    final existing = _macroWorkLease;
    if (existing != null && !existing.isReleased) return existing;
    final lease = await _scopeWorkerQueue.acquireSession(
      kind: kind,
      label: label,
      policy: ScopeSessionPolicy.wait,
    );
    final wanted =
        _isMacroPlaying ||
        _macroDebugController.hasSession ||
        (kind == ScopeSessionKind.macroDebug && _macroDebugActionPending);
    if (!wanted || lease.isReleased) {
      lease.release();
      return lease;
    }
    final racing = _macroWorkLease;
    if (racing != null && !racing.isReleased) {
      lease.release();
      return racing;
    }
    _macroWorkLease = lease;
    return lease;
  }

  void _releaseMacroWorkSession() {
    final lease = _macroWorkLease;
    if (lease == null) return;
    _macroWorkLease = null;
    lease.release();
  }

  /// Keeps the macro lease in sync with the step-by-step debug session.
  void _syncMacroDebugWorkSession() {
    final hasSession = _macroDebugController.hasSession;
    if (!hasSession && !_isMacroPlaying) {
      if (_macroDebugActionPending) return;
      _releaseMacroWorkSession();
      return;
    }
    if (hasSession &&
        !_isMacroPlaying &&
        _macroWorkLease == null &&
        !_macroDebugActionPending) {
      unawaited(
        _ensureMacroWorkSession(
          ScopeSessionKind.macroDebug,
          'Macro debug session',
        ),
      );
    }
  }

  /// Runs one debug action after the macro has exclusive instrument access.
  Future<void> _runMacroDebugAction(FutureOr<void> Function() action) async {
    if (_macroDebugActionPending || _isMacroPlaying) return;
    _macroDebugActionPending = true;
    try {
      _explainWorkWait(
        'The macro debug session',
        ownSessionKind: ScopeSessionKind.macroDebug,
      );
      final lease = await _ensureMacroWorkSession(
        ScopeSessionKind.macroDebug,
        'Macro debug session',
      );
      // The action was cancelled or the queue shut down while it waited for
      // the instrument.
      if (lease.isReleased) return;
      await action();
    } catch (e) {
      AppLogger().error('Macro debug action failed: $e');
    } finally {
      _macroDebugActionPending = false;
      if (!_macroDebugController.hasSession && !_isMacroPlaying) {
        _releaseMacroWorkSession();
      }
    }
  }

  /// Play button of the macro editor's debug bar.
  ///
  /// A paused session continues from its breakpoint; otherwise a fresh run
  /// starts from the beginning.
  Future<void> _onMacroDebugPlay() async {
    final controller = _macroDebugController;
    if (controller.hasSession && controller.isPaused) {
      controller.onContinue();
      return;
    }
    await controller.runFromEditor();
  }

  // ---------------------------------------------------------------------------
  // Queue controls
  // ---------------------------------------------------------------------------

  /// Cancels every acquisition that is still waiting for the instrument.
  void _cancelQueuedAcquisitions() {
    final cancelled = _scopeWorkerQueue.cancelPending();
    if (cancelled == 0) return;
    _showInfoSnackBar(
      cancelled == 1
          ? 'Queued acquisition cancelled.'
          : '$cancelled queued acquisitions cancelled.',
    );
  }
}
