part of 'home_page.dart';

// Digital (MSO) view and its device commands. Kept in a separate part so the
// waveform view does not grow another acquisition-specific branch.

/// Maximum number of user-placed digital time markers.
const int _maxDigitalMarkers = 4;

/// 1-2-5 timebase sequence from 1 ns/div to 100 s/div.
const List<double> _digitalTimebaseSteps = <double>[
  1e-9,
  2e-9,
  5e-9,
  10e-9,
  20e-9,
  50e-9,
  100e-9,
  200e-9,
  500e-9,
  1e-6,
  2e-6,
  5e-6,
  10e-6,
  20e-6,
  50e-6,
  100e-6,
  200e-6,
  500e-6,
  1e-3,
  2e-3,
  5e-3,
  10e-3,
  20e-3,
  50e-3,
  100e-3,
  200e-3,
  500e-3,
  1.0,
  2.0,
  5.0,
  10.0,
  20.0,
  50.0,
  100.0,
];

extension _HomeDigitalView on _OsciHomePageState {
  /// Number of analog channels of the connected instrument (2 or 4).
  int get _analogChannelCount =>
      _numChannels < 0 ? 0 : (_numChannels > 4 ? 4 : _numChannels);

  bool get _canControlDigital =>
      _isOnline && !_isMacroPlaying && !_digitalController.isAcquiringDigital;

  bool get _canSelectDigitalChannels => _canControlDigital;

  bool get _canChangeDigitalThresholds =>
      _canControlDigital && _digitalController.digitalEnabled;

  Future<ScopeJobResult> _acquireDigital({bool background = false}) async {
    _exitHistoryPlayback(restoreLive: false);
    _dismissTimelapsePlayback();
    final result = await _acquisitionOrchestrator.acquireDigital(
      background: background,
    );
    if (!mounted) return result;
    _refreshDigitalProtocolView();
    return result;
  }

