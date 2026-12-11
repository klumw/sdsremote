import 'dart:async';

import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../digital/digital_models.dart';
import '../digital/protocols/can_fd_models.dart';
import '../digital/protocols/can_fd_protocol.dart';
import '../digital/protocols/can_protocol.dart';
import '../digital/protocols/decode_export.dart';
import '../digital/protocols/i2s_protocol.dart';
import '../digital/protocols/protocol_display.dart';
import '../digital/protocols/protocol_models.dart';
import '../digital/protocols/spi_protocol.dart';
import '../digital/protocols/uart_protocol.dart';
import '../waveform/waveform_measurements.dart' show formatTime;
import '../waveform/waveform_models.dart' show waveformChannelColors;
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
    this.analogChannelCount = 0,
    this.analogChannelVisible = const <bool>[],
    this.analogChannelHasData = const <bool>[],
    this.digitalChannelsAvailable = true,
    this.onAnalogChannelChanged,
    this.onAnalogChannelGroupChanged,
    required this.onLogicFamilyChanged,
    required this.onCustomThresholdChanged,
    required this.onBusEnabledChanged,
    required this.onBusFormatChanged,
    this.decodeSettings = const DigitalDecodeSettings(),
    this.protocolDetection,
    this.decodeResult,
    this.decodeSearchQuery = '',
    this.decodeSearchHitCount = 0,
    this.onDecodeSearchChanged,
    this.onExportDecode,
    this.onDecodeSettingsChanged,
    this.onDetectNow,
    this.onUseDetectedAssignment,
    this.onOpenTriggerSetup,
    this.canAddMarker = true,
    this.onAddMarker,
    this.onResetView,
    this.zoomFactor = 1.0,
    this.maxZoom = 16.0,
    this.onZoomOut,
    this.onZoomIn,
    this.onZoomReset,
    this.headerAction,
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

  /// Number of analog channels of the connected instrument (0, 2 or 4).
  final int analogChannelCount;

  /// Local visibility of the analog channels, index 0 = CH1.
  final List<bool> analogChannelVisible;

  /// Whether an analog lane has acquired data, index 0 = CH1.
  final List<bool> analogChannelHasData;

  /// Whether the instrument exposes the digital lines D0–D15.
  ///
  /// Two-channel instruments have no digital subsystem. The panel then hides
  /// the digital switch, the digital channel groups, the bus strip and the
  /// digital thresholds, and decoding is limited to two-channel protocols on
  /// the analog lanes.
  final bool digitalChannelsAvailable;

  /// Hides or shows one analog channel. Null makes the chips read-only.
  final Future<void> Function(int channel, bool visible)?
  onAnalogChannelChanged;

  /// Hides or shows an inclusive analog channel range.
  final Future<void> Function(int first, int last, bool visible)?
  onAnalogChannelGroupChanged;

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

  /// Current search text over the decoded elements.
  final String decodeSearchQuery;

  /// Number of elements matching [decodeSearchQuery].
  final int decodeSearchHitCount;

  /// Applies a new search query. Null hides the search row.
  final ValueChanged<String>? onDecodeSearchChanged;

  /// Exports the current decode (or the search hits). Null hides the buttons.
  final Future<void> Function(DecodeExportFormat format)? onExportDecode;

  /// Applies a new decode configuration. When `null`, the decode controls are
  /// read-only.
  final ValueChanged<DigitalDecodeSettings>? onDecodeSettingsChanged;

  /// Runs the detector again.
  final VoidCallback? onDetectNow;

  /// Copies the detected assignment into the manual configuration.
  final VoidCallback? onUseDetectedAssignment;

  /// Opens the trigger setup popup.
  final VoidCallback? onOpenTriggerSetup;

  /// Whether another time marker can be added to the digital chart.
  final bool canAddMarker;

  /// Adds a named time marker to the digital chart. Null disables the action.
  final VoidCallback? onAddMarker;

  /// Resets the digital view: channel positions, markers and horizontal zoom.
  /// Null disables the action.
  final VoidCallback? onResetView;

  /// Current zoom factor of the digital chart.
  final double zoomFactor;

  /// Largest zoom factor of the digital chart.
  final double maxZoom;

  final VoidCallback? onZoomOut;
  final VoidCallback? onZoomIn;
  final VoidCallback? onZoomReset;

  /// Optional action shown at the right end of the panel header, for example
  /// the AI assistant button.
  final Widget? headerAction;

  @override
  State<DigitalControlPanel> createState() => _DigitalControlPanelState();
}

class _DigitalControlPanelState extends State<DigitalControlPanel> {
  /// Protocols offered by the decoder drop-down for the connected instrument.
  List<DigitalProtocol> get _decodableProtocols =>
      widget.digitalChannelsAvailable
      ? decodableDigitalProtocols
      : twoChannelDigitalProtocols;

  /// Drop-down value that switches the UART bit-rate row to the custom field.
  static const int _customBaudRate = -1;

  /// Drop-down value that selects automatic bit-rate detection.
  static const int _autoBaudRate = 0;

  /// Drop-down value that switches the CAN bit-rate row to the custom field.
  static const int _customCanBitRate = -1;

  /// Drop-down value that selects automatic CAN bit-rate detection.
  static const int _autoCanBitRate = 0;

