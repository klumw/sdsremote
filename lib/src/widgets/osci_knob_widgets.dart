import 'dart:math' show pi;

import 'package:flutter/gestures.dart' show kPrimaryButton;
import 'package:flutter/material.dart';

// ===========================================================================
// KnobWithDisplay Widget
// ===========================================================================

class KnobWithDisplay extends StatefulWidget {
  final double size;
  final double initialValue;
  final bool enabled;
  final ValueChanged<double>? onChanged;
  final bool showCounter;
  final VoidCallback? onTap;

  /// Reports a finished zone drag as signed 30° steps.
  ///
  /// Positive steps turn the knob clockwise, negative steps counter-clockwise.
  /// [newValue] is the visual value after the drag. Commands are only sent
  /// when the mouse button is released, not while dragging.
  final void Function(int steps, double newValue)? onStepped;

  /// Swaps the arrow-button steps. Scale knobs on the oscilloscope count a
  /// positive front-panel step as a decrease, so their arrows are inverted.
  final bool invertArrowDirection;

  const KnobWithDisplay({
    super.key,
    required this.size,
    this.initialValue = 0.5,
    this.enabled = true,
    this.onChanged,
    this.showCounter = true,
    this.onTap,
    this.onStepped,
    this.invertArrowDirection = false,
  });

  @override
  State<KnobWithDisplay> createState() => _KnobWithDisplayState();
}

class _KnobWithDisplayState extends State<KnobWithDisplay> {
  late double _currentValue;

  @override
  void initState() {
    super.initState();
    _currentValue = widget.initialValue;
  }

  /// Value change of one 30° knob step; one full turn is 1.0.
  static const double _turnPerStep = 1 / 12;

  /// Maximum number of steps one drag can preview and send.
  static const int _maxDragSteps = 3;

  Offset? _dragOrigin;
  double _dragStartValue = 0.5;
  int _dragSteps = 0;

  /// Width of one of the three horizontal or vertical drag zones.
  ///
  /// Three zones span 1.5× the knob size.
  double get _zoneSize => widget.size / 2;

  /// Starts the zone drag on a primary-button press on or near the knob.
  void _startDrag(PointerDownEvent event) {
    if (!widget.enabled || _dragOrigin != null) return;
    if ((event.buttons & kPrimaryButton) == 0) return;
    _dragOrigin = event.localPosition;
    _dragStartValue = _currentValue;
    _dragSteps = 0;
  }

  /// Previews the 30°, 60° or 90° rotation for the zone of the mouse.
  ///
  /// The dominant axis selects the direction. By default moving left or up
  /// turns the knob clockwise, and moving right or down turns it
  /// counter-clockwise. A horizontal drag started above the knob center is
  /// inverted, as is a vertical drag started right of the center, so the
  /// gesture matches grabbing the knob at that point. Each zone is half the
  /// knob size wide, so the three zones span 1.5× the knob size.
  ///
  /// Moving back towards the press point counts the steps down again and
  /// rotates the knob back. At the press point the preview is zero, so a
  /// release there reports no steps and sends no commands.
  void _updateDrag(PointerMoveEvent event) {
    final origin = _dragOrigin;
    if (origin == null || !widget.enabled) return;
    final delta = event.localPosition - origin;
    final bool horizontal = delta.dx.abs() >= delta.dy.abs();
    final double travel = horizontal ? delta.dx.abs() : delta.dy.abs();
    final Offset center = Offset(widget.size / 2, widget.size / 2);
    final bool invert = horizontal
        ? origin.dy < center.dy
        : origin.dx > center.dx;
    final bool towardNegative = (horizontal ? delta.dx : delta.dy) < 0;
    final int direction = towardNegative != invert ? 1 : -1;
    final int magnitude = travel == 0
        ? 0
        : (travel / _zoneSize).ceil().clamp(1, _maxDragSteps);
    final int steps = direction * magnitude;
    if (steps == _dragSteps) return;
    setState(() {
      _dragSteps = steps;
      _currentValue = _dragStartValue + steps * _turnPerStep;
    });
  }