  Widget _buildDigitalView() {
    final controller = _digitalController;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildDigitalHeader(),
          const SizedBox(height: 12),
          Expanded(
            child: Stack(
              // The section legend sits outside the frame's top edge.
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: SectionFrame(
                    title: 'Signals',
                    child: RepaintBoundary(
                      key: _digitalChartKey,
                      child: DigitalChart(
                        traces: controller.traces,
                        channelVisible: controller.channelVisible,
                        channelOffsets: controller.channelOffsets,
                        timebase: controller.timebase,
                        tdDiv: controller.tdDiv,
                        trdl: controller.trdl,
                        zoom: _zoomState,
                        display: controller.display,
                        digitalEnabled: controller.digitalEnabled,
                        markers: _digitalMarkers,
                        markerLabels: _digitalMarkerLabels,
                        markerDistanceFraction: _digitalMarkerDistanceFraction,
                        channelLabels: _digitalChannelLabels,
                        decodeResult: controller.activeProtocolDecode,
                        decodeHighlightIndices:
                            _digitalDecodeSearch?.indices.toSet() ??
                            const <int>{},
                        onMarkerMoved: _moveDigitalMarker,
                        onMarkerDeleted: _deleteDigitalMarker,
                        onMarkerDistanceMoved:
                            _setDigitalMarkerDistanceFraction,
                        onMarkerLabelChanged: _setDigitalMarkerLabel,
                        onChannelLabelChanged: _setDigitalChannelLabel,
                        onZoomChanged: _onZoomFactorChanged,
                        onPanXChanged: _onPanXChanged,
                        onChannelRowChanged: _setDigitalChannelRow,
                        analogChannelCount: _analogChannelCount,
                        analogTraces: controller.analogTraces,
                        analogLogicTraces: controller.analogLogicTraces,
                        analogChannelVisible: controller.analogChannelVisible,
                        analogChannelOffsets: controller.analogChannelOffsets,
                        showDigitalLanes: controller.digitalChannelsAvailable,
                        onAnalogChannelRowChanged: _setAnalogChannelRow,
                      ),
                    ),
                  ),
                ),
                if (controller.allChannelsHidden &&
                    controller.allAnalogChannelsHidden &&
                    !controller.isAcquiringDigital)
                  _buildDigitalOverlayCard(
                    title: 'All channels are hidden',
                    message: controller.digitalChannelsAvailable
                        ? 'Switch on at least one channel in the Analog or '
                              'Digital Channels group.'
                        : 'Switch on at least one channel in the Analog '
                              'Channels group.',
                  ),
                if ((!controller.allChannelsHidden ||
                        !controller.allAnalogChannelsHidden) &&
                    !controller.hasAnyTrace &&
                    !controller.hasAnyAnalogTrace &&
                    !controller.isAcquiringDigital)
                  _buildDigitalOverlayCard(
                    title: 'No channel data received',
                    message:
                        'Check the probes and the channel settings, '
                        'then refresh.',
                    action: FilledButton(
                      onPressed: () => unawaited(_acquireDigital()),
                      child: const Text('Refresh'),
                    ),
                  ),
                if (controller.isAcquiringDigital)
                  _buildDigitalLoadingOverlay(),
                if (controller.lastError != null &&
                    !controller.isAcquiringDigital)
                  _buildDigitalErrorCard(controller.lastError!),
              ],
            ),
          ),
          if (_zoomState.zoomFactor > 1.0) ...[
            const SizedBox(height: 8),
            _buildHorizontalPanSlider(),
          ],
        ],
      ),
    );
  }

  Widget _buildDigitalHeader() {
    final controller = _digitalController;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          children: [
            const Icon(Icons.stairs, size: 20, color: Colors.white70),
            const SizedBox(width: 8),
            Text(
              controller.digitalChannelsAvailable
                  ? 'Digital Channels'
                  : 'Digital Panel',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (controller.digitalChannelsAvailable) ...[
                      _digitalStatusChip(
                        controller.digitalEnabled
                            ? 'Digital ON'
                            : 'Digital OFF',
                        color: controller.digitalEnabled
                            ? Colors.greenAccent
                            : Colors.white54,
                        tooltip: 'Digital state',
                      ),
                      const SizedBox(width: 8),
                    ],
                    _digitalStatusChip(
                      _formatDigitalRate(controller.sampleRate),
                      tooltip: 'Scope sample rate',
                    ),
                    const SizedBox(width: 8),
                    _digitalStatusChip(
                      _formatDigitalPoints(controller.recordPoints),
                      tooltip: 'Record',
                    ),
                    if (controller.transferredPoints !=
                        controller.recordPoints) ...[
                      const SizedBox(width: 8),
                      _digitalStatusChip(
                        _formatDigitalPoints(controller.transferredPoints),
                        tooltip: 'Transferred',
                      ),
                    ],
                    const SizedBox(width: 8),
                    _digitalStatusChip(
                      _formatDigitalTimebase(controller.tdDiv),
                      tooltip: 'Time base',
                    ),
                    const SizedBox(width: 8),
                    _digitalStatusChip(
                      _formatDigitalClock(controller.acquiredAt),
                      tooltip: 'Acquired',
                    ),
                    if (controller.activeProtocolDecode != null) ...[
                      const SizedBox(width: 8),
                      _digitalStatusChip(
                        _formatDigitalDecodeChip(
                          controller.activeProtocolDecode!,
                        ),
                        color: Colors.greenAccent,
                        tooltip: _digitalDecodeTooltip(
                          controller.activeProtocolDecode!,
                          controller.protocolDetection,
                        ),
                      ),
                    ],
                    // The action buttons follow the decode chip so they stay
                    // next to the protocol information while it is visible.
                    const SizedBox(width: 12),
                    _buildDigitalMarkerButton(),
                    const SizedBox(width: 10),
                    _buildDigitalPositionResetButton(),
                    const SizedBox(width: 12),
                    _buildDigitalRefreshButton(),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            _buildDigitalAiButton(),
          ],
        ),
        if (controller.isAcquiringDigital) ...[
          const SizedBox(height: 6),
          LinearProgressIndicator(
            value: controller.progressTotal > 0
                ? controller.progressDone / controller.progressTotal
                : null,
            minHeight: 2,
          ),
        ],
      ],
    );
  }

  /// AI assistant button of the Digital Panel.
  ///
  /// Uses the same frame colors and unavailable states as the Control Panel
  /// assistant button: translucent black background, cyan border while the
  /// assistant is available and a dimmed border before the AI is configured.
  Widget _buildDigitalAiButton() {
    final controller = _digitalPanelChatController;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final configured =
            _aiSettings?.isConfigured == true && controller.isAvailable;
        final open = controller.isOpen;
        return AiAssistantButton(
          buttonKey: const ValueKey('digital-ai-button'),
          tooltip: configured
              ? (open
                    ? 'Collapse AI Digital Assistant'
                    : 'AI Digital Assistant')
              : 'Configure AI settings first',
          enabled: configured,
          open: open,
          onPressed: configured ? controller.toggleOpen : null,
        );
      },
    );
  }

  Widget _buildDigitalMarkerButton() {
    final bool canAdd = _digitalMarkers.length < _maxDigitalMarkers;
    return Tooltip(
      message: canAdd
          ? 'Add time marker'
          : 'Maximum of $_maxDigitalMarkers markers reached',
      child: TextButton.icon(
        key: const ValueKey('digital-header-add-marker'),
        onPressed: canAdd ? _addDigitalMarker : null,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: Colors.white70,
          backgroundColor: const Color(0xFF172A45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Colors.white24, width: 0.8),
          ),
        ),
        icon: const Icon(Icons.bookmark_add, size: 14),
        label: const Text('Add marker', style: TextStyle(fontSize: 10)),
      ),
    );
  }

  /// Whether the Reset button has anything to clear.
  bool get _hasDigitalResetTarget =>
      _digitalController.hasCustomOffsets ||
      _digitalController.hasCustomAnalogOffsets ||
      _digitalController.hasHiddenAnalogChannels ||
      _digitalController.hasSelection ||
      _digitalMarkers.isNotEmpty ||
      _digitalChannelLabels.any((label) => label != null && label.isNotEmpty);

  Widget _buildDigitalPositionResetButton() {
    return Tooltip(
      message: 'Reset digital view',
      child: TextButton.icon(
        key: const ValueKey('digital-header-reset'),
        onPressed: _hasDigitalResetTarget ? _resetDigitalView : null,
        style: TextButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 40),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          foregroundColor: Colors.white70,
          backgroundColor: const Color(0xFF172A45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
            side: const BorderSide(color: Colors.white24, width: 0.8),
          ),
        ),
        icon: const Icon(Icons.restart_alt, size: 14),
        label: const Text('Reset', style: TextStyle(fontSize: 10)),
      ),
    );
  }

  Widget _buildDigitalRefreshButton() {
    final controller = _digitalController;
    final bool anyAnalogVisible = [
      for (var channel = 0; channel < _analogChannelCount; channel++)
        channel < controller.analogChannelVisible.length &&
            controller.analogChannelVisible[channel],
    ].any((visible) => visible);
    // Refresh is possible as soon as one analog or digital channel is
    // visible; the analog lanes do not need the digital mode. On a
    // two-channel instrument the hidden digital selection does not count.
    final bool anyDigitalVisible =
        controller.digitalChannelsAvailable && controller.hasSelection;
    final enabled =
        _isOnline &&
        !_isMacroPlaying &&
        !controller.isAcquiringDigital &&
        (anyDigitalVisible || anyAnalogVisible);
    return FilledButton.icon(
      key: const ValueKey('digital-acquire'),
      onPressed: enabled ? () => unawaited(_acquireDigital()) : null,
      icon: controller.isAcquiringDigital
          ? const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.refresh, size: 18),
      label: Text(
        controller.isAcquiringDigital
            ? 'Reading ${controller.progressDone}/'
                  '${controller.progressTotal}'
            : 'Refresh',
      ),
    );
  }

  Widget _digitalStatusChip(String label, {Color? color, String? tooltip}) {
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white24, width: 0.8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color ?? Colors.white70,
          fontSize: 10,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
    return tooltip == null ? chip : Tooltip(message: tooltip, child: chip);
  }

  Widget _buildDigitalOverlayCard({
    required String title,
    required String message,
    Widget? action,
  }) {
    return Center(
      child: Container(
        constraints: const BoxConstraints(maxWidth: 360),
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: const Color(0xFF10233D),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white60, fontSize: 11),
            ),
            if (action != null) ...[const SizedBox(height: 12), action],
          ],
        ),
      ),
    );
  }

  Widget _buildDigitalLoadingOverlay() {
    final controller = _digitalController;
    return Container(
      color: Colors.black.withAlpha(90),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(strokeWidth: 2),
            const SizedBox(height: 12),
            Text(
              'Reading ${controller.progressDone}/${controller.progressTotal}',
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDigitalErrorCard(String message) {
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: Colors.red.withAlpha(40),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: Colors.redAccent, width: 0.8),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, color: Colors.redAccent, size: 16),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                message,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _setDigitalEnabled(bool enabled) async {
    if (!_canControlDigital) return;
    if (!await _sendCommand('DI:SW ${enabled ? 'ON' : 'OFF'}')) return;
    await _readDigitalDeviceState();
    if (enabled) {
      // Channels selected while digital mode was off were not written to the
      // scope yet. Enable their display before reading them.
      for (final channel in _digitalController.selectedChannels) {
        await _sendCommand('D$channel:TRA ON');
      }
      await _acquireDigital();
    }
  }

  Future<void> _setDigitalChannelVisible(int channel, bool visible) async {
    if (!_canSelectDigitalChannels) return;
    // The local selection is the source of truth for the app view. It is
    // updated immediately and survives view changes.
    _setState(() => _digitalController.setChannelVisible(channel, visible));
    unawaited(_persistDigitalChannelVisibility());
    // While digital mode is off, only the local selection changes; the scope
    // is updated and the channel is read once digital mode is enabled.
    if (!_digitalController.digitalEnabled) return;
    if (!await _sendCommand('D$channel:TRA ${visible ? 'ON' : 'OFF'}')) {
      _setState(() => _digitalController.setChannelVisible(channel, !visible));
      unawaited(_persistDigitalChannelVisibility());
      return;
    }
    if (visible) {
      await _acquisitionOrchestrator.acquireDigitalChannels([channel]);
      if (mounted) _refreshDigitalProtocolView();
    }
  }

  Future<void> _setDigitalChannelGroupVisible(
    int first,
    int last,
    bool visible,
  ) async {
    if (!_canSelectDigitalChannels) return;
    final previous = List<bool>.of(_digitalController.channelVisible);
    _setState(
      () => _digitalController.setChannelRangeVisible(first, last, visible),
    );
    unawaited(_persistDigitalChannelVisibility());
    if (!_digitalController.digitalEnabled) return;
    var ok = true;
    for (var channel = first; channel <= last; channel++) {
      if (!await _sendCommand('D$channel:TRA ${visible ? 'ON' : 'OFF'}')) {
        ok = false;
        break;
      }
    }
    if (!ok) {
      _setState(() {
        for (var channel = first; channel <= last; channel++) {
          _digitalController.setChannelVisible(channel, previous[channel]);
        }
      });
      unawaited(_persistDigitalChannelVisibility());
      return;
    }
    if (visible) {
      await _acquisitionOrchestrator.acquireDigitalChannels([
        for (var channel = first; channel <= last; channel++) channel,
      ]);
      if (mounted) _refreshDigitalProtocolView();
    }
  }

  /// Steps the scope timebase through the 1-2-5 sequence and refreshes the
  /// digital record.
  Future<void> _stepDigitalTimebase(int direction) async {
    if (!_canControlDigital) return;
    final double current = _digitalController.tdDiv;
    if (current <= 0) return;
    var index = _digitalTimebaseSteps.indexWhere(
      (value) => (value - current).abs() <= current * 0.01,
    );
    if (index < 0) {
      // A readback that is not exactly on the sequence: start at the next
      // step that is not smaller than the current value.
      index = _digitalTimebaseSteps.indexWhere((value) => value >= current);
      if (index < 0) index = _digitalTimebaseSteps.length - 1;
      if (direction < 0 && _digitalTimebaseSteps[index] > current) {
        index = (index - 1).clamp(0, _digitalTimebaseSteps.length - 1);
      }
    } else {
      index = (index + direction).clamp(0, _digitalTimebaseSteps.length - 1);
    }
    final double next = _digitalTimebaseSteps[index];
    if ((next - current).abs() <= current * 1e-6) return;
    final String value = next.toStringAsExponential(2).toUpperCase();
    if (!await _sendCommand('TDIV $value')) return;
    _setState(() {
      _digitalController.tdDiv = next;
    });
    if (!mounted || !_digitalController.digitalEnabled) return;
    // Let the instrument apply the new timebase before reading the record.
    await Future.delayed(
      const Duration(milliseconds: _OsciHomePageState._refreshDelayMs),
    );
    if (!mounted || _digitalController.isAcquiringDigital) return;
    await _acquireDigital();
  }

  Future<void> _setDigitalLogicFamily(
    int group,
    DigitalLogicFamily family,
  ) async {
    if (!_canChangeDigitalThresholds) return;
    final name = group == 0 ? 'L8' : 'H8';
    if (!await _sendCommand('$name:TSM ${family.scpiValue}')) return;
    await _readDigitalThreshold(group);
  }

  Future<void> _setDigitalCustomThreshold(int group, double volts) async {
    if (!_canChangeDigitalThresholds) return;
    final name = group == 0 ? 'L8' : 'H8';
    if (!await _sendCommand('$name:CUS ${volts.toStringAsFixed(3)}V')) {
      return;
    }
    await _readDigitalThreshold(group);
  }

  void _setDigitalBusEnabled(bool enabled) {
    _setState(() {
      _digitalController.setDisplay(
        _digitalController.display.copyWith(busEnabled: enabled),
      );
    });
  }

  void _setDigitalBusFormat(DigitalBusFormat format) {
    _setState(() {
      _digitalController.setDisplay(
        _digitalController.display.copyWith(busFormat: format),
      );
    });
  }

  void _addDigitalMarker() {
    if (_digitalMarkers.length >= _maxDigitalMarkers) return;
    final controller = _digitalController;
    final double displaySpan =
        controller.tdDiv * DigitalWaveformPainter.hDivisions;
    final double visibleSpan = displaySpan / _zoomState.zoomFactor;
    final double centerTime =
        controller.trdl + (_zoomState.panX - 0.5) * displaySpan;
    final double minTime = centerTime - visibleSpan * 0.4;
    final double maxTime = centerTime + visibleSpan * 0.4;
    // Stagger new markers so several of them do not stack at the centre.
    var time = centerTime;
    for (var attempt = 0; attempt < _maxDigitalMarkers; attempt++) {
      final bool conflict = _digitalMarkers.any(
        (marker) => (marker - time).abs() < visibleSpan * 0.05,
      );
      if (!conflict) break;
      time += visibleSpan * 0.08;
      if (time > maxTime) time = minTime;
    }
    _setState(() {
      _digitalMarkers.add(time.clamp(minTime, maxTime).toDouble());
      _digitalMarkerLabels.add(null);
    });
  }

  void _setDigitalMarkerLabel(int index, String? label) {
    if (index < 0 || index >= _digitalMarkers.length) return;
    _setState(() {
      if (index >= _digitalMarkerLabels.length) {
        _digitalMarkerLabels.addAll(
          List<String?>.filled(index + 1 - _digitalMarkerLabels.length, null),
        );
      }
      _digitalMarkerLabels[index] = label;
    });
  }

  void _setDigitalChannelLabel(int channel, String? label) {
    if (channel < 0 || channel >= _digitalChannelLabels.length) return;
    _setState(() {
      _digitalChannelLabels[channel] = label;
    });
  }

  void _moveDigitalMarker(int index, double time) {
    if (index < 0 || index >= _digitalMarkers.length) return;
    _setState(() {
      _digitalMarkers[index] = time;
    });
  }

  void _deleteDigitalMarker(int index) {
    if (index < 0 || index >= _digitalMarkers.length) return;
    _setState(() {
      _digitalMarkers.removeAt(index);
      if (index < _digitalMarkerLabels.length) {
        _digitalMarkerLabels.removeAt(index);
      }
    });
  }

  void _setDigitalMarkerDistanceFraction(double fraction) {
    _setState(() {
      _digitalMarkerDistanceFraction = fraction.clamp(0.03, 0.97).toDouble();
    });
  }

  void _setDigitalChannelRow(int channel, int targetRow) {
    _setState(() => _digitalController.moveChannelToRow(channel, targetRow));
    unawaited(_persistDigitalChannelOffsets());
  }

  /// Hides or shows one analog lane.
  ///
  /// The analog lanes are a local display filter, like the channel toggles of
  /// the waveform view; the scope channel itself stays untouched. The data
  /// was read with the last acquisition, so showing a lane again needs no
  /// new transfer.
  Future<void> _setAnalogChannelVisible(int channel, bool visible) async {
    if (!_canSelectDigitalChannels) return;
    _setState(
      () => _digitalController.setAnalogChannelVisible(channel, visible),
    );
    await _persistAnalogChannelVisibility();
  }

  Future<void> _setAnalogChannelGroupVisible(
    int first,
    int last,
    bool visible,
  ) async {
    if (!_canSelectDigitalChannels) return;
    _setState(
      () =>
          _digitalController.setAnalogChannelRangeVisible(first, last, visible),
    );
    await _persistAnalogChannelVisibility();
  }

  void _setAnalogChannelRow(int channel, int targetRow) {
    _setState(
      () => _digitalController.moveAnalogChannelToRow(channel, targetRow),
    );
    unawaited(_persistAnalogChannelOffsets());
  }

  /// Full digital reset: channel positions, active data lines, marker data
  /// and labels.
  void _resetDigitalView() {
    _setState(() {
      _digitalController.resetChannelOffsets();
      if (_digitalController.digitalChannelsAvailable) {
        _digitalController.setChannelRangeVisible(0, 15, false);
      }
      _digitalController.resetAnalogChannelOffsets();
      _digitalController.setAnalogChannelRangeVisible(
        0,
        _analogChannelCount - 1,
        true,
      );
      _digitalMarkers.clear();
      _digitalMarkerLabels.clear();
      _digitalChannelLabels.fillRange(0, 16, null);
    });
    unawaited(_persistDigitalChannelVisibility());
    unawaited(_persistDigitalChannelOffsets());
    unawaited(_persistAnalogChannelVisibility());
    unawaited(_persistAnalogChannelOffsets());
    unawaited(_persistDigitalAnnotations());
  }

  Future<void> _readDigitalDeviceState() async {
    final instr = await _getInstrument();
    if (instr == null) return;
    try {
      final state = await DigitalAcquisition(_ipAddress).readState(instr);
      _setState(() {
        _digitalController.digitalEnabled = state.digitalEnabled;
        _digitalController.sampleRate = state.sampleRate;
        if (state.lowThreshold != null) {
          _digitalController.lowThreshold = state.lowThreshold!;
        }
        if (state.highThreshold != null) {
          _digitalController.highThreshold = state.highThreshold!;
        }
      });
    } on DigitalUnsupportedException {
      _setState(() => _digitalSupported = false);
    } catch (e) {
      AppLogger().warning('Failed to read digital state: $e');
    }
  }

  Future<void> _readDigitalThreshold(int group) async {
    final instr = await _getInstrument();
    if (instr == null) return;
    final name = group == 0 ? 'L8' : 'H8';
    try {
      final tsm = await instr.queryString('$name:TSM?');
      final cus = await instr.queryString('$name:CUS?');
      final family = DigitalLogicFamily.fromScpi(tsm);
      if (family == null) return;
      final volts = ScpiParser.parseValue(cus);
      _setState(() {
        final threshold = DigitalGroupThreshold(
          family: family,
          customVolts: volts,
        );
        if (group == 0) {
          _digitalController.lowThreshold = threshold;
        } else {
          _digitalController.highThreshold = threshold;
        }
      });
    } catch (e) {
      AppLogger().warning('Failed to read digital threshold: $e');
    }
  }

  /// Re-runs the manual decode or the automatic detection for the current
  /// acquisition and refreshes the view.
  void _refreshDigitalProtocolView() {
    if (!mounted || !_digitalController.hasAnyLogicTrace) return;
    _digitalController.refreshProtocolView();
    _refreshDigitalDecodeSearch();
    _setState(() {});
  }

  /// Applies decode settings, persists them and refreshes the decode view.
  void _onDigitalDecodeSettingsChanged(DigitalDecodeSettings settings) {
    _setState(() => _digitalController.setDecodeSettings(settings));
    unawaited(_persistDigitalDecodeSettings());
    _refreshDigitalProtocolView();
  }

  /// Runs the detector again without changing the manual configuration.
  void _detectDigitalProtocolNow() {
    final settings = _digitalController.decodeSettings;
    _digitalController.detectProtocols(
      protocols: <DigitalProtocol>{
        settings.assignment?.protocol ?? settings.protocol,
      },
      minConfidence: 0.0,
    );
    _refreshDigitalDecodeSearch();
    _setState(() {});
  }

  /// Copies the detected assignment into the manual configuration.
  void _useDetectedDigitalAssignment() {
    final detection = _digitalController.protocolDetection;
    if (detection == null) return;
    _onDigitalDecodeSettingsChanged(
      _digitalController.decodeSettings.copyWith(
        autoDetect: false,
        assignment: detection.assignment,
      ),
    );
  }

  String _formatDigitalDecodeChip(ProtocolDecodeResult decode) {
    final layout = decodedChannelLayout(decode);
    final width = decodedDataWidthLabel(decode);
    final parts = <String>[
      detectedProtocolFormatLabel(decode),
      if (decode.framesPerSecond != null) _formatDigitalDecodeRate(decode),
      ?width,
      ?layout,
    ];
    return parts.join(' · ');
  }

  /// Rate of the decode: a baud rate for UART, a bit rate for CAN, a
  /// frequency otherwise.
  String _formatDigitalDecodeRate(ProtocolDecodeResult decode) {
    final double? hertz = decode.framesPerSecond;
    if (hertz == null) return '—';
    if (decode.assignment.protocol == DigitalProtocol.uart) {
      return '${hertz.round()} baud';
    }
    if (decode.assignment.protocol == DigitalProtocol.can) {
      return _formatDigitalBitRate(hertz);
    }
    return _formatDigitalDecodeFrequency(hertz);
  }

  /// CAN bit rate in bit/s, kbit/s or Mbit/s.
  String _formatDigitalBitRate(double bitsPerSecond) {
    if (!bitsPerSecond.isFinite || bitsPerSecond <= 0) return '—';
    if (bitsPerSecond >= 1e6) {
      return '${_formatDigitalRateValue(bitsPerSecond / 1e6)} Mbit/s';
    }
    if (bitsPerSecond >= 1e3) {
      return '${_formatDigitalRateValue(bitsPerSecond / 1e3)} kbit/s';
    }
    return '${bitsPerSecond.round()} bit/s';
  }

  String _formatDigitalRateValue(double value) => value == value.roundToDouble()
      ? '${value.round()}'
      : value.toStringAsFixed(2);

  String _formatDigitalDecodeFrequency(double hertz) {
    if (!hertz.isFinite || hertz <= 0) return '—';
    if (hertz >= 1e6) return '${(hertz / 1e6).toStringAsFixed(2)} MHz';
    if (hertz >= 1e3) return '${(hertz / 1e3).toStringAsFixed(2)} kHz';
    return '${hertz.toStringAsFixed(1)} Hz';
  }

  String _digitalDecodeTooltip(
    ProtocolDecodeResult decode,
    ProtocolDetection? detection,
  ) {
    final layout = decodedChannelLayout(decode);
    final width = decodedDataWidthLabel(decode);
    final lines = <String>[
      'Protocol: ${decode.assignment.protocol.label}',
      'Format: ${detectedProtocolFormatLabel(decode)}',
      for (final entry in decode.assignment.channels.entries)
        '${protocolRoleDisplayLabel(entry.key, decode.assignment)}: '
            '${digitalChannelName(entry.value)}',
      if (decode.framesPerSecond != null)
        '${decodedRateLabel(decode)}: ${_formatDigitalDecodeRate(decode)}',
      if (width != null) 'Data width: $width',
      if (layout != null) 'Channels: $layout',
      if (detection != null && identical(decode, detection.decode))
        'Confidence: ${(detection.confidence * 100).round()} %',
      ...?detection?.evidence,
    ];
    return lines.join('\n');
  }

  String _formatDigitalRate(double value) {
    if (value <= 0) return '— Sa/s';
    if (value >= 1e9) return '${(value / 1e9).toStringAsFixed(2)} GSa/s';
    if (value >= 1e6) return '${(value / 1e6).toStringAsFixed(2)} MSa/s';
    if (value >= 1e3) return '${(value / 1e3).toStringAsFixed(2)} kSa/s';
    return '${value.toStringAsFixed(0)} Sa/s';
  }

  String _formatDigitalTimebase(double value) {
    if (value <= 0) return '—/div';
    if (value >= 1e-3) return '${(value * 1e3).toStringAsFixed(2)} ms/div';
    if (value >= 1e-6) return '${(value * 1e6).toStringAsFixed(2)} µs/div';
    return '${(value * 1e9).toStringAsFixed(2)} ns/div';
  }

  String _formatDigitalPoints(int points) {
    if (points <= 0) return '— pts';
    if (points >= 1e6) return '${(points / 1e6).toStringAsFixed(2)} Mpts';
    if (points >= 1e3) return '${(points / 1e3).toStringAsFixed(1)} kpts';
    return '$points pts';
  }

  String _formatDigitalClock(DateTime? time) {
    if (time == null) return '—';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}
