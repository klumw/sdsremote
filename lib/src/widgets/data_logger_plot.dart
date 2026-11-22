/// XY plot widget for the Data Logger.
///
/// Displays voltage (left Y-axis), Frequency (right Y-axis), duty cycle and
/// voltage gain in dB (inner-left axes) over time (X-axis) for channels 1–4.
/// Features auto-scaling for all Y-axes and a legend in the top-right corner.
library;

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../data_logger/data_logger_alarms.dart';
import '../data_logger/data_logger_models.dart';
import '../data_logger/data_logger_statistics.dart';
import '../data_logger/data_logger_viewport.dart';

// =============================================================================
// Colors (consistent with oscilloscope display conventions)
// =============================================================================

const Color _ch1Color = Color(0xFFFFFF00); // Yellow
const Color _ch1MeanColor = Color(0xFF00E676); // Green
const Color _ch2Color = Color(0xFFFF20FF); // Magenta
const Color _ch2MeanColor = Color(0xFFFF5252); // Red
const Color _ch3Color = Color(0xFF4FC3F7); // Light blue
const Color _ch3MeanColor = Color(0xFF00B0FF); // Blue
const Color _ch4Color = Color(0xFF66BB6A); // Green
const Color _ch4MeanColor = Color(0xFFFFA726); // Orange
const Color _gainColor = Color(0xFF00E5FF); // Cyan
const Color _gridColor = Color(0xFF1E3A5F);
const Color _axisColor = Color(0xFF475569);
const Color _labelColor = Color(0xFF94A3B8);
const Color _bgColor = Color(0xFF0A192F);

// =============================================================================
// Main Plot Widget
// =============================================================================

/// XY plot widget for Data Logger measurements.
///
/// Renders voltage (left Y-axis), Frequency (right Y-axis), duty cycle and
/// voltage gain in dB (inner-left axes) as functions of elapsed time
/// (X-axis) for channels 1–4. All axes auto-scale to fit the data.
class DataLoggerPlot extends StatelessWidget {
  final List<DataLoggerPoint> points;
  final bool ch1VppEnabled;
  final bool ch1MeanEnabled;
  final bool ch1RmsEnabled;
  final bool ch1DutyEnabled;
  final bool ch1FreqEnabled;
  final bool ch2VppEnabled;
  final bool ch2MeanEnabled;
  final bool ch2RmsEnabled;
  final bool ch2DutyEnabled;
  final bool ch2FreqEnabled;
  final bool ch3VppEnabled;
  final bool ch3MeanEnabled;
  final bool ch3RmsEnabled;
  final bool ch3DutyEnabled;
  final bool ch3FreqEnabled;
  final bool ch4VppEnabled;
  final bool ch4MeanEnabled;
  final bool ch4RmsEnabled;
  final bool ch4DutyEnabled;
  final bool ch4FreqEnabled;
  final bool gainDbEnabled;
  final DataLoggerStatus status;

  /// Total configured recording duration in seconds.
  /// Used to fix the X-axis range so it doesn't shift during recording.
  final double totalDurationSeconds;

  /// Set of line IDs that are currently hidden.
  final Set<String> hiddenLines;

  /// Configured alarm rules keyed by parameter id.
  final Map<String, DataLoggerAlarmRule> alarmRules;

  /// Alarm events to mark in the plot.
  final List<DataLoggerAlarmEvent> alarmEvents;

  /// Called when a legend line is tapped.
  final ValueChanged<String>? onToggleLine;

  /// Called on mouse hover with (time_seconds, local_x, local_y).
  final void Function(double time, double localX, double localY)? onHover;

  /// Horizontal zoom/pan window of the time axis.
  final DataLoggerViewport viewport;

  /// Upper zoom limit derived from the number of recorded points.
  final double maxZoom;

  /// Reports zoom and pan changes. When null the chart cannot be zoomed.
  final ValueChanged<DataLoggerViewport>? onViewportChanged;

  const DataLoggerPlot({
    super.key,
    required this.points,
    this.ch1VppEnabled = true,
    this.ch1MeanEnabled = false,
    this.ch1RmsEnabled = false,
    this.ch1DutyEnabled = false,
    this.ch1FreqEnabled = true,
    this.ch2VppEnabled = false,
    this.ch2MeanEnabled = false,
    this.ch2RmsEnabled = false,
    this.ch2DutyEnabled = false,
    this.ch2FreqEnabled = false,
    this.ch3VppEnabled = false,
    this.ch3MeanEnabled = false,
    this.ch3RmsEnabled = false,
    this.ch3DutyEnabled = false,
    this.ch3FreqEnabled = false,
    this.ch4VppEnabled = false,
    this.ch4MeanEnabled = false,
    this.ch4RmsEnabled = false,
    this.ch4DutyEnabled = false,
    this.ch4FreqEnabled = false,
    this.gainDbEnabled = false,
    required this.status,
    this.totalDurationSeconds = 60,
    this.hiddenLines = const {},
    this.alarmRules = const {},
    this.alarmEvents = const [],
    this.onToggleLine,
    this.onHover,
    this.viewport = const DataLoggerViewport(),
    this.maxZoom = 1.0,
    this.onViewportChanged,
  });

  /// Whether any voltage measurement is selected, i.e. the left Y-axis is
  /// drawn and reserves its label band.
  bool get _voltageAxisEnabled =>
      ch1VppEnabled ||
      ch1MeanEnabled ||
      ch1RmsEnabled ||
      ch2VppEnabled ||
      ch2MeanEnabled ||
      ch2RmsEnabled ||
      ch3VppEnabled ||
      ch3MeanEnabled ||
      ch3RmsEnabled ||
      ch4VppEnabled ||
      ch4MeanEnabled ||
      ch4RmsEnabled;

  /// Whether any frequency measurement is selected.
  bool get _frequencyAxisEnabled =>
      ch1FreqEnabled || ch2FreqEnabled || ch3FreqEnabled || ch4FreqEnabled;

  /// Whether any duty-cycle measurement is selected.
  bool get _dutyAxisEnabled =>
      ch1DutyEnabled || ch2DutyEnabled || ch3DutyEnabled || ch4DutyEnabled;

