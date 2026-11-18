import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../digital/digital_models.dart';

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
    required this.zoomFactor,
    required this.onDigitalEnabledChanged,
    required this.onChannelChanged,
    required this.onChannelGroupChanged,
    required this.onLogicFamilyChanged,
    required this.onCustomThresholdChanged,
    required this.onBusGroupChanged,
    required this.onBusFormatChanged,
    required this.onZoomChanged,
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
  final double zoomFactor;

  final Future<void> Function(bool enabled) onDigitalEnabledChanged;
  final Future<void> Function(int channel, bool visible) onChannelChanged;
  final Future<void> Function(int first, int last, bool visible)
  onChannelGroupChanged;
  final Future<void> Function(int group, DigitalLogicFamily family)
  onLogicFamilyChanged;
  final Future<void> Function(int group, double volts) onCustomThresholdChanged;
  final ValueChanged<DigitalBusGroup> onBusGroupChanged;
  final ValueChanged<DigitalBusFormat> onBusFormatChanged;
  final ValueChanged<double> onZoomChanged;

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
              _buildThresholds(),
              const SizedBox(height: 16),
              _buildDisplayOptions(),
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
        Text(
          'off',
          style: TextStyle(
            color: widget.digitalEnabled ? Colors.white38 : Colors.white70,
            fontSize: 11,
          ),
        ),
        const SizedBox(width: 6),
        Switch(
          key: const ValueKey('digital-switch'),
          value: widget.digitalEnabled,
          activeThumbColor: Colors.cyanAccent,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          onChanged: switchEnabled
              ? (value) => unawaited(widget.onDigitalEnabledChanged(value))
              : null,
        ),
        const SizedBox(width: 6),
        Text(
          'on',
          style: TextStyle(
            color: widget.digitalEnabled ? Colors.greenAccent : Colors.white38,
            fontSize: 11,
          ),
        ),
      ],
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
        DropdownButton<DigitalBusGroup>(
          key: const ValueKey('digital-bus-group'),
          value: widget.display.busGroup,
          isExpanded: true,
          dropdownColor: AppColors.panelBackground,
          style: TextStyle(
            color: enabled ? Colors.white70 : Colors.white38,
            fontSize: 12,
          ),
          underline: Container(height: 1, color: Colors.white24),
          items: [
            for (final group in DigitalBusGroup.values)
              DropdownMenuItem(value: group, child: Text(group.label)),
          ],
          onChanged: enabled
              ? (group) {
                  if (group != null) widget.onBusGroupChanged(group);
                }
              : null,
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

  Widget _buildDisplayOptions() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Display',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 12,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 4),
        Row(
          children: [
            const Text(
              'Zoom',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
            Expanded(
              child: Slider(
                value: widget.zoomFactor.clamp(1.0, 4.0),
                min: 1.0,
                max: 4.0,
                divisions: 12,
                label: '${widget.zoomFactor.toStringAsFixed(1)}×',
                onChanged: widget.onZoomChanged,
              ),
            ),
          ],
        ),
      ],
    );
  }
}
