import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../digital/digital_models.dart';
import '../digital/protocols/i2s_protocol.dart';
import '../digital/protocols/protocol_display.dart';
import '../digital/protocols/protocol_models.dart';
import '../digital/protocols/spi_protocol.dart';
import '../waveform/waveform_measurements.dart' show formatTime;
import 'section_frame.dart';
import 'trigger_section.dart';
import 'zoom_section.dart';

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
    this.decodeSettings = const DigitalDecodeSettings(),
    this.protocolDetection,
    this.decodeResult,
    this.onDecodeSettingsChanged,
    this.onDetectNow,
    this.onUseDetectedAssignment,
    this.onOpenTriggerSetup,
    this.zoomFactor = 1.0,
    this.maxZoom = 16.0,
    this.onZoomOut,
    this.onZoomIn,
    this.onZoomReset,
  });

  /// Width of the digital control sidebar.
  ///
  /// The Digital Panel AI chat overlay is twice as wide as this sidebar.
  static const double panelWidth = 300;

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

  /// User-facing protocol decode configuration.
  final DigitalDecodeSettings decodeSettings;

  /// Latest detector candidate for the current acquisition.
  final ProtocolDetection? protocolDetection;

  /// Manual decode result when [DigitalDecodeSettings.assignment] is set.
  final ProtocolDecodeResult? decodeResult;

  /// Applies a new decode configuration. When `null`, the decode controls are
  /// read-only.
  final ValueChanged<DigitalDecodeSettings>? onDecodeSettingsChanged;

  /// Runs the detector again.
  final VoidCallback? onDetectNow;

  /// Copies the detected assignment into the manual configuration.
  final VoidCallback? onUseDetectedAssignment;

  /// Opens the trigger setup popup.
  final VoidCallback? onOpenTriggerSetup;

  /// Current zoom factor of the digital chart.
  final double zoomFactor;

  /// Largest zoom factor of the digital chart.
  final double maxZoom;

  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomReset;

  @override
  State<DigitalControlPanel> createState() => _DigitalControlPanelState();
}

class _DigitalControlPanelState extends State<DigitalControlPanel> {
  static const List<DigitalProtocol> _decodableProtocols = <DigitalProtocol>[
    DigitalProtocol.i2s,
    DigitalProtocol.i2c,
    DigitalProtocol.spi,
  ];

