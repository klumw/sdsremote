part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeWaveformView on _OsciHomePageState {
  /// The view mode actually shown; the Analysis tab falls back to the time
  /// view while the debug flag is off.
  _WaveformViewMode get _effectiveWaveformViewMode =>
      _waveformViewMode == _WaveformViewMode.analysis &&
          !_isWaveformAnalysisAvailable
      ? _WaveformViewMode.time
      : _waveformViewMode;

  /// The Analysis tab is a debug-only feature enabled by the `--debug` start
  /// flag.
  bool get _isWaveformAnalysisAvailable => widget.debugMode;

  /// First and last timestamp across all acquired channels and Math traces,
  /// used to place the cursor read-out along the visible time axis.
  (double?, double?) _waveformTimeBounds() {
    var (tMin, tMax) = _waveformChannelTimeBounds();
    for (final layer in _mathTraceController.layers) {
      final points = layer.data.points;
      if (points.isEmpty) continue;
      final first = points.first.$1;
      final last = points.last.$1;
      if (tMin == null || first < tMin) tMin = first;
      if (tMax == null || last > tMax) tMax = last;
    }
    return (tMin, tMax);
  }

  /// First and last timestamp across the acquired analog channels only.
  ///
  /// Reference loading uses this variant so a REF-derived Math trace cannot
  /// influence where a new reference is aligned.
  (double?, double?) _waveformChannelTimeBounds() {
    double? tMin;
    double? tMax;
    for (final data in [
      _waveformCh1,
      _waveformCh2,
      _waveformCh3,
      _waveformCh4,
    ]) {
      if (data == null || data.points.isEmpty) continue;
      final first = data.points.first.$1;
      final last = data.points.last.$1;
      if (tMin == null || first < tMin) tMin = first;
      if (tMax == null || last > tMax) tMax = last;
    }
    return (tMin, tMax);
  }

  /// Windows margin around the waveform view.
  static const double _waveformOuterMargin = 16;

  /// Whether the time-domain chart is zoomed; the zoomed chart fills the
  /// waveform area.
  bool get _isZoomedTimeView =>
      _effectiveWaveformViewMode == _WaveformViewMode.time &&
      _zoomState.zoomFactor > 1.0;

  /// Left marker band of the time-domain chart. While zoomed the band and the
  /// window margin together shrink by 40%, so the zoomed trace gains
  /// horizontal room.
  double get _waveformMarkerBand => _isZoomedTimeView
      ? (_OsciHomePageState._waveformMarkerGutterWidth + _waveformOuterMargin) *
            0.6
      : _OsciHomePageState._waveformMarkerGutterWidth;

  /// Space reserved left of the chart frame. While zoomed the marker band
  /// extends into the window margin, so the frame moves closer to the window
  /// edge.
  double get _waveformMarkerGutter => _isZoomedTimeView
      ? _waveformMarkerBand - _waveformOuterMargin
      : _waveformMarkerBand;

  Widget _buildWaveformAnalysisView() {
    final timingMismatches = _referenceTimingMismatches();
    final timingWarningSignature = timingMismatches.isEmpty
        ? null
        : _referenceTimingWarningSignature(timingMismatches);
    // Without a visible reference there is nothing to compare against, so
    // hide the settings mismatch warning as well.
    final showTimingWarning =
        _refVisible &&
        timingWarningSignature != null &&
        timingWarningSignature != _dismissedReferenceTimingWarning;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        _waveformOuterMargin,
        8,
        _waveformOuterMargin,
        8,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The Time domain and Spectrum buttons live in the Wave Tools panel
          // below the channel chips. Only the debug-only Analysis switch
          // stays above the chart.
          if (_isWaveformAnalysisAvailable) ...[
            Row(
              children: [
                _buildViewModeButton('Analysis', _WaveformViewMode.analysis),
              ],
            ),
            const SizedBox(height: 8),
          ],
          if (_historyPlayback != null) ...[
            _buildHistoryPlaybackBar(),
            const SizedBox(height: 8),
          ],
          Expanded(
            child: _effectiveWaveformViewMode == _WaveformViewMode.time
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Center(
                          child: Padding(
                            padding: EdgeInsets.only(
                              left: _waveformMarkerGutter,
                              right: _OsciHomePageState
                                  ._waveformZeroMarkerGutterWidth,
                            ),
                            // The timing warning floats over the bottom edge of
                            // the chart so showing or hiding it never changes
                            // the chart height.
                            child: SectionFrame(
                              title: 'Waveform',
                              child: Stack(
                                children: [
                                  _buildWaveformView(),
                                  if (showTimingWarning)
                                    Positioned(
                                      left: 8,
                                      right: 8,
                                      bottom: 8,
                                      child: ReferenceTimingBanner(
                                        mismatches: timingMismatches,
                                        onDismiss: () => _setState(
                                          () =>
                                              _dismissedReferenceTimingWarning =
                                                  timingWarningSignature,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),
                      WaveformMeasurementPanel(
                        measurements: _currentMeasurements(),
                        referenceMeasurement: _refVisible
                            ? _refMeasurements
                            : null,
                        referenceVdivVolts: _refVdivVolts,
                        referenceOffsetVolts: _refOffsetVolts,
                        statistics: _measurementStatistics(),
                        deviceParams: _deviceParams,
                        history: _measurementHistory(),
                        acquisitionGeneration: _acquisitionGeneration,
                        onClearHistory: _clearChannelMeasurementHistory,
                        gate: _measurementGate,
                        onGateChanged: _onMeasurementGateChanged,
                        phaseDelays: _phaseDelays,
                        phaseReferenceChannel: _phaseReferenceChannel(
                          _enabledLiveChannels(),
                        ),
                        // The mask is derived from the reference; without a
                        // visible reference there is nothing to compare and
                        // the mask bar at the bottom is hidden as well.
                        maskAvailable: _refVisible && _refWaveform != null,
                        referenceVppVolts: _referenceVpp(),
                        referenceDurationSeconds: _referenceDurationSeconds(),
                        maskSettings: _maskSettings,
                        maskResult: _maskResult,
                        onMaskSettingsChanged: _onMaskSettingsChanged,
                        onRippleNoise: _showRippleNoiseDialog,
                        triggerSourceChannel: _triggerSourceChannel,
                        onOptimizeTimeDomain: _triggerSourcePeriod() == null
                            ? null
                            : () => unawaited(_optimizeTimeDomain()),
                        onOptimizeFrequencyAnalysis:
                            _triggerSourcePeriod() == null
                            ? null
                            : () => unawaited(_optimizeFrequencyAnalysis()),
                      ),
                    ],
                  )
                : _effectiveWaveformViewMode == _WaveformViewMode.analysis
                ? WaveformAnalysisView(
                    channels: _acquiredWaveformChannels(),
                    service: _waveformAnalysisService,
                    captureGeneration: _acquisitionGeneration,
                  )
                : SpectrumView(
                    result: _spectrumResult,
                    settings: _spectrumSettings,
                    selectedChannel: _spectrumChannel,
                    showAllChannels: _spectrumShowAll,
                    logFrequency: _spectrumLogFrequency,
                    loading: _spectrumLoading,
                    viewport: _spectrumViewport,
                    onViewportChanged: (viewport) =>
                        _setState(() => _spectrumViewport = viewport),
                    channelNotices: _spectrumChannelNotices(),
                    onChannelSelectionChanged: (channel) => _setState(() {
                      _spectrumShowAll = channel == null;
                      if (channel != null) _spectrumChannel = channel;
                    }),
                    onSettingsChanged: _onSpectrumSettingsChanged,
                    onResetAveraging: () =>
                        unawaited(_resetSpectrumAveraging()),
                    onLogFrequencyChanged: (value) =>
                        _setState(() => _spectrumLogFrequency = value),
                    plotKey: _spectrumKey,
                    cursors: _spectrumCursorState,
                    onCursorsChanged: (cursors) =>
                        _setState(() => _spectrumCursorState = cursors),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildViewModeButton(String label, _WaveformViewMode mode) {
    final selected = _effectiveWaveformViewMode == mode;
    return TextButton(
      onPressed: () => _setWaveformViewMode(mode),
      style: TextButton.styleFrom(
        foregroundColor: selected ? Colors.white : Colors.white54,
        backgroundColor: selected
            ? const Color(0xFF1E3A8A)
            : const Color(0xFF172A45),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: selected ? Colors.blueAccent : AppColors.border,
            width: 0.8,
          ),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }

  void _setWaveformViewMode(_WaveformViewMode mode) {
    if (mode == _WaveformViewMode.analysis && !_isWaveformAnalysisAvailable) {
      return;
    }
    if (mode == _WaveformViewMode.spectrum && !_hasEnoughSpectrumData) {
      return;
    }
    if (_effectiveWaveformViewMode == mode) return;
    _setState(() => _waveformViewMode = mode);
    if (mode == _WaveformViewMode.spectrum &&
        _spectrumResult == null &&
        !_spectrumLoading) {
      unawaited(_recomputeSpectrum());
    }
  }

  Widget _buildWaveformView() {
    final (dataTMin, dataTMax) = _waveformTimeBounds();
    final mathTraces = _mathTraceController.layers;
    final showZeroOriginMarker =
        (_ch1Enabled && (_waveformCh1?.points.isNotEmpty ?? false)) ||
        (_ch2Enabled && (_waveformCh2?.points.isNotEmpty ?? false)) ||
        (_numChannels >= 4 &&
            _ch3Enabled &&
            (_waveformCh3?.points.isNotEmpty ?? false)) ||
        (_numChannels >= 4 &&
            _ch4Enabled &&
            (_waveformCh4?.points.isNotEmpty ?? false)) ||
        mathTraces.any((layer) => layer.data.points.isNotEmpty) ||
        (_refVisible && (_refWaveform?.points.isNotEmpty ?? false));
    final chart = Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) => RepaintBoundary(
              key: _waveformKey,
              child: MouseRegion(
                cursor: _refMoving
                    ? (_draggingRef
                          ? SystemMouseCursors.grabbing
                          : SystemMouseCursors.move)
                    : _draggingPan
                    ? SystemMouseCursors.grabbing
                    : _hoveredCursorType == 'x'
                    ? SystemMouseCursors.resizeColumn
                    : _hoveredCursorType == 'y'
                    ? SystemMouseCursors.resizeRow
                    : _hoveredCursorType == 'info'
                    ? SystemMouseCursors.move
                    : _hoveredCursorType == 'marker'
                    ? (_draggingMarkerIndex != null
                          ? SystemMouseCursors.grabbing
                          : SystemMouseCursors.grab)
                    : SystemMouseCursors.basic,
                onHover: _onCursorHover,
                child: Listener(
                  // Scrolling over the chart zooms the time axis in and out.
                  onPointerSignal: (event) =>
                      _onWaveformWheelZoom(event, constraints.maxWidth),
                  child: GestureDetector(
                    // Right-clicking a marker opens its context menu.
                    onSecondaryTapUp: _onWaveformSecondaryTapUp,
                    // Both modes share the same pan gesture; the dispatcher
                    // decides between aligning the reference and dragging a
                    // cursor.
                    onPanStart: _onWaveformPanStart,
                    onPanUpdate: _onWaveformPanUpdate,
                    onPanEnd: _onWaveformPanEnd,
                    onPanCancel: _onWaveformPanCancel,
                    child: Stack(
                      children: [
                        RepaintBoundary(
                          child: CustomPaint(
                            painter: WaveformBasePainter(
                              ch1: _waveformCh1,
                              ch2: _waveformCh2,
                              ch3: _waveformCh3,
                              ch4: _waveformCh4,
                              ref: _refWaveform,
                              refVisible: _refVisible,
                              refChannelOrigin: _refChannelOrigin,
                              refOffset: _refOffset,
                              refHighlighted: _refMoving,
                              diffTrace: _diffTrace,
                              diffVisible: _diffVisible,
                              mathTraces: mathTraces,
                              maskBand: _maskBand,
                              // The mask is derived from the reference, so it
                              // disappears together with a hidden reference
                              // even while the mask test stays enabled.
                              maskVisible: _maskSettings.enabled && _refVisible,
                              maskViolations:
                                  _maskResult?.violationPoints ?? const [],
                              params: _deviceParams!,
                              ch1Enabled: _ch1Enabled,
                              ch2Enabled: _ch2Enabled,
                              ch3Enabled: _numChannels >= 4 && _ch3Enabled,
                              ch4Enabled: _numChannels >= 4 && _ch4Enabled,
                              zoom: _zoomState,
                            ),
                            child: const SizedBox.expand(),
                          ),
                        ),
                        if (_measurementGate.isActive)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: MeasurementGatePainter(
                                  gate: _measurementGate,
                                  params: _deviceParams!,
                                  zoom: _zoomState,
                                  dataTMin: dataTMin,
                                  dataTMax: dataTMax,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        if (_analogMarkers.isNotEmpty)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: WaveformMarkerPainter(
                                  markers: List<WaveformMarker>.of(
                                    _analogMarkers,
                                  ),
                                  params: _deviceParams!,
                                  zoom: _zoomState,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        if (_histogramController.isVisible &&
                            _deviceParams != null)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: CustomPaint(
                                painter: HistogramPainter(
                                  result: _histogramController.result,
                                  channel: _histogramController.settings.source,
                                  params: _deviceParams!,
                                  zoom: _zoomState,
                                  gaussianFit:
                                      _histogramController.settings.gaussianFit,
                                  rightInset: _zoomState.zoomFactor > 1
                                      ? 24
                                      : 0,
                                ),
                                child: const SizedBox.expand(),
                              ),
                            ),
                          ),
                        CustomPaint(
                          painter: CursorPainter(
                            cursors: _cursorState,
                            params: _deviceParams!,
                            zoom: _zoomState,
                            dataTMin: dataTMin,
                            dataTMax: dataTMax,
                          ),
                          child: const SizedBox.expand(),
                        ),
                        if (_refMoving && _refVisible && _refWaveform != null)
                          Positioned(
                            left: 12,
                            top: 12,
                            child: _buildRefMoveHint(),
                          ),
                        if (_zoomState.zoomFactor > 1.0)
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            height: 24,
                            child: _buildHorizontalPanSlider(),
                          ),
                        if (_zoomState.zoomFactor > 1.0)
                          Positioned(
                            top: 0,
                            bottom: 24,
                            right: 0,
                            width: 24,
                            child: _buildVerticalPanSlider(),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(
          left: -_waveformMarkerBand,
          top: 0,
          bottom: 0,
          width: _waveformMarkerBand,
          child: IgnorePointer(
            child: CustomPaint(
              painter: WaveformOffsetMarkerPainter(
                params: _deviceParams!,
                zoom: _zoomState,
                ch1Active:
                    _ch1Enabled && (_waveformCh1?.points.isNotEmpty ?? false),
                ch2Active:
                    _ch2Enabled && (_waveformCh2?.points.isNotEmpty ?? false),
                ch3Active:
                    _numChannels >= 4 &&
                    _ch3Enabled &&
                    (_waveformCh3?.points.isNotEmpty ?? false),
                ch4Active:
                    _numChannels >= 4 &&
                    _ch4Enabled &&
                    (_waveformCh4?.points.isNotEmpty ?? false),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        ),
        if (showZeroOriginMarker)
          Positioned(
            right: -_OsciHomePageState._waveformZeroMarkerGutterWidth,
            top: 0,
            bottom: 0,
            width: _OsciHomePageState._waveformZeroMarkerGutterWidth,
            child: IgnorePointer(
              child: CustomPaint(
                painter: WaveformZeroOriginMarkerPainter(zoom: _zoomState),
                child: const SizedBox.expand(),
              ),
            ),
          ),
      ],
    );

    // The aspect-ratio box leaves horizontal margins unused. While zoomed in,
    // the chart keeps its unzoomed height but widens to the full waveform
    // area, so the zoomed trace gets as much horizontal resolution as the
    // window offers.
    if (_zoomState.zoomFactor > 1.0) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final double heightFromWidth = constraints.maxWidth * 8 / 14;
          return SizedBox(
            width: constraints.maxWidth,
            height: heightFromWidth < constraints.maxHeight
                ? heightFromWidth
                : constraints.maxHeight,
            child: chart,
          );
        },
      );
    }
    return AspectRatio(aspectRatio: 14 / 8, child: chart);
  }

  Widget _buildPhysicalPanel() {
    return PhysicalControlPanel(
      isOnline: _isOnline,
      isProcessingEvent: _isProcessingEvent,
      screenshot: _screenshot!,
      ch1Enabled: _ch1Enabled,
      ch2Enabled: _ch2Enabled,
      channelCount: _numChannels,
      selectedChannel: _selectedChannel,
      onChannelToggle: _handleChannelButtonPress,
      onSoftKeyPressed: _handleSoftKeyPress,
      onMenuPressed: _handleMenuPress,
      onKnobChanged: _handleKnobChanged,
      onKnobStepped: _handleKnobStepped,
      onKnobTapped: _handleKnobTapped,
      onMenuButtonPressed: _handleButtonPress,
      onVerticalButtonPressed: _handleButtonPress,
      onNavigationButtonPressed: _handleButtonPress,
      onHorizontalButtonPressed: _handleButtonPress,
      onTriggerButtonPressed: _handleButtonPress,
      autoCaptureEnabled: _autoCaptureEnabled,
      onAutoCaptureChanged: _setAutoCaptureEnabled,
      timelapseRunning: _timelapseRunning,
      onTimelapsePressed: _isMacroPlaying
          ? null
          : (_timelapseRunning
                ? _stopTimelapse
                : (_isOnline ? _showTimelapseDialog : null)),
      showLiveButton: _showLiveButton,
      liveEnabled: _vncLive,
      liveAvailable: _vncReachable,
      onLiveChanged: _setVncLiveEnabled,
      liveScreen: _liveScreenImage,
      screenSettings: _screenSettings,
      onDisplaySettingsRequested: _openDisplayAdjustPanel,
      aiSettings: _aiSettings,
      chatController: _controlPanelChatController,
      vxi11Host: _ipAddress,
      instrumentDeviceContext: _sdsDeviceContext,
      voiceInput: _voiceInputService,
      timelapsePlayback: _timelapsePlayback,
    );
  }

  Widget _buildWelcomeScreen() {
    final FirmwareCompatibility? firmware = _firmwareCompatibility;
    // An unsupported model never has a firmware check result, so the two
    // warnings are mutually exclusive.
    final String? unsupportedWarning = _isOnline
        ? unsupportedOscilloscopeWarning(_deviceModel)
        : null;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Opacity(
            opacity: 0.8,
            child: Image.asset(
              'assets/icons/sds-remote.png',
              width: 400,
              fit: BoxFit.contain,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            "Version 0.5.0",
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.4),
              fontSize: 16,
              fontWeight: FontWeight.w300,
              letterSpacing: 1.5,
            ),
          ),
          if (_isOnline && firmware != null && firmware.isOutdated) ...[
            const SizedBox(height: 20),
            _buildWarning(firmware.warningMessage),
          ],
          if (unsupportedWarning != null) ...[
            const SizedBox(height: 20),
            _buildWarning(unsupportedWarning),
          ],
        ],
      ),
    );
  }

  /// Warning below the version label, shared by the outdated-firmware and
  /// unsupported-model cases.
  Widget _buildWarning(String message) {
    return Container(
      constraints: const BoxConstraints(maxWidth: 620),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.orangeAccent.withValues(alpha: 0.08),
        border: Border.all(color: Colors.orangeAccent.withValues(alpha: 0.6)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(
            Icons.warning_amber_rounded,
            color: Colors.orangeAccent,
            size: 22,
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              message,
              style: const TextStyle(
                color: Colors.orangeAccent,
                fontSize: 13,
                height: 1.4,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