  late final TextEditingController _lowController;
  late final TextEditingController _highController;
  late final TextEditingController _customBaudController;
  late final TextEditingController _customCanBitRateController;
  late final TextEditingController _decodeSearchController;
  late final FocusNode _lowFocus;
  late final FocusNode _highFocus;
  late final FocusNode _customBaudFocus;
  late final FocusNode _customCanBitRateFocus;
  late final FocusNode _decodeSearchFocus;
  bool _decodeDetailsExpanded = false;

  /// Whether the UART bit-rate row shows the custom entry. The stored rate
  /// alone cannot express this: a custom entry may equal a standard rate.
  bool _customBaudMode = false;

  /// Whether the CAN bit-rate row shows the custom entry.
  bool _customCanBitRateMode = false;

  /// Channel selection and the group buttons work independently of the
  /// scope's digital mode; only the thresholds need the digital subsystem.
  bool get _canControl => widget.isOnline && !widget.isAcquiring;

  bool get _canControlThresholds => _canControl && widget.digitalEnabled;

  /// Whether an SPI chip-select line can be assigned.
  ///
  /// A two-channel instrument has only SCLK plus one data line; CS needs a
  /// third channel or a digital input.
  bool get _chipSelectRoleAvailable =>
      widget.digitalChannelsAvailable || widget.analogChannelCount >= 3;

  @override
  void initState() {
    super.initState();
    _lowController = TextEditingController(
      text: widget.lowThreshold.customVolts.toStringAsFixed(2),
    );
    _highController = TextEditingController(
      text: widget.highThreshold.customVolts.toStringAsFixed(2),
    );
    _customBaudController = TextEditingController(
      text: '${_uartBaudRate(widget.decodeSettings.assignment) ?? 9600}',
    );
    _customCanBitRateController = TextEditingController(
      text: '${_canBitRate(widget.decodeSettings.assignment) ?? 500000}',
    );
    _decodeSearchController = TextEditingController(
      text: widget.decodeSearchQuery,
    );
    _lowFocus = FocusNode();
    _highFocus = FocusNode();
    _customBaudFocus = FocusNode();
    _customCanBitRateFocus = FocusNode();
    _decodeSearchFocus = FocusNode();
    _customBaudMode = _hasCustomBaudRate(widget.decodeSettings.assignment);
    _customCanBitRateMode = _hasCustomCanBitRate(
      widget.decodeSettings.assignment,
    );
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
    _syncCustomBaudRate();
    _syncCustomCanBitRate();
    if (!_decodeSearchFocus.hasFocus &&
        _decodeSearchController.text != widget.decodeSearchQuery) {
      _decodeSearchController.text = widget.decodeSearchQuery;
    }
    final int? previousBaud = _uartBaudRate(
      oldWidget.decodeSettings.assignment,
    );
    final int? currentBaud = _uartBaudRate(widget.decodeSettings.assignment);
    if (currentBaud != previousBaud) {
      // A new configured rate decides the mode; a standard rate closes the
      // custom entry, a non-standard rate keeps it.
      _customBaudMode =
          currentBaud != null && !uartStandardBaudRates.contains(currentBaud);
    }
    final int? previousCanRate = _canBitRate(
      oldWidget.decodeSettings.assignment,
    );
    final int? currentCanRate = _canBitRate(widget.decodeSettings.assignment);
    if (currentCanRate != previousCanRate) {
      _customCanBitRateMode =
          currentCanRate != null &&
          !canStandardBitRates.contains(currentCanRate);
    }
  }

  void _syncCustomBaudRate() {
    if (_customBaudFocus.hasFocus) return;
    final int? rate = _uartBaudRate(widget.decodeSettings.assignment);
    if (rate == null) return;
    final String text = '$rate';
    if (_customBaudController.text != text) _customBaudController.text = text;
  }

