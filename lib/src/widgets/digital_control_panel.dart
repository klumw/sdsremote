import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../digital/digital_models.dart';
import '../waveform/waveform_measurements.dart' show formatTime;

/// Right-hand control panel for the digital (MSO) view.
///
/// Purely presentational: every command is executed by the home page, which
/// reads the state back from the instrument before updating this widget.
class DigitalControlPanel extends StatefulWidget {
  const DigitalControlPanel({
    super.key,
    required this.isOnline,
    required this.isAcquiring,
    required this.digitalEnabled,
    required this.channelVisible,
    required this.channelHasData,
    required this.lowThreshold,
    required this.highThreshold,
    required this.lastError,
    required this.display,
    required this.timebase,
    required this.onTimebaseStepUp,
    required this.onTimebaseStepDown,
    required this.onDigitalEnabledChanged,
    required this.onChannelChanged,
    required this.onChannelGroupChanged,
    required this.onLogicFamilyChanged,
    required this.onCustomThresholdChanged,
    required this.onBusEnabledChanged,
    required this.onBusFormatChanged,
  });

  final bool isOnline;
  final bool isAcquiring;
  final bool digitalEnabled;
  final List<bool> channelVisible;
  final List<bool> channelHasData;
  final DigitalGroupThreshold lowThreshold;
  final DigitalGroupThreshold highThreshold;
  final String? lastError;
  final DigitalDisplaySettings display;

  /// Current horizontal timebase in seconds per division.
  final double timebase;
  final VoidCallback onTimebaseStepUp;
  final VoidCallback onTimebaseStepDown;

  final Future<void> Function(bool enabled) onDigitalEnabledChanged;
  final Future<void> Function(int channel, bool visible) onChannelChanged;
  final Future<void> Function(int first, int last, bool visible)
  onChannelGroupChanged;
  final Future<void> Function(int group, DigitalLogicFamily family)
  onLogicFamilyChanged;
  final Future<void> Function(int group, double volts) onCustomThresholdChanged;
  final ValueChanged<bool> onBusEnabledChanged;
  final ValueChanged<DigitalBusFormat> onBusFormatChanged;

  @override
  State<DigitalControlPanel> createState() => _DigitalControlPanelState();
}

class _DigitalControlPanelState extends State<DigitalControlPanel> {
  late final TextEditingController _lowController;
  late final TextEditingController _highController;
  late final FocusNode _lowFocus;
  late final FocusNode _highFocus;

  /// Channel selection and the group buttons work independently of the
  /// scope's digital mode; only the thresholds need the digital subsystem.
  bool get _canControl => widget.isOnline && !widget.isAcquiring;

  bool get _canControlThresholds => _canControl && widget.digitalEnabled;

  @override
  void initState() {
    super.initState();
    _lowController = TextEditingController(
      text: widget.lowThreshold.customVolts.toStringAsFixed(2),
    );
    _highController = TextEditingController(
      text: widget.highThreshold.customVolts.toStringAsFixed(2),
    );
    _lowFocus = FocusNode();
    _highFocus = FocusNode();
  }

  @override
  void didUpdateWidget(DigitalControlPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncController(_lowController, _lowFocus, widget.lowThreshold.customVolts);
    _syncController(
      _highController,
      _highFocus,
      widget.highThreshold.customVolts,
    );
  }

  void _syncController(
    TextEditingController controller,
    FocusNode focus,
    double value,
  ) {
    if (focus.hasFocus) return;
    final text = value.toStringAsFixed(2);
    if (controller.text != text) controller.text = text;
  }