  @override
  Widget build(BuildContext context) {
    final ranges = _AxisRanges.compute(
      points,
      totalDurationSeconds: totalDurationSeconds,
    );
    final maxTime = ranges.niceMaxTime;
    // Same horizontal margins as the painter, so the hover position maps to
    // the time of the sample actually under the cursor.
    final marginLeft = _DataLoggerPlotPainter.effectiveMarginLeftFor(
      _voltageAxisEnabled,
    );
    final marginRight = _DataLoggerPlotPainter.effectiveMarginRightFor(
      _frequencyAxisEnabled,
      _dutyAxisEnabled,
    );
    final (visibleMin, visibleMax) = viewport.visibleRange(
      fullMax: maxTime,
      maxZoom: maxZoom,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        return _ChartInteractionLayer(
          width: constraints.maxWidth,
          marginLeft: marginLeft,
          marginRight: marginRight,
          fullMaxTime: maxTime,
          maxZoom: maxZoom,
          viewport: viewport,
          onViewportChanged: onViewportChanged,
          child: Container(
            decoration: BoxDecoration(
              color: _bgColor,
              border: Border.all(color: _axisColor, width: 1.0),
              borderRadius: BorderRadius.circular(8),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: MouseRegion(
                onHover: (event) {
                  if (onHover != null && maxTime > 0) {
                    final plotAreaWidth =
                        constraints.maxWidth - marginLeft - marginRight;
                    if (plotAreaWidth > 0) {
                      final relX =
                          (event.localPosition.dx - marginLeft) / plotAreaWidth;
                      final time =
                          visibleMin +
                          relX.clamp(0.0, 1.0) * (visibleMax - visibleMin);
                      onHover!(
                        time,
                        event.localPosition.dx,
                        event.localPosition.dy,
                      );
                    }
                  }
                },
                onExit: (_) {
                  if (onHover != null) onHover!(-1, 0, 0);
                },
                child: CustomPaint(
                  painter: _DataLoggerPlotPainter(
                    points: points,
                    ch1VppEnabled: ch1VppEnabled,
                    ch1MeanEnabled: ch1MeanEnabled,
                    ch1RmsEnabled: ch1RmsEnabled,
                    ch1DutyEnabled: ch1DutyEnabled,
                    ch1FreqEnabled: ch1FreqEnabled,
                    ch2VppEnabled: ch2VppEnabled,
                    ch2MeanEnabled: ch2MeanEnabled,
                    ch2RmsEnabled: ch2RmsEnabled,
                    ch2DutyEnabled: ch2DutyEnabled,
                    ch2FreqEnabled: ch2FreqEnabled,
                    ch3VppEnabled: ch3VppEnabled,
                    ch3MeanEnabled: ch3MeanEnabled,
                    ch3RmsEnabled: ch3RmsEnabled,
                    ch3DutyEnabled: ch3DutyEnabled,
                    ch3FreqEnabled: ch3FreqEnabled,
                    ch4VppEnabled: ch4VppEnabled,
                    ch4MeanEnabled: ch4MeanEnabled,
                    ch4RmsEnabled: ch4RmsEnabled,
                    ch4DutyEnabled: ch4DutyEnabled,
                    ch4FreqEnabled: ch4FreqEnabled,
                    gainDbEnabled: gainDbEnabled,
                    status: status,
                    totalDurationSeconds: totalDurationSeconds,
                    hiddenLines: hiddenLines,
                    alarmRules: alarmRules,
                    alarmEvents: alarmEvents,
                    visibleMinTime: visibleMin,
                    visibleMaxTime: visibleMax,
                  ),
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Mouse-wheel zoom and drag-pan layer around the chart.
///
/// The layer mirrors the spectrum chart: the wheel zooms horizontally around
/// the pointer and, while zoomed, dragging pans the visible time window.
class _ChartInteractionLayer extends StatefulWidget {
  const _ChartInteractionLayer({
    required this.width,
    required this.marginLeft,
    required this.marginRight,
    required this.fullMaxTime,
    required this.maxZoom,
    required this.viewport,
    required this.onViewportChanged,
    required this.child,
  });

  /// Width of the chart widget, used for the zoom anchor and pan distance.
  final double width;
  final double marginLeft;
  final double marginRight;
  final double fullMaxTime;
  final double maxZoom;
  final DataLoggerViewport viewport;
  final ValueChanged<DataLoggerViewport>? onViewportChanged;
  final Widget child;

  @override
  State<_ChartInteractionLayer> createState() => _ChartInteractionLayerState();
}

class _ChartInteractionLayerState extends State<_ChartInteractionLayer> {
  bool _dragging = false;

  double get _plotAreaWidth =>
      math.max(1.0, widget.width - widget.marginLeft - widget.marginRight);

  void _handlePointerSignal(PointerSignalEvent event) {
    final onChanged = widget.onViewportChanged;
    if (onChanged == null ||
        event is! PointerScrollEvent ||
        event.scrollDelta.dy == 0) {
      return;
    }
    final fraction =
        ((event.localPosition.dx - widget.marginLeft) / _plotAreaWidth)
            .clamp(0.0, 1.0)
            .toDouble();
    final factor = math
        .exp((-event.scrollDelta.dy).clamp(-200.0, 200.0) * 0.002)
        .clamp(0.5, 2.0)
        .toDouble();
    final next = widget.viewport.zoomAt(
      newZoom: widget.viewport.zoom * factor,
      fraction: fraction,
      fullMax: widget.fullMaxTime,
      maxZoom: widget.maxZoom,
    );
    if (next == widget.viewport) return;
    onChanged(next);
  }

  void _panBy(double visibleFraction) {
    final onChanged = widget.onViewportChanged;
    if (onChanged == null) return;
    onChanged(widget.viewport.panBy(visibleFraction, widget.maxZoom));
  }

  @override
  Widget build(BuildContext context) {
    final zoomed = widget.viewport.isZoomed;
    return MouseRegion(
      cursor: zoomed
          ? (_dragging ? SystemMouseCursors.grabbing : SystemMouseCursors.grab)
          : SystemMouseCursors.basic,
      child: Listener(
        onPointerSignal: _handlePointerSignal,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: zoomed
              ? (_) => setState(() => _dragging = true)
              : null,
          onHorizontalDragUpdate: zoomed
              ? (details) => _panBy(-details.delta.dx / _plotAreaWidth)
              : null,
          onHorizontalDragEnd: zoomed
              ? (_) => setState(() => _dragging = false)
              : null,
          onHorizontalDragCancel: zoomed
              ? () => setState(() => _dragging = false)
              : null,
          child: widget.child,
        ),
      ),
    );
  }
}

// =============================================================================
// Axis Range Helper
// =============================================================================

/// Computed ranges for auto-scaling the plot axes.
class _AxisRanges {
  final double maxTime;
  final double minVpp;
  final double maxVpp;
  final double minFreq;
  final double maxFreq;
  final double minDuty;
  final double maxDuty;
  final double minGain;
  final double maxGain;

  const _AxisRanges({
    required this.maxTime,
    required this.minVpp,
    required this.maxVpp,
    required this.minFreq,
    required this.maxFreq,
    required this.minDuty,
    required this.maxDuty,
    required this.minGain,
    required this.maxGain,
  });

  // Use the exact configured maxTime (recording duration) without nice-rounding,
  // so a 60-second recording shows exactly 0-60s on the X-axis.
  double get niceMaxTime => maxTime;
  double get niceMinVpp => minVpp;
  double get niceMaxVpp => maxVpp;
  double get niceMinFreq => minFreq;
  double get niceMaxFreq => maxFreq;

  static _AxisRanges compute(
    List<DataLoggerPoint> points, {
    double totalDurationSeconds = 60,
  }) {
    // X-axis: Use the total configured recording duration for the X-axis max,
    // so the axis doesn't shift as data is collected during recording, but
    // expand it if any recorded points exceed totalDurationSeconds.
    double maxTime = totalDurationSeconds;
    for (final p in points) {
      if (p.elapsedSeconds > maxTime) {
        maxTime = p.elapsedSeconds;
      }
    }

    // Find the min/max Voltage and peak Frequency among the recorded points.
    // Mean voltage can be negative (DC offset), so track both min and max.
    // Vpp is always positive (amplitude).
    double minVoltage = 0.0;
    double maxVoltage = 0.0;
    double peakFreq = 0.0;
    double minDuty = 100.0;
    double maxDuty = 0.0;
    // Gain in dB can be positive (amplification) or negative (attenuation),
    // so track both ends. Seeding both with 0.0 keeps the 0 dB unity-gain
    // line inside the axis range, which is the natural reference for a gain
    // plot, and also guarantees a usable range when every recorded point
    // sits on one side of 0 dB.
    double minGain = 0.0;
    double maxGain = 0.0;

    for (final p in points) {
      // Voltage: track min and max across Vpp, Mean, and Rms
      if (p.ch1Vpp != null) {
        if (p.ch1Vpp! > maxVoltage) maxVoltage = p.ch1Vpp!;
        if (p.ch1Vpp! < minVoltage) minVoltage = p.ch1Vpp!;
      }
      if (p.ch1Mean != null) {
        if (p.ch1Mean! > maxVoltage) maxVoltage = p.ch1Mean!;
        if (p.ch1Mean! < minVoltage) minVoltage = p.ch1Mean!;
      }
      if (p.ch1Rms != null) {
        if (p.ch1Rms! > maxVoltage) maxVoltage = p.ch1Rms!;
        if (p.ch1Rms! < minVoltage) minVoltage = p.ch1Rms!;
      }
      if (p.ch2Vpp != null) {
        if (p.ch2Vpp! > maxVoltage) maxVoltage = p.ch2Vpp!;
        if (p.ch2Vpp! < minVoltage) minVoltage = p.ch2Vpp!;
      }
      if (p.ch2Mean != null) {
        if (p.ch2Mean! > maxVoltage) maxVoltage = p.ch2Mean!;
        if (p.ch2Mean! < minVoltage) minVoltage = p.ch2Mean!;
      }
      if (p.ch2Rms != null) {
        if (p.ch2Rms! > maxVoltage) maxVoltage = p.ch2Rms!;
        if (p.ch2Rms! < minVoltage) minVoltage = p.ch2Rms!;
      }
      if (p.ch3Vpp != null) {
        if (p.ch3Vpp! > maxVoltage) maxVoltage = p.ch3Vpp!;
        if (p.ch3Vpp! < minVoltage) minVoltage = p.ch3Vpp!;
      }
      if (p.ch3Mean != null) {
        if (p.ch3Mean! > maxVoltage) maxVoltage = p.ch3Mean!;
        if (p.ch3Mean! < minVoltage) minVoltage = p.ch3Mean!;
      }
      if (p.ch3Rms != null) {
        if (p.ch3Rms! > maxVoltage) maxVoltage = p.ch3Rms!;
        if (p.ch3Rms! < minVoltage) minVoltage = p.ch3Rms!;
      }
      if (p.ch4Vpp != null) {
        if (p.ch4Vpp! > maxVoltage) maxVoltage = p.ch4Vpp!;
        if (p.ch4Vpp! < minVoltage) minVoltage = p.ch4Vpp!;
      }
      if (p.ch4Mean != null) {
        if (p.ch4Mean! > maxVoltage) maxVoltage = p.ch4Mean!;
        if (p.ch4Mean! < minVoltage) minVoltage = p.ch4Mean!;
      }
      if (p.ch4Rms != null) {
        if (p.ch4Rms! > maxVoltage) maxVoltage = p.ch4Rms!;
        if (p.ch4Rms! < minVoltage) minVoltage = p.ch4Rms!;
      }
      // Frequency: always positive, track only max
      if (p.ch1Freq != null && p.ch1Freq! > peakFreq) peakFreq = p.ch1Freq!;
      if (p.ch2Freq != null && p.ch2Freq! > peakFreq) peakFreq = p.ch2Freq!;
      if (p.ch3Freq != null && p.ch3Freq! > peakFreq) peakFreq = p.ch3Freq!;
      if (p.ch4Freq != null && p.ch4Freq! > peakFreq) peakFreq = p.ch4Freq!;
      // Duty cycle: 0-100%, track min and max
      if (p.ch1Duty != null) {
        if (p.ch1Duty! > maxDuty) maxDuty = p.ch1Duty!;
        if (p.ch1Duty! < minDuty) minDuty = p.ch1Duty!;
      }
      if (p.ch2Duty != null) {
        if (p.ch2Duty! > maxDuty) maxDuty = p.ch2Duty!;
        if (p.ch2Duty! < minDuty) minDuty = p.ch2Duty!;
      }
      if (p.ch3Duty != null) {
        if (p.ch3Duty! > maxDuty) maxDuty = p.ch3Duty!;
        if (p.ch3Duty! < minDuty) minDuty = p.ch3Duty!;
      }
      if (p.ch4Duty != null) {
        if (p.ch4Duty! > maxDuty) maxDuty = p.ch4Duty!;
        if (p.ch4Duty! < minDuty) minDuty = p.ch4Duty!;
      }
      // Gain (dB): can be either sign, so track min and max.
      if (p.gainDb != null) {
        if (p.gainDb! > maxGain) maxGain = p.gainDb!;
        if (p.gainDb! < minGain) minGain = p.gainDb!;
      }
    }

    // Y-axes dynamic scaling: 20% margin above and below the data range.
    // For purely positive data (typical Vpp), keep min at 0.
    // For data with negative values (mean with DC offset), extend below zero.
    final voltageRange = maxVoltage - minVoltage;
    double minVpp;
    double maxVpp;
    if (voltageRange <= 0) {
      // All voltage values are 0 or no data — use default range.
      minVpp = -1.0;
      maxVpp = 1.0;
    } else if (minVoltage >= 0) {
      // All values are positive (typical Vpp-only): keep axis starting at 0.
      minVpp = 0.0;
      maxVpp = maxVoltage * 1.2;
    } else {
      // Negative values present (mean with DC offset): extend axis symmetrically.
      final padding = voltageRange * 0.2;
      minVpp = minVoltage - padding;
      maxVpp = maxVoltage + padding;
    }

    double minFreq = 0.0;
    double maxFreq = peakFreq > 0 ? peakFreq * 1.2 : 1.0;

    // Duty cycle: fixed 0–100% scale.
    const double finalMinDuty = 0.0;
    const double finalMaxDuty = 100.0;

    // Gain (dB) axis: 20% padding around the observed range. A flat trace
    // (all points at the same gain) would produce a zero-height range, so
    // fall back to a symmetric window around the value instead.
    double finalMinGain;
    double finalMaxGain;
    final gainSpan = maxGain - minGain;
    if (gainSpan < 0.1) {
      final center = (minGain + maxGain) / 2;
      final halfSpan = math.max(center.abs() * 0.1, 1.0);
      finalMinGain = center - halfSpan;
      finalMaxGain = center + halfSpan;
    } else {
      final gainPadding = gainSpan * 0.2;
      finalMinGain = minGain - gainPadding;
      finalMaxGain = maxGain + gainPadding;
    }

    return _AxisRanges(
      maxTime: maxTime,
      minVpp: minVpp,
      maxVpp: maxVpp,
      minFreq: minFreq,
      maxFreq: maxFreq,
      minDuty: finalMinDuty,
      maxDuty: finalMaxDuty,
      minGain: finalMinGain,
      maxGain: finalMaxGain,
    );
  }
}

// =============================================================================
// Custom Painter
// =============================================================================

class _DataLoggerPlotPainter extends CustomPainter {
  final List<DataLoggerPoint> points;
  final bool ch1VppEnabled;
  final bool ch1MeanEnabled;
  final bool ch1RmsEnabled;
  final bool ch1DutyEnabled;
  final bool ch1FreqEnabled;
  final bool ch2VppEnabled;
  final bool ch2MeanEnabled;
  final bool ch2RmsEnabled;
  final bool ch2DutyEnabled;
  final bool ch2FreqEnabled;
  final bool ch3VppEnabled;
  final bool ch3MeanEnabled;
  final bool ch3RmsEnabled;
  final bool ch3DutyEnabled;
  final bool ch3FreqEnabled;
  final bool ch4VppEnabled;
  final bool ch4MeanEnabled;
  final bool ch4RmsEnabled;
  final bool ch4DutyEnabled;
  final bool ch4FreqEnabled;
  final bool gainDbEnabled;
  final DataLoggerStatus status;
  final double totalDurationSeconds;
  final Set<String> hiddenLines;
  final Map<String, DataLoggerAlarmRule> alarmRules;
  final List<DataLoggerAlarmEvent> alarmEvents;

  /// Visible time window of the horizontal axis, in seconds.
  final double visibleMinTime;
  final double visibleMaxTime;

  _DataLoggerPlotPainter({
    required this.points,
    required this.ch1VppEnabled,
    required this.ch1MeanEnabled,
    required this.ch1RmsEnabled,
    required this.ch1DutyEnabled,
    required this.ch1FreqEnabled,
    required this.ch2VppEnabled,
    required this.ch2MeanEnabled,
    required this.ch2RmsEnabled,
    required this.ch2DutyEnabled,
    required this.ch2FreqEnabled,
    required this.ch3VppEnabled,
    required this.ch3MeanEnabled,
    required this.ch3RmsEnabled,
    required this.ch3DutyEnabled,
    required this.ch3FreqEnabled,
    required this.ch4VppEnabled,
    required this.ch4MeanEnabled,
    required this.ch4RmsEnabled,
    required this.ch4DutyEnabled,
    required this.ch4FreqEnabled,
    required this.gainDbEnabled,
    required this.status,
    this.totalDurationSeconds = 60,
    this.hiddenLines = const {},
    this.alarmRules = const {},
    this.alarmEvents = const [],
    this.visibleMinTime = 0,
    this.visibleMaxTime = 60,
  });

  /// Width of the visible time window in seconds.
  double get _visibleSpan => math.max(1e-9, visibleMaxTime - visibleMinTime);

  /// Maps a time in seconds to its horizontal pixel position.
  double _mapTime(double time, Rect plotRect) =>
      plotRect.left + ((time - visibleMinTime) / _visibleSpan) * plotRect.width;

  // Layout constants
  static const double _marginLeft = 75.0; // Left Y-axis labels + ticks
  static const double _marginRight = 75.0; // Right Y-axis labels + ticks

  /// Horizontal space reserved for the left Y-axis labels.
  ///
  /// The hover mapping uses the same values as [paint], so the cursor time
  /// matches the position of the plotted samples.
  static double effectiveMarginLeftFor(bool vppEnabled) =>
      vppEnabled ? _marginLeft : 10.0;

  /// Horizontal space reserved for the right Y-axis labels.
  static double effectiveMarginRightFor(bool freqEnabled, bool dutyEnabled) =>
      (freqEnabled || dutyEnabled) ? _marginRight : 10.0;

  static const double _marginTop = 16.0;
  static const double _marginBottom = 40.0; // X-axis labels
  /// Width reserved inside the plot for the Gain (dB) tick column, so the
  /// duty-cycle ticks can be shifted clear of it when both are shown.
  static const double _gainLabelColumnWidth = 46.0;
  static const double _legendWidth = 140.0;
  static const double _legendPadding = 8.0;
  static const double _legendItemHeight = 16.0;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) {
      // When in the setup/configuring phase, the plot area is intentionally
      // left blank — there is nothing to show yet and "No data recorded"
      // would be misleading.
      if (status != DataLoggerStatus.configuring) {
        _drawEmptyState(canvas, size);
      }
      return;
    }

    // Determine which axes to show based on selected measurements.
    // Vpp, Mean, and Rms are voltage-based — contribute to the left (voltage) axis.
    final vppEnabled =
        ch1VppEnabled ||
        ch1MeanEnabled ||
        ch1RmsEnabled ||
        ch2VppEnabled ||
        ch2MeanEnabled ||
        ch2RmsEnabled ||
        ch3VppEnabled ||
        ch3MeanEnabled ||
        ch3RmsEnabled ||
        ch4VppEnabled ||
        ch4MeanEnabled ||
        ch4RmsEnabled;
    final freqEnabled =
        ch1FreqEnabled || ch2FreqEnabled || ch3FreqEnabled || ch4FreqEnabled;
    final dutyEnabled =
        ch1DutyEnabled || ch2DutyEnabled || ch3DutyEnabled || ch4DutyEnabled;
    final effectiveMarginLeft = effectiveMarginLeftFor(vppEnabled);
    final effectiveMarginRight = effectiveMarginRightFor(
      freqEnabled,
      dutyEnabled,
    );

    final ranges = _AxisRanges.compute(
      points,
      totalDurationSeconds: totalDurationSeconds,
    );
    final plotRect = Rect.fromLTWH(
      effectiveMarginLeft,
      _marginTop,
      size.width - effectiveMarginLeft - effectiveMarginRight,
      size.height - _marginTop - _marginBottom,
    );

    if (plotRect.width <= 0 || plotRect.height <= 0) return;

    // Draw grid
    _drawGrid(
      canvas,
      plotRect,
      ranges,
      vppEnabled: vppEnabled,
      freqEnabled: freqEnabled,
      gainEnabled: gainDbEnabled,
    );

    // Draw alarm bounds behind the data, then the traces, then the markers.
    _drawAlarmThresholds(canvas, plotRect, ranges);

    // Draw data lines
    _drawDataLines(canvas, plotRect, ranges);

    _drawAlarmEventMarkers(canvas, plotRect, ranges);

    // Draw axes labels
    _drawAxesLabels(
      canvas,
      plotRect,
      ranges,
      size,
      vppEnabled: vppEnabled,
      freqEnabled: freqEnabled,
      dutyEnabled: dutyEnabled,
      gainEnabled: gainDbEnabled,
    );

    // Draw legend
    _drawLegend(canvas, plotRect, size);

    // Draw border
    final borderPaint = Paint()
      ..color = _axisColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;
    canvas.drawRect(plotRect, borderPaint);
  }

  void _drawEmptyState(Canvas canvas, Size size) {
    final textPainter = TextPainter(
      text: TextSpan(
        text: status == DataLoggerStatus.running
            ? 'Waiting for first sample...'
            : 'No data recorded',
        style: const TextStyle(color: _labelColor, fontSize: 14),
      ),
      textDirection: TextDirection.ltr,
    );
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(
        (size.width - textPainter.width) / 2,
        (size.height - textPainter.height) / 2,
      ),
    );
  }

  /// Compute a "nice" tick step size for an axis range.
  /// E.g. range=5 → step=1, range=2000 → step=500, range=10 → step=2.
  static double _tickStep(double min, double max) {
    final rawRange = max - min;
    if (rawRange <= 0) return 1.0;
    // Target ~5 ticks
    final rough = rawRange / 5;
    final magnitude = math
        .pow(10, (math.log(rough) / math.ln10).floor())
        .toDouble();
    final fraction = rough / magnitude;
    if (fraction <= 1.5) return magnitude;
    if (fraction <= 3.5) return 2.0 * magnitude;
    if (fraction <= 7.5) return 5.0 * magnitude;
    return 10.0 * magnitude;
  }

  /// Return X-axis tick positions (in raw seconds) inside the visible window
  /// that align on integer display values after conversion by [timeFactor].
  /// Used for both vertical grid lines and tick labels so they stay
  /// consistent.
  static List<double> _timeTickPositions(
    double startTime,
    double endTime,
    double timeFactor,
  ) {
    final displayStart = startTime / timeFactor;
    final displayEnd = endTime / timeFactor;
    final roughStep = (displayEnd - displayStart) / 5;
    int step;
    if (roughStep <= 1) {
      step = 1;
    } else if (roughStep <= 2) {
      step = 2;
    } else if (roughStep <= 5) {
      step = 5;
    } else if (roughStep <= 10) {
      step = 10;
    } else if (roughStep <= 15) {
      step = 15;
    } else if (roughStep <= 30) {
      step = 30;
    } else if (roughStep <= 60) {
      step = 60;
    } else {
      step = ((roughStep / 60).ceil()) * 60;
    }

    final positions = <double>[];
    final first = ((displayStart / step).ceil() * step).toDouble();
    for (double v = first; v <= displayEnd + 1e-9; v += step) {
      positions.add(v * timeFactor);
    }
    return positions;
  }

  void _drawGrid(
    Canvas canvas,
    Rect plotRect,
    _AxisRanges ranges, {
    required bool vppEnabled,
    required bool freqEnabled,
    required bool gainEnabled,
  }) {
    final gridPaint = Paint()
      ..color = _gridColor
      ..strokeWidth = 0.5;

    // Horizontal grid lines — use Vpp ticks when Vpp is measured,
    // otherwise fall back to Freq ticks.
    if (vppEnabled) {
      final vppStep = _tickStep(ranges.niceMinVpp, ranges.niceMaxVpp);
      double v = ranges.niceMinVpp;
      while (v <= ranges.niceMaxVpp + 0.001) {
        final y = _mapValueToY(
          v,
          ranges.niceMinVpp,
          ranges.niceMaxVpp,
          plotRect,
        );
        canvas.drawLine(
          Offset(plotRect.left, y),
          Offset(plotRect.right, y),
          gridPaint,
        );
        v += vppStep;
      }
    } else if (freqEnabled) {
      final freqStep = _tickStep(ranges.niceMinFreq, ranges.niceMaxFreq);
      double f = ranges.niceMinFreq;
      while (f <= ranges.niceMaxFreq + 0.001) {
        final y = _mapValueToY(
          f,
          ranges.niceMinFreq,
          ranges.niceMaxFreq,
          plotRect,
        );
        canvas.drawLine(
          Offset(plotRect.left, y),
          Offset(plotRect.right, y),
          gridPaint,
        );
        f += freqStep;
      }
    } else if (gainEnabled) {
      final gainStep = _tickStep(ranges.minGain, ranges.maxGain);
      double g = ranges.minGain;
      while (g <= ranges.maxGain + 0.001) {
        final y = _mapValueToY(g, ranges.minGain, ranges.maxGain, plotRect);
        canvas.drawLine(
          Offset(plotRect.left, y),
          Offset(plotRect.right, y),
          gridPaint,
        );
        g += gainStep;
      }
    }

    // Vertical grid lines (Time) — integer display values of the visible
    // window converted back to raw seconds, so grid lines align with the
    // integer labels.
    final (timeFactor, _) = _timeUnitInfo(_visibleSpan);
    final tickPositions = _timeTickPositions(
      visibleMinTime,
      visibleMaxTime,
      timeFactor,
    );
    for (final t in tickPositions) {
      final x = _mapTime(t, plotRect);
      canvas.drawLine(
        Offset(x, plotRect.top),
        Offset(x, plotRect.bottom),
        gridPaint,
      );
    }
  }

  double _mapValueToY(
    double value,
    double axisMin,
    double axisMax,
    Rect plotRect,
  ) {
    return plotRect.bottom -
        ((value - axisMin) / (axisMax - axisMin)) * plotRect.height;
  }

  void _drawDataLines(Canvas canvas, Rect plotRect, _AxisRanges ranges) {
    if (points.length < 2) return;

    // Traces extending beyond the visible time window are clipped to the
    // plot area while zoomed.
    canvas.save();
    canvas.clipRect(plotRect);

    final vppRange = ranges.niceMaxVpp - ranges.niceMinVpp;
    final freqRange = ranges.niceMaxFreq - ranges.niceMinFreq;

    /// Map data value to pixel coordinate.
    double mapTime(double t) => _mapTime(t, plotRect);
    double mapVpp(double v) =>
        plotRect.bottom -
        ((v - ranges.niceMinVpp) / vppRange) * plotRect.height;
    double mapFreq(double f) =>
        plotRect.bottom -
        ((f - ranges.niceMinFreq) / freqRange) * plotRect.height;
    final dutyRange = ranges.maxDuty - ranges.minDuty;
    double mapDuty(double d) =>
        plotRect.bottom - ((d - ranges.minDuty) / dutyRange) * plotRect.height;
    final gainRange = ranges.maxGain - ranges.minGain;
    double mapGain(double g) =>
        plotRect.bottom - ((g - ranges.minGain) / gainRange) * plotRect.height;

    void drawLine(
      List<Offset> pts,
      Color color,
      String label, {
      bool dashed = false,
      bool dotted = false,
    }) {
      if (pts.length < 2) return;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.5
        ..style = PaintingStyle.stroke;
      if (dotted) {
        final path = Path();
        path.addPolygon(pts, false);
        canvas.drawPath(_dashPath(path, 2, 6), paint);
      } else if (dashed) {
        final path = Path();
        path.addPolygon(pts, false);
        canvas.drawPath(_dashPath(path, 6, 4), paint);
      } else {
        final path = Path();
        path.addPolygon(pts, false);
        canvas.drawPath(path, paint);
      }
    }

    // Build line segments for CH1 Vpp
    if (ch1VppEnabled) {
      if (!hiddenLines.contains('ch1_vpp')) {
        final ch1VppPts = <Offset>[];
        for (final p in points) {
          if (p.ch1Vpp != null) {
            ch1VppPts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch1Vpp!)));
          }
        }
        drawLine(ch1VppPts, _ch1Color, 'CH1 Vpp', dashed: false);
      }
    }
    // Build line segments for CH1 Mean
    if (ch1MeanEnabled) {
      if (!hiddenLines.contains('ch1_mean')) {
        final ch1MeanPts = <Offset>[];
        for (final p in points) {
          if (p.ch1Mean != null) {
            ch1MeanPts.add(
              Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch1Mean!)),
            );
          }
        }
        drawLine(ch1MeanPts, _ch1MeanColor, 'CH1 Mean', dashed: true);
      }
    }
    // Build line segments for CH1 Rms
    if (ch1RmsEnabled) {
      if (!hiddenLines.contains('ch1_rms')) {
        final ch1RmsPts = <Offset>[];
        for (final p in points) {
          if (p.ch1Rms != null) {
            ch1RmsPts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch1Rms!)));
          }
        }
        drawLine(ch1RmsPts, _ch1MeanColor, 'CH1 Rms', dashed: false);
      }
    }
    // Build line segments for CH1 Duty
    if (ch1DutyEnabled) {
      if (!hiddenLines.contains('ch1_duty')) {
        final ch1DutyPts = <Offset>[];
        for (final p in points) {
          if (p.ch1Duty != null) {
            ch1DutyPts.add(
              Offset(mapTime(p.elapsedSeconds), mapDuty(p.ch1Duty!)),
            );
          }
        }
        drawLine(ch1DutyPts, _ch1Color, 'CH1 Duty', dotted: true);
      }
    }
    if (ch1FreqEnabled) {
      if (!hiddenLines.contains('ch1_freq')) {
        final ch1FreqPts = <Offset>[];
        for (final p in points) {
          if (p.ch1Freq != null) {
            ch1FreqPts.add(
              Offset(mapTime(p.elapsedSeconds), mapFreq(p.ch1Freq!)),
            );
          }
        }
        drawLine(ch1FreqPts, _ch1Color, 'CH1 Freq', dashed: true);
      }
    }

    // Build line segments for CH2 Vpp
    if (ch2VppEnabled) {
      if (!hiddenLines.contains('ch2_vpp')) {
        final ch2VppPts = <Offset>[];
        for (final p in points) {
          if (p.ch2Vpp != null) {
            ch2VppPts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch2Vpp!)));
          }
        }
        drawLine(ch2VppPts, _ch2Color, 'CH2 Vpp', dashed: false);
      }
    }
    // Build line segments for CH2 Mean
    if (ch2MeanEnabled) {
      if (!hiddenLines.contains('ch2_mean')) {
        final ch2MeanPts = <Offset>[];
        for (final p in points) {
          if (p.ch2Mean != null) {
            ch2MeanPts.add(
              Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch2Mean!)),
            );
          }
        }
        drawLine(ch2MeanPts, _ch2MeanColor, 'CH2 Mean', dashed: true);
      }
    }
    // Build line segments for CH2 Rms
    if (ch2RmsEnabled) {
      if (!hiddenLines.contains('ch2_rms')) {
        final ch2RmsPts = <Offset>[];
        for (final p in points) {
          if (p.ch2Rms != null) {
            ch2RmsPts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch2Rms!)));
          }
        }
        drawLine(ch2RmsPts, _ch2MeanColor, 'CH2 Rms', dashed: false);
      }
    }
    // Build line segments for CH2 Duty
    if (ch2DutyEnabled) {
      if (!hiddenLines.contains('ch2_duty')) {
        final ch2DutyPts = <Offset>[];
        for (final p in points) {
          if (p.ch2Duty != null) {
            ch2DutyPts.add(
              Offset(mapTime(p.elapsedSeconds), mapDuty(p.ch2Duty!)),
            );
          }
        }
        drawLine(ch2DutyPts, _ch2Color, 'CH2 Duty', dotted: true);
      }
    }
    if (ch2FreqEnabled) {
      if (!hiddenLines.contains('ch2_freq')) {
        final ch2FreqPts = <Offset>[];
        for (final p in points) {
          if (p.ch2Freq != null) {
            ch2FreqPts.add(
              Offset(mapTime(p.elapsedSeconds), mapFreq(p.ch2Freq!)),
            );
          }
        }
        drawLine(ch2FreqPts, _ch2Color, 'CH2 Freq', dashed: true);
      }
    }

    // Build line segments for CH3 measurements
    if (ch3VppEnabled && !hiddenLines.contains('ch3_vpp')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch3Vpp != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch3Vpp!)));
        }
      }
      drawLine(pts, _ch3Color, 'CH3 Vpp', dashed: false);
    }
    if (ch3MeanEnabled && !hiddenLines.contains('ch3_mean')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch3Mean != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch3Mean!)));
        }
      }
      drawLine(pts, _ch3MeanColor, 'CH3 Mean', dashed: true);
    }
    if (ch3RmsEnabled && !hiddenLines.contains('ch3_rms')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch3Rms != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch3Rms!)));
        }
      }
      drawLine(pts, _ch3MeanColor, 'CH3 Rms', dashed: false);
    }
    if (ch3DutyEnabled && !hiddenLines.contains('ch3_duty')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch3Duty != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapDuty(p.ch3Duty!)));
        }
      }
      drawLine(pts, _ch3Color, 'CH3 Duty', dotted: true);
    }
    if (ch3FreqEnabled && !hiddenLines.contains('ch3_freq')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch3Freq != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapFreq(p.ch3Freq!)));
        }
      }
      drawLine(pts, _ch3Color, 'CH3 Freq', dashed: true);
    }

    // Build line segments for CH4 measurements
    if (ch4VppEnabled && !hiddenLines.contains('ch4_vpp')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch4Vpp != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch4Vpp!)));
        }
      }
      drawLine(pts, _ch4Color, 'CH4 Vpp', dashed: false);
    }
    if (ch4MeanEnabled && !hiddenLines.contains('ch4_mean')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch4Mean != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch4Mean!)));
        }
      }
      drawLine(pts, _ch4MeanColor, 'CH4 Mean', dashed: true);
    }
    if (ch4RmsEnabled && !hiddenLines.contains('ch4_rms')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch4Rms != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapVpp(p.ch4Rms!)));
        }
      }
      drawLine(pts, _ch4MeanColor, 'CH4 Rms', dashed: false);
    }
    if (ch4DutyEnabled && !hiddenLines.contains('ch4_duty')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch4Duty != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapDuty(p.ch4Duty!)));
        }
      }
      drawLine(pts, _ch4Color, 'CH4 Duty', dotted: true);
    }
    if (ch4FreqEnabled && !hiddenLines.contains('ch4_freq')) {
      final pts = <Offset>[];
      for (final p in points) {
        if (p.ch4Freq != null) {
          pts.add(Offset(mapTime(p.elapsedSeconds), mapFreq(p.ch4Freq!)));
        }
      }
      drawLine(pts, _ch4Color, 'CH4 Freq', dashed: true);
    }

    // Cross-channel voltage gain in dB — drawn solid so it stands out as the
    // primary RF figure of merit, and in its own color.
    if (gainDbEnabled) {
      if (!hiddenLines.contains('gain_db')) {
        final gainPts = <Offset>[];
        for (final p in points) {
          if (p.gainDb != null) {
            gainPts.add(Offset(mapTime(p.elapsedSeconds), mapGain(p.gainDb!)));
          }
        }
        drawLine(gainPts, _gainColor, 'Gain (dB)', dashed: false);
      }
    }

    canvas.restore();
  }

  /// Draws configured alarm bounds as dashed horizontal lines.
  void _drawAlarmThresholds(Canvas canvas, Rect plotRect, _AxisRanges ranges) {
    if (alarmRules.isEmpty) return;
    final paint = Paint()
      ..color = Colors.redAccent.withValues(alpha: 0.55)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.clipRect(plotRect);
    for (final entry in alarmRules.entries) {
      final rule = entry.value;
      if (!rule.isActive) continue;
      final parameter = dataLoggerParameterById(entry.key);
      if (parameter == null ||
          !_isParameterEnabled(parameter) ||
          hiddenLines.contains(entry.key)) {
        continue;
      }
      for (final bound in [rule.lower, rule.upper]) {
        if (bound == null) continue;
        final y = _axisY(parameter.axis, bound, ranges, plotRect);
        if (!y.isFinite || y < plotRect.top || y > plotRect.bottom) continue;
        final path = Path()
          ..moveTo(plotRect.left, y)
          ..lineTo(plotRect.right, y);
        canvas.drawPath(_dashPath(path, 5, 4), paint);
      }
    }
    canvas.restore();
  }

  /// Marks alarm events with a faint vertical line and a dot at the value.
  void _drawAlarmEventMarkers(
    Canvas canvas,
    Rect plotRect,
    _AxisRanges ranges,
  ) {
    if (alarmEvents.isEmpty || ranges.niceMaxTime <= 0) return;
    final linePaint = Paint()
      ..color = Colors.redAccent.withValues(alpha: 0.35)
      ..strokeWidth = 1.0;
    final dotPaint = Paint()..color = Colors.redAccent;

    canvas.save();
    canvas.clipRect(plotRect);
    final limit = math.min(alarmEvents.length, 500);
    for (var i = 0; i < limit; i++) {
      final event = alarmEvents[i];
      final x = _mapTime(event.elapsedSeconds, plotRect);
      if (x < plotRect.left || x > plotRect.right) continue;
      canvas.drawLine(
        Offset(x, plotRect.top),
        Offset(x, plotRect.bottom),
        linePaint,
      );
      final parameter = dataLoggerParameterById(event.parameterId);
      if (parameter == null) continue;
      final y = _axisY(parameter.axis, event.value, ranges, plotRect);
      if (y.isFinite && y >= plotRect.top && y <= plotRect.bottom) {
        canvas.drawCircle(Offset(x, y), 2.5, dotPaint);
      }
    }
    canvas.restore();
  }

  /// Maps a value of [axis] to its pixel row.
  double _axisY(
    DataLoggerAxis axis,
    double value,
    _AxisRanges ranges,
    Rect plotRect,
  ) {
    double scale(double min, double max) {
      if (max <= min) return double.nan;
      return _mapValueToY(value, min, max, plotRect);
    }

    return switch (axis) {
      DataLoggerAxis.voltage => scale(ranges.niceMinVpp, ranges.niceMaxVpp),
      DataLoggerAxis.frequency => scale(ranges.niceMinFreq, ranges.niceMaxFreq),
      DataLoggerAxis.duty => scale(ranges.minDuty, ranges.maxDuty),
      DataLoggerAxis.gain => scale(ranges.minGain, ranges.maxGain),
    };
  }

  /// Whether the line belonging to [parameter] is enabled on this plot.
  bool _isParameterEnabled(DataLoggerParameter parameter) =>
      switch (parameter.id) {
        'ch1_vpp' => ch1VppEnabled,
        'ch1_mean' => ch1MeanEnabled,
        'ch1_rms' => ch1RmsEnabled,
        'ch1_duty' => ch1DutyEnabled,
        'ch1_freq' => ch1FreqEnabled,
        'ch2_vpp' => ch2VppEnabled,
        'ch2_mean' => ch2MeanEnabled,
        'ch2_rms' => ch2RmsEnabled,
        'ch2_duty' => ch2DutyEnabled,
        'ch2_freq' => ch2FreqEnabled,
        'ch3_vpp' => ch3VppEnabled,
        'ch3_mean' => ch3MeanEnabled,
        'ch3_rms' => ch3RmsEnabled,
        'ch3_duty' => ch3DutyEnabled,
        'ch3_freq' => ch3FreqEnabled,
        'ch4_vpp' => ch4VppEnabled,
        'ch4_mean' => ch4MeanEnabled,
        'ch4_rms' => ch4RmsEnabled,
        'ch4_duty' => ch4DutyEnabled,
        'ch4_freq' => ch4FreqEnabled,
        'gain_db' => gainDbEnabled,
        _ => false,
      };

  Path _dashPath(Path source, double dashLength, double gapLength) {
    final result = Path();
    for (final metric in source.computeMetrics()) {
      double distance = 0;
      while (distance < metric.length) {
        final next = distance + dashLength;
        result.addPath(
          metric.extractPath(distance, next.clamp(0, metric.length)),
          Offset.zero,
        );
        distance = next + gapLength;
      }
    }
    return result;
  }

  /// Returns (conversionFactor, unitSuffix) for the X-axis time unit
  /// based on the total recording duration.
  ///
  /// - < 2 min → seconds
  /// - 2 min up to < 2 hours → minutes
  /// - >= 2 hours → hours
  static (double, String) _timeUnitInfo(double totalDurationSeconds) {
    if (totalDurationSeconds >= 7200) {
      return (3600.0, 'h');
    } else if (totalDurationSeconds >= 120) {
      return (60.0, 'min');
    } else {
      return (1.0, 's');
    }
  }

  void _drawAxesLabels(
    Canvas canvas,
    Rect plotRect,
    _AxisRanges ranges,
    Size size, {
    required bool vppEnabled,
    required bool freqEnabled,
    bool dutyEnabled = false,
    bool gainEnabled = false,
  }) {
    final textStyle = TextStyle(color: _labelColor, fontSize: 10);
    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    // Left Y-axis label (Voltage) — shown when any voltage measurement is enabled
    if (vppEnabled) {
      textPainter.text = TextSpan(text: 'Voltage (V)', style: textStyle);
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(4, plotRect.top + (plotRect.height - textPainter.height) / 2),
      );
    }

    // Right Y-axis label (Frequency) — only when Freq measurements are enabled
    if (freqEnabled) {
      textPainter.text = TextSpan(text: 'Freq (Hz)', style: textStyle);
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(
          size.width - textPainter.width - 4,
          plotRect.top + (plotRect.height - textPainter.height) / 2,
        ),
      );
    }

    // X-axis label (Time) — choose seconds / minutes / hours based on the
    // visible span, so a zoomed-in window uses finer units.
    final (timeFactor, timeUnit) = _timeUnitInfo(_visibleSpan);
    textPainter.text = TextSpan(text: 'Time ($timeUnit)', style: textStyle);
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(
        plotRect.left + (plotRect.width - textPainter.width) / 2,
        size.height - textPainter.height - 2,
      ),
    );

    // Y-axis tick labels (left: Voltage at each tick)
    if (vppEnabled) {
      final vppStep = _tickStep(ranges.niceMinVpp, ranges.niceMaxVpp);
      double v = ranges.niceMinVpp;
      while (v <= ranges.niceMaxVpp + 0.001) {
        final y = _mapValueToY(
          v,
          ranges.niceMinVpp,
          ranges.niceMaxVpp,
          plotRect,
        );
        textPainter.text = TextSpan(
          text: _formatAxisValue(v),
          style: textStyle,
        );
        textPainter.layout();
        textPainter.paint(
          canvas,
          Offset(
            plotRect.left - textPainter.width - 4,
            y - textPainter.height / 2,
          ),
        );
        v += vppStep;
      }
      // Always show the 0 label when the axis spans across zero and
      // the tick step didn't already place a label at exactly 0.
      if (ranges.niceMinVpp < 0 && ranges.niceMaxVpp > 0) {
        final zeroOnTick =
            ((0 - ranges.niceMinVpp) / vppStep) % 1.0 < 0.001 ||
            ((0 - ranges.niceMinVpp) / vppStep) % 1.0 > 0.999;
        if (!zeroOnTick) {
          final zeroY = _mapValueToY(
            0,
            ranges.niceMinVpp,
            ranges.niceMaxVpp,
            plotRect,
          );
          textPainter.text = TextSpan(text: '0', style: textStyle);
          textPainter.layout();
          textPainter.paint(
            canvas,
            Offset(
              plotRect.left - textPainter.width - 4,
              zeroY - textPainter.height / 2,
            ),
          );
        }
      }
    }

    // Y-axis tick labels (right: Freq at each tick)
    if (freqEnabled) {
      final freqStep = _tickStep(ranges.niceMinFreq, ranges.niceMaxFreq);
      double f = ranges.niceMinFreq;
      while (f <= ranges.niceMaxFreq + 0.001) {
        final y = _mapValueToY(
          f,
          ranges.niceMinFreq,
          ranges.niceMaxFreq,
          plotRect,
        );
        textPainter.text = TextSpan(
          text: _formatAxisValue(f),
          style: textStyle,
        );
        textPainter.layout();
        textPainter.paint(
          canvas,
          Offset(plotRect.right + 4, y - textPainter.height / 2),
        );
        f += freqStep;
      }
    }

    // Y-axis tick labels (left inner: Gain in dB) — drawn in the innermost
    // column inside the plot area, next to the left Y-axis. The "dB" suffix
    // distinguishes these ticks from the duty-cycle ticks ("%") that share
    // the same inner-left area.
    if (gainEnabled) {
      final gainStep = _tickStep(ranges.minGain, ranges.maxGain);
      double g = ranges.minGain;
      while (g <= ranges.maxGain + 0.001) {
        final y = _mapValueToY(g, ranges.minGain, ranges.maxGain, plotRect);
        textPainter.text = TextSpan(
          text: '${_formatDbValue(g)}dB',
          style: textStyle,
        );
        textPainter.layout();
        textPainter.paint(
          canvas,
          Offset(plotRect.left + 4, y - textPainter.height / 2),
        );
        g += gainStep;
      }
      // Always mark 0 dB (unity gain), the reference point of a gain plot.
      // The tick loop only lands on it when the step happens to divide it.
      final zeroOnTick =
          ((0 - ranges.minGain) / gainStep) % 1.0 < 0.001 ||
          ((0 - ranges.minGain) / gainStep) % 1.0 > 0.999;
      if (!zeroOnTick) {
        final zeroY = _mapValueToY(0, ranges.minGain, ranges.maxGain, plotRect);
        textPainter.text = TextSpan(
          text: '${_formatDbValue(0)}dB',
          style: textStyle,
        );
        textPainter.layout();
        textPainter.paint(
          canvas,
          Offset(plotRect.left + 4, zeroY - textPainter.height / 2),
        );
      }
    }

    // Y-axis tick labels (left inner: Duty cycle in %) — placed between
    // the voltage labels and the plot area on the left side. Shifted right
    // of the gain column when both inner axes are active.
    if (dutyEnabled) {
      final dutyStep = _tickStep(ranges.minDuty, ranges.maxDuty);
      final dutyLabelLeft =
          plotRect.left + 4 + (gainEnabled ? _gainLabelColumnWidth : 0.0);
      double d = ranges.minDuty;
      while (d <= ranges.maxDuty + 0.001) {
        final y = _mapValueToY(d, ranges.minDuty, ranges.maxDuty, plotRect);
        textPainter.text = TextSpan(
          text: '${d.toStringAsFixed(0)}%',
          style: textStyle,
        );
        textPainter.layout();
        // Place duty labels inside the plot area, to the right of the left Y-axis.
        textPainter.paint(
          canvas,
          Offset(dutyLabelLeft, y - textPainter.height / 2),
        );
        d += dutyStep;
      }
    }

    // X-axis tick labels — integer display values (s/min/h), grid lines
    // are already aligned from _drawGrid.
    final tickPositions = _timeTickPositions(
      visibleMinTime,
      visibleMaxTime,
      timeFactor,
    );
    for (final t in tickPositions) {
      final x = _mapTime(t, plotRect);
      final displayVal = (t / timeFactor).round();
      textPainter.text = TextSpan(
        text: displayVal.toString(),
        style: textStyle,
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(x - textPainter.width / 2, plotRect.bottom + 4),
      );
    }

    // Always label the right edge of the visible window. A fractional edge
    // value keeps one decimal so the label matches the plotted position.
    final lastDisplayValue = visibleMaxTime / timeFactor;
    final lastText = (lastDisplayValue - lastDisplayValue.round()).abs() < 0.05
        ? lastDisplayValue.round().toString()
        : lastDisplayValue.toStringAsFixed(1);
    textPainter.text = TextSpan(text: lastText, style: textStyle);
    textPainter.layout();
    textPainter.paint(
      canvas,
      Offset(plotRect.right - textPainter.width / 2, plotRect.bottom + 4),
    );
  }

  void _drawLegend(Canvas canvas, Rect plotRect, Size size) {
    final items = <_LegendItem>[];

    if (ch1VppEnabled) {
      items.add(_LegendItem('CH1 Vpp', _ch1Color, false));
    }
    if (ch1MeanEnabled) {
      items.add(_LegendItem('CH1 Mean', _ch1MeanColor, true));
    }
    if (ch1RmsEnabled) {
      items.add(_LegendItem('CH1 Rms', _ch1MeanColor, false));
    }
    if (ch1DutyEnabled) {
      items.add(_LegendItem('CH1 Duty', _ch1Color, false, dotted: true));
    }
    if (ch1FreqEnabled) {
      items.add(_LegendItem('CH1 Freq', _ch1Color, true));
    }
    if (ch2VppEnabled) {
      items.add(_LegendItem('CH2 Vpp', _ch2Color, false));
    }
    if (ch2MeanEnabled) {
      items.add(_LegendItem('CH2 Mean', _ch2MeanColor, true));
    }
    if (ch2RmsEnabled) {
      items.add(_LegendItem('CH2 Rms', _ch2MeanColor, false));
    }
    if (ch2DutyEnabled) {
      items.add(_LegendItem('CH2 Duty', _ch2Color, false, dotted: true));
    }
    if (ch2FreqEnabled) {
      items.add(_LegendItem('CH2 Freq', _ch2Color, true));
    }
    if (ch3VppEnabled) {
      items.add(_LegendItem('CH3 Vpp', _ch3Color, false));
    }
    if (ch3MeanEnabled) {
      items.add(_LegendItem('CH3 Mean', _ch3MeanColor, true));
    }
    if (ch3RmsEnabled) {
      items.add(_LegendItem('CH3 Rms', _ch3MeanColor, false));
    }
    if (ch3DutyEnabled) {
      items.add(_LegendItem('CH3 Duty', _ch3Color, false, dotted: true));
    }
    if (ch3FreqEnabled) {
      items.add(_LegendItem('CH3 Freq', _ch3Color, true));
    }
    if (ch4VppEnabled) {
      items.add(_LegendItem('CH4 Vpp', _ch4Color, false));
    }
    if (ch4MeanEnabled) {
      items.add(_LegendItem('CH4 Mean', _ch4MeanColor, true));
    }
    if (ch4RmsEnabled) {
      items.add(_LegendItem('CH4 Rms', _ch4MeanColor, false));
    }
    if (ch4DutyEnabled) {
      items.add(_LegendItem('CH4 Duty', _ch4Color, false, dotted: true));
    }
    if (ch4FreqEnabled) {
      items.add(_LegendItem('CH4 Freq', _ch4Color, true));
    }
    if (gainDbEnabled) {
      items.add(_LegendItem('Gain (dB)', _gainColor, false));
    }
    if (items.isEmpty) return;

    final legendHeight = items.length * _legendItemHeight + _legendPadding * 2;
    final legendRect = Rect.fromLTWH(
      plotRect.right - _legendWidth - 8,
      plotRect.top + 8,
      _legendWidth,
      legendHeight,
    );

    // Background
    final bgPaint = Paint()..color = const Color(0xB00A192F);
    canvas.drawRRect(
      RRect.fromRectAndRadius(legendRect, const Radius.circular(4)),
      bgPaint,
    );

    // Border
    canvas.drawRRect(
      RRect.fromRectAndRadius(legendRect, const Radius.circular(4)),
      Paint()
        ..color = _axisColor.withValues(alpha: 0.5)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.5,
    );

    // Items
    final textPainter = TextPainter(textDirection: TextDirection.ltr);
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final y = legendRect.top + _legendPadding + i * _legendItemHeight;

      // Line sample
      final lineStart = Offset(
        legendRect.left + 8,
        y + _legendItemHeight / 2 - 1,
      );
      final lineEnd = Offset(
        legendRect.left + 28,
        y + _legendItemHeight / 2 - 1,
      );
      final linePaint = Paint()
        ..color = item.color
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke;

      if (item.dotted) {
        final path = Path();
        path.moveTo(lineStart.dx, lineStart.dy);
        path.lineTo(lineEnd.dx, lineEnd.dy);
        canvas.drawPath(_dashPath(path, 2, 6), linePaint);
      } else if (item.dashed) {
        final path = Path();
        path.moveTo(lineStart.dx, lineStart.dy);
        path.lineTo(lineEnd.dx, lineEnd.dy);
        canvas.drawPath(_dashPath(path, 4, 3), linePaint);
      } else {
        canvas.drawLine(lineStart, lineEnd, linePaint);
      }

      // Label
      textPainter.text = TextSpan(
        text: item.label,
        style: const TextStyle(color: Colors.white70, fontSize: 10),
      );
      textPainter.layout();
      textPainter.paint(canvas, Offset(lineEnd.dx + 6, y));
    }
  }

  @override
  bool shouldRepaint(covariant _DataLoggerPlotPainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.points.length != points.length ||
        oldDelegate.ch1VppEnabled != ch1VppEnabled ||
        oldDelegate.ch1MeanEnabled != ch1MeanEnabled ||
        oldDelegate.ch1RmsEnabled != ch1RmsEnabled ||
        oldDelegate.ch1DutyEnabled != ch1DutyEnabled ||
        oldDelegate.ch1FreqEnabled != ch1FreqEnabled ||
        oldDelegate.ch2VppEnabled != ch2VppEnabled ||
        oldDelegate.ch2MeanEnabled != ch2MeanEnabled ||
        oldDelegate.ch2RmsEnabled != ch2RmsEnabled ||
        oldDelegate.ch2DutyEnabled != ch2DutyEnabled ||
        oldDelegate.ch2FreqEnabled != ch2FreqEnabled ||
        oldDelegate.ch3VppEnabled != ch3VppEnabled ||
        oldDelegate.ch3MeanEnabled != ch3MeanEnabled ||
        oldDelegate.ch3RmsEnabled != ch3RmsEnabled ||
        oldDelegate.ch3DutyEnabled != ch3DutyEnabled ||
        oldDelegate.ch3FreqEnabled != ch3FreqEnabled ||
        oldDelegate.ch4VppEnabled != ch4VppEnabled ||
        oldDelegate.ch4MeanEnabled != ch4MeanEnabled ||
        oldDelegate.ch4RmsEnabled != ch4RmsEnabled ||
        oldDelegate.ch4DutyEnabled != ch4DutyEnabled ||
        oldDelegate.ch4FreqEnabled != ch4FreqEnabled ||
        oldDelegate.gainDbEnabled != gainDbEnabled ||
        oldDelegate.alarmRules != alarmRules ||
        oldDelegate.alarmEvents != alarmEvents ||
        oldDelegate.alarmEvents.length != alarmEvents.length ||
        oldDelegate.status != status ||
        oldDelegate.totalDurationSeconds != totalDurationSeconds ||
        oldDelegate.visibleMinTime != visibleMinTime ||
        oldDelegate.visibleMaxTime != visibleMaxTime ||
        oldDelegate.hiddenLines != hiddenLines;
  }
}