  late final TextEditingController _lowController;
  late final TextEditingController _highController;
  late final FocusNode _lowFocus;
  late final FocusNode _highFocus;
  bool _decodeDetailsExpanded = false;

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
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: SizedBox(
        width: DigitalControlPanel.panelWidth,
        child: SectionFrame(
          key: const ValueKey('digital-panel'),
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
                  TriggerSection(
                    enabled: widget.isOnline && !widget.isAcquiring,
                    onOpenSetup: widget.onOpenTriggerSetup,
                  ),
                  const SizedBox(height: 16),
                  _buildHorizontalOptions(),
                  const SizedBox(height: 16),
                  _buildBusOptions(),
                  const SizedBox(height: 16),
                  _buildDecodeSection(),
                  const SizedBox(height: 16),
                  ZoomSection(
                    zoomFactor: widget.zoomFactor,
                    maxZoom: widget.maxZoom,
                    onZoomOut: widget.onZoomOut,
                    onZoomIn: widget.onZoomIn,
                    onZoomReset: widget.onZoomReset,
                  ),
                  const SizedBox(height: 16),
                  _buildThresholds(),
                  if (widget.lastError != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      widget.lastError!,
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ],
              ),
            ),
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
        Transform.scale(
          scale: 0.7,
          child: Switch(
            key: const ValueKey('digital-switch'),
            value: widget.digitalEnabled,
            activeThumbColor: Colors.cyanAccent,
            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
            onChanged: switchEnabled
                ? (value) => unawaited(widget.onDigitalEnabledChanged(value))
                : null,
          ),
        ),
      ],
    );
  }

  /// Horizontal timebase with up/down buttons (1-2-5 sequence, 1 ns…100 s).
  Widget _buildHorizontalOptions() {
    final bool enabled =
        widget.isOnline && !widget.isAcquiring && widget.timebase > 0;
    return SectionFrame(
      title: 'Horizontal',
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            decoration: BoxDecoration(
              color: const Color(0xFF172A45),
              border: Border.all(color: const Color(0xFF475569)),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildTimebaseArrowButton(
                  key: const ValueKey('digital-timebase-down'),
                  tooltip: 'Smaller time/div',
                  icon: Icons.keyboard_arrow_down,
                  enabled: enabled,
                  onPressed: widget.onTimebaseStepDown,
                ),
                const SizedBox(width: 18),
                _buildTimebaseArrowButton(
                  key: const ValueKey('digital-timebase-up'),
                  tooltip: 'Larger time/div',
                  icon: Icons.keyboard_arrow_up,
                  enabled: enabled,
                  onPressed: widget.onTimebaseStepUp,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              widget.timebase > 0 ? '${formatTime(widget.timebase)}/div' : '—',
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
    return SectionFrame(
      title: 'Channels',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Spacer before the embedded channel group sections.
          const SizedBox(height: 10),
          _buildChannelGroup('L8', 0, 7),
          const SizedBox(height: 10),
          _buildChannelGroup('H8', 8, 15),
        ],
      ),
    );
  }

  /// Recessed section frame that groups related controls, used by the
  /// channel, decode and threshold groups.
  Widget _buildGroupPanel(Widget child) {
    return SectionFrame(child: child);
  }

  Widget _buildChannelGroup(String group, int first, int last) {
    final allVisible = [
      for (var i = first; i <= last; i++) widget.channelVisible[i],
    ].every((visible) => visible);
    return _buildGroupPanel(
      Column(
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
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: _canControl
                      ? () => unawaited(
                          widget.onChannelGroupChanged(
                            first,
                            last,
                            !allVisible,
                          ),
                        )
                      : null,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: const Color(0xFF172A45),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: const Color(0xFF475569)),
                    ),
                    child: Text(
                      allVisible ? 'All off' : 'All on',
                      style: TextStyle(
                        color: _canControl ? Colors.cyanAccent : Colors.white24,
                        fontSize: 11,
                      ),
                    ),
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
    return SectionFrame(
      title: 'Bus',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.view_column, size: 16, color: Colors.white70),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Show Bus',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
              Transform.scale(
                scale: 0.7,
                child: Switch(
                  key: const ValueKey('digital-bus-switch'),
                  value: enabled,
                  activeThumbColor: Colors.cyanAccent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: (value) => widget.onBusEnabledChanged(value),
                ),
              ),
            ],
          ),
          // 30% less than the previous 4.2 px gap.
          const SizedBox(height: 2.94),
          DropdownButton<DigitalBusFormat>(
            key: const ValueKey('digital-bus-format'),
            value: widget.display.busFormat,
            isExpanded: true,
            // Half of the default 3 × 48 px menu height; the menu scrolls.
            menuMaxHeight: 72,
            // Remove the default vertical padding above the selected value.
            isDense: true,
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
      ),
    );
  }

  Widget _buildDecodeSection() {
    final settings = widget.decodeSettings;
    final detection = widget.protocolDetection;
    final manual = settings.autoDetect ? null : settings.assignment;
    final assignment = manual ?? detection?.assignment;
    final decode = manual != null ? widget.decodeResult : detection?.decode;
    final canConfigure =
        widget.isOnline &&
        !widget.isAcquiring &&
        widget.onDecodeSettingsChanged != null;
    final canDetect =
        canConfigure && widget.channelHasData.any((hasData) => hasData);

    return SectionFrame(
      title: 'Decoder',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.account_tree_outlined,
                size: 16,
                color: Colors.white70,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'Decode',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Transform.scale(
                scale: 0.7,
                child: Switch(
                  key: const ValueKey('digital-decode-switch'),
                  value: settings.enabled,
                  activeThumbColor: Colors.cyanAccent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: canConfigure
                      ? (value) => widget.onDecodeSettingsChanged!(
                          settings.copyWith(enabled: value),
                        )
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Auto detect',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
              Transform.scale(
                scale: 0.7,
                child: Switch(
                  key: const ValueKey('digital-decode-auto'),
                  value: settings.autoDetect,
                  activeThumbColor: Colors.cyanAccent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: canConfigure
                      ? (value) {
                          final detected = detection?.assignment;
                          widget.onDecodeSettingsChanged!(
                            value
                                ? settings.copyWith(
                                    autoDetect: true,
                                    clearAssignment: true,
                                  )
                                : settings.copyWith(
                                    autoDetect: false,
                                    assignment: settings.assignment ?? detected,
                                  ),
                          );
                        }
                      : null,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildDecodeProtocolRow(
            settings.assignment?.protocol ?? settings.protocol,
            canConfigure,
          ),
          if (!settings.autoDetect) ...[
            const SizedBox(height: 8),
            for (final role in protocolRoles(
              assignment?.protocol ?? settings.protocol,
            ))
              _buildDecodeRoleRow(
                protocolRoleShortLabel(role),
                role,
                assignment,
                canConfigure,
              ),
            const SizedBox(height: 6),
            ..._buildDecodeSettingsRows(
              assignment,
              canConfigure,
              assignment?.protocol ?? settings.protocol,
            ),
          ],
          const SizedBox(height: 4),
          Row(
            children: [
              TextButton(
                key: const ValueKey('digital-decode-detect'),
                onPressed: canDetect && widget.onDetectNow != null
                    ? widget.onDetectNow
                    : null,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 30),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: const Color(0xFF172A45),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                    side: const BorderSide(color: Color(0xFF475569)),
                  ),
                ),
                child: const Text('Detect now', style: TextStyle(fontSize: 10)),
              ),
              if (detection != null || decode != null) ...[
                const SizedBox(width: 4),
                InkWell(
                  key: const ValueKey('digital-decode-details'),
                  onTap: () => setState(
                    () => _decodeDetailsExpanded = !_decodeDetailsExpanded,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _decodeDetailsExpanded
                            ? Icons.expand_less
                            : Icons.expand_more,
                        size: 14,
                        color: Colors.white54,
                      ),
                      const SizedBox(width: 4),
                      const Text(
                        'Details',
                        style: TextStyle(color: Colors.white54, fontSize: 10),
                      ),
                    ],
                  ),
                ),
              ],
              if (!settings.autoDetect && detection != null) ...[
                const SizedBox(width: 4),
                TextButton(
                  key: const ValueKey('digital-decode-use-detection'),
                  onPressed:
                      canConfigure && widget.onUseDetectedAssignment != null
                      ? widget.onUseDetectedAssignment
                      : null,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    'Use detection',
                    style: TextStyle(fontSize: 10),
                  ),
                ),
              ],
            ],
          ),
          if (_decodeDetailsExpanded &&
              (detection != null || decode != null)) ...[
            const SizedBox(height: 4),
            // Detection evidence only describes the displayed decode
            // when the decode comes from that detection. A manual decode
            // would otherwise show stale evidence from an earlier
            // acquisition.
            if (detection != null &&
                (decode == null || identical(decode, detection.decode))) ...[
              for (final line in detection.evidence)
                _decodeDetailText(line, Colors.white54),
              for (final line in detection.warnings)
                _decodeDetailText(line, Colors.orangeAccent),
            ],
            for (final line in decode?.warnings ?? const <String>[])
              _decodeDetailText(line, Colors.orangeAccent),
          ],
        ],
      ),
    );
  }

  Widget _buildDecodeProtocolRow(DigitalProtocol protocol, bool enabled) {
    final selected = _decodableProtocols.contains(protocol)
        ? protocol
        : _decodableProtocols.first;
    return _buildDecodeDropdownRow<DigitalProtocol>(
      key: const ValueKey('digital-decode-protocol'),
      label: 'Protocol',
      value: selected,
      items: [
        for (final value in _decodableProtocols)
          DropdownMenuItem<DigitalProtocol>(
            value: value,
            child: Text(value.label),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateProtocol(value);
            }
          : null,
    );
  }

  List<Widget> _buildDecodeSettingsRows(
    ProtocolAssignment? assignment,
    bool enabled,
    DigitalProtocol protocol,
  ) {
    if (protocol == DigitalProtocol.spi) {
      return <Widget>[
        _buildDecodeSpiWordLength(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeSpiMode(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeBitOrder(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeChipSelectPolarity(assignment, enabled),
      ];
    }
    if (protocol == DigitalProtocol.i2c) {
      return <Widget>[_buildDecodeAddressMode(assignment, enabled)];
    }
    if (protocol != DigitalProtocol.i2s) return const <Widget>[];
    return <Widget>[
      _buildDecodeWordLength(assignment, enabled),
      const SizedBox(height: 4),
      _buildDecodeSlotMode(assignment, enabled),
      const SizedBox(height: 4),
      _buildDecodeFormat(assignment, enabled),
      if (I2sFormat.fromName(assignment?.settings['format']) ==
          I2sFormat.pcmShort) ...[
        const SizedBox(height: 4),
        _buildDecodePcmShortMsbEdge(assignment, enabled),
      ],
      const SizedBox(height: 4),
      _buildDecodeSampleEdge(assignment, enabled),
      const SizedBox(height: 4),
      _buildDecodeWordSelectPolarity(assignment, enabled),
    ];
  }

  Widget _buildDecodeAddressMode(ProtocolAssignment? assignment, bool enabled) {
    final Object? raw = assignment?.settings['addressBits'];
    final int? configured = raw is num ? raw.toInt() : null;
    return _buildDecodeDropdownRow<int?>(
      label: 'Address',
      value: configured == 7 || configured == 10 ? configured : null,
      items: const [
        DropdownMenuItem<int?>(value: null, child: Text('Auto')),
        DropdownMenuItem<int?>(value: 7, child: Text('7 bit')),
        DropdownMenuItem<int?>(value: 10, child: Text('10 bit')),
      ],
      onChanged: enabled
          ? (value) => _updateDecodeSetting('addressBits', value)
          : null,
    );
  }

  Widget _buildDecodeSpiWordLength(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final Object? raw = assignment?.settings['wordLength'];
    final int? configured = raw is num ? raw.toInt() : null;
    final options = <int?>[null, 8, 16, 24, 32];
    return _buildDecodeDropdownRow<int?>(
      label: 'Word',
      value: options.contains(configured) ? configured : null,
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Auto')),
        for (final bits in <int>[8, 16, 24, 32])
          DropdownMenuItem<int?>(value: bits, child: Text('$bits bit')),
      ],
      onChanged: enabled
          ? (value) => _updateDecodeSetting('wordLength', value)
          : null,
    );
  }

  Widget _buildDecodeSpiMode(ProtocolAssignment? assignment, bool enabled) {
    final mode = SpiMode.fromName(assignment?.settings['mode']);
    return _buildDecodeDropdownRow<SpiMode>(
      label: 'Mode',
      value: mode,
      items: [
        for (final value in SpiMode.values)
          DropdownMenuItem<SpiMode>(value: value, child: Text(value.label)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('mode', value.name);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeBitOrder(ProtocolAssignment? assignment, bool enabled) {
    final msbFirst = assignment?.settings['bitOrder'] != 'lsbFirst';
    return _buildDecodeDropdownRow<bool>(
      label: 'Bit',
      value: msbFirst,
      items: const [
        DropdownMenuItem<bool>(value: true, child: Text('MSB first')),
        DropdownMenuItem<bool>(value: false, child: Text('LSB first')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting(
                  'bitOrder',
                  value ? 'msbFirst' : 'lsbFirst',
                );
              }
            }
          : null,
    );
  }

  Widget _buildDecodeChipSelectPolarity(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final activeLow = assignment?.settings['csActiveLow'] != false;
    return _buildDecodeDropdownRow<bool>(
      label: 'CS',
      value: activeLow,
      items: const [
        DropdownMenuItem<bool>(value: true, child: Text('Active low')),
        DropdownMenuItem<bool>(value: false, child: Text('Active high')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('csActiveLow', value);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeRoleRow(
    String label,
    ProtocolRole role,
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final int? selected = assignment?.channels[role];
    // Every role needs its own line. Offer a channel already used by another
    // role only when it is this role's current value, so the selection stays
    // visible.
    final usedByOtherRoles = <int>{
      for (final entry
          in (assignment?.channels ?? const <ProtocolRole, int>{}).entries)
        if (entry.key != role) entry.value,
    };
    final channels = <int>[
      for (var channel = 0; channel < 16; channel++)
        if (widget.channelHasData[channel] &&
            (!usedByOtherRoles.contains(channel) || channel == selected))
          channel,
    ];
    if (selected != null && !channels.contains(selected)) {
      channels.add(selected);
    }
    channels.sort();
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          Expanded(
            child: DropdownButton<int?>(
              key: ValueKey('digital-decode-role-${role.name}'),
              value: channels.contains(selected) ? selected : null,
              isExpanded: true,
              dropdownColor: AppColors.panelBackground,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
              underline: Container(height: 1, color: Colors.white24),
              hint: const Text(
                '—',
                style: TextStyle(color: Colors.white38, fontSize: 11),
              ),
              items: [
                const DropdownMenuItem<int?>(value: null, child: Text('—')),
                for (final channel in channels)
                  DropdownMenuItem<int?>(
                    value: channel,
                    child: Text('D$channel'),
                  ),
              ],
              onChanged: enabled
                  ? (channel) => _updateDecodeAssignment(role, channel)
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDecodeWordLength(ProtocolAssignment? assignment, bool enabled) {
    final Object? raw = assignment?.settings['wordLength'];
    final int? configured = raw is num ? raw.toInt() : null;
    final options = <int?>[null, 16, 24, 32];
    return _buildDecodeDropdownRow<int?>(
      label: 'Word',
      value: options.contains(configured) ? configured : null,
      items: [
        const DropdownMenuItem<int?>(value: null, child: Text('Auto')),
        for (final bits in <int>[16, 24, 32])
          DropdownMenuItem<int?>(value: bits, child: Text('$bits bit')),
      ],
      onChanged: enabled
          ? (value) => _updateDecodeSetting('wordLength', value)
          : null,
    );
  }

  Widget _buildDecodeSlotMode(ProtocolAssignment? assignment, bool enabled) {
    final mode = I2sSlotMode.fromName(assignment?.settings['slotMode']);
    return _buildDecodeDropdownRow<I2sSlotMode>(
      label: 'Slots',
      value: mode,
      items: [
        for (final value in I2sSlotMode.values)
          DropdownMenuItem<I2sSlotMode>(value: value, child: Text(value.label)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('slotMode', value.name);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeFormat(ProtocolAssignment? assignment, bool enabled) {
    final format = I2sFormat.fromName(assignment?.settings['format']);
    return _buildDecodeDropdownRow<I2sFormat>(
      label: 'Format',
      value: format,
      items: [
        for (final value in I2sFormat.values)
          DropdownMenuItem<I2sFormat>(value: value, child: Text(value.label)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('format', value.name);
              }
            }
          : null,
    );
  }

  Widget _buildDecodePcmShortMsbEdge(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final firstEdge = assignment?.settings['pcmShortMsbEdge'] == 'first';
    return _buildDecodeDropdownRow<bool>(
      label: 'MSB',
      value: firstEdge,
      items: const [
        DropdownMenuItem<bool>(value: false, child: Text('Second edge')),
        DropdownMenuItem<bool>(value: true, child: Text('First edge')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting(
                  'pcmShortMsbEdge',
                  value ? 'first' : 'second',
                );
              }
            }
          : null,
    );
  }

  Widget _buildDecodeSampleEdge(ProtocolAssignment? assignment, bool enabled) {
    final edge = assignment?.settings['sampleEdge'] == 'falling'
        ? 'falling'
        : 'rising';
    return _buildDecodeDropdownRow<String>(
      label: 'Edge',
      value: edge,
      items: const [
        DropdownMenuItem<String>(value: 'rising', child: Text('Rising')),
        DropdownMenuItem<String>(value: 'falling', child: Text('Falling')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('sampleEdge', value);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeWordSelectPolarity(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final highIsLeft = assignment?.settings['wsHighIsLeft'] == true;
    return _buildDecodeDropdownRow<bool>(
      label: 'WS',
      value: highIsLeft,
      items: const [
        DropdownMenuItem<bool>(value: false, child: Text('Low = left')),
        DropdownMenuItem<bool>(value: true, child: Text('High = left')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('wsHighIsLeft', value);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeDropdownRow<T>({
    Key? key,
    required String label,
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ),
          Expanded(
            child: DropdownButton<T>(
              key: key,
              isExpanded: true,
              value: value,
              dropdownColor: AppColors.panelBackground,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
              underline: Container(height: 1, color: Colors.white24),
              items: items,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _decodeDetailText(String text, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: 2),
    child: Text(
      '• $text',
      style: TextStyle(color: color, fontSize: 9, height: 1.25),
    ),
  );

  /// Switches the protocol. Manual role assignments are protocol-specific, so
  /// they are reset to an empty assignment of the new protocol.
  void _updateProtocol(DigitalProtocol protocol) {
    final callback = widget.onDecodeSettingsChanged;
    if (callback == null) return;
    final settings = widget.decodeSettings;
    if (settings.protocol == protocol) return;
    final bool autoDetect = settings.autoDetect;
    callback(
      settings.copyWith(
        protocol: protocol,
        assignment: autoDetect
            ? null
            : ProtocolAssignment(
                protocol: protocol,
                channels: const <ProtocolRole, int>{},
              ),
        clearAssignment: autoDetect,
      ),
    );
  }

  void _updateDecodeAssignment(ProtocolRole role, int? channel) {
    final callback = widget.onDecodeSettingsChanged;
    if (callback == null) return;
    final settings = widget.decodeSettings;
    final base =
        settings.assignment ??
        widget.protocolDetection?.assignment ??
        ProtocolAssignment(
          protocol: settings.protocol,
          channels: const <ProtocolRole, int>{},
        );
    final channels = Map<ProtocolRole, int>.of(base.channels);
    if (channel == null) {
      channels.remove(role);
    } else {
      channels[role] = channel;
    }
    // I2S slot geometry and word length were derived from the previous bus.
    // Drop them so the decoder re-derives them from the new channels.
    final values = Map<String, Object?>.of(base.settings);
    if (base.protocol == DigitalProtocol.i2s) {
      values
        ..remove('slotBits')
        ..remove('frameBits')
        ..remove('sampleEdge')
        ..remove('wordLength');
    }
    // The SPI mode and word length are derived from the previous bus in the
    // same way.
    if (base.protocol == DigitalProtocol.spi) {
      values
        ..remove('mode')
        ..remove('wordLength');
    }
    callback(
      settings.copyWith(
        autoDetect: false,
        assignment: base.copyWith(channels: channels, settings: values),
      ),
    );
  }

  void _updateDecodeSetting(String key, Object? value) {
    final callback = widget.onDecodeSettingsChanged;
    if (callback == null) return;
    final settings = widget.decodeSettings;
    final base =
        settings.assignment ??
        widget.protocolDetection?.assignment ??
        ProtocolAssignment(
          protocol: settings.protocol,
          channels: const <ProtocolRole, int>{},
        );
    final values = Map<String, Object?>.of(base.settings);
    if (value == null) {
      values.remove(key);
    } else {
      values[key] = value;
    }
    callback(
      settings.copyWith(
        autoDetect: false,
        assignment: base.copyWith(settings: values),
      ),
    );
  }

  Widget _buildThresholds() {
    return SectionFrame(
      title: 'Thresholds',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Spacer before the embedded threshold group sections.
          const SizedBox(height: 10),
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
      ),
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
    return _buildGroupPanel(
      Column(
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
