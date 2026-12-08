part of 'home_page.dart';

// Measurement-gate and phase/delay wiring for the waveform view. Kept in a
// separate part so the home page does not grow another analysis branch.

extension _HomeMeasurementGate on _OsciHomePageState {
  /// Applies a new measurement gate and recomputes the live measurements from
  /// the last raw acquisition.
  ///
  /// The stored capture history is not touched: it keeps the measurements of
  /// completed captures, while the gate is an analysis setting for the current
  /// one. The history browser restores a capture's gate when it is displayed.
  void _onMeasurementGateChanged(MeasurementGate gate) {
    final normalized = gate.normalized();
    _setState(() => _measurementGate = normalized);

    final raw = _lastRawData;
    if (raw != null) {
      final measurements = _acquisitionController.measureRawChannels(
        raw,
        gate: normalized,
      );
      _setState(() {
        _acquisitionController.measurementsCh1 = measurements.$1;
        _acquisitionController.measurementsCh2 = measurements.$2;
        _acquisitionController.measurementsCh3 = measurements.$3;
        _acquisitionController.measurementsCh4 = measurements.$4;
      });
    }
    _recomputePhaseDelays();
  }

  /// Reference channel for phase and delay.
  ///
  /// Uses the trigger source while it is an enabled analog channel, otherwise
  /// the first enabled channel.
  String? _phaseReferenceChannel(Map<String, WaveformData> channels) {
    final trigger = _triggerSourceChannel;
    if (trigger != null && channels.containsKey(trigger)) return trigger;
    for (final channel in const ['ch1', 'ch2', 'ch3', 'ch4']) {
      if (channels.containsKey(channel)) return channel;
    }
    return null;
  }

  /// Recomputes the phase and delay of every enabled channel relative to the
  /// reference channel.
  void _recomputePhaseDelays() {
    final channels = _enabledLiveChannels();
    final reference = _phaseReferenceChannel(channels);
    if (reference == null || channels[reference]!.points.length < 3) {
      if (_phaseDelays.isNotEmpty) {
        _setState(() => _phaseDelays = const <String, PhaseDelayResult>{});
      }
      return;
    }

    final referencePoints = channels[reference]!.points;
    final measurements = _currentMeasurements();
    final results = <String, PhaseDelayResult>{};
    for (final entry in channels.entries) {
      if (entry.key == reference) continue;
      final result = measurePhaseDelay(
        referenceChannel: reference,
        signalChannel: entry.key,
        referencePoints: referencePoints,
        signalPoints: entry.value.points,
        frequencyHz: measurements[reference]?.frequencyHz,
        gate: _measurementGate,
      );
      if (result != null) results[entry.key] = result;
    }
    _setState(() => _phaseDelays = results);
  }

  /// Visible-chart x fractions of the two active gate edges, or null when the
  /// gate is not shown.
  ///
  /// The mapping mirrors [MeasurementGatePainter], so the grab zones sit on
  /// the exact pixels where the dashed edge lines are drawn.
  (double, double)? _gateEdgeRelX(Size size) {
    final params = _deviceParams;
    final gate = _measurementGate;
    if (params == null || !gate.isActive) return null;
    final (dataTMin, dataTMax) = _waveformTimeBounds();
    if (dataTMin == null || dataTMax == null || dataTMax <= dataTMin) {
      return null;
    }
    final transform = WaveformViewTransform.forChannel(
      params: params,
      zoom: _zoomState,
      size: size,
      vdiv: params.vdivFor(null) ?? 1.0,
      voffset: params.voffsetFor(null) ?? 0.0,
    );
    final double span = transform.tMax - transform.tMin;
    if (span <= 0) return null;
    final (startTime, endTime) = gate.resolve(dataTMin, dataTMax);
    return (
      (startTime - transform.tMin) / span,
      (endTime - transform.tMin) / span,
    );
  }

  /// Gate edge under the pointer: 0 = start, 1 = end, or null when neither
  /// edge is close enough.
  int? _findGateEdge(double relX, Size size) {
    final edges = _gateEdgeRelX(size);
    if (edges == null) return null;
    final double dStart = (relX - edges.$1).abs();
    final double dEnd = (relX - edges.$2).abs();
    const threshold = _OsciHomePageState._cursorHitThreshold;
    if (dStart <= threshold && dStart <= dEnd) return 0;
    if (dEnd <= threshold) return 1;
    return null;
  }

  /// Starts dragging a gate edge when the pointer presses on one.
  ///
  /// Returns true when the gesture belongs to the gate; the caller then skips
  /// the cursor and pan handling. The cursor info panel keeps priority over
  /// an edge that passes underneath it.
  bool _startGateDrag(DragStartDetails details) {
    final size = _getWaveformSize();
    if (size == null || size.width == 0 || size.height == 0) return false;
    final panelRect = _getCursorInfoPanelRect(size);
    if (panelRect != null && panelRect.contains(details.localPosition)) {
      return false;
    }
    final edge = _findGateEdge(details.localPosition.dx / size.width, size);
    if (edge == null) return false;
    _setState(() => _gateDragEdge = edge);
    return true;
  }

  /// Moves the dragged gate edge with the pointer.
  ///
  /// The edge follows the visible time axis, so the band tracks the mouse at
  /// any zoom and pan position. The measurements are recomputed once when the
  /// drag ends, matching the Start/End sliders in the measurement panel.
  void _updateGateDrag(DragUpdateDetails details) {
    final edge = _gateDragEdge;
    final params = _deviceParams;
    final size = _getWaveformSize();
    if (edge == null ||
        params == null ||
        size == null ||
        size.width <= 0 ||
        size.height <= 0) {
      return;
    }
    final (dataTMin, dataTMax) = _waveformTimeBounds();
    if (dataTMin == null || dataTMax == null || dataTMax <= dataTMin) return;
    final transform = WaveformViewTransform.forChannel(
      params: params,
      zoom: _zoomState,
      size: size,
      vdiv: params.vdivFor(null) ?? 1.0,
      voffset: params.voffsetFor(null) ?? 0.0,
    );
    final double span = transform.tMax - transform.tMin;
    if (span <= 0) return;
    final double relX = (details.localPosition.dx / size.width).clamp(0.0, 1.0);
    final double time = transform.tMin + relX * span;
    final double fraction = ((time - dataTMin) / (dataTMax - dataTMin)).clamp(
      0.0,
      1.0,
    );
    final gate = _measurementGate;
    _setState(() {
      _measurementGate = edge == 0
          ? gate.copyWith(
              startFraction: fraction.clamp(
                0.0,
                math.max(0.0, gate.endFraction - 0.001),
              ),
            )
          : gate.copyWith(
              endFraction: fraction.clamp(
                math.min(1.0, gate.startFraction + 0.001),
                1.0,
              ),
            );
    });
  }

  /// Ends a gate drag and recomputes the measurements for the new slice.
  void _endGateDrag() {
    if (_gateDragEdge == null) return;
    _setState(() => _gateDragEdge = null);
    _onMeasurementGateChanged(_measurementGate);
  }
}
