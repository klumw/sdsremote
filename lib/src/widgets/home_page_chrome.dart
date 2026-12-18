part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeChrome on _OsciHomePageState {
  Widget _buildMainContent() {
    // A full-memory transfer replaces the regular view while it runs: the
    // previous capture has been cleared and the transfer can take several
    // seconds, so the progress and the Cancel button need the center stage.
    final transfer = _waveformTransferProgress;
    if (transfer != null) return _buildFullMemoryTransferView(transfer);
    if (_activePanel != ActivePanel.none) {
      return switch (_activePanel) {
        ActivePanel.help => _buildHelpWindow(),
        ActivePanel.chat => _buildChatWindow(),
        ActivePanel.profiles => _buildProfilesWindow(),
        ActivePanel.dataLogger => _buildDataLoggerWindow(),
        ActivePanel.macroRecorder => _buildMacroRecorderWindow(),
        ActivePanel.bode => _buildBodePlotWindow(),
        _ => const SizedBox.shrink(),
      };
    }
    if (_digitalAcquired) return _buildDigitalView();
    if (_waveformAcquired) return _buildWaveformAnalysisView();
    if (_screenshot != null) return _buildPhysicalPanel();
    return _buildWelcomeScreen();
  }

  /// Progress panel of a running full-memory waveform transfer.
  ///
  /// [transfer] reports the transferred payload bytes across all channels.
  /// `DAT2` sends one byte per sample, so the byte count equals the point
  /// count and can be shown directly.
  Widget _buildFullMemoryTransferView(
    ({int done, int total, DateTime startedAt, bool cancelled}) transfer,
  ) {
    final total = transfer.total;
    final done = transfer.done;
    final double? progress = total > 0 ? (done / total).clamp(0.0, 1.0) : null;
    final elapsed = DateTime.now().difference(transfer.startedAt);
    String? remaining;
    if (done > 0 && total > done && elapsed.inMilliseconds > 0) {
      final bytesPerSecond = done / (elapsed.inMilliseconds / 1000.0);
      if (bytesPerSecond > 0) {
        final seconds = ((total - done) / bytesPerSecond).round().clamp(
          0,
          3600,
        );
        remaining = 'About $seconds s remaining';
      }
    }
    final percent = progress == null ? null : (progress * 100).round();
    return Padding(
      padding: const EdgeInsets.all(24),
      child: SectionFrame(
        title: 'Full memory acquisition',
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const AnimatedSyncIcon(size: 22, color: Colors.amberAccent),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text(
                        'Reading the complete acquisition memory',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (percent != null)
                      Text(
                        '$percent %',
                        style: const TextStyle(
                          color: Colors.amberAccent,
                          fontSize: 14,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress,
                    minHeight: 8,
                    backgroundColor: const Color(0xFF172A45),
                    color: Colors.amberAccent,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        total > 0
                            ? '${_formatPointCount(done)} of '
                                  '${_formatPointCount(total)} points'
                            : 'Waiting for the transfer setup...',
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 12,
                        ),
                      ),
                    ),
                    if (remaining != null)
                      Text(
                        remaining,
                        style: const TextStyle(
                          color: Colors.white54,
                          fontSize: 12,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 18),
                Align(
                  alignment: Alignment.centerRight,
                  child: OutlinedButton.icon(
                    key: const ValueKey('full-memory-cancel'),
                    onPressed: transfer.cancelled
                        ? null
                        : _cancelWaveformTransfer,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.amberAccent,
                      disabledForegroundColor: Colors.white38,
                      side: BorderSide(
                        color: transfer.cancelled
                            ? const Color(0xFF475569)
                            : Colors.amberAccent,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(6),
                      ),
                    ),
                    icon: transfer.cancelled
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.stop_circle_outlined, size: 18),
                    label: Text(
                      transfer.cancelled ? 'Cancelling...' : 'Cancel',
                    ),
                  ),
                ),
                if (transfer.cancelled) ...[
                  const SizedBox(height: 8),
                  const Text(
                    'Stopping the transfer and restoring the trigger mode.',
                    style: TextStyle(color: Colors.white38, fontSize: 11),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Formats a point count for the transfer progress, e.g. `14.0 Mpts`.
  String _formatPointCount(int points) {
    if (points >= 1000000) {
      return '${(points / 1000000).toStringAsFixed(2)} Mpts';
    }
    if (points >= 1000) {
      return '${(points / 1000).toStringAsFixed(1)} kpts';
    }
    return '$points pts';
  }

  Widget _buildTopBar() {
    return HomePageTopBar(
      voiceStatus: _voiceInputService.status,
      activePanel: _activePanel,
      hasScreenshot: _screenshot != null,
      waveformAcquired: _waveformAcquired,
      digitalAcquired: _digitalAcquired,
      isAcquiringDigital: _digitalController.isAcquiringDigital,
      digitalAnalogOnly: _numChannels < 4,
      digitalAvailable: _digitalSupported != false,
      isOnline: _isOnline,
      isAcquiring: _isAcquiring,
      isAcquiringWaveform: _isAcquiringWaveform,
      isMacroPlaying: _isMacroPlaying,
      isMacroRecording: _isMacroRecording,
      isAiEnabled: _isAiEnabled,
      signalGenerator: _signalGenerator,
      signalGeneratorDetected: _sigGenDetected,
      hasUnreadUpdate: _hasUnreadUpdate,
      canSave:
          _canSaveStandard ||
          _canSaveDataLoggerReport ||
          _canSaveBodeReport ||
          _canSaveDigitalReport,
      canExportWaveform: _canExportWaveform,
      labNoteHasText: _labNoteText.trim().isNotEmpty,
      labNoteUnsaved: _hasUnsavedLabNote,
      loggerIcon: _buildDlButtonIcon(),
      onAcquireScreenshot: _acquireScreenshot,
      onAcquireWaveform: _acquireWaveform,
      onAcquireDigital: () => unawaited(_acquireDigital()),
      onTogglePanel: _togglePanel,
      onShowNews: _showNewsDialog,
      onOpenSettings: () => _showConfigDialog(context),
      onOpenScpiConsole: () => unawaited(_openScpiConsole()),
      onOpenLabNotes: () => unawaited(_openLabNotes()),
      onToggleLabNoteMicrophone: () => unawaited(_toggleLabNoteDictation()),
      onSave: _saveCurrentView,
      onShowExport: _showWaveformExportDialog,
    );
  }

  Widget _buildStatusBar() {
    return HomePageStatusBar(
      isUsb: _isUsb,
      ipAddress: _ipAddress,
      isOnline: _isOnline,
      signalGeneratorDetected: _sigGenDetected,
      signalGeneratorModel: _sigGenService?.deviceInfo?.modelName ?? 'JDS6600',
      tokenCount: widget.debugMode
          ? TokenUsageTracker.instance.totalTokens.value
          : null,
      promptTokens: widget.debugMode
          ? TokenUsageTracker.instance.promptTokens.value
          : null,
      cachedTokens: widget.debugMode
          ? TokenUsageTracker.instance.cachedPromptTokens.value
          : null,
      cacheWriteTokens: widget.debugMode
          ? TokenUsageTracker.instance.cacheWritePromptTokens.value
          : null,
      queueStatus: _scopeWorkerQueue.status,
      onCancelQueuedWork: _cancelQueuedAcquisitions,
    );
  }

  void _togglePanel(ActivePanel panel) {
    _dismissTimelapsePlayback();
    // Switching between top-bar panels always ends an assistant microphone
    // session; the microphone starts switched off when the next panel opens.
    unawaited(_voiceInputService.stop());
    final previousActivePanel = _activePanel;
    final bool wasOnControlPanel =
        _activePanel == ActivePanel.none &&
        !_waveformAcquired &&
        !_digitalAcquired;
    // Leaving the Control Panel stops its periodic screen capture and the
    // live screen stream. A running live screen is remembered and restored
    // when the Control Panel is shown again.
    if (panel != ActivePanel.none) {
      if (wasOnControlPanel && _vncLive) {
        _restoreLiveOnPanelReturn = true;
      }
      _stopAutoCapture();
      _stopVncLive(fetchScreen: false, restoreAutoCapture: false);
      _clearVncAvailability();
    }
    // Stop the Data Logger immediately when switching away from it
    if (_activePanel == ActivePanel.dataLogger &&
        panel != ActivePanel.dataLogger) {
      _stopDataLoggerIfRunning();
      _stopBodeIfRunning();
    }
    // Stop a running Bode sweep when leaving its panel.
    if (_activePanel == ActivePanel.bode && panel != ActivePanel.bode) {
      _stopBodeIfRunning();
    }
    // A debug session keeps an instrument connection open; stop it when
    // leaving the macro recorder.
    if (_activePanel == ActivePanel.macroRecorder &&
        panel != ActivePanel.macroRecorder) {
      unawaited(_macroDebugController.stop());
    }
    _setState(() {
      if (_activePanel == panel) {
        // Toggle off: go back to previous
        _activePanel = _previousPanel;
        _previousPanel = ActivePanel.none;
      } else {
        // Toggle on: store current as previous and set new
        _previousPanel = _activePanel;
        _activePanel = panel;
      }

      // Remember exactly which macro view (player or editor) was visible
      // when the macro panel was left.
      if (previousActivePanel == ActivePanel.macroRecorder &&
          _activePanel != ActivePanel.macroRecorder) {
        _lastMacroPanelWasEditor = _showMacroEditor;
      }

      // Special logic for profiles
      if (_activePanel == ActivePanel.profiles) {
        _loadProfileFiles();
      }

      // Special logic for macro recorder
      if (_activePanel == ActivePanel.macroRecorder) {
        // Restore the view the user left.
        _showMacroEditor = _lastMacroPanelWasEditor;
        _loadMacroFiles();
      }
    });

    // Back on the Control Panel: re-check the VNC server and restore the
    // live screen when it was active before switching away.
    if (_activePanel == ActivePanel.none &&
        !_waveformAcquired &&
        !_digitalAcquired) {
      unawaited(_refreshVncAndRestoreLive());
    }
  }

  void _showErrorSnackBar(
    String message, {
    Duration duration = const Duration(seconds: 5),
  }) {
    // Every error that is shown to the user must also be in the log at ERROR
    // level, even when the widget is no longer mounted.
    AppLogger().error('UI error: $message');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: Colors.red,
        duration: duration,
      ),
    );
  }

  void _showInfoSnackBar(
    String message, {
    Duration duration = const Duration(seconds: 3),
    Color? backgroundColor,
  }) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        duration: duration,
        backgroundColor: backgroundColor,
      ),
    );
  }
}
