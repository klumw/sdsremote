import 'package:flutter/material.dart';

import '../waveform/waveform_compare.dart';
import '../waveform/waveform_models.dart';
import 'section_frame.dart';

/// A panel that displays oscilloscope device parameters (timebase, V/div, etc.).
class DeviceParametersPanel extends StatefulWidget {
  final DeviceParams params;
  final bool ch1Enabled;
  final bool ch2Enabled;
  final bool ch3Enabled;
  final bool ch4Enabled;

  /// Analog channel count of the connected instrument (2 or 4).
  final int channelCount;

  final bool isOnline;
  final bool cursorsXEnabled;
  final bool cursorsYEnabled;
  final double zoomFactor;
  final ValueChanged<String>? onChannelToggle;
  final ValueChanged<bool>? onCursorXToggled;
  final ValueChanged<bool>? onCursorYToggled;
  final ValueChanged<double>? onZoomFactorChanged;
  final bool refVisible;
  final String? refLabel; // "REF" when a reference is loaded

  /// Subtle hint shown in the reference section, e.g. when the loaded file
  /// has no timing metadata and cannot be compared with the current settings.
  final String? referenceTimingNote;

  final VoidCallback? onLoadReference;
  final ValueChanged<bool>? onRefToggled;
  final bool refMoving; // "Move Reference" mode armed
  final ValueChanged<bool>? onRefMovingToggled;
  final ReferenceOffset refOffset; // manual alignment offset of the reference
  final VoidCallback? onRefReset;
  final bool diffAvailable; // a reference and live data are available
  final bool diffVisible;
  final ValueChanged<bool>? onDiffToggled;
  final ComparisonMetrics? comparison;
  final VoidCallback? onUseCurrentAsReference;

  /// Opens the Waveform AI assistant. The button is hidden when null.
  final VoidCallback? onOpenAi;

  /// Whether the waveform window currently shows the time-domain chart.
  final bool timeDomainSelected;

  /// Whether the waveform window currently shows the spectrum chart.
  final bool spectrumSelected;

  /// Spectrum is only selectable once enough acquisition data is available.
  final bool spectrumAvailable;
  final VoidCallback? onTimeDomainPressed;
  final VoidCallback? onSpectrumPressed;

  const DeviceParametersPanel({
    super.key,
    required this.params,
    required this.ch1Enabled,
    required this.ch2Enabled,
    this.ch3Enabled = false,
    this.ch4Enabled = false,
    this.channelCount = 2,
    required this.isOnline,
    this.cursorsXEnabled = false,
    this.cursorsYEnabled = false,
    this.zoomFactor = 1.0,
    this.onChannelToggle,
    this.onCursorXToggled,
    this.onCursorYToggled,
    this.onZoomFactorChanged,
    this.refVisible = false,
    this.refLabel,
    this.referenceTimingNote,
    this.onLoadReference,
    this.onRefToggled,
    this.refMoving = false,
    this.onRefMovingToggled,
    this.refOffset = const ReferenceOffset(),
    this.onRefReset,
    this.diffAvailable = false,
    this.diffVisible = false,
    this.onDiffToggled,
    this.comparison,
    this.onUseCurrentAsReference,
    this.onOpenAi,
    this.timeDomainSelected = false,
    this.spectrumSelected = false,
    this.spectrumAvailable = true,
    this.onTimeDomainPressed,
    this.onSpectrumPressed,
  });

  @override
  State<DeviceParametersPanel> createState() => _DeviceParametersPanelState();
}

class _DeviceParametersPanelState extends State<DeviceParametersPanel> {
  /// Tracks the slider position during dragging for smooth visual feedback
  /// without triggering waveform repaint on every tick.
  late double _sliderZoomFactor;

  @override
  void initState() {
    super.initState();
    _sliderZoomFactor = widget.zoomFactor;
  }

  @override
  void didUpdateWidget(DeviceParametersPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Sync local slider value when parent commits a new zoom factor
    // (e.g. after the user releases the slider or zoom is reset externally)
    if (widget.zoomFactor != oldWidget.zoomFactor) {
      _sliderZoomFactor = widget.zoomFactor;
    }
  }