  @override
  void dispose() {
    _lowController.dispose();
    _highController.dispose();
    _lowFocus.dispose();
    _highFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      key: const ValueKey('digital-panel'),
      width: 300,
      margin: const EdgeInsets.only(left: 12),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.panelBackground,
        border: Border.all(color: AppColors.border, width: 1.5),
        borderRadius: BorderRadius.circular(12),
      ),
      child: SingleChildScrollView(
        child: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              const SizedBox(height: 16),
              _buildChannels(),
              const SizedBox(height: 16),
              _buildBusOptions(),
              const SizedBox(height: 16),
              _buildHorizontalOptions(),
              const SizedBox(height: 16),
              _buildThresholds(),
              if (widget.lastError != null) ...[
                const SizedBox(height: 12),
                Text(
                  widget.lastError!,
                  style: const TextStyle(color: Colors.redAccent, fontSize: 11),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader() {
    final switchEnabled = widget.isOnline && !widget.isAcquiring;
    return Row(
      children: [
        const Icon(Icons.stairs, size: 18, color: Colors.white70),
        const SizedBox(width: 8),
        const Expanded(
          child: Text(
            'Digital',
            style: TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        Switch(
          key: const ValueKey('digital-switch'),
          value: widget.digitalEnabled,
          activeThumbColor: Colors.cyanAccent,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: switchEnabled
              ? (value) => unawaited(widget.onDigitalEnabledChanged(value))
              : null,
        ),
      ],
    );
  }

  /// Horizontal timebase with up/down buttons (1-2-5 sequence, 1 ns…100 s).
  Widget _buildHorizontalOptions() {
    final bool enabled =
        widget.isOnline && !widget.isAcquiring && widget.timebase > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Horizontal',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            _buildTimebaseArrowButton(
              key: const ValueKey('digital-timebase-down'),
              tooltip: 'Smaller time/div',
              icon: Icons.keyboard_arrow_down,
              enabled: enabled,
              onPressed: widget.onTimebaseStepDown,
            ),
            const SizedBox(width: 30),
            _buildTimebaseArrowButton(
              key: const ValueKey('digital-timebase-up'),
              tooltip: 'Larger time/div',
              icon: Icons.keyboard_arrow_up,
              enabled: enabled,
              onPressed: widget.onTimebaseStepUp,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.timebase > 0
                    ? '${formatTime(widget.timebase)}/div'
                    : '—',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  /// Timebase arrow button styled like the knob arrows in the control panel.
  Widget _buildTimebaseArrowButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required bool enabled,
    required VoidCallback onPressed,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          onTap: enabled ? onPressed : null,
          borderRadius: BorderRadius.circular(4),
          child: Container(
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: const Color(0xFF1B2631),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: const Color(0xFF475569)),
            ),
            child: Icon(icon, size: 15, color: Colors.blueAccent),
          ),
        ),
      ),
    );
  }

