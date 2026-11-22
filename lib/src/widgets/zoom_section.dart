import 'package:flutter/material.dart';

import 'section_frame.dart';

/// Zoom controls in a titled section frame: zoom out, current factor, zoom in
/// and reset. The parent supplies the value, limits and callbacks of the
/// active view, so the same elements serve the time-domain, spectrum and
/// digital charts.
class ZoomSection extends StatelessWidget {
  const ZoomSection({
    super.key,
    required this.zoomFactor,
    this.minZoom = 1.0,
    this.maxZoom = 4.0,
    this.onZoomOut,
    this.onZoomIn,
    this.onZoomReset,
  });

  /// Current zoom factor of the active view.
  final double zoomFactor;

  /// Zoom limits of the active view.
  final double minZoom;
  final double maxZoom;

  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomReset;

  @override
  Widget build(BuildContext context) {
    final bool zoomed = zoomFactor > minZoom + 1e-6;
    return SectionFrame(
      title: 'Zoom',
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          _zoomButton(
            icon: Icons.remove,
            tooltip: 'Zoom out',
            onPressed: zoomed ? onZoomOut : null,
          ),
          SizedBox(
            width: 46,
            child: Text(
              _zoomLabel(zoomFactor),
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          _zoomButton(
            icon: Icons.add,
            tooltip: 'Zoom in',
            onPressed: zoomFactor < maxZoom - 1e-6 ? onZoomIn : null,
          ),
          _zoomButton(
            icon: Icons.restart_alt,
            tooltip: 'Reset zoom',
            onPressed: zoomed ? onZoomReset : null,
          ),
        ],
      ),
    );
  }

  /// Label format of the spectrum zoom controls.
  String _zoomLabel(double zoom) =>
      zoom < 10 ? '${zoom.toStringAsFixed(1)}x' : '${zoom.toStringAsFixed(0)}x';

  /// Compact zoom button matching the spectrum zoom controls.
  Widget _zoomButton({
    required IconData icon,
    required String tooltip,
    VoidCallback? onPressed,
  }) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 26, height: 30),
      visualDensity: VisualDensity.compact,
      icon: Icon(icon, size: 16),
      color: Colors.white70,
      disabledColor: Colors.white24,
    );
  }
}