// =============================================================================
// Legend Item
// =============================================================================

class _LegendItem {
  final String label;
  final Color color;
  final bool dashed;
  final bool dotted;

  const _LegendItem(this.label, this.color, this.dashed, {this.dotted = false});
}

// =============================================================================
// Formatting Helpers
// =============================================================================

/// Format a gain value for a dB axis tick label.
///
/// Unlike [_formatAxisValue], no SI prefix is applied — a decibel is already
/// a logarithmic unit, so a value below 1 must not be rendered as "milli".
/// Precision increases as the values get smaller so that neighbouring ticks
/// stay distinguishable.
String _formatDbValue(double value) {
  if (value == 0) return '0';
  final abs = value.abs();
  if (abs >= 100) return value.toStringAsFixed(0);
  if (abs >= 1) return value.toStringAsFixed(1);
  return value.toStringAsFixed(2);
}

String _formatAxisValue(double value) {
  if (value == 0) return '0';
  if (value.abs() >= 1e6) {
    return '${(value / 1e6).toStringAsFixed(1)}M';
  } else if (value.abs() >= 1e3) {
    return '${(value / 1e3).toStringAsFixed(1)}k';
  } else if (value.abs() >= 1) {
    return value.toStringAsFixed(1);
  } else if (value.abs() >= 1e-3) {
    return '${(value * 1e3).toStringAsFixed(1)}m';
  } else if (value.abs() >= 1e-6) {
    return '${(value * 1e6).toStringAsFixed(1)}µ';
  } else {
    return value.toStringAsExponential(1);
  }
}
