part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeCursorsZoom on _OsciHomePageState {
  /// Zoom range of the time-domain chart; matches the Zoom controls in the
  /// Wave Tools panel.
  static const double _waveformMinZoom = 1.0;
  static const double _waveformMaxZoom = 4.0;

  /// Scroll distance of one mouse-wheel notch, used to scale the wheel zoom
  /// like the digital chart does.
  static const double _waveformWheelNotch = 120.0;

  /// Zooms the time-domain chart with the mouse wheel: scrolling up zooms in,
  /// scrolling down zooms out. The time under the pointer stays fixed, so a
  /// feature can be zoomed into directly.
  void _onWaveformWheelZoom(PointerSignalEvent event, double plotWidth) {
    if (event is! PointerScrollEvent) return;
    final double dy = event.scrollDelta.dy;
    if (dy == 0 || plotWidth <= 1) return;
    final double current = _zoomState.zoomFactor;
    final double next = (current * math.pow(1.25, -dy / _waveformWheelNotch))
        .clamp(_waveformMinZoom, _waveformMaxZoom)
        .toDouble();
    if (next == current) return;
    final double fraction = (event.localPosition.dx / plotWidth)
        .clamp(0.0, 1.0)
        .toDouble();
    // The visible window is centered on panX and spans displaySpan / zoom.
    // Solving for the pan that keeps the time under the pointer fixed gives
    // this correction.
    final double panX = next == _waveformMinZoom
        ? 0.5
        : (_zoomState.panX + (fraction - 0.5) * (1 / current - 1 / next))
              .clamp(0.0, 1.0)
              .toDouble();
    _setState(() {
      _zoomState = _zoomState.copyWith(
        zoomFactor: next,
        panX: panX,
        // Fully zoomed out, the view returns to the centered full span.
        panY: next == _waveformMinZoom ? 0.5 : null,
      );
    });
    _recomputeHistogramAfterViewChange();
  }

  void _waveformZoomIn() => _onZoomFactorChanged(
    (_zoomState.zoomFactor * 2)
        .clamp(_waveformMinZoom, _waveformMaxZoom)
        .toDouble(),
  );

  void _waveformZoomOut() => _onZoomFactorChanged(
    (_zoomState.zoomFactor / 2)
        .clamp(_waveformMinZoom, _waveformMaxZoom)
        .toDouble(),
  );

  void _waveformZoomReset() {
    if (_zoomState.zoomFactor == _waveformMinZoom) return;
    _onZoomFactorChanged(_waveformMinZoom);
  }

  void _spectrumZoomIn() => _spectrumZoomBy(2);

  void _spectrumZoomOut() => _spectrumZoomBy(0.5);

  void _spectrumZoomReset() {
    if (!_spectrumViewport.isZoomed) return;
    _setState(() => _spectrumViewport = _spectrumViewport.reset());
  }

  void _spectrumZoomBy(double factor) {
    _setState(() => _spectrumViewport = _spectrumViewport.zoomBy(factor));
  }

  void _digitalZoomIn() => _onZoomFactorChanged(
    (_zoomState.zoomFactor * 2)
        .clamp(DigitalChart.minZoom, DigitalChart.maxZoom)
        .toDouble(),
  );

  void _digitalZoomOut() => _onZoomFactorChanged(
    (_zoomState.zoomFactor / 2)
        .clamp(DigitalChart.minZoom, DigitalChart.maxZoom)
        .toDouble(),
  );

  void _digitalZoomReset() {
    if (_zoomState.zoomFactor == DigitalChart.minZoom) return;
    _onZoomFactorChanged(DigitalChart.minZoom);
  }

  /// Whether the spectrum chart is the active waveform view.
  bool get _isSpectrumViewActive =>
      _effectiveWaveformViewMode == _WaveformViewMode.spectrum;

  /// Zoom value shown by the shared Zoom controls in the Wave Tools panel.
  double get _activeZoomFactor =>
      _isSpectrumViewActive ? _spectrumViewport.zoom : _zoomState.zoomFactor;

  /// Upper zoom limit of the active view.
  double get _activeMaxZoom =>
      _isSpectrumViewActive ? SpectrumViewport.maxZoom : _waveformMaxZoom;

  VoidCallback get _activeZoomOut =>
      _isSpectrumViewActive ? _spectrumZoomOut : _waveformZoomOut;

  VoidCallback get _activeZoomIn =>
      _isSpectrumViewActive ? _spectrumZoomIn : _waveformZoomIn;

  VoidCallback get _activeZoomReset =>
      _isSpectrumViewActive ? _spectrumZoomReset : _waveformZoomReset;

  /// Checks if the mouse position is near any cursor line.
  /// Returns the index of the nearest cursor, or null if none is close enough.
  int? _findNearestCursor(double relX, double relY) {
    double minDist = double.infinity;
    int? closestIndex;

    if (_cursorState.cursorsXEnabled) {
      final d1 = (relX - _cursorState.cursorX1).abs();
      final d2 = (relX - _cursorState.cursorX2).abs();
      if (d1 < minDist) {
        minDist = d1;
        closestIndex = 0;
      }
      if (d2 < minDist) {
        minDist = d2;
        closestIndex = 1;
      }
    }

    if (_cursorState.cursorsYEnabled) {
      final d1 = (relY - _cursorState.cursorY1).abs();
      final d2 = (relY - _cursorState.cursorY2).abs();
      if (d1 < minDist) {
        minDist = d1;
        closestIndex = 2;
      }
      if (d2 < minDist) {
        minDist = d2;
        closestIndex = 3;
      }
    }

    // Only return a cursor if it's within the hit threshold
    if (closestIndex != null &&
        minDist <= _OsciHomePageState._cursorHitThreshold) {
      return closestIndex;
    }
    return null;
  }

  /// Valid horizontal pan interval for the digital record at the current
  /// zoom, so neither plot edge shows empty space beyond the acquisition.
  ///
  /// The record extent comes from the acquired timebase; the result is
  /// clamped to the slider's 0–1 range. A degenerate interval is returned
  /// when the visible window is wider than the record.
  ({double min, double max})? _digitalPanXRange() {
    final tb = _digitalController.timebase;
    final double displaySpan =
        _digitalController.tdDiv * DigitalWaveformPainter.hDivisions;
    if (tb == null ||
        tb.pointCount <= 1 ||
        tb.sampleInterval <= 0 ||
        displaySpan <= 0) {
      return null;
    }
    final double visibleSpan = displaySpan / _zoomState.zoomFactor;
    final double recordStart = tb.startTime;
    final double recordEnd =
        tb.startTime + (tb.pointCount - 1) * tb.sampleInterval;
    final double minCenter = recordStart + visibleSpan / 2;
    final double maxCenter = recordEnd - visibleSpan / 2;
    if (maxCenter <= minCenter) return (min: 0.5, max: 0.5);
    final double minPan =
        (0.5 + (minCenter - _digitalController.trdl) / displaySpan)
            .clamp(0.0, 1.0)
            .toDouble();
    final double maxPan =
        (0.5 + (maxCenter - _digitalController.trdl) / displaySpan)
            .clamp(0.0, 1.0)
            .toDouble();
    if (maxPan <= minPan) return (min: 0.5, max: 0.5);
    return (min: minPan, max: maxPan);
  }

  void _onZoomFactorChanged(double factor) {
    _setState(() {
      // When zooming out completely to 1.0x, reset pan to center
      // so the waveform returns to its original centered position.
      _zoomState = _zoomState.copyWith(
        zoomFactor: factor,
        panX: factor == 1.0 ? 0.5 : null,
        panY: factor == 1.0 ? 0.5 : null,
      );
      if (_digitalAcquired && factor > 1.0) {
        final range = _digitalPanXRange();
        if (range != null) {
          _zoomState = _zoomState.copyWith(
            panX: _zoomState.panX.clamp(range.min, range.max).toDouble(),
          );
        }
      }
    });
    _recomputeHistogramAfterViewChange();
  }

  void _onPanXChanged(double panX) {
    _setState(() {
      var next = panX;
      if (_digitalAcquired) {
        final range = _digitalPanXRange();
        if (range != null) {
          next = next.clamp(range.min, range.max).toDouble();
        }
      }
      _zoomState = _zoomState.copyWith(panX: next);
    });
    _recomputeHistogramAfterViewChange();
  }

  void _onPanYChanged(double panY) {
    _setState(() {
      _zoomState = _zoomState.copyWith(panY: panY);
    });
    _recomputeHistogramAfterViewChange();
  }

  Widget _buildHorizontalPanSlider() {
    double min = 0.0;
    double max = 1.0;
    if (_digitalAcquired) {
      final range = _digitalPanXRange();
      if (range != null) {
        min = range.min;
        max = range.max;
      }
    }
    // No meaningful pan range (visible window covers the whole record).
    if (max - min < 1e-6) return const SizedBox.shrink();
    final double value = _zoomState.panX.clamp(min, max).toDouble();
    return Container(
      decoration: BoxDecoration(
        color: AppColors.scaffoldBackground.withValues(alpha: 0.8),
        border: const Border(top: BorderSide(color: AppColors.border)),
      ),
      child: SliderTheme(
        data: const SliderThemeData(
          trackHeight: 4,
          thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
          overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
          activeTrackColor: Colors.cyanAccent,
          inactiveTrackColor: Colors.white24,
          thumbColor: Colors.cyanAccent,
        ),
        child: Slider(
          value: value,
          min: min,
          max: max,
          onChanged: _onPanXChanged,
        ),
      ),
    );
  }

  Widget _buildVerticalPanSlider() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.scaffoldBackground.withValues(alpha: 0.8),
        border: const Border(left: BorderSide(color: AppColors.border)),
      ),
      child: RotatedBox(
        quarterTurns: 1,
        child: SliderTheme(
          data: const SliderThemeData(
            trackHeight: 4,
            thumbShape: RoundSliderThumbShape(enabledThumbRadius: 6),
            overlayShape: RoundSliderOverlayShape(overlayRadius: 12),
            activeTrackColor: Colors.orangeAccent,
            inactiveTrackColor: Colors.white24,
            thumbColor: Colors.orangeAccent,
          ),
          child: Slider(value: _zoomState.panY, onChanged: _onPanYChanged),
        ),
      ),
    );
  }

  void _onDeviceParamChannelToggle(String channel) {
    _setState(() {
      switch (channel) {
        case 'CH1':
          _ch1Enabled = !_ch1Enabled;
        case 'CH2':
          _ch2Enabled = !_ch2Enabled;
        case 'CH3':
          _ch3Enabled = !_ch3Enabled;
        case 'CH4':
          _ch4Enabled = !_ch4Enabled;
      }
    });
  }

  /// Cursor state of the view currently shown in the waveform area.
  CursorState get _activeCursorState =>
      _isSpectrumViewActive ? _spectrumCursorState : _cursorState;

  void _onSpectrumCursorXToggled(bool enabled) {
    _setState(() {
      _spectrumCursorState = _spectrumCursorState.copyWith(
        cursorsXEnabled: enabled,
      );
    });
  }

  void _onSpectrumCursorYToggled(bool enabled) {
    _setState(() {
      _spectrumCursorState = _spectrumCursorState.copyWith(
        cursorsYEnabled: enabled,
      );
    });
  }

  /// Routes the Wave Tools cursor switches to the active view.
  void _onActiveCursorXToggled(bool enabled) {
    if (_isSpectrumViewActive) {
      _onSpectrumCursorXToggled(enabled);
    } else {
      _onCursorXToggled(enabled);
    }
  }

  void _onActiveCursorYToggled(bool enabled) {
    if (_isSpectrumViewActive) {
      _onSpectrumCursorYToggled(enabled);
    } else {
      _onCursorYToggled(enabled);
    }
  }

  void _onCursorXToggled(bool enabled) {
    _setState(() {
      _cursorState = _cursorState.copyWith(cursorsXEnabled: enabled);
    });
  }

  void _onCursorYToggled(bool enabled) {
    _setState(() {
      _cursorState = _cursorState.copyWith(cursorsYEnabled: enabled);
    });
  }

  /// Returns the size of the waveform widget, or null if not available.
  Size? _getWaveformSize() {
    final renderBox =
        _waveformKey.currentContext?.findRenderObject() as RenderBox?;
    return renderBox?.size;
  }

  Rect? _getCursorInfoPanelRect(Size size) =>
      getCursorInfoPanelRect(size, _cursorState);

  void _onCursorHover(PointerHoverEvent event) {
    // While the reference is being moved the cursor drag is suspended, so no
    // cursor highlight is computed either.
    if (_refMoving) {
      if (_hoveredCursorType != null) {
        _setState(() => _hoveredCursorType = null);
      }
      return;
    }

    final size = _getWaveformSize();
    if (size == null || size.width == 0 || size.height == 0) return;

    final localPos = event.localPosition;
    final relX = localPos.dx / size.width;
    final relY = localPos.dy / size.height;

    // Check if hovering over cursor info panel
    final panelRect = _getCursorInfoPanelRect(size);
    final bool overPanel = panelRect != null && panelRect.contains(localPos);

    if (overPanel) {
      if (_hoveredCursorType != 'info') {
        _setState(() => _hoveredCursorType = 'info');
      }
      return;
    }

    // The whole marker line is grabbable, like in the digital chart.
    if (_draggingMarkerIndex == null &&
        _findMarkerUnder(localPos, size) != null) {
      if (_hoveredCursorType != 'marker') {
        _setState(() => _hoveredCursorType = 'marker');
      }
      return;
    }

    // Gate edges can be grabbed whenever the gate is active, regardless of
    // the cursor switches; they use the same horizontal-resize pointer as the
    // vertical cursor lines.
    if (_findGateEdge(relX, size) != null) {
      if (_hoveredCursorType != 'x') {
        _setState(() => _hoveredCursorType = 'x');
      }
      return;
    }

    if (!_cursorState.cursorsXEnabled && !_cursorState.cursorsYEnabled) {
      if (_hoveredCursorType != null) {
        _setState(() => _hoveredCursorType = null);
      }
      return;
    }

    final nearest = _findNearestCursor(relX, relY);
    final newType = switch (nearest) {
      null => null,
      0 || 1 => 'x',
      _ => 'y',
    };

    if (newType != _hoveredCursorType) {
      _setState(() => _hoveredCursorType = newType);
    }
  }

  void _onCursorDragStart(DragStartDetails details) {
    final size = _getWaveformSize();
    if (size == null || size.width == 0 || size.height == 0) return;

    final localPos = details.localPosition;

    // Check if starting drag on cursor info panel
    final panelRect = _getCursorInfoPanelRect(size);
    if (panelRect != null && panelRect.contains(localPos)) {
      _draggingCursorInfo = true;
      return;
    }

    if (_cursorState.cursorsXEnabled || _cursorState.cursorsYEnabled) {
      final relX = localPos.dx / size.width;
      final relY = localPos.dy / size.height;

      // Only start drag if directly over a cursor line
      final nearest = _findNearestCursor(relX, relY);
      if (nearest != null) {
        _draggingCursorIndex = nearest;
        return;
      }
    }

    // Grabbing the zoomed chart pans the visible window with the pointer.
    if (_zoomState.zoomFactor > 1.0) {
      _setState(() => _draggingPan = true);
    }
  }

  Offset _clampCursorInfoOffset(Offset proposedOffset, Size size) =>
      clampCursorInfoOffset(proposedOffset, size, _cursorState);

  void _onCursorDragUpdate(DragUpdateDetails details) {
    if (_draggingPan) {
      _updateContentPan(details);
      return;
    }

    if (_draggingCursorInfo) {
      final size = _getWaveformSize();
      if (size == null || size.width == 0 || size.height == 0) return;

      final newOffset = _cursorState.cursorInfoOffset + details.delta;
      final clampedOffset = _clampCursorInfoOffset(newOffset, size);
      _setState(() {
        _cursorState = _cursorState.copyWith(cursorInfoOffset: clampedOffset);
      });
      return;
    }

    if (_draggingCursorIndex == null) return;

    final size = _getWaveformSize();
    if (size == null || size.width == 0 || size.height == 0) return;

    final localPos = details.localPosition;
    final relX = (localPos.dx / size.width).clamp(0.0, 1.0);
    final relY = (localPos.dy / size.height).clamp(0.0, 1.0);

    _setState(() {
      switch (_draggingCursorIndex) {
        case 0:
          _cursorState = _cursorState.copyWith(cursorX1: relX);
          break;
        case 1:
          _cursorState = _cursorState.copyWith(cursorX2: relX);
          break;
        case 2:
          _cursorState = _cursorState.copyWith(cursorY1: relY);
          break;
        case 3:
          _cursorState = _cursorState.copyWith(cursorY2: relY);
          break;
      }
    });
  }

  void _onCursorDragEnd(DragEndDetails details) {
    _draggingCursorIndex = null;
    _draggingCursorInfo = false;
    _draggingPan = false;
  }

  /// Pans the zoomed time-domain window so the chart content follows the
  /// pointer, like grabbing the plot on the instrument.
  void _updateContentPan(DragUpdateDetails details) {
    final size = _getWaveformSize();
    if (size == null || size.width <= 0 || size.height <= 0) return;
    final double zoom = _zoomState.zoomFactor;
    if (zoom <= 1.0) return;
    final double dx = details.delta.dx;
    final double dy = details.delta.dy;
    if (dx == 0 && dy == 0) return;
    _setState(() {
      _zoomState = _zoomState.copyWith(
        // The visible window moves opposite to the pointer; one screen width
        // covers 1 / zoom of the full span.
        panX: (_zoomState.panX - dx / (size.width * zoom))
            .clamp(0.0, 1.0)
            .toDouble(),
        panY: (_zoomState.panY + dy / (size.height * zoom))
            .clamp(0.0, 1.0)
            .toDouble(),
      );
    });
    _recomputeHistogramAfterViewChange();
  }
}