  /// Ends the drag, optionally reporting the previewed steps as commands.
  ///
  /// A cancelled gesture restores the angle and sends nothing; a normal
  /// release keeps the rotation and reports the steps once.
  void _endDrag({required bool send}) {
    if (_dragOrigin == null) return;
    final steps = _dragSteps;
    if (!send) {
      setState(() => _currentValue = _dragStartValue);
    }
    _dragOrigin = null;
    _dragSteps = 0;
    if (send && steps != 0) {
      widget.onStepped?.call(steps, _currentValue);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: AbsorbPointer(
        absorbing: !widget.enabled,
        child: Opacity(
          opacity: widget.enabled ? 1.0 : 0.5,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The knob itself with the pan/tap gesture layer.
                  SizedBox(
                    width: widget.size,
                    height: widget.size,
                    child: Stack(
                      children: [
                        // Content (visual only)
                        RotaryKnob(
                          value: _currentValue,
                          size: widget.size,
                          knobColor: const Color(0xFF475569),
                          trackColor: const Color(0xFF1E293B),
                          indicatorColor: Colors.blueAccent,
                        ),
                        // Gesture handling layer (Listener for the zone drag,
                        // InkWell for tap). It only covers the knob so the
                        // arrow buttons next to it stay tappable.
                        Positioned.fill(
                          child: Material(
                            color: Colors.transparent,
                            child: Listener(
                              behavior: HitTestBehavior.translucent,
                              onPointerDown: _startDrag,
                              onPointerMove: _updateDrag,
                              onPointerUp: (_) => _endDrag(send: true),
                              onPointerCancel: (_) => _endDrag(send: false),
                              child: InkWell(
                                onTap: widget.onTap,
                                borderRadius: BorderRadius.circular(
                                  widget.size / 2,
                                ),
                                splashColor: Colors.blueAccent.withValues(
                                  alpha: 0.3,
                                ),
                                highlightColor: Colors.blueAccent.withValues(
                                  alpha: 0.1,
                                ),
                                child: Container(),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.showCounter) const SizedBox(height: 6),
                  if (widget.showCounter)
                    Container(
                      width: widget.size * 0.9,
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: const Color(0xFF1B2631),
                        borderRadius: BorderRadius.circular(4),
                        border: Border.all(
                          color: const Color(0xFF8BA9D1),
                          width: 1,
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            offset: const Offset(0, 1),
                            blurRadius: 1,
                          ),
                        ],
                      ),
                      child: Center(
                        child: Text(
                          (widget.enabled
                              ? ((_currentValue % 1.0).abs() * 100)
                                    .toStringAsFixed(0)
                              : "---"),
                          style: const TextStyle(
                            color: Colors.cyanAccent,
                            fontFamily: 'monospace',
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 2),
              // Alternative step input next to the knob.
              Padding(
                padding: EdgeInsets.only(top: _arrowTopPadding),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildArrowButton(
                      Icons.keyboard_arrow_up,
                      widget.invertArrowDirection ? -1 : 1,
                    ),
                    const SizedBox(height: 2),
                    _buildArrowButton(
                      Icons.keyboard_arrow_down,
                      widget.invertArrowDirection ? 1 : -1,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  static const double _arrowButtonSize = 18;
  static const double _arrowColumnHeight = _arrowButtonSize * 2 + 2;

  /// Centers the arrow column on the knob, not on the counter below it.
  double get _arrowTopPadding {
    final padding = (widget.size - _arrowColumnHeight) / 2;
    return padding > 0 ? padding : 0;
  }

  /// Arrow button that advances the knob by one step in [direction].
  Widget _buildArrowButton(IconData icon, double direction) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: widget.enabled ? () => _step(direction) : null,
        borderRadius: BorderRadius.circular(4),
        child: Container(
          width: _arrowButtonSize,
          height: _arrowButtonSize,
          decoration: BoxDecoration(
            color: const Color(0xFF1B2631),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: const Color(0xFF475569)),
          ),
          child: Icon(icon, size: 15, color: Colors.blueAccent),
        ),
      ),
    );
  }

  /// Advances the knob value by one arrow step and reports it.
  ///
  /// Consumers only use the direction of the reported value, so a small
  /// normalized step maps to exactly one front-panel command.
  void _step(double direction) {
    const step = 0.01;
    final newValue = _currentValue + direction * step;
    setState(() => _currentValue = newValue);
    widget.onChanged?.call(newValue);
  }
}

// ===========================================================================
// RotaryKnob Widget (visual only - no gesture handling)
// ===========================================================================

class RotaryKnob extends StatelessWidget {
  final double value;
  final double size;
  final Color knobColor;
  final Color trackColor;
  final Color indicatorColor;
  final ValueChanged<double>? onChanged;

  const RotaryKnob({
    super.key,
    required this.value,
    required this.size,
    required this.knobColor,
    required this.trackColor,
    required this.indicatorColor,
    this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: trackColor,
        border: Border.all(color: Colors.white12, width: 0.5),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.2),
            blurRadius: 4,
            offset: const Offset(1, 1),
          ),
        ],
      ),
      child: Center(
        child: Transform.rotate(
          angle: value * 2 * pi,
          child: Container(
            width: size * 0.85,
            height: size * 0.85,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: Colors.white38, width: 0.5),
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  knobColor.withValues(alpha: 1.0),
                  knobColor.withValues(alpha: 0.7),
                ],
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.5),
                  blurRadius: 2,
                  offset: const Offset(1, 1),
                ),
              ],
            ),
            child: Stack(
              children: [
                Align(
                  alignment: Alignment.topCenter,
                  child: Container(
                    margin: const EdgeInsets.only(top: 4),
                    width: 3,
                    height: size * 0.2,
                    decoration: BoxDecoration(
                      color: indicatorColor,
                      borderRadius: BorderRadius.circular(2),
                      boxShadow: [
                        BoxShadow(
                          color: indicatorColor.withValues(alpha: 0.5),
                          blurRadius: 4,
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
