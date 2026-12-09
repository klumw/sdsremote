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
  /// Used for the grab-and-drag gesture and the context menu, matching the
  /// digital chart: the top strip accepts the handle with a wider tolerance,
  /// the rest of the chart the marker line.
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
  ///
  /// The menu matches the digital chart menu: add or edit the marker label,
  /// delete the label, then delete the marker itself.
  Future<void> _showMarkerMenu(Offset globalPosition, int index) async {
    if (index < 0 || index >= _analogMarkers.length) return;
    final overlay = Overlay.of(context).context.findRenderObject();
    if (overlay is! RenderBox) return;
    final current = _analogMarkers[index].label?.trim();
    final hasLabel = current != null && current.isNotEmpty;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 0, 0),
        Offset.zero & overlay.size,
      ),
      items: <PopupMenuEntry<String>>[
        PopupMenuItem<String>(
          value: 'edit-label',
          child: _markerMenuRow(
            Icons.label_outline,
            hasLabel ? 'Edit label…' : 'Add label…',
          ),
        ),
        if (hasLabel)
          PopupMenuItem<String>(
            value: 'delete-label',
            child: _markerMenuRow(Icons.label_off_outlined, 'Delete label'),
          ),
        const PopupMenuDivider(),
        PopupMenuItem<String>(
          value: 'delete-marker',
          child: _markerMenuRow(Icons.delete_outline, 'Delete marker'),
        ),
      ],
    );
    if (selected == null || !mounted) return;
    if (selected == 'edit-label') {
      final label = await showMarkerLabelDialog(
        context,
        title: 'Label for marker ${index + 1}',
        initial: current,
      );
      if (!mounted || label == null) return;
      _setAnalogMarkerLabel(index, label.isEmpty ? null : label);
    } else if (selected == 'delete-label') {
      _setAnalogMarkerLabel(index, null);
    } else if (selected == 'delete-marker') {
      _deleteAnalogMarker(index);
    }
  }

  /// Menu row with an icon and a label, matching the digital chart menu.
  Widget _markerMenuRow(IconData icon, String text) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [Icon(icon, size: 16), const SizedBox(width: 8), Text(text)],
  );

  /// Sets or clears the label of an analog marker.
  void _setAnalogMarkerLabel(int index, String? label) {
    if (index < 0 || index >= _analogMarkers.length) return;
    final marker = _analogMarkers[index];
    _setState(() {
      _analogMarkers[index] = WaveformMarker(
        timeSeconds: marker.timeSeconds,
        label: label,
      );
    });
  }

  /// Starts dragging the marker under the pointer.
  ///
  /// Like the digital chart, the whole marker line is grabbable, not only the
  /// triangle at the top of the chart.
  bool _startMarkerDrag(DragStartDetails details) {
    final size = _getWaveformSize();
    if (size == null || size.width <= 0) return false;
    final index = _findMarkerUnder(details.localPosition, size);
    if (index == null) return false;
    _setState(() {
      _draggingMarkerIndex = index;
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

    final double x = details.localPosition.dx.clamp(0.0, size.width).toDouble();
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

  /// Adds a marker directly, without a dialog; the label and position are
  /// edited in the chart (drag the line, right-click for the label menu).
  void _addAnalogMarker() {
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
    _setState(() => _analogMarkers.add(WaveformMarker(timeSeconds: time)));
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