  @override
  Widget build(BuildContext context) {
    final ch1Enabled = widget.ch1Enabled;
    final ch2Enabled = widget.ch2Enabled;
    final ch3Enabled = widget.ch3Enabled;
    final ch4Enabled = widget.ch4Enabled;
    final refLabel = widget.refLabel;
    final refVisible = widget.refVisible;
    final onRefToggled = widget.onRefToggled;
    final cursorsXEnabled = widget.cursorsXEnabled;
    final cursorsYEnabled = widget.cursorsYEnabled;
    final onCursorXToggled = widget.onCursorXToggled;
    final onCursorYToggled = widget.onCursorYToggled;
    return Container(
      width: 300,
      margin: const EdgeInsets.only(top: 24, bottom: 24, right: 24),
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: const BoxDecoration(
              color: Color(0xFF172A45),
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(12),
                topRight: Radius.circular(12),
              ),
            ),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    "Wave Tools",
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                if (widget.onOpenAi != null)
                  Container(
                    key: const ValueKey('waveform-ai-button-frame'),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.2),
                      border: Border.all(
                        color: Colors.lightBlueAccent,
                        width: 1,
                      ),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: IconButton(
                      tooltip: "Waveform AI assistant",
                      onPressed: widget.onOpenAi,
                      icon: const Icon(Icons.auto_awesome, size: 20),
                      color: Colors.lightBlueAccent,
                      padding: const EdgeInsets.all(4),
                      constraints: const BoxConstraints(),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Channel Status Section (channels are always enabled)
                  _buildBorderedSection(
                    Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildChannelStatus(
                              label: "CH1",
                              enabled: ch1Enabled,
                              activeColor: waveformChannelColors[0],
                            ),
                            const SizedBox(width: 4),
                            _buildChannelStatus(
                              label: "CH2",
                              enabled: ch2Enabled,
                              activeColor: waveformChannelColors[1],
                            ),
                            if (refLabel != null) ...[
                              const SizedBox(width: 4),
                              _buildChannelStatus(
                                label: refLabel,
                                enabled: refVisible,
                                activeColor: Colors.white54,
                                onTap: onRefToggled != null
                                    ? () => onRefToggled(!refVisible)
                                    : null,
                              ),
                            ],
                          ],
                        ),
                        if (widget.channelCount >= 4) ...[
                          const SizedBox(height: 4),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              _buildChannelStatus(
                                label: "CH3",
                                enabled: ch3Enabled,
                                activeColor: waveformChannelColors[2],
                              ),
                              const SizedBox(width: 4),
                              _buildChannelStatus(
                                label: "CH4",
                                enabled: ch4Enabled,
                                activeColor: waveformChannelColors[3],
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  // View mode selector directly below the channel chips. The
                  // panel's rounded box groups the two chart-switching
                  // buttons.
                  _buildBorderedSection(
                    Row(
                      children: [
                        Expanded(
                          child: _buildViewModeButton(
                            'Time domain',
                            selected: widget.timeDomainSelected,
                            onPressed: widget.onTimeDomainPressed,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: _buildViewModeButton(
                            'Spectrum',
                            selected: widget.spectrumSelected,
                            enabled: widget.spectrumAvailable,
                            onPressed: widget.onSpectrumPressed,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFF475569), height: 24),
                  const Text(
                    "Cursors",
                    style: TextStyle(
                      color: Colors.blueAccent,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  _buildToggleRow(
                    "Cursors X",
                    cursorsXEnabled,
                    Colors.cyanAccent,
                    onCursorXToggled,
                  ),
                  const SizedBox(height: 8),
                  _buildToggleRow(
                    "Cursors Y",
                    cursorsYEnabled,
                    Colors.orangeAccent,
                    onCursorYToggled,
                  ),
                  const SizedBox(height: 12),
                  _buildZoomSliderSection(),
                  const SizedBox(height: 16),
                  const Divider(color: Color(0xFF475569), height: 24),
                  _buildReferenceSection(),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// A chart-switching button for the time-domain and spectrum views. The
  /// selected mode is highlighted; the rounded box stays visible while the
  /// button is disabled and only the content dims.
  Widget _buildViewModeButton(
    String label, {
    required bool selected,
    bool enabled = true,
    VoidCallback? onPressed,
  }) {
    final active = enabled && selected;
    return TextButton(
      onPressed: enabled ? onPressed : null,
      style: TextButton.styleFrom(
        foregroundColor: active ? Colors.white : Colors.white54,
        disabledForegroundColor: Colors.white24,
        backgroundColor: active
            ? const Color(0xFF1E3A8A)
            : const Color(0xFF172A45),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(6),
          side: BorderSide(
            color: active ? Colors.blueAccent : const Color(0xFF475569),
            width: 0.8,
          ),
        ),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }

  /// A labelled switch row, used for the cursor and reference toggles.
  Widget _buildToggleRow(
    String label,
    bool value,
    Color activeColor,
    ValueChanged<bool>? onChanged,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(
                value ? Icons.check_circle : Icons.radio_button_unchecked,
                size: 16,
                color: value ? activeColor : Colors.white38,
              ),
              const SizedBox(width: 8),
              Text(
                label,
                style: TextStyle(
                  color: value ? activeColor : Colors.white70,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          // 30% smaller than the default Material switch.
          Transform.scale(
            scale: 0.7,
            child: Switch(
              value: value,
              onChanged: onChanged,
              activeThumbColor: activeColor,
              activeTrackColor: activeColor.withValues(alpha: 0.4),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildZoomSliderSection() {
    return SectionFrame(
      title: 'Zoom',
      child: Row(
        children: [
          Expanded(
            child: SliderTheme(
              data: const SliderThemeData(
                trackHeight: 4,
                thumbShape: RoundSliderThumbShape(enabledThumbRadius: 8),
                overlayShape: RoundSliderOverlayShape(overlayRadius: 14),
                activeTrackColor: Colors.cyanAccent,
                inactiveTrackColor: Colors.white24,
                thumbColor: Colors.cyanAccent,
                valueIndicatorColor: Color(0xFF172A45),
                valueIndicatorTextStyle: TextStyle(color: Colors.white),
              ),
              child: Slider(
                value: _sliderZoomFactor,
                min: 1.0,
                max: 4.0,
                divisions: 12,
                label: '${_sliderZoomFactor.toStringAsFixed(1)}x',
                onChanged: (v) {
                  setState(() => _sliderZoomFactor = v);
                },
                onChangeEnd: (v) {
                  widget.onZoomFactorChanged?.call(v);
                },
              ),
            ),
          ),
          SizedBox(
            width: 64,
            child: Text(
              '${_sliderZoomFactor.toStringAsFixed(1)}x',
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.cyanAccent,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// The reference waveform section: loading a CSV, and — once one is loaded
  /// — manually aligning it against the live trace.
  ///
  /// The alignment offset is shown in divisions of the graticule, the unit
  /// the user counts on the screen.
  Widget _buildReferenceSection() {
    final refLoaded = widget.refLabel != null;
    final refVisible = widget.refVisible;
    final refOffset = widget.refOffset;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Reference',
          style: TextStyle(
            color: Colors.white70,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        if (refLoaded) ...[
          // Aligning only makes sense while the reference is displayed, so the
          // switch stays disabled while the REF chip is switched off.
          _buildToggleRow(
            'Move Reference',
            widget.refMoving,
            Colors.lightBlueAccent,
            refVisible ? widget.onRefMovingToggled : null,
          ),
          const SizedBox(height: 4),
          if (widget.refMoving) ...[
            const SizedBox(height: 4),
            const Text(
              'Drag the reference in the plot. Hold Shift to snap to the '
              'grid.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ],
          const SizedBox(height: 8),
          _buildActionRow(
            icon: Icons.restart_alt,
            label: 'Reset Offset',
            onTap: refOffset.isZero ? null : widget.onRefReset,
            // Highlight the action while a manual alignment offset is active,
            // so the reset is easy to spot.
            accentColor: refOffset.isZero ? null : Colors.orangeAccent,
          ),
          const SizedBox(height: 8),
        ],
        _buildToggleRow(
          'Difference',
          widget.diffVisible,
          Colors.deepOrangeAccent,
          widget.diffAvailable ? widget.onDiffToggled : null,
        ),
        if (widget.diffVisible) ...[
          const SizedBox(height: 6),
          _buildComparisonMetrics(),
        ],
        const SizedBox(height: 8),
        _buildActionRow(
          icon: Icons.content_copy,
          label: 'Use Current as Reference',
          onTap: widget.onUseCurrentAsReference,
        ),
        const SizedBox(height: 8),
        _buildActionRow(
          icon: Icons.file_open,
          label: 'Load Reference',
          onTap: widget.onLoadReference,
        ),
        if (widget.referenceTimingNote != null) ...[
          const SizedBox(height: 6),
          Text(
            widget.referenceTimingNote!,
            style: const TextStyle(
              color: Colors.white38,
              fontSize: 10,
              height: 1.3,
            ),
          ),
        ],
      ],
    );
  }

  /// Deviation metrics of the difference trace, shown below its toggle.
  Widget _buildComparisonMetrics() {
    final comparison = widget.comparison;
    if (comparison == null || !comparison.hasData) {
      return const Text(
        'No overlapping data for comparison.',
        style: TextStyle(color: Colors.white54, fontSize: 11),
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _metricRow('RMS error', comparison.rmsErrorVolts),
          _metricRow('Max deviation', comparison.maxAbsDeviationVolts),
          _metricRow('Mean error', comparison.meanErrorVolts),
          _paramRow(
            'Coverage',
            '${comparison.coveragePercent.toStringAsFixed(0)} %',
          ),
        ],
      ),
    );
  }

  Widget _metricRow(String label, double? value) =>
      _paramRow(label, value == null ? '—' : _fmtSi(value, 'V'));

  /// A full-width row that acts as a button, used for the panel's actions.
  /// A null [onTap] greys the row out instead of hiding it. [accentColor]
  /// overrides the icon and label colour, for example while an offset is
  /// active and the reset action needs attention.
  Widget _buildActionRow({
    required IconData icon,
    required String label,
    VoidCallback? onTap,
    Color? accentColor,
  }) {
    final enabled = onTap != null;
    final Color contentColor =
        accentColor ?? (enabled ? Colors.white70 : Colors.white38);
    return Container(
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
                color:
                    accentColor ?? Colors.white.withAlpha(enabled ? 180 : 60),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  label,
                  style: TextStyle(
                    color: contentColor,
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
  }

  Widget _buildBorderedSection(Widget child) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.3),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: child,
    );
  }

  Widget _buildChannelStatus({
    required String label,
    required bool enabled,
    required Color activeColor,
    VoidCallback? onTap,
  }) {
    return _ChannelStatusButton(
      label: label,
      enabled: enabled,
      activeColor: activeColor,
      onTap:
          onTap ??
          (widget.onChannelToggle != null
              ? () => widget.onChannelToggle!(label)
              : null),
    );
  }

  Widget _paramRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white70, fontSize: 14),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.bold,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }

  /// Format a value with SI prefix
  String _fmtSi(double v, String unit) {
    final abs = v.abs();
    double scaled;
    String prefix;
    if (abs == 0) return '0 $unit';
    if (abs >= 1e9) {
      scaled = v / 1e9;
      prefix = 'G';
    } else if (abs >= 1e6) {
      scaled = v / 1e6;
      prefix = 'M';
    } else if (abs >= 1e3) {
      scaled = v / 1e3;
      prefix = 'k';
    } else if (abs >= 1) {
      scaled = v;
      prefix = '';
    } else if (abs >= 1e-3) {
      scaled = v * 1e3;
      prefix = 'm';
    } else if (abs >= 1e-6) {
      scaled = v * 1e6;
      prefix = 'µ';
    } else {
      scaled = v * 1e9;
      prefix = 'n';
    }

    // Remove trailing zeros: 100.000 → 100, 1.500 → 1.5
    String s = scaled.toStringAsFixed(3);
    if (s.contains('.')) {
      s = s.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
    }
    return '$s $prefix$unit';
  }
}

/// A stateful widget that provides hover effect for channel status buttons.
class _ChannelStatusButton extends StatefulWidget {
  final String label;
  final bool enabled;
  final Color activeColor;
  final VoidCallback? onTap;

  const _ChannelStatusButton({
    required this.label,
    required this.enabled,
    required this.activeColor,
    this.onTap,
  });

  @override
  State<_ChannelStatusButton> createState() => _ChannelStatusButtonState();
}

class _ChannelStatusButtonState extends State<_ChannelStatusButton> {
  bool _isHovered = false;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: widget.onTap != null
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _isHovered = true),
      onExit: (_) => setState(() => _isHovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
          decoration: BoxDecoration(
            color: _isHovered && widget.onTap != null
                ? widget.activeColor.withValues(alpha: 0.15)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          foregroundDecoration: _isHovered && widget.onTap != null
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: widget.activeColor.withValues(alpha: 0.4),
                  ),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.circle,
                size: 18,
                color: widget.enabled ? widget.activeColor : Colors.transparent,
              ),
              const SizedBox(width: 4),
              Text(
                widget.label,
                style: TextStyle(
                  color: widget.activeColor,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
