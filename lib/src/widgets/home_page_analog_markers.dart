part of 'home_page.dart';

// Named time markers of the analog waveform plot.

/// Height of the grabbable marker handle strip at the top of the chart.
const double _markerGrabHeight = 30;

/// Maximum horizontal distance from the marker line that starts a drag.
const double _markerGrabRadius = 10;

extension _HomeAnalogMarkers on _OsciHomePageState {
  /// Display time at [fraction] of the visible waveform width.
  double _analogTimeAtFraction(double fraction) {
    final params = _deviceParams;
    if (params == null || params.timebase <= 0) return 0;
    final displaySpan = params.timebase * 14;
    final center = params.trdl + (_zoomState.panX - 0.5) * displaySpan;
    final zoomedSpan = displaySpan / _zoomState.zoomFactor;
    return center + (fraction - 0.5) * zoomedSpan;
  }

  /// Fraction of the visible waveform width at [timeSeconds].
  double _analogMarkerFraction(double timeSeconds) {
    final params = _deviceParams;
    if (params == null || params.timebase <= 0) return 0.5;
    final displaySpan = params.timebase * 14;
    final center = params.trdl + (_zoomState.panX - 0.5) * displaySpan;
    final zoomedSpan = displaySpan / _zoomState.zoomFactor;
    if (zoomedSpan <= 0) return 0.5;
    return (timeSeconds - center) / zoomedSpan + 0.5;
  }

  /// Index of the marker whose handle is under [localPosition], or null.
  ///
  /// The grabbable area is the top strip of the chart around the marker line,
  /// where the triangle and the label are drawn.
  int? _findMarkerHandle(Offset localPosition, Size size) {
    if (_analogMarkers.isEmpty || size.width <= 0) return null;
    if (localPosition.dy < 0 || localPosition.dy > _markerGrabHeight) {
      return null;
    }
    int? best;
    var bestDistance = _markerGrabRadius;
    for (var index = 0; index < _analogMarkers.length; index++) {
      final x =
          _analogMarkerFraction(_analogMarkers[index].timeSeconds) * size.width;
      final distance = (x - localPosition.dx).abs();
      if (distance <= bestDistance) {
        best = index;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Index of the marker whose handle or dashed line is under
  /// [localPosition], or null.
  ///
  /// The context menu accepts the whole marker line, while dragging starts
  /// only at the handle above it.
  int? _findMarkerUnder(Offset localPosition, Size size) {
    final handle = _findMarkerHandle(localPosition, size);
    if (handle != null) return handle;
    if (_analogMarkers.isEmpty || size.width <= 0) return null;
    int? best;
    var bestDistance = 4.0;
    for (var index = 0; index < _analogMarkers.length; index++) {
      final x =
          _analogMarkerFraction(_analogMarkers[index].timeSeconds) * size.width;
      final distance = (x - localPosition.dx).abs();
      if (distance <= bestDistance) {
        best = index;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// Opens the delete menu when the right click lands on a marker.
  void _onWaveformSecondaryTapUp(TapUpDetails details) {
    final size = _getWaveformSize();
    if (size == null) return;
    final index = _findMarkerUnder(details.localPosition, size);
    if (index == null) return;
    unawaited(_showMarkerMenu(details.globalPosition, index));
  }

  /// Shows the marker context menu at [globalPosition].
  Future<void> _showMarkerMenu(Offset globalPosition, int index) async {
    if (index < 0 || index >= _analogMarkers.length) return;
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'delete-marker',
          child: const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(Icons.delete_outline, size: 16),
              SizedBox(width: 8),
              Text('Delete marker'),
            ],
          ),
        ),
      ],
    );
    if (selected == 'delete-marker') {
      _deleteAnalogMarker(index);
    }
  }

  /// Starts dragging the marker handle under the pointer.
  bool _startMarkerDrag(DragStartDetails details) {
    final size = _getWaveformSize();
    if (size == null || size.width <= 0) return false;
    final index = _findMarkerHandle(details.localPosition, size);
    if (index == null) return false;
    final markerX =
        _analogMarkerFraction(_analogMarkers[index].timeSeconds) * size.width;
    _setState(() {
      _draggingMarkerIndex = index;
      _markerDragOffsetPx = details.localPosition.dx - markerX;
      _hoveredCursorType = 'marker';
    });
    return true;
  }

  /// Moves the dragged marker to the pointer position.
  void _updateMarkerDrag(DragUpdateDetails details) {
    final index = _draggingMarkerIndex;
    final size = _getWaveformSize();
    if (index == null || index >= _analogMarkers.length) return;
    if (size == null || size.width <= 0) return;

    final double x = (details.localPosition.dx - _markerDragOffsetPx)
        .clamp(0.0, size.width)
        .toDouble();
    final time = _analogTimeAtFraction(x / size.width);
    final marker = _analogMarkers[index];
    if (marker.timeSeconds == time) return;
    _setState(() {
      _analogMarkers[index] = marker.copyWith(timeSeconds: time);
    });
  }

  /// Ends a marker drag and restores the normal pointer.
  void _endMarkerDrag() {
    if (_draggingMarkerIndex == null) return;
    _setState(() {
      _draggingMarkerIndex = null;
      _hoveredCursorType = null;
    });
  }

  Future<void> _addAnalogMarker() async {
    if (_analogMarkers.length >= analogMarkerLimit || !_waveformAcquired) {
      return;
    }
    final params = _deviceParams;
    final displaySpan = (params?.timebase ?? 0) * 14;
    final visibleSpan = displaySpan / _zoomState.zoomFactor;
    var time = _cursorState.cursorsXEnabled
        ? _analogTimeAtFraction(_cursorState.cursorX1)
        : _analogTimeAtFraction(0.5);
    // Stagger a new marker when it would sit on top of an existing one.
    for (var attempt = 0; attempt < analogMarkerLimit; attempt++) {
      final conflict = _analogMarkers.any(
        (marker) => (marker.timeSeconds - time).abs() < visibleSpan * 0.04,
      );
      if (!conflict) break;
      time += visibleSpan * 0.08;
    }
    if (!mounted) return;
    final result = await showAnalogMarkerDialog(
      context,
      initial: WaveformMarker(timeSeconds: time),
      title: 'Add marker',
    );
    if (!mounted || result == null) return;
    _setState(() => _analogMarkers.add(result));
  }

  Future<void> _editAnalogMarker(int index) async {
    if (index < 0 || index >= _analogMarkers.length) return;
    final initial = _analogMarkers[index];
    if (!mounted) return;
    final result = await showAnalogMarkerDialog(
      context,
      initial: initial,
      title: 'Edit marker ${initial.displayLabel(index)}',
    );
    if (!mounted || result == null) return;
    _setState(() => _analogMarkers[index] = result);
  }

  void _deleteAnalogMarker(int index) {
    if (index < 0 || index >= _analogMarkers.length) return;
    _setState(() => _analogMarkers.removeAt(index));
  }

  void _clearAnalogMarkers() {
    if (_analogMarkers.isEmpty) return;
    _setState(_analogMarkers.clear);
  }
}