  Widget _buildChannels() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Channels',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        _buildChannelGroup('L8', 0, 7),
        const SizedBox(height: 10),
        _buildChannelGroup('H8', 8, 15),
      ],
    );
  }

  Widget _buildChannelGroup(String group, int first, int last) {
    final allVisible = [
      for (var i = first; i <= last; i++) widget.channelVisible[i],
    ].every((visible) => visible);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F223D),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$group · D$first–D$last',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
              InkWell(
                onTap: _canControl
                    ? () => unawaited(
                        widget.onChannelGroupChanged(first, last, !allVisible),
                      )
                    : null,
                child: Text(
                  allVisible ? 'All off' : 'All on',
                  style: TextStyle(
                    color: _canControl ? Colors.cyanAccent : Colors.white24,
                    fontSize: 11,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (var channel = first; channel <= last; channel++)
                _buildChannelChip(channel),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildChannelChip(int channel) {
    final visible = widget.channelVisible[channel];
    final hasData = widget.channelHasData[channel];
    final color = digitalChannelColors[channel];
    final enabled = _canControl;
    return InkWell(
      key: ValueKey('digital-channel-D$channel'),
      onTap: enabled
          ? () => unawaited(widget.onChannelChanged(channel, !visible))
          : null,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        width: 55,
        height: 28,
        decoration: BoxDecoration(
          color: visible ? color.withAlpha(45) : const Color(0xFF101D33),
          border: Border.all(
            color: visible ? color.withAlpha(200) : Colors.white24,
            width: 1,
          ),
          borderRadius: BorderRadius.circular(6),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              'D$channel',
              style: TextStyle(
                color: visible ? color : Colors.white38,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (visible && !hasData && widget.digitalEnabled) ...[
              const SizedBox(width: 3),
              const Icon(Icons.warning_amber, size: 10, color: Colors.orange),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildBusOptions() {
    final enabled = widget.display.busEnabled;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const Icon(Icons.view_column, size: 16, color: Colors.white70),
            const SizedBox(width: 6),
            const Expanded(
              child: Text(
                'Bus',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            Switch(
              key: const ValueKey('digital-bus-switch'),
              value: enabled,
              activeThumbColor: Colors.cyanAccent,
              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              onChanged: (value) => widget.onBusEnabledChanged(value),
            ),
          ],
        ),
        const SizedBox(height: 6),
        DropdownButton<DigitalBusFormat>(
          key: const ValueKey('digital-bus-format'),
          value: widget.display.busFormat,
          isExpanded: true,
          dropdownColor: AppColors.panelBackground,
          style: TextStyle(
            color: enabled ? Colors.white70 : Colors.white38,
            fontSize: 12,
          ),
          underline: Container(height: 1, color: Colors.white24),
          items: [
            for (final format in DigitalBusFormat.values)
              DropdownMenuItem(value: format, child: Text(format.label)),
          ],
          onChanged: enabled
              ? (format) {
                  if (format != null) widget.onBusFormatChanged(format);
                }
              : null,
        ),
      ],
    );
  }

  Widget _buildThresholds() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Thresholds',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        _buildThresholdGroup(
          label: 'L8 · D0–D7',
          groupIndex: 0,
          threshold: widget.lowThreshold,
          controller: _lowController,
          focusNode: _lowFocus,
        ),
        const SizedBox(height: 10),
        _buildThresholdGroup(
          label: 'H8 · D8–D15',
          groupIndex: 1,
          threshold: widget.highThreshold,
          controller: _highController,
          focusNode: _highFocus,
        ),
      ],
    );
  }

  Widget _buildThresholdGroup({
    required String label,
    required int groupIndex,
    required DigitalGroupThreshold threshold,
    required TextEditingController controller,
    required FocusNode focusNode,
  }) {
    final enabled = _canControlThresholds;
    final isCustom = threshold.family == DigitalLogicFamily.custom;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF0F223D),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            label,
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
          const SizedBox(height: 6),
          DropdownButton<DigitalLogicFamily>(
            key: ValueKey('digital-family-$label'),
            value: threshold.family,
            isExpanded: true,
            dropdownColor: AppColors.panelBackground,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
            underline: Container(height: 1, color: Colors.white24),
            items: [
              for (final family in DigitalLogicFamily.values)
                DropdownMenuItem(value: family, child: Text(family.label)),
            ],
            onChanged: enabled
                ? (family) {
                    if (family == null) return;
                    unawaited(widget.onLogicFamilyChanged(groupIndex, family));
                  }
                : null,
          ),
          if (isCustom) ...[
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    key: ValueKey('digital-threshold-$label'),
                    controller: controller,
                    focusNode: focusNode,
                    enabled: enabled,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                      signed: true,
                    ),
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                    decoration: const InputDecoration(
                      isDense: true,
                      hintText: 'Threshold',
                      suffixText: 'V',
                      hintStyle: TextStyle(color: Colors.white38),
                    ),
                    onSubmitted: (text) =>
                        _applyCustomThreshold(groupIndex, controller),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  key: ValueKey('digital-threshold-apply-$label'),
                  tooltip: 'Apply threshold',
                  icon: const Icon(Icons.check, size: 16),
                  color: Colors.cyanAccent,
                  onPressed: enabled
                      ? () => _applyCustomThreshold(groupIndex, controller)
                      : null,
                ),
              ],
            ),
          ] else
            Text(
              'Readback ${threshold.customVolts.toStringAsFixed(2)} V',
              style: const TextStyle(color: Colors.white38, fontSize: 10),
            ),
        ],
      ),
    );
  }

  void _applyCustomThreshold(int groupIndex, TextEditingController controller) {
    final volts = double.tryParse(controller.text.trim());
    if (volts == null || !volts.isFinite) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid threshold in volts.')),
      );
      return;
    }
    unawaited(widget.onCustomThresholdChanged(groupIndex, volts));
  }
}
