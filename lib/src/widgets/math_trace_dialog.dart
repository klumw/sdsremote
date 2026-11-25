import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../instrument/measurement.dart' show formatMeasurementValue;
import '../waveform/math_filters.dart';
import '../waveform/math_trace.dart';
import '../waveform/math_trace_controller.dart';
import '../waveform/waveform_models.dart';
import 'section_frame.dart';
import 'trigger_controls.dart';

/// Popup for configuring the four Math traces M1–M4.
///
/// Settings are applied live: every edit calls [onSettingsChanged], the parent
/// updates the controller, and the [ListenableBuilder] below refreshes the
/// readout without an Apply step.
class MathTraceDialog extends StatelessWidget {
  const MathTraceDialog({
    super.key,
    required this.controller,
    required this.onSettingsChanged,
  });

  final MathTraceController controller;
  final void Function(int index, MathTraceSettings settings) onSettingsChanged;

  @override
  Widget build(BuildContext context) {
    final windowSize = MediaQuery.sizeOf(context);
    final dialogHeight = math
        .min(660.0, windowSize.height - 24)
        .clamp(420.0, 660.0)
        .toDouble();
    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: const Color(0xFF0B1A2F),
      child: SizedBox(
        width: 700,
        height: dialogHeight,
        child: MathTracePanel(
          controller: controller,
          onSettingsChanged: onSettingsChanged,
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}

/// Floating Math Setup panel for the waveform view.
///
/// It stays inside the bounds of its parent and is moved by dragging the
/// header. The parent places it after the plot in a [Stack], so the chart
/// remains interactive outside the panel.
class MathTraceFloatingPanel extends StatefulWidget {
  const MathTraceFloatingPanel({
    super.key,
    required this.controller,
    required this.onSettingsChanged,
    required this.onClose,
    this.initialOffset,
    this.onMoved,
    this.width = 700,
    this.height = 660,
  });

  final MathTraceController controller;
  final void Function(int index, MathTraceSettings settings) onSettingsChanged;
  final VoidCallback onClose;

  /// Top-left position inside the parent when the panel opens; null centers
  /// it. The owner can keep the last position for the next open.
  final Offset? initialOffset;

  /// Reports the position after every drag so the owner can remember it.
  final ValueChanged<Offset>? onMoved;

  final double width;
  final double height;

  @override
  State<MathTraceFloatingPanel> createState() => _MathTraceFloatingPanelState();
}

class _MathTraceFloatingPanelState extends State<MathTraceFloatingPanel> {
  /// Gap to the parent edges so the panel border stays fully visible.
  static const double _edgeGap = 8;

  /// Top-left position inside the parent; null centers the panel.
  late Offset? _offset = widget.initialOffset;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final panelWidth = math.min(
          widget.width,
          math.max(0.0, constraints.maxWidth - 2 * _edgeGap),
        );
        final panelHeight = math.min(
          widget.height,
          math.max(0.0, constraints.maxHeight - 2 * _edgeGap),
        );
        final maxLeft = math.max(
          _edgeGap,
          constraints.maxWidth - panelWidth - _edgeGap,
        );
        final maxTop = math.max(
          _edgeGap,
          constraints.maxHeight - panelHeight - _edgeGap,
        );
        final centered = Offset(
          (constraints.maxWidth - panelWidth) / 2,
          (constraints.maxHeight - panelHeight) / 2,
        );
        final requested = _offset ?? centered;
        final left = requested.dx.clamp(_edgeGap, maxLeft);
        final top = requested.dy.clamp(_edgeGap, maxTop);
        return Stack(
          children: [
            Positioned(
              left: left,
              top: top,
              width: panelWidth,
              height: panelHeight,
              child: Material(
                key: const ValueKey('math-floating-panel'),
                color: const Color(0xFF0B1A2F),
                elevation: 12,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: const BorderSide(color: Color(0xFF475569)),
                ),
                clipBehavior: Clip.antiAlias,
                child: MathTracePanel(
                  controller: widget.controller,
                  onSettingsChanged: widget.onSettingsChanged,
                  onClose: widget.onClose,
                  onDrag: (delta) {
                    final next = Offset(
                      (left + delta.dx).clamp(_edgeGap, maxLeft),
                      (top + delta.dy).clamp(_edgeGap, maxTop),
                    );
                    setState(() => _offset = next);
                    widget.onMoved?.call(next);
                  },
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Content of the Math Setup panel, shared by the popup and the floating
/// panel inside the waveform view.
class MathTracePanel extends StatefulWidget {
  const MathTracePanel({
    super.key,
    required this.controller,
    required this.onSettingsChanged,
    required this.onClose,
    this.onDrag,
  });

  final MathTraceController controller;
  final void Function(int index, MathTraceSettings settings) onSettingsChanged;
  final VoidCallback onClose;

  /// Receives the pointer delta while the header is dragged. When null the
  /// header is static (popup mode).
  final ValueChanged<Offset>? onDrag;

  @override
  State<MathTracePanel> createState() => _MathTracePanelState();
}

class _MathTracePanelState extends State<MathTracePanel>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: MathTraceController.slotCount, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  void _update(int index, MathTraceSettings settings) {
    widget.onSettingsChanged(index, settings);
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        _buildHeader(),
        TabBar(
          controller: _tabs,
          labelColor: Colors.cyanAccent,
          unselectedLabelColor: Colors.white54,
          indicatorColor: Colors.cyanAccent,
          tabs: [
            for (var i = 0; i < MathTraceController.slotCount; i++)
              Tab(text: 'M${i + 1}'),
          ],
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: widget.controller,
            builder: (context, _) => TabBarView(
              controller: _tabs,
              children: [
                for (var i = 0; i < MathTraceController.slotCount; i++)
                  _buildSlotTab(i),
              ],
            ),
          ),
        ),
        _buildFooter(),
      ],
    );
  }

  Widget _buildHeader() {
    final onDrag = widget.onDrag;
    final header = Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      color: const Color(0xFF10233D),
      child: Row(
        children: [
          if (onDrag != null) ...[
            const Icon(Icons.drag_indicator, color: Colors.white38, size: 18),
            const SizedBox(width: 4),
          ],
          const Icon(Icons.functions, color: Color(0xFF64FFDA), size: 22),
          const SizedBox(width: 10),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MATH TRACES',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'Computed from CH1–CH4 and REF · settings are not saved',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close, color: Colors.white70),
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
    if (onDrag == null) return header;
    return MouseRegion(
      cursor: SystemMouseCursors.move,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onPanUpdate: (details) => onDrag(details.delta),
        child: header,
      ),
    );
  }

  Widget _buildFooter() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      color: const Color(0xFF10233D),
      child: Row(
        children: [
          TextButton(
            onPressed: widget.controller.resetAll,
            child: const Text('Reset All'),
          ),
          const Spacer(),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.cyanAccent,
              foregroundColor: Colors.black87,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            onPressed: widget.onClose,
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  Widget _buildSlotTab(int index) {
    final settings = widget.controller.settingsAt(index);
    final result = widget.controller.resultAt(index);
    final color = mathTraceColors[index];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTraceSection(index, settings, color),
          const SizedBox(height: 16),
          _buildOptionsSection(index, settings, color),
          const SizedBox(height: 16),
          _buildScaleSection(index, settings, result),
          const SizedBox(height: 16),
          _buildResultSection(index, settings, result, color),
        ],
      ),
    );
  }

  Widget _buildTraceSection(
    int index,
    MathTraceSettings settings,
    Color color,
  ) {
    return SectionFrame(
      title: 'Trace',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          _buildSwitchRow(
            label: 'Visible',
            value: settings.visible,
            color: color,
            onChanged: (value) =>
                _update(index, settings.copyWith(visible: value)),
          ),
          const SizedBox(height: 6),
          TriggerDropdownRow<MathOperation>(
            label: 'Operation',
            value: settings.operation,
            items: MathOperation.values,
            labelOf: (operation) => operation.label,
            onChanged: (operation) {
              if (operation != null) {
                _update(index, settings.copyWith(operation: operation));
              }
            },
          ),
          if (settings.operation != MathOperation.equation)
            TriggerDropdownRow<MathSource>(
              label: 'Source A',
              value: settings.sourceA,
              items: MathSource.values,
              labelOf: _sourceLabel,
              onChanged: (source) {
                if (source != null) {
                  _update(index, settings.copyWith(sourceA: source));
                }
              },
            ),
          if (settings.operation.isBinary)
            TriggerDropdownRow<MathSource>(
              label: 'Source B',
              value: settings.sourceB,
              items: MathSource.values,
              labelOf: _sourceLabel,
              onChanged: (source) {
                if (source != null) {
                  _update(index, settings.copyWith(sourceB: source));
                }
              },
            ),
          if (settings.operation == MathOperation.power) ...[
            const SizedBox(height: 4),
            const Text(
              'Source A is the voltage, Source B the current.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
          if (settings.operation == MathOperation.equation) ...[
            const SizedBox(height: 6),
            _EquationField(
              value: settings.equation,
              onChanged: (value) =>
                  _update(index, settings.copyWith(equation: value)),
            ),
            const SizedBox(height: 4),
            const Text(
              'CH1–CH4, REF, t · functions: abs, sqrt, sin, cos, min, max, '
              'mean, integral, derivative',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            settings.operationSummary,
            style: TextStyle(
              color: color,
              fontSize: 12,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOptionsSection(
    int index,
    MathTraceSettings settings,
    Color color,
  ) {
    return SectionFrame(
      title: 'Options',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          _buildSwitchRow(
            label: 'Invert',
            value: settings.invert,
            color: color,
            onChanged: (value) =>
                _update(index, settings.copyWith(invert: value)),
          ),
          if (settings.operation == MathOperation.derivative) ...[
            const SizedBox(height: 6),
            _buildSwitchRow(
              label: 'Smoothing',
              value: settings.smoothDerivative,
              color: color,
              onChanged: (value) =>
                  _update(index, settings.copyWith(smoothDerivative: value)),
            ),
          ],
          if (settings.operation == MathOperation.integral) ...[
            const SizedBox(height: 6),
            _buildSwitchRow(
              label: 'Remove DC',
              value: settings.removeIntegralDc,
              color: color,
              onChanged: (value) =>
                  _update(index, settings.copyWith(removeIntegralDc: value)),
            ),
            const SizedBox(height: 6),
            TriggerDropdownRow<MathIntegralReset>(
              label: 'Reset at',
              value: settings.integralReset,
              items: MathIntegralReset.values,
              labelOf: (reset) => switch (reset) {
                MathIntegralReset.recordStart => 'Record start',
                MathIntegralReset.trigger => 'Trigger (t = 0)',
              },
              onChanged: (reset) {
                if (reset != null) {
                  _update(index, settings.copyWith(integralReset: reset));
                }
              },
            ),
          ],
          if (settings.operation == MathOperation.squareRoot) ...[
            const SizedBox(height: 6),
            TriggerDropdownRow<MathSqrtNegativeMode>(
              label: 'Negatives',
              value: settings.sqrtNegativeMode,
              items: MathSqrtNegativeMode.values,
              labelOf: (mode) => switch (mode) {
                MathSqrtNegativeMode.nan => 'NaN (break trace)',
                MathSqrtNegativeMode.clampToZero => 'Clamp to zero',
              },
              onChanged: (mode) {
                if (mode != null) {
                  _update(index, settings.copyWith(sqrtNegativeMode: mode));
                }
              },
            ),
          ],
          if (settings.operation == MathOperation.filter) ...[
            const SizedBox(height: 6),
            TriggerDropdownRow<MathFilterType>(
              label: 'Type',
              value: settings.filterType,
              items: MathFilterType.values,
              labelOf: (type) => type.label,
              onChanged: (type) {
                if (type != null) {
                  _update(index, settings.copyWith(filterType: type));
                }
              },
            ),
            TriggerNumberRow(
              label: settings.filterType.isBand ? 'Low' : 'Cutoff',
              value: settings.filterCutoffHz,
              unit: 'Hz',
              decimals: _decimalsFor(settings.filterCutoffHz),
              onChanged: (value) {
                if (value.isFinite && value > 0) {
                  _update(index, settings.copyWith(filterCutoffHz: value));
                }
              },
            ),
            if (settings.filterType.isBand)
              TriggerNumberRow(
                label: 'High',
                value: settings.filterHighCutoffHz,
                unit: 'Hz',
                decimals: _decimalsFor(settings.filterHighCutoffHz),
                onChanged: (value) {
                  if (value.isFinite && value > 0) {
                    _update(
                      index,
                      settings.copyWith(filterHighCutoffHz: value),
                    );
                  }
                },
              ),
            TriggerDropdownRow<int>(
              label: 'Order',
              value: settings.filterOrder,
              items: const [2, 4, 6, 8],
              labelOf: (order) => '$order',
              onChanged: (order) {
                if (order != null) {
                  _update(index, settings.copyWith(filterOrder: order));
                }
              },
            ),
            const SizedBox(height: 6),
            _buildSwitchRow(
              label: 'Zero phase',
              value: settings.zeroPhase,
              color: color,
              onChanged: (value) =>
                  _update(index, settings.copyWith(zeroPhase: value)),
            ),
            const SizedBox(height: 4),
            const Text(
              'Cutoffs must stay below the Nyquist frequency.',
              style: TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildScaleSection(
    int index,
    MathTraceSettings settings,
    MathTraceResult result,
  ) {
    final unit = result.unit;
    return SectionFrame(
      title: 'Scale',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          _buildSwitchRow(
            label: 'Auto scale',
            value: settings.autoScale,
            color: Colors.cyanAccent,
            onChanged: (value) {
              if (value) {
                _update(index, settings.copyWith(autoScale: true));
              } else {
                // Turning auto scale off starts from a neutral scale of one
                // unit per division and zero offset.
                _update(
                  index,
                  settings.copyWith(
                    autoScale: false,
                    manualVdiv: 1,
                    manualVoffset: 0,
                  ),
                );
              }
            },
          ),
          if (!settings.autoScale) ...[
            const SizedBox(height: 6),
            TriggerNumberRow(
              label: 'Scale',
              value: settings.manualVdiv ?? result.vdiv,
              unit: '$unit/div',
              decimals: _decimalsFor(settings.manualVdiv ?? result.vdiv),
              onChanged: (value) {
                if (value.isFinite && value > 0) {
                  _update(index, settings.copyWith(manualVdiv: value));
                }
              },
            ),
            TriggerNumberRow(
              label: 'Offset',
              value: settings.manualVoffset ?? result.voffset,
              unit: unit,
              decimals: _decimalsFor(settings.manualVoffset ?? result.voffset),
              onChanged: (value) {
                if (value.isFinite) {
                  _update(index, settings.copyWith(manualVoffset: value));
                }
              },
            ),
          ],
          const SizedBox(height: 4),
          _buildValueRow(
            'Effective',
            '${formatMeasurementValue(result.vdiv, '$unit/div')} · '
                '${formatMeasurementValue(result.voffset, unit)}',
          ),
        ],
      ),
    );
  }

  Widget _buildResultSection(
    int index,
    MathTraceSettings settings,
    MathTraceResult result,
    Color color,
  ) {
    return SectionFrame(
      title: 'Result',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                'M${index + 1}',
                style: TextStyle(
                  color: color,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              Text(
                result.unit,
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
          const SizedBox(height: 6),
          if (result.error != null)
            Text(
              result.error!,
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 11),
            )
          else if (!result.hasData)
            Text(
              _missingDataHint(settings),
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            )
          else ...[
            _buildValueRow(
              'Min',
              formatMeasurementValue(result.minValue!, result.unit),
            ),
            _buildValueRow(
              'Max',
              formatMeasurementValue(result.maxValue!, result.unit),
            ),
            _buildValueRow(
              'Mean',
              formatMeasurementValue(result.meanValue!, result.unit),
            ),
            _buildValueRow('Finite samples', '${result.finiteSamples}'),
            if (result.readouts.isNotEmpty) ...[
              const SizedBox(height: 4),
              for (final readout in result.readouts)
                _buildValueRow(
                  readout.label,
                  readout.unit.isEmpty
                      ? readout.value.toStringAsFixed(3)
                      : formatMeasurementValue(readout.value, readout.unit),
                ),
            ],
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => widget.controller.resetSlot(index),
            child: const Text('Reset Slot'),
          ),
        ],
      ),
    );
  }

  Widget _buildSwitchRow({
    required String label,
    required bool value,
    required Color color,
    required ValueChanged<bool> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: value ? color : Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: color,
              activeTrackColor: color.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildValueRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(
            width: 110,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ),
        ],
      ),
    );
  }

  String _sourceLabel(MathSource source) {
    final available = widget.controller.availableSources.contains(source);
    return available ? source.label : '${source.label} (no data)';
  }

  String _missingDataHint(MathTraceSettings settings) {
    if (settings.operation == MathOperation.equation) {
      return 'The operation produced no finite samples.';
    }
    final available = widget.controller.availableSources;
    if (!available.contains(settings.sourceA)) {
      return '${settings.sourceA.label} is not available.';
    }
    if (settings.operation.isBinary && !available.contains(settings.sourceB)) {
      return '${settings.sourceB.label} is not available.';
    }
    return 'The operation produced no finite samples.';
  }

  /// Enough decimals to keep small scale values readable (e.g. 1e-7).
  int _decimalsFor(double value) {
    final magnitude = value.abs();
    if (magnitude == 0 || !magnitude.isFinite) return 3;
    final exponent = (math.log(magnitude) / math.ln10).floor();
    return (3 - exponent).clamp(0, 9);
  }
}

/// Expression field that keeps its text while the dialog rebuilds live.
class _EquationField extends StatefulWidget {
  const _EquationField({required this.value, required this.onChanged});

  final String value;
  final ValueChanged<String> onChanged;

  @override
  State<_EquationField> createState() => _EquationFieldState();
}

class _EquationFieldState extends State<_EquationField> {
  late final TextEditingController _controller;
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.value);
  }

  @override
  void didUpdateWidget(covariant _EquationField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && widget.value != oldWidget.value) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: _controller,
      focusNode: _focus,
      onChanged: widget.onChanged,
      style: const TextStyle(
        color: Colors.white70,
        fontSize: 12,
        fontFamily: 'monospace',
      ),
      decoration: InputDecoration(
        isDense: true,
        hintText: 'e.g. (CH1 - CH2) * 10',
        hintStyle: const TextStyle(color: Colors.white38, fontSize: 11),
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: Colors.white24),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(6),
          borderSide: const BorderSide(color: Colors.white24),
        ),
      ),
    );
  }
}