  void _syncCustomCanBitRate() {
    if (_customCanBitRateFocus.hasFocus) return;
    final int? rate = _canBitRate(widget.decodeSettings.assignment);
    if (rate == null) return;
    final String text = '$rate';
    if (_customCanBitRateController.text != text) {
      _customCanBitRateController.text = text;
    }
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
    _customBaudController.dispose();
    _customCanBitRateController.dispose();
    _decodeSearchController.dispose();
    _lowFocus.dispose();
    _highFocus.dispose();
    _customBaudFocus.dispose();
    _customCanBitRateFocus.dispose();
    _decodeSearchFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      // The 24 px top and bottom insets match the DeviceParametersPanel and
      // the main content margin, so both sidebars start and end at the same
      // vertical positions.
      padding: const EdgeInsets.only(top: 24, bottom: 24, left: 12),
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
                  _buildMarkers(),
                  if (widget.digitalChannelsAvailable) ...[
                    const SizedBox(height: 16),
                    _buildBusOptions(),
                  ],
                  const SizedBox(height: 16),
                  _buildActionRow(
                    key: const ValueKey('digital-reset-view'),
                    icon: Icons.restart_alt,
                    label: 'Reset View',
                    tooltip: widget.onResetView != null
                        ? 'Reset channel positions, markers and horizontal zoom.'
                        : 'Nothing to reset.',
                    onTap: widget.onResetView,
                  ),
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
                  if (widget.digitalChannelsAvailable) ...[
                    const SizedBox(height: 16),
                    _buildThresholds(),
                  ],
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
        if (widget.digitalChannelsAvailable)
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
        if (widget.headerAction != null) ...[
          const SizedBox(width: 8),
          widget.headerAction!,
        ],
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

  /// Add action for the time markers of the digital chart.
  ///
  /// The markers themselves are drawn, dragged and labelled in the chart; the
  /// panel only offers the add action, styled like the Wave Tools Markers row.
  Widget _buildMarkers() {
    final bool canAdd = widget.canAddMarker && widget.onAddMarker != null;
    return SectionFrame(
      title: 'Markers',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 10),
          _buildActionRow(
            key: const ValueKey('digital-marker-add'),
            icon: Icons.bookmark_add,
            label: 'Add Time Marker',
            tooltip: canAdd
                ? 'Add a named time marker.'
                : 'Up to four markers.',
            onTap: canAdd ? widget.onAddMarker : null,
          ),
        ],
      ),
    );
  }

  /// A full-width row that acts as a button, matching the Wave Tools rows.
  ///
  /// A null [onTap] greys the row out instead of hiding it.
  Widget _buildActionRow({
    Key? key,
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    String? tooltip,
  }) {
    final bool enabled = onTap != null;
    final row = Container(
      key: key,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 16,
                color: Colors.white.withAlpha(enabled ? 180 : 60),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: enabled ? Colors.white70 : Colors.white38,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return tooltip == null ? row : Tooltip(message: tooltip, child: row);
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
        if (widget.analogChannelCount > 0) ...[
          SectionFrame(
            title: 'Analog Channels',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Spacer before the embedded analog channel group section.
                const SizedBox(height: 10),
                _buildAnalogChannelGroup(),
              ],
            ),
          ),
          if (widget.digitalChannelsAvailable) const SizedBox(height: 16),
        ],
        if (widget.digitalChannelsAvailable)
          SectionFrame(
            title: 'Digital Channels',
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
          ),
      ],
    );
  }

  /// Analog channels as a single group, styled like the L8/H8 groups.
  Widget _buildAnalogChannelGroup() {
    final int count = widget.analogChannelCount;
    final bool allVisible = [
      for (var index = 0; index < count; index++)
        index < widget.analogChannelVisible.length &&
            widget.analogChannelVisible[index],
    ].every((visible) => visible);
    final String label = count <= 1 ? 'CH1' : 'CH1–CH$count';
    final bool canChange =
        _canControl && widget.onAnalogChannelGroupChanged != null;
    return _buildGroupPanel(
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
              Material(
                color: Colors.transparent,
                child: InkWell(
                  onTap: canChange
                      ? () => unawaited(
                          widget.onAnalogChannelGroupChanged!(
                            0,
                            count - 1,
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
                        color: canChange ? Colors.cyanAccent : Colors.white24,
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
              for (var channel = 0; channel < count; channel++)
                _buildAnalogChannelChip(channel),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAnalogChannelChip(int channel) {
    final bool visible = channel < widget.analogChannelVisible.length
        ? widget.analogChannelVisible[channel]
        : false;
    final bool hasData = channel < widget.analogChannelHasData.length
        ? widget.analogChannelHasData[channel]
        : false;
    final Color color = channel < waveformChannelColors.length
        ? waveformChannelColors[channel]
        : Colors.white70;
    final bool enabled = _canControl && widget.onAnalogChannelChanged != null;
    return InkWell(
      key: ValueKey('analog-channel-CH${channel + 1}'),
      onTap: enabled
          ? () => unawaited(widget.onAnalogChannelChanged!(channel, !visible))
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
              'CH${channel + 1}',
              style: TextStyle(
                color: visible ? color : Colors.white38,
                fontSize: 10,
                fontWeight: FontWeight.w600,
              ),
            ),
            if (visible && !hasData) ...[
              const SizedBox(width: 3),
              const Icon(Icons.warning_amber, size: 10, color: Colors.orange),
            ],
          ],
        ),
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
    final DigitalProtocol configuredProtocol =
        assignment?.protocol ?? settings.protocol;
    final DigitalProtocol protocol =
        _decodableProtocols.contains(configuredProtocol)
        ? configuredProtocol
        : _decodableProtocols.first;
    final decode = manual != null ? widget.decodeResult : detection?.decode;
    final canConfigure =
        widget.isOnline &&
        !widget.isAcquiring &&
        widget.onDecodeSettingsChanged != null;
    final canDetect =
        canConfigure &&
        (widget.channelHasData.any((hasData) => hasData) ||
            widget.analogChannelHasData.any((hasData) => hasData));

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
                  value: protocol == DigitalProtocol.canFd
                      ? false
                      : settings.autoDetect,
                  activeThumbColor: Colors.cyanAccent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: canConfigure && protocol != DigitalProtocol.canFd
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
          _buildDecodeProtocolRow(protocol, canConfigure),
          if (!settings.autoDetect) ...[
            const SizedBox(height: 8),
            for (final role in protocolRoles(protocol).where(
              (role) =>
                  role != ProtocolRole.chipSelect || _chipSelectRoleAvailable,
            ))
              _buildDecodeRoleRow(
                protocolRoleShortLabelFor(role, assignment),
                role,
                assignment,
                canConfigure,
              ),
            const SizedBox(height: 6),
            ..._buildDecodeSettingsRows(assignment, canConfigure, protocol),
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
          if (decode != null && widget.onDecodeSearchChanged != null) ...[
            const SizedBox(height: 4),
            _buildDecodeSearchRow(),
          ],
          if (decode != null &&
              decode.items.isNotEmpty &&
              widget.onExportDecode != null) ...[
            const SizedBox(height: 2),
            _buildDecodeExportRow(),
          ],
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

  Widget _buildDecodeSearchRow() {
    final query = widget.decodeSearchQuery.trim();
    final hits = widget.decodeSearchHitCount;
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('digital-decode-search'),
            controller: _decodeSearchController,
            focusNode: _decodeSearchFocus,
            onChanged: widget.onDecodeSearchChanged,
            style: const TextStyle(color: Colors.white70, fontSize: 11),
            decoration: InputDecoration(
              isDense: true,
              hintText: 'Search label, value, frame',
              hintStyle: const TextStyle(color: Colors.white30, fontSize: 10),
              prefixIcon: const Icon(
                Icons.search,
                size: 14,
                color: Colors.white38,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 26,
                minHeight: 26,
              ),
              suffixIcon: query.isEmpty
                  ? null
                  : IconButton(
                      key: const ValueKey('digital-decode-search-clear'),
                      tooltip: 'Clear search',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(
                        minWidth: 26,
                        minHeight: 26,
                      ),
                      icon: const Icon(
                        Icons.close,
                        size: 14,
                        color: Colors.white54,
                      ),
                      onPressed: () {
                        _decodeSearchController.clear();
                        widget.onDecodeSearchChanged?.call('');
                      },
                    ),
              filled: true,
              fillColor: const Color(0xFF172A45),
              contentPadding: const EdgeInsets.symmetric(vertical: 7),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: Color(0xFF475569)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: Color(0xFF475569)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(6),
                borderSide: const BorderSide(color: Colors.cyanAccent),
              ),
            ),
          ),
        ),
        if (query.isNotEmpty) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: hits == 0
                ? 'No decoded element matches'
                : '$hits matching elements',
            child: Text(
              '$hits',
              key: const ValueKey('digital-decode-search-hits'),
              style: TextStyle(
                color: hits == 0 ? Colors.orangeAccent : Colors.yellowAccent,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDecodeExportRow() {
    return Row(
      children: [
        const Text(
          'Export',
          style: TextStyle(color: Colors.white54, fontSize: 10),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Wrap(
            spacing: 4,
            runSpacing: 4,
            children: [
              for (final format in DecodeExportFormat.values)
                TextButton(
                  key: ValueKey('digital-decode-export-${format.name}'),
                  onPressed: () => unawaited(widget.onExportDecode!(format)),
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    minimumSize: const Size(0, 26),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    backgroundColor: const Color(0xFF172A45),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(6),
                      side: const BorderSide(color: Color(0xFF475569)),
                    ),
                  ),
                  child: Text(
                    format.label,
                    style: const TextStyle(fontSize: 10),
                  ),
                ),
            ],
          ),
        ),
      ],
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
        if (_chipSelectRoleAvailable) ...[
          const SizedBox(height: 4),
          _buildDecodeChipSelectPolarity(assignment, enabled),
        ],
      ];
    }
    if (protocol == DigitalProtocol.i2c) {
      return <Widget>[_buildDecodeAddressMode(assignment, enabled)];
    }
    if (protocol == DigitalProtocol.uart) {
      return <Widget>[
        _buildDecodeUartBaudRate(assignment, enabled),
        if (_customBaudMode) ...[
          const SizedBox(height: 4),
          _buildDecodeUartCustomBaudRate(enabled),
        ],
        const SizedBox(height: 4),
        _buildDecodeUartDataBits(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeUartParity(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeUartStopBits(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeUartIdleLevel(assignment, enabled),
        const SizedBox(height: 4),
        // UART transmits the LSB first unless the bit order is configured.
        _buildDecodeBitOrder(assignment, enabled, defaultMsbFirst: false),
      ];
    }
    if (protocol == DigitalProtocol.can) {
      return <Widget>[
        _buildDecodeCanBitRate(assignment, enabled),
        if (_customCanBitRateMode) ...[
          const SizedBox(height: 4),
          _buildDecodeCanCustomBitRate(enabled),
        ],
        const SizedBox(height: 4),
        _buildDecodeCanPolarity(assignment, enabled),
      ];
    }
    if (protocol == DigitalProtocol.canFd) {
      return <Widget>[
        _buildDecodeCanFdInput(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeCanFdRate(
          assignment,
          enabled,
          label: 'Nominal',
          key: 'digital-decode-canfd-nominal-bitrate',
          rates: canFdNominalBitRates,
          setting: 'nominalBitRate',
        ),
        const SizedBox(height: 4),
        _buildDecodeCanFdRate(
          assignment,
          enabled,
          label: 'Data',
          key: 'digital-decode-canfd-data-bitrate',
          rates: canFdDataBitRates,
          setting: 'dataBitRate',
        ),
        const SizedBox(height: 4),
        _buildDecodeCanFdSamplePoints(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeCanFdPolarity(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeCanFdThreshold(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeCanFdDeskew(assignment, enabled),
        const SizedBox(height: 4),
        _buildDecodeCanFdCrcStandard(assignment, enabled),
      ];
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

  /// UART settings of [assignment] with the UI defaults applied.
  UartDecoderSettings _uartSettings(ProtocolAssignment? assignment) =>
      UartDecoderSettings.fromAssignment(
        assignment ??
            const ProtocolAssignment(
              protocol: DigitalProtocol.uart,
              channels: <ProtocolRole, int>{},
            ),
      );

  int? _uartBaudRate(ProtocolAssignment? assignment) =>
      _uartSettings(assignment).baudRate;

  bool _hasCustomBaudRate(ProtocolAssignment? assignment) {
    final int? rate = _uartBaudRate(assignment);
    return rate != null && !uartStandardBaudRates.contains(rate);
  }

  Widget _buildDecodeUartBaudRate(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final int? configured = _uartBaudRate(assignment);
    return _buildDecodeDropdownRow<int>(
      key: const ValueKey('digital-decode-uart-baud'),
      label: 'Baud',
      value: _customBaudMode ? _customBaudRate : (configured ?? _autoBaudRate),
      items: [
        const DropdownMenuItem<int>(value: _autoBaudRate, child: Text('Auto')),
        for (final rate in uartStandardBaudRates)
          DropdownMenuItem<int>(value: rate, child: Text('$rate')),
        const DropdownMenuItem<int>(
          value: _customBaudRate,
          child: Text('Custom'),
        ),
      ],
      onChanged: enabled
          ? (value) {
              if (value == null) return;
              if (value == _autoBaudRate) {
                setState(() => _customBaudMode = false);
                _updateDecodeSetting('baudRate', null);
                return;
              }
              if (value == _customBaudRate) {
                setState(() {
                  _customBaudMode = true;
                  _customBaudController.text = '${configured ?? 9600}';
                });
                return;
              }
              setState(() => _customBaudMode = false);
              _updateDecodeSetting('baudRate', value);
            }
          : null,
    );
  }

  Widget _buildDecodeUartCustomBaudRate(bool enabled) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('digital-decode-uart-baud-custom'),
            controller: _customBaudController,
            focusNode: _customBaudFocus,
            enabled: enabled,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Baud rate',
              suffixText: 'bit/s',
              hintStyle: TextStyle(color: Colors.white38),
            ),
            onSubmitted: (_) => _applyCustomBaudRate(),
          ),
        ),
        const SizedBox(width: 6),
        _buildDecodeApplyButton(
          key: const ValueKey('digital-decode-uart-baud-apply'),
          tooltip: 'Apply baud rate',
          onPressed: enabled ? _applyCustomBaudRate : null,
        ),
      ],
    );
  }

  void _applyCustomBaudRate() {
    final int? rate = int.tryParse(_customBaudController.text.trim());
    if (rate == null || rate < 1 || rate > 10000000) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a baud rate between 1 and 10,000,000 bit/s.'),
        ),
      );
      return;
    }
    _updateDecodeSetting('baudRate', rate);
  }

  /// CAN settings of [assignment] with the UI defaults applied.
  CanDecoderSettings _canSettings(ProtocolAssignment? assignment) =>
      CanDecoderSettings.fromAssignment(
        assignment ??
            const ProtocolAssignment(
              protocol: DigitalProtocol.can,
              channels: <ProtocolRole, int>{},
            ),
      );

  int? _canBitRate(ProtocolAssignment? assignment) =>
      _canSettings(assignment).bitRate;

  bool _hasCustomCanBitRate(ProtocolAssignment? assignment) {
    final int? rate = _canBitRate(assignment);
    return rate != null && !canStandardBitRates.contains(rate);
  }

  /// Short label of a standard CAN bit rate such as `500 kbit/s`.
  String _canBitRateLabel(int rate) {
    if (rate >= 1000000) return '${rate ~/ 1000000} Mbit/s';
    if (rate % 1000 == 0) return '${rate ~/ 1000} kbit/s';
    return '$rate bit/s';
  }

  Widget _buildDecodeCanBitRate(ProtocolAssignment? assignment, bool enabled) {
    final int? configured = _canBitRate(assignment);
    return _buildDecodeDropdownRow<int>(
      key: const ValueKey('digital-decode-can-bitrate'),
      label: 'Bit rate',
      value: _customCanBitRateMode
          ? _customCanBitRate
          : (configured ?? _autoCanBitRate),
      items: [
        const DropdownMenuItem<int>(
          value: _autoCanBitRate,
          child: Text('Auto'),
        ),
        for (final rate in canStandardBitRates)
          DropdownMenuItem<int>(
            value: rate,
            child: Text(_canBitRateLabel(rate)),
          ),
        const DropdownMenuItem<int>(
          value: _customCanBitRate,
          child: Text('Custom'),
        ),
      ],
      onChanged: enabled
          ? (value) {
              if (value == null) return;
              if (value == _autoCanBitRate) {
                setState(() => _customCanBitRateMode = false);
                _updateDecodeSetting('bitRate', null);
                return;
              }
              if (value == _customCanBitRate) {
                setState(() {
                  _customCanBitRateMode = true;
                  _customCanBitRateController.text = '${configured ?? 500000}';
                });
                return;
              }
              setState(() => _customCanBitRateMode = false);
              _updateDecodeSetting('bitRate', value);
            }
          : null,
    );
  }

  Widget _buildDecodeCanCustomBitRate(bool enabled) {
    return Row(
      children: [
        Expanded(
          child: TextField(
            key: const ValueKey('digital-decode-can-bitrate-custom'),
            controller: _customCanBitRateController,
            focusNode: _customCanBitRateFocus,
            enabled: enabled,
            keyboardType: TextInputType.number,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'Bit rate',
              suffixText: 'bit/s',
              hintStyle: TextStyle(color: Colors.white38),
            ),
            onSubmitted: (_) => _applyCustomCanBitRate(),
          ),
        ),
        const SizedBox(width: 6),
        _buildDecodeApplyButton(
          key: const ValueKey('digital-decode-can-bitrate-apply'),
          tooltip: 'Apply bit rate',
          onPressed: enabled ? _applyCustomCanBitRate : null,
        ),
      ],
    );
  }

  void _applyCustomCanBitRate() {
    final int? rate = int.tryParse(_customCanBitRateController.text.trim());
    if (rate == null || rate < canMinBitRate || rate > canMaxBitRate) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Enter a bit rate between 10,000 and 1,000,000 bit/s.'),
        ),
      );
      return;
    }
    _updateDecodeSetting('bitRate', rate);
  }

  Widget _buildDecodeCanPolarity(ProtocolAssignment? assignment, bool enabled) {
    final polarity = _canSettings(assignment).polarity;
    return _buildDecodeDropdownRow<CanPolarity>(
      key: const ValueKey('digital-decode-can-polarity'),
      label: 'Polarity',
      value: polarity,
      items: [
        for (final value in CanPolarity.values)
          DropdownMenuItem<CanPolarity>(value: value, child: Text(value.label)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateDecodeSetting('polarity', value.name);
            }
          : null,
    );
  }

  CanFdDecoderSettings _canFdSettings(ProtocolAssignment? assignment) =>
      CanFdDecoderSettings.fromAssignment(
        assignment ??
            const ProtocolAssignment(
              protocol: DigitalProtocol.canFd,
              channels: <ProtocolRole, int>{},
            ),
      );

  Widget _buildDecodeCanFdInput(ProtocolAssignment? assignment, bool enabled) {
    final settings = _canFdSettings(assignment);
    return _buildDecodeDropdownRow<CanFdInputMode>(
      key: const ValueKey('digital-decode-canfd-input'),
      label: 'Input',
      value: settings.inputMode,
      items: <DropdownMenuItem<CanFdInputMode>>[
        for (final mode in CanFdInputMode.values)
          DropdownMenuItem<CanFdInputMode>(
            value: mode,
            child: Text(mode.label),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateDecodeSetting('inputMode', value.name);
            }
          : null,
    );
  }

  Widget _buildDecodeCanFdRate(
    ProtocolAssignment? assignment,
    bool enabled, {
    required String label,
    required String key,
    required List<int> rates,
    required String setting,
  }) {
    final settings = _canFdSettings(assignment);
    final int configured = setting == 'nominalBitRate'
        ? settings.nominalBitRate
        : settings.dataBitRate;
    final List<int> values = <int>{
      ...rates,
      if (configured > 0) configured,
    }.toList()..sort();
    return _buildDecodeDropdownRow<int>(
      key: ValueKey(key),
      label: label,
      value: configured,
      items: <DropdownMenuItem<int>>[
        for (final int rate in values)
          DropdownMenuItem<int>(
            value: rate,
            child: Text(_canBitRateLabel(rate)),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateDecodeSetting(setting, value);
            }
          : null,
    );
  }

  Widget _buildDecodeCanFdSamplePoints(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final settings = _canFdSettings(assignment);
    final List<double> nominalPoints = <double>{
      70,
      75,
      80,
      87.5,
      settings.nominalSamplePointPercent,
    }.toList()..sort();
    final List<double> dataPoints = <double>{
      70,
      75,
      80,
      87.5,
      settings.dataSamplePointPercent,
    }.toList()..sort();
    return Column(
      children: <Widget>[
        _buildDecodeDropdownRow<double>(
          key: const ValueKey('digital-decode-canfd-nominal-sp'),
          label: 'SP nom',
          value: settings.nominalSamplePointPercent,
          items: <DropdownMenuItem<double>>[
            for (final double point in nominalPoints)
              DropdownMenuItem<double>(
                value: point,
                child: Text('${point.toStringAsFixed(1)} %'),
              ),
          ],
          onChanged: enabled
              ? (value) {
                  if (value != null) {
                    _updateDecodeSetting('nominalSamplePointPercent', value);
                  }
                }
              : null,
        ),
        _buildDecodeDropdownRow<double>(
          key: const ValueKey('digital-decode-canfd-data-sp'),
          label: 'SP data',
          value: settings.dataSamplePointPercent,
          items: <DropdownMenuItem<double>>[
            for (final double point in dataPoints)
              DropdownMenuItem<double>(
                value: point,
                child: Text('${point.toStringAsFixed(1)} %'),
              ),
          ],
          onChanged: enabled
              ? (value) {
                  if (value != null) {
                    _updateDecodeSetting('dataSamplePointPercent', value);
                  }
                }
              : null,
        ),
      ],
    );
  }

  Widget _buildDecodeCanFdPolarity(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final settings = _canFdSettings(assignment);
    return _buildDecodeDropdownRow<CanFdPolarity>(
      key: const ValueKey('digital-decode-canfd-polarity'),
      label: 'Polarity',
      value: settings.polarity,
      items: <DropdownMenuItem<CanFdPolarity>>[
        for (final value in CanFdPolarity.values)
          DropdownMenuItem<CanFdPolarity>(
            value: value,
            child: Text(value.label),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateDecodeSetting('polarity', value.name);
            }
          : null,
    );
  }

  Widget _buildDecodeCanFdThreshold(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final settings = _canFdSettings(assignment);
    final bool differential =
        settings.inputMode == CanFdInputMode.differential ||
        (settings.inputMode == CanFdInputMode.auto &&
            assignment?.hasRole(ProtocolRole.canLow) == true);
    final Widget modeRow = _buildDecodeDropdownRow<CanFdThresholdMode>(
      key: const ValueKey('digital-decode-canfd-threshold-mode'),
      label: 'Level',
      value: settings.thresholdMode,
      items: <DropdownMenuItem<CanFdThresholdMode>>[
        for (final mode in CanFdThresholdMode.values)
          DropdownMenuItem<CanFdThresholdMode>(
            value: mode,
            child: Text(mode.label),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('thresholdMode', value.name);
              }
            }
          : null,
    );
    if (settings.thresholdMode != CanFdThresholdMode.manual) return modeRow;
    final List<double> values = differential
        ? const <double>[0.5, 0.6, 0.7, 0.8, 0.9]
        : const <double>[2.5, 2.75, 3.0, 3.25, 3.5];
    final double? configured = differential
        ? settings.differentialThresholdVolts
        : settings.singleEndedThresholdVolts;
    final double value = configured != null && values.contains(configured)
        ? configured
        : values[2];
    return Column(
      children: <Widget>[
        modeRow,
        _buildDecodeDropdownRow<double>(
          key: const ValueKey('digital-decode-canfd-threshold'),
          label: 'Thresh.',
          value: value,
          items: <DropdownMenuItem<double>>[
            for (final double threshold in values)
              DropdownMenuItem<double>(
                value: threshold,
                child: Text('${threshold.toStringAsFixed(2)} V'),
              ),
          ],
          onChanged: enabled
              ? (selected) {
                  if (selected == null) return;
                  _updateDecodeSetting(
                    differential
                        ? 'differentialThresholdVolts'
                        : 'singleEndedThresholdVolts',
                    selected,
                  );
                }
              : null,
        ),
      ],
    );
  }

  Widget _buildDecodeCanFdDeskew(ProtocolAssignment? assignment, bool enabled) {
    final settings = _canFdSettings(assignment);
    final bool nanoseconds = settings.deskewUnit == CanFdDeskewUnit.nanoseconds;
    final List<double> baseValues = nanoseconds
        ? const <double>[0, 5, 10, 15, 20, 25, 50, 100]
        : const <double>[0, 1, 2, 3, 4, 5, 8, 10];
    final List<double> values = <double>{
      ...baseValues,
      settings.deskew,
    }.toList()..sort();
    return Column(
      children: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: _buildDecodeDropdownRow<CanFdDeskewUnit>(
                key: const ValueKey('digital-decode-canfd-deskew-unit'),
                label: 'Deskew',
                value: settings.deskewUnit,
                items: <DropdownMenuItem<CanFdDeskewUnit>>[
                  for (final unit in CanFdDeskewUnit.values)
                    DropdownMenuItem<CanFdDeskewUnit>(
                      value: unit,
                      child: Text(unit.label),
                    ),
                ],
                onChanged: enabled
                    ? (value) {
                        if (value != null) {
                          _updateDecodeSetting('deskewUnit', value.name);
                        }
                      }
                    : null,
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 86,
              child: _buildDecodeDropdownRow<double>(
                key: const ValueKey('digital-decode-canfd-deskew'),
                label: '',
                value: settings.deskew,
                items: <DropdownMenuItem<double>>[
                  for (final double value in values)
                    DropdownMenuItem<double>(
                      value: value,
                      child: Text(
                        nanoseconds
                            ? '${value.toStringAsFixed(0)} ns'
                            : '${value.toStringAsFixed(0)} smp',
                      ),
                    ),
                ],
                onChanged: enabled
                    ? (value) {
                        if (value != null) {
                          _updateDecodeSetting('deskew', value);
                        }
                      }
                    : null,
              ),
            ),
          ],
        ),
        Row(
          children: <Widget>[
            const Expanded(
              child: Text(
                'Interpolate',
                style: TextStyle(color: Colors.white54, fontSize: 10),
              ),
            ),
            Transform.scale(
              scale: 0.7,
              child: Switch(
                key: const ValueKey('digital-decode-canfd-deskew-interpolate'),
                value: settings.interpolateDeskew,
                activeThumbColor: Colors.cyanAccent,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onChanged: enabled
                    ? (value) =>
                          _updateDecodeSetting('interpolateDeskew', value)
                    : null,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDecodeCanFdCrcStandard(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final settings = _canFdSettings(assignment);
    final CanFdCrcStandard standard = settings.isoFd
        ? CanFdCrcStandard.iso
        : CanFdCrcStandard.bosch2012;
    return _buildDecodeDropdownRow<CanFdCrcStandard>(
      key: const ValueKey('digital-decode-canfd-crc-standard'),
      label: 'CRC',
      value: standard,
      items: <DropdownMenuItem<CanFdCrcStandard>>[
        for (final value in CanFdCrcStandard.values)
          DropdownMenuItem<CanFdCrcStandard>(
            value: value,
            child: Text(value.label),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('crcStandard', value.name);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeUartDataBits(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final int configured = _uartSettings(assignment).dataBits;
    return _buildDecodeDropdownRow<int>(
      key: const ValueKey('digital-decode-uart-data-bits'),
      label: 'Data',
      value: configured,
      items: [
        for (final bits in const <int>[5, 6, 7, 8])
          DropdownMenuItem<int>(value: bits, child: Text('$bits bit')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateDecodeSetting('dataBits', value);
            }
          : null,
    );
  }

  Widget _buildDecodeUartParity(ProtocolAssignment? assignment, bool enabled) {
    final parity = _uartSettings(assignment).parity;
    return _buildDecodeDropdownRow<UartParity>(
      key: const ValueKey('digital-decode-uart-parity'),
      label: 'Parity',
      value: parity,
      items: [
        for (final value in UartParity.values)
          DropdownMenuItem<UartParity>(value: value, child: Text(value.label)),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) _updateDecodeSetting('parity', value.name);
            }
          : null,
    );
  }

  Widget _buildDecodeUartStopBits(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final stopBits = _uartSettings(assignment).stopBits;
    return _buildDecodeDropdownRow<UartStopBits>(
      key: const ValueKey('digital-decode-uart-stop-bits'),
      label: 'Stop',
      value: stopBits,
      items: [
        for (final value in UartStopBits.values)
          DropdownMenuItem<UartStopBits>(
            value: value,
            child: Text('${value.label} bit'),
          ),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('stopBits', value.bits);
              }
            }
          : null,
    );
  }

  Widget _buildDecodeUartIdleLevel(
    ProtocolAssignment? assignment,
    bool enabled,
  ) {
    final idleHigh = _uartSettings(assignment).idleHigh;
    return _buildDecodeDropdownRow<bool>(
      key: const ValueKey('digital-decode-uart-idle'),
      label: 'Idle',
      value: idleHigh,
      items: const [
        DropdownMenuItem<bool>(value: true, child: Text('High (1)')),
        DropdownMenuItem<bool>(value: false, child: Text('Low (0)')),
      ],
      onChanged: enabled
          ? (value) {
              if (value != null) {
                _updateDecodeSetting('idleLevel', value ? 1 : 0);
              }
            }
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

  Widget _buildDecodeBitOrder(
    ProtocolAssignment? assignment,
    bool enabled, {
    bool defaultMsbFirst = true,
  }) {
    final Object? setting = assignment?.settings['bitOrder'];
    final bool msbFirst = setting == null
        ? defaultMsbFirst
        : setting == 'msbFirst';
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
      if (widget.digitalChannelsAvailable)
        for (var channel = 0; channel < digitalChannelCount; channel++)
          if (widget.channelHasData[channel] &&
              (!usedByOtherRoles.contains(channel) || channel == selected))
            channel,
      for (var analog = 0; analog < widget.analogChannelCount; analog++)
        if (analog < widget.analogChannelHasData.length &&
            widget.analogChannelHasData[analog] &&
            (!usedByOtherRoles.contains(digitalChannelCount + analog) ||
                digitalChannelCount + analog == selected))
          digitalChannelCount + analog,
    ];
    final bool selectedAllowed =
        selected != null &&
        selected >= 0 &&
        selected < digitalChannelCount + widget.analogChannelCount &&
        (widget.digitalChannelsAvailable || selected >= digitalChannelCount);
    if (selectedAllowed && !channels.contains(selected)) {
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
                    child: Text(digitalChannelName(channel)),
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

  /// Small apply button of the custom entry rows, with the shared rounded box
  /// that stays visible while the button is disabled.
  Widget _buildDecodeApplyButton({
    Key? key,
    required String tooltip,
    required VoidCallback? onPressed,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF172A45),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF475569)),
      ),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        icon: const Icon(Icons.check, size: 16),
        color: Colors.cyanAccent,
        onPressed: onPressed,
      ),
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
    // CAN FD has no automatic detector in this version; select it manually.
    final bool autoDetect =
        settings.autoDetect && protocol != DigitalProtocol.canFd;
    callback(
      settings.copyWith(
        protocol: protocol,
        autoDetect: autoDetect,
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

  /// Protocol configured for the current settings, restricted to the
  /// protocols the connected instrument can decode.
  DigitalProtocol _effectiveDecodeProtocol(DigitalDecodeSettings settings) {
    final DigitalProtocol protocol =
        settings.assignment?.protocol ?? settings.protocol;
    return _decodableProtocols.contains(protocol)
        ? protocol
        : _decodableProtocols.first;
  }

  void _updateDecodeAssignment(ProtocolRole role, int? channel) {
    final callback = widget.onDecodeSettingsChanged;
    if (callback == null) return;
    final settings = widget.decodeSettings;
    final base =
        settings.assignment ??
        widget.protocolDetection?.assignment ??
        ProtocolAssignment(
          protocol: _effectiveDecodeProtocol(settings),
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
          protocol: _effectiveDecodeProtocol(settings),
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
