import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../instrument/measurement.dart' show formatMeasurementValue;
import '../waveform/waveform_mask.dart';
import '../waveform/measurement_gate.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_relationship.dart';
import '../waveform/waveform_models.dart';
import 'section_frame.dart';

export '../waveform/waveform_mask.dart' show MaskSettings, defaultMaskSettings;

/// Short offline explanations for the measurement labels shown in the cards.
const Map<String, String> measurementExplanations = {
  'Vpp':
      'Peak-to-peak voltage: the difference between the highest and '
      'lowest sampled voltage.',
  'RMS':
      'Root-mean-square voltage: the equivalent DC voltage that would '
      'produce the same heating power.',
  'Frequency':
      'Reciprocal of the mean period between rising mid-level '
      'crossings.',
  'Duty':
      'High time as a percentage of the period, measured between '
      'mid-level crossings.',
  'Rise':
      '10-90 % rise time: time to go from 10 % to 90 % of the '
      'top-base amplitude.',
  'Fall':
      '90-10 % fall time: time to go from 90 % down to 10 % of the '
      'top-base amplitude.',
  'Overshoot':
      'Amount by which the maximum exceeds the high level (Top), '
      'relative to the top-base amplitude.',
  'Undershoot':
      'Amount by which the minimum falls below the low level '
      '(Base), relative to the top-base amplitude.',
  'Vmax': 'Highest sampled voltage.',
  'Vmin': 'Lowest sampled voltage.',
  'Vmean': 'Arithmetic mean of all analysed samples.',
  'Top': 'High level estimate from the 95 % voltage percentile.',
  'Base': 'Low level estimate from the 5 % voltage percentile.',
  'Pulse mean': 'Mean high pulse width over all complete periods.',
  'Pulse min': 'Shortest high pulse width in the analysed record.',
  'Pulse max': 'Longest high pulse width in the analysed record.',
  'Pulse σ': 'Standard deviation of the high pulse widths.',
  'Jitter σ': 'Standard deviation of the measured periods (period jitter).',
  'Area':
      'Signed area under the waveform (volt-seconds), integrated over the '
      'measurement gate.',
  '+Area': 'Area of the waveform above 0 V.',
  '−Area': 'Area of the waveform below 0 V.',
  'Cycle mean': 'Mean voltage of one cycle, averaged over all complete cycles.',
  'Cycle RMS':
      'Root-mean-square voltage of one cycle, averaged over all complete '
      'cycles.',
  'Cycle area': 'Area of one cycle, averaged over all complete cycles.',
  'Periods': 'Number of complete periods used for the periodic measurements.',
  'Samples': 'Number of samples that contributed to the measurement.',
  'Δt': 'Effective interval between the analysed samples.',
};

/// Measurement panel shown below the waveform chart.
///
/// It lists the automatic measurements of every acquired channel, switches
/// between the standard measurement set and the PWM/signal-integrity set, and
/// hosts the software mask test controls.
class WaveformMeasurementPanel extends StatefulWidget {
  /// Measurements keyed by channel (`'ch1'` … `'ch4'`).
  final Map<String, WaveformMeasurements> measurements;

  /// Measurements of the loaded reference waveform, if any.
  ///
  /// Rendered as an extra `REF` card after the channel cards so the standard
  /// and PWM metrics of a reference loaded from a CSV file (or taken from the
  /// current acquisition) are visible as well.
  final WaveformMeasurements? referenceMeasurement;

  /// V/div of the loaded reference, restored from the CSV metadata. Null
  /// shows a dash in the REF card.
  final double? referenceVdivVolts;

  /// Offset of the loaded reference, restored from the CSV metadata. Null
  /// shows a dash in the REF card.
  final double? referenceOffsetVolts;

  /// Statistics over the stored acquisition history, keyed by channel.
  final Map<String, WaveformChannelStatistics> statistics;

  /// Device parameters; per-channel V/div and offset are shown in the cards.
  final DeviceParams? deviceParams;

  /// Stored previous acquisitions per channel (`'ch1'` … `'ch4'`), newest
  /// first. The live acquisition is not included.
  final Map<String, List<WaveformMeasurements>> history;

  /// Clears the stored history of all channels. The button is hidden when
  /// this is null.
  final VoidCallback? onClearHistory;

  /// Incremented after every successful waveform acquisition. A change resets
  /// every channel card to the live `current` values.
  final int acquisitionGeneration;

  /// Whether a reference waveform is available for the mask test.
  final bool maskAvailable;

  /// Peak-to-peak voltage of the loaded reference (for the volt tolerance).
  final double referenceVppVolts;

  /// Duration of the loaded reference (for the time tolerance slider).
  final double referenceDurationSeconds;

  final MaskSettings maskSettings;
  final MaskResult? maskResult;
  final ValueChanged<MaskSettings>? onMaskSettingsChanged;

  /// Opens the ripple/noise measurement dialog. The header button is hidden
  /// when this is null.
  final VoidCallback? onRippleNoise;

  /// Channel selected as the oscilloscope trigger source (`'ch1'`…`'ch4'`),
  /// or null when the source is unknown or not an analog channel.
  final String? triggerSourceChannel;

  /// Optimizes the timebase for time-domain analysis. Null disables the
  /// button.
  final VoidCallback? onOptimizeTimeDomain;

  /// Optimizes the timebase for frequency analysis. Null disables the button.
  final VoidCallback? onOptimizeFrequencyAnalysis;

  /// Horizontal measurement gate of the current acquisition.
  final MeasurementGate gate;

  /// Applies a new gate. Null hides the gate controls.
  final ValueChanged<MeasurementGate>? onGateChanged;

  /// Phase and delay per channel relative to [phaseReferenceChannel].
  final Map<String, PhaseDelayResult> phaseDelays;

  /// Channel the phase and delay values refer to.
  final String? phaseReferenceChannel;

  const WaveformMeasurementPanel({
    super.key,
    required this.measurements,
    this.referenceMeasurement,
    this.referenceVdivVolts,
    this.referenceOffsetVolts,
    this.statistics = const {},
    this.deviceParams,
    this.history = const {},
    this.onClearHistory,
    this.acquisitionGeneration = 0,
    this.maskAvailable = false,
    this.referenceVppVolts = 0,
    this.referenceDurationSeconds = 0,
    this.maskSettings = defaultMaskSettings,
    this.maskResult,
    this.onMaskSettingsChanged,
    this.onRippleNoise,
    this.triggerSourceChannel,
    this.onOptimizeTimeDomain,
    this.onOptimizeFrequencyAnalysis,
    this.gate = const MeasurementGate(),
    this.onGateChanged,
    this.phaseDelays = const {},
    this.phaseReferenceChannel,
  });

  @override
  State<WaveformMeasurementPanel> createState() =>
      _WaveformMeasurementPanelState();
}

class _WaveformMeasurementPanelState extends State<WaveformMeasurementPanel> {
  bool _pwmMode = false;
  bool _showDetails = false;
  bool _collapsed = false;

  /// Local gate values while a slider is dragged; committed on release.
  late bool _gateEnabled;

  /// Selected history entry per channel: `'current'`, `'mean'`, `'min'`,
  /// `'max'` or `'1'` … `'4'`.
  final Map<String, String> _historySelection = {};

  static const String _currentHistoryEntry = 'current';
  static const Set<String> _aggregateEntries = {'mean', 'min', 'max'};

  /// Scale applied to the Material dropdown defaults: the history list uses a
  /// 30 % smaller font and 30 % tighter spacing.
  static const double _historyMenuScale = 0.7;
  static const TextStyle _historyMenuTextStyle = TextStyle(
    fontSize: 16 * _historyMenuScale,
  );
  static const double _historyMenuItemHeight = 48 * _historyMenuScale;
  static const EdgeInsets _historyMenuItemPadding = EdgeInsets.symmetric(
    horizontal: 16 * _historyMenuScale,
  );
  static const EdgeInsets _historyMenuPadding = EdgeInsets.symmetric(
    vertical: 8 * _historyMenuScale,
  );

  /// Drives the horizontal scrollbar of the channel-card row.
  final ScrollController _channelScrollController = ScrollController();

  late double _toleranceValue;
  late double _timeTolerance;

  static const double _percentMax = 20;
  static const double _timeFractionMax = 0.2; // 20 % of the reference duration

  @override
  void initState() {
    super.initState();
    _toleranceValue = widget.maskSettings.toleranceValue;
    _timeTolerance = widget.maskSettings.timeToleranceSeconds;
    _gateEnabled = widget.gate.enabled;
  }

  @override
  void dispose() {
    _channelScrollController.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(WaveformMeasurementPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.maskSettings != widget.maskSettings) {
      _toleranceValue = widget.maskSettings.toleranceValue;
      _timeTolerance = widget.maskSettings.timeToleranceSeconds;
    }
    if (oldWidget.acquisitionGeneration != widget.acquisitionGeneration) {
      // A new acquisition always brings the live values back into view.
      _historySelection.clear();
    }
    if (oldWidget.gate != widget.gate) {
      _gateEnabled = widget.gate.enabled;
    }
    _pruneHistorySelections();
  }

  List<WaveformMeasurements> _historyEntries(String channel) =>
      widget.history[channel] ?? const [];

  String _selectedEntry(String channel) =>
      _historySelection[channel] ?? _currentHistoryEntry;

  /// Drops selections whose history entry no longer exists, for example after
  /// Clear History or when the stored entries shift out.
  void _pruneHistorySelections() {
    _historySelection.removeWhere(
      (channel, selection) => !_selectionAvailable(channel, selection),
    );
  }

  bool _selectionAvailable(String channel, String selection) {
    final entries = _historyEntries(channel);
    if (_aggregateEntries.contains(selection)) return entries.isNotEmpty;
    final index = int.tryParse(selection);
    if (index == null) return true; // `current`
    return index >= 1 && index <= entries.length;
  }

  /// The measurement a channel card shows for the selected history entry.
  WaveformMeasurements _displayMeasurement(
    String channel,
    WaveformMeasurements current,
  ) {
    final selection = _selectedEntry(channel);
    if (selection == _currentHistoryEntry) return current;

    if (_aggregateEntries.contains(selection)) {
      final stats = widget.statistics[channel];
      if (stats != null) {
        return aggregateWaveformMeasurements(stats, switch (selection) {
          'mean' => MeasurementAggregate.mean,
          'min' => MeasurementAggregate.min,
          _ => MeasurementAggregate.max,
        });
      }
    } else {
      final index = int.tryParse(selection);
      final entries = _historyEntries(channel);
      if (index != null && index >= 1 && index <= entries.length) {
        return entries[index - 1];
      }
    }

    return WaveformMeasurements(
      channel: channel,
      sampleCount: 0,
      notes: ['No stored values for history entry "$selection".'],
    );
  }

  bool get _hasHistory =>
      widget.history.values.any((entries) => entries.isNotEmpty);

  void _clearHistory() {
    setState(() => _historySelection.clear());
    widget.onClearHistory?.call();
  }

  double get _toleranceMax => widget.maskSettings.usePercent
      ? _percentMax
      : (widget.referenceVppVolts > 0 ? widget.referenceVppVolts / 2 : 1.0);

  double get _timeToleranceMax => widget.referenceDurationSeconds > 0
      ? widget.referenceDurationSeconds * _timeFractionMax
      : 1.0;

  void _emitMaskSettings({
    bool? enabled,
    bool? usePercent,
    double? toleranceValue,
    double? timeToleranceSeconds,
  }) {
    final current = widget.maskSettings;
    widget.onMaskSettingsChanged?.call((
      enabled: enabled ?? current.enabled,
      usePercent: usePercent ?? current.usePercent,
      toleranceValue: toleranceValue ?? current.toleranceValue,
      timeToleranceSeconds:
          timeToleranceSeconds ?? current.timeToleranceSeconds,
    ));
  }

  /// Switches the tolerance unit while keeping the physical band width.
  void _switchToleranceMode(bool usePercent) {
    final current = widget.maskSettings;
    if (current.usePercent == usePercent) return;
    final vpp = widget.referenceVppVolts;
    final double value;
    if (usePercent) {
      value = vpp > 0
          ? (current.toleranceValue / vpp * 100)
                .clamp(0.0, _percentMax)
                .toDouble()
          : current.toleranceValue.clamp(0.0, _percentMax).toDouble();
    } else {
      final maxVolts = vpp > 0 ? vpp / 2 : 1.0;
      value = (vpp * current.toleranceValue / 100)
          .clamp(0.0, maxVolts)
          .toDouble();
    }
    _emitMaskSettings(usePercent: usePercent, toleranceValue: value);
  }

  @override
  Widget build(BuildContext context) {
    return SectionFrame(
      child: Column(
        // The panel sizes itself to its content so every measurement value of
        // the channel cards stays visible without scrolling inside a card.
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(),
          if (!_collapsed) ...[
            _buildChannelCards(),
            if (widget.phaseDelays.isNotEmpty) _buildPhaseDelayBar(),
            if (widget.maskAvailable) _buildMaskBar(),
          ],
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      height: 44,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(
        color: Color(0xFF172A45),
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(6),
          topRight: Radius.circular(6),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.straighten, size: 16, color: Colors.blueAccent),
          const SizedBox(width: 16),
          _ModeButton(
            label: 'Measurements',
            tooltip: 'Show the standard measurement values for each channel',
            selected: !_pwmMode,
            onTap: () => setState(() => _pwmMode = false),
          ),
          const SizedBox(width: 6),
          _ModeButton(
            label: 'PWM',
            tooltip:
                'Show PWM values such as duty cycle, pulse width and jitter',
            selected: _pwmMode,
            onTap: () => setState(() => _pwmMode = true),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Trigger source '
                    '${widget.triggerSourceChannel?.toUpperCase() ?? '--'}: '
                    'Optimize for ',
                    style: const TextStyle(
                      color: Colors.white70,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(width: 6),
                  _buildOptimizeButton(
                    'Time-Domain Analysis',
                    'Set the timebase so about four periods of the trigger '
                        'source fill the chart',
                    widget.onOptimizeTimeDomain,
                  ),
                  const SizedBox(width: 6),
                  _buildOptimizeButton(
                    'Frequency-Analysis',
                    'Set the timebase so enough periods are visible for the '
                        'frequency analysis',
                    widget.onOptimizeFrequencyAnalysis,
                  ),
                  if (widget.onGateChanged != null) ...[
                    const SizedBox(width: 12),
                    const Icon(
                      Icons.linear_scale,
                      size: 15,
                      color: Colors.blueAccent,
                    ),
                    const SizedBox(width: 4),
                    const Text(
                      'Gate',
                      style: TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    Transform.scale(
                      scale: 0.7,
                      child: Tooltip(
                        message:
                            'Limit the analysis to the shaded gate window; '
                            'drag the blue lines in the chart to set its start '
                            'and end',
                        child: Switch(
                          value: _gateEnabled,
                          activeThumbColor: Colors.blueAccent,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          onChanged: (value) => _emitGate(enabled: value),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(width: 16),
          if (widget.onClearHistory != null) ...[
            IconButton(
              tooltip: 'Delete the stored measurement history of all channels',
              onPressed: _hasHistory ? _clearHistory : null,
              icon: Icon(
                Icons.delete_sweep,
                size: 18,
                color: _hasHistory ? Colors.white70 : Colors.white24,
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (widget.onRippleNoise != null)
            IconButton(
              tooltip: 'Measure ripple and noise on the current acquisition',
              onPressed: widget.onRippleNoise,
              icon: const Icon(
                Icons.graphic_eq,
                size: 18,
                color: Colors.white70,
              ),
            ),
          Tooltip(
            message: _showDetails
                ? 'Hide the extended measurement values'
                : 'Show the extended measurement values',
            child: TextButton.icon(
              onPressed: () => setState(() => _showDetails = !_showDetails),
              icon: Icon(
                _showDetails ? Icons.expand_less : Icons.expand_more,
                size: 16,
              ),
              label: Text(_showDetails ? 'Less' : 'Details'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.white70,
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ),
          IconButton(
            tooltip: _collapsed
                ? 'Expand the measurement panel'
                : 'Collapse the measurement panel',
            onPressed: () => setState(() => _collapsed = !_collapsed),
            icon: Icon(
              _collapsed ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
              size: 18,
              color: Colors.white70,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildOptimizeButton(
    String label,
    String tooltip,
    VoidCallback? onPressed,
  ) {
    return _ModeButton(
      label: label,
      tooltip: tooltip,
      selected: false,
      onTap: onPressed,
      pressEffect: true,
    );
  }

  Widget _buildChannelCards() {
    if (widget.measurements.isEmpty && widget.referenceMeasurement == null) {
      return const Center(
        child: Text(
          'No measurements available',
          style: TextStyle(color: Colors.white54, fontSize: 12),
        ),
      );
    }

    return ScrollConfiguration(
      // Material never adds a horizontal scrollbar automatically, so use an
      // explicit, always-visible one. Mouse dragging makes the row usable
      // even without grabbing the thumb.
      behavior: ScrollConfiguration.of(context).copyWith(
        dragDevices: {
          PointerDeviceKind.touch,
          PointerDeviceKind.mouse,
          PointerDeviceKind.trackpad,
          PointerDeviceKind.stylus,
        },
      ),
      child: ScrollbarTheme(
        data: const ScrollbarThemeData(
          thumbColor: WidgetStatePropertyAll(Color(0xFF94A3B8)),
          trackColor: WidgetStatePropertyAll(Color(0x1AFFFFFF)),
        ),
        child: Scrollbar(
          controller: _channelScrollController,
          thumbVisibility: true,
          scrollbarOrientation: ScrollbarOrientation.bottom,
          thickness: 8,
          radius: const Radius.circular(4),
          child: SingleChildScrollView(
            controller: _channelScrollController,
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final entry in widget.measurements.entries) ...[
                  _buildChannelCard(
                    entry.key,
                    _displayMeasurement(entry.key, entry.value),
                  ),
                  const SizedBox(width: 10),
                ],
                if (widget.referenceMeasurement != null)
                  _buildChannelCard('ref', widget.referenceMeasurement!),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildChannelCard(String channel, WaveformMeasurements measurement) {
    final color = _channelColor(channel);

    return Container(
      width: _showDetails ? 420 : 340,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.35),
        border: Border.all(color: color.withValues(alpha: 0.5)),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 10, color: color),
              const SizedBox(width: 6),
              Text(
                channel.toUpperCase(),
                style: TextStyle(
                  color: color,
                  fontSize: 13,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const Spacer(),
              if (measurement.notes.isNotEmpty)
                Tooltip(
                  message: measurement.notes.join('\n'),
                  child: const Icon(
                    Icons.info_outline,
                    size: 13,
                    color: Colors.amberAccent,
                  ),
                ),
              if (channel != 'ref') ...[
                const SizedBox(width: 6),
                Text(
                  _selectedEntry(channel),
                  style: const TextStyle(color: Colors.white54, fontSize: 9),
                ),
                _buildHistoryMenu(channel),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final metric
                  in _pwmMode
                      ? _pwmMetrics(measurement)
                      : _measurementMetrics(measurement))
                _MetricCell(
                  label: metric.$1,
                  value: metric.$2,
                  explanation: measurementExplanations[metric.$1],
                ),
            ],
          ),
          if (_showDetails) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final metric
                    in _pwmMode
                        ? _pwmDetailMetrics(measurement)
                        : _measurementDetailMetrics(measurement))
                  _MetricCell(
                    label: metric.$1,
                    value: metric.$2,
                    explanation: measurementExplanations[metric.$1],
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  PopupMenuItem<String> _historyMenuItem(
    String channel,
    String value,
    String label,
  ) => PopupMenuItem<String>(
    key: ValueKey('history-$channel-$value'),
    value: value,
    height: _historyMenuItemHeight,
    padding: _historyMenuItemPadding,
    child: Text(label, style: _historyMenuTextStyle),
  );

  /// Right-aligned chevron that unfolds the history entry list of [channel].
  Widget _buildHistoryMenu(String channel) {
    final entries = _historyEntries(channel);
    return PopupMenuButton<String>(
      key: ValueKey('history-menu-$channel'),
      tooltip:
          'Select the current value, an aggregate or a previous '
          'acquisition',
      padding: EdgeInsets.zero,
      menuPadding: _historyMenuPadding,
      onSelected: (value) => setState(() => _historySelection[channel] = value),
      itemBuilder: (context) => [
        _historyMenuItem(channel, _currentHistoryEntry, 'current'),
        if (entries.isNotEmpty) ...[
          _historyMenuItem(channel, 'mean', 'mean'),
          _historyMenuItem(channel, 'min', 'min'),
          _historyMenuItem(channel, 'max', 'max'),
          for (var index = 0; index < entries.length; index++)
            _historyMenuItem(channel, '${index + 1}', '${index + 1}'),
        ],
      ],
      child: const Padding(
        padding: EdgeInsets.all(4),
        child: Icon(Icons.expand_more, size: 16, color: Colors.white70),
      ),
    );
  }

  List<(String, String)> _measurementMetrics(WaveformMeasurements m) => [
    ..._channelSettingMetrics(m),
    ('Vpp', _formatVoltage(m.vPp)),
    ('RMS', _formatVoltage(m.vRms)),
    ('Area', _formatArea(m.areaVoltSeconds)),
    ('Frequency', _formatFrequency(m.frequencyHz)),
    ('Duty', _formatPercent(m.dutyPercent)),
    ('Rise', _formatSeconds(m.riseTimeSeconds)),
    ('Fall', _formatSeconds(m.fallTimeSeconds)),
    ('Overshoot', _formatPercent(m.overshootPercent)),
  ];

  /// V/div and offset of [m], rendered in the same style as the measurement
  /// values.
  ///
  /// History entries carry the settings they were captured with. The live
  /// acquisition stores them as well and falls back to the current device
  /// parameters for measurements created without them. The reference card
  /// uses its own stored vertical settings (restored from the CSV metadata)
  /// and falls back to a dash when the file did not carry them, so its
  /// parameter rows stay aligned with the channel cards.
  List<(String, String)> _channelSettingMetrics(WaveformMeasurements m) {
    if (m.channel == 'ref') {
      return [
        ('V/div', _formatVoltage(widget.referenceVdivVolts)),
        ('Offset', _formatVoltage(widget.referenceOffsetVolts)),
      ];
    }
    final vdiv =
        m.verticalScaleVoltsPerDiv ?? widget.deviceParams?.vdivFor(m.channel);
    if (vdiv == null) return const [];
    final offset =
        m.offsetVolts ?? widget.deviceParams?.voffsetFor(m.channel) ?? 0;
    return [
      ('V/div', _formatVoltage(vdiv)),
      ('Offset', _formatVoltage(offset)),
    ];
  }

  List<(String, String)> _measurementDetailMetrics(WaveformMeasurements m) => [
    ('Vmax', _formatVoltage(m.vMax)),
    ('Vmin', _formatVoltage(m.vMin)),
    ('Vmean', _formatVoltage(m.vMean)),
    ('Top', _formatVoltage(m.vTop)),
    ('Base', _formatVoltage(m.vBase)),
    ('+Area', _formatArea(m.positiveAreaVoltSeconds)),
    ('−Area', _formatArea(m.negativeAreaVoltSeconds)),
    ('Cycle mean', _formatVoltage(m.cycleMeanVolts)),
    ('Cycle RMS', _formatVoltage(m.cycleRmsVolts)),
    ('Cycle area', _formatArea(m.cycleAreaVoltSeconds)),
    ('Pulse', _formatSeconds(m.pulseWidthSeconds)),
    ('Periods', '${m.periodCount}'),
    ('Samples', '${m.sampleCount}'),
    ('Δt', _formatSeconds(m.sampleIntervalSeconds)),
  ];

  List<(String, String)> _pwmMetrics(WaveformMeasurements m) => [
    ..._channelSettingMetrics(m),
    ('Frequency', _formatFrequency(m.frequencyHz)),
    ('Duty', _formatPercent(m.dutyPercent)),
    ('Pulse mean', _formatSeconds(m.pulseWidthSeconds)),
    ('Pulse min', _formatSeconds(m.pulseWidthMinSeconds)),
    ('Pulse max', _formatSeconds(m.pulseWidthMaxSeconds)),
    ('Pulse σ', _formatSeconds(m.pulseWidthStdDevSeconds)),
    ('Jitter σ', _formatSeconds(m.periodStdDevSeconds)),
  ];

  List<(String, String)> _pwmDetailMetrics(WaveformMeasurements m) => [
    ('Rise', _formatSeconds(m.riseTimeSeconds)),
    ('Fall', _formatSeconds(m.fallTimeSeconds)),
    ('Overshoot', _formatPercent(m.overshootPercent)),
    ('Undershoot', _formatPercent(m.undershootPercent)),
    ('Area', _formatArea(m.areaVoltSeconds)),
    ('Cycle mean', _formatVoltage(m.cycleMeanVolts)),
    ('Cycle RMS', _formatVoltage(m.cycleRmsVolts)),
    ('Cycle area', _formatArea(m.cycleAreaVoltSeconds)),
    ('Rising edges', '${m.risingEdgeCount}'),
    ('Falling edges', '${m.fallingEdgeCount}'),
    ('Periods', '${m.periodCount}'),
    ('Samples', '${m.sampleCount}'),
    ('Δt', _formatSeconds(m.sampleIntervalSeconds)),
  ];

  void _emitGate({bool? enabled}) {
    final gate = MeasurementGate(
      enabled: enabled ?? _gateEnabled,
      startFraction: widget.gate.startFraction,
      endFraction: widget.gate.endFraction,
    ).normalized();
    setState(() => _gateEnabled = gate.enabled);
    widget.onGateChanged?.call(gate);
  }

  /// Compact bar for phase and delay relative to the reference channel.
  Widget _buildPhaseDelayBar() {
    final reference = widget.phaseReferenceChannel?.toUpperCase();
    final entries =
        widget.phaseDelays.entries
            .where((entry) => widget.measurements.containsKey(entry.key))
            .toList()
          ..sort((a, b) => a.key.compareTo(b.key));
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: SectionFrame(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              const Icon(
                Icons.compare_arrows,
                size: 15,
                color: Colors.purpleAccent,
              ),
              const SizedBox(width: 6),
              const Text(
                'Phase / Delay',
                style: TextStyle(
                  color: Colors.white70,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (reference != null) ...[
                const SizedBox(width: 6),
                Text(
                  'vs $reference',
                  style: const TextStyle(color: Colors.white38, fontSize: 10),
                ),
              ],
              const SizedBox(width: 12),
              Expanded(
                child: Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  children: [
                    for (final entry in entries)
                      _MetricCell(
                        label: entry.key.toUpperCase(),
                        value:
                            '${_formatPhase(entry.value.phaseDegrees)} · '
                            '${_formatSeconds(entry.value.delaySeconds)}',
                        explanation: _phaseDelayExplanation,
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

  static const String _phaseDelayExplanation =
      'Phase and delay of this channel relative to the reference channel '
      '(the trigger source). A positive delay means the channel arrives after '
      'the reference.';

  Widget _buildMaskBar() {
    final settings = widget.maskSettings;
    final toleranceMax = _toleranceMax;

    return Padding(
      // Spacer before the embedded mask section frame.
      padding: const EdgeInsets.only(top: 10),
      child: SectionFrame(
        child: SizedBox(
          width: double.infinity,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                const Icon(
                  Icons.verified_outlined,
                  size: 15,
                  color: Colors.redAccent,
                ),
                const SizedBox(width: 6),
                const Text(
                  'Mask',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                // 30% smaller than the default Material switch.
                Transform.scale(
                  scale: 0.7,
                  child: Tooltip(
                    message:
                        'Compare the live trace against a tolerance band '
                        'around the reference',
                    child: Switch(
                      value: settings.enabled,
                      onChanged: (value) => _emitMaskSettings(enabled: value),
                      activeThumbColor: Colors.redAccent,
                      activeTrackColor: Colors.redAccent.withValues(alpha: 0.4),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                _ModeButton(
                  label: '% Vpp',
                  tooltip:
                      'Set the mask tolerance as a percentage of the '
                      'reference Vpp',
                  selected: settings.usePercent,
                  onTap: () => _switchToleranceMode(true),
                ),
                const SizedBox(width: 4),
                _ModeButton(
                  label: 'V',
                  tooltip: 'Set the mask tolerance in volts',
                  selected: !settings.usePercent,
                  onTap: () => _switchToleranceMode(false),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Tolerance',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
                SizedBox(
                  width: 150,
                  child: Slider(
                    value: _toleranceValue.clamp(0.0, toleranceMax).toDouble(),
                    min: 0,
                    max: toleranceMax,
                    activeColor: Colors.redAccent,
                    inactiveColor: Colors.white24,
                    onChanged: (value) =>
                        setState(() => _toleranceValue = value),
                    onChangeEnd: (value) =>
                        _emitMaskSettings(toleranceValue: value),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    settings.usePercent
                        ? '${_toleranceValue.toStringAsFixed(1)} %'
                        : '${_toleranceValue.toStringAsFixed(3)} V',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                const Text(
                  'Time',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
                SizedBox(
                  width: 110,
                  child: Slider(
                    value: _timeTolerance
                        .clamp(0.0, _timeToleranceMax)
                        .toDouble(),
                    min: 0,
                    max: _timeToleranceMax,
                    activeColor: Colors.orangeAccent,
                    inactiveColor: Colors.white24,
                    onChanged: (value) =>
                        setState(() => _timeTolerance = value),
                    onChangeEnd: (value) =>
                        _emitMaskSettings(timeToleranceSeconds: value),
                  ),
                ),
                SizedBox(
                  width: 52,
                  child: Text(
                    _timeTolerance <= 0 ? 'off' : formatTime(_timeTolerance),
                    style: const TextStyle(color: Colors.white, fontSize: 11),
                  ),
                ),
                const SizedBox(width: 12),
                _buildMaskResult(widget.maskResult),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMaskResult(MaskResult? result) {
    if (result == null || !result.hasData) {
      return const Text(
        'Mask: —',
        style: TextStyle(color: Colors.white54, fontSize: 12),
      );
    }
    if (result.passed) {
      return const Text(
        'PASS',
        style: TextStyle(
          color: Colors.greenAccent,
          fontSize: 13,
          fontWeight: FontWeight.bold,
        ),
      );
    }
    final first = result.firstViolationTime;
    final last = result.lastViolationTime;
    return Text(
      'FAIL – ${result.violations} violations'
      '${first == null || last == null ? '' : ' (${formatTime(first)} … ${formatTime(last)})'}'
      ' · max ${result.maxViolationVolts.toStringAsFixed(3)} V',
      style: const TextStyle(
        color: Colors.redAccent,
        fontSize: 12,
        fontWeight: FontWeight.bold,
      ),
    );
  }

  Color _channelColor(String channel) => switch (channel) {
    'ch1' => const Color(0xFFFFEB3B),
    'ch2' => const Color(0xFFFF20FF),
    'ch3' => const Color(0xFF4FC3F7),
    'ch4' => const Color(0xFF66BB6A),
    _ => Colors.white,
  };
}

/// A compact metric label/value pair.
class _MetricCell extends StatelessWidget {
  final String label;
  final String value;
  final String? explanation;

  const _MetricCell({
    required this.label,
    required this.value,
    this.explanation,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 76,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: const TextStyle(color: Colors.white54, fontSize: 9),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (explanation != null) ...[
                const SizedBox(width: 2),
                Tooltip(
                  message: explanation!,
                  child: const Icon(
                    Icons.info_outline,
                    size: 9,
                    color: Colors.white38,
                  ),
                ),
              ],
            ],
          ),
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}

/// A small selectable label used for the mode and tolerance switches.
class _ModeButton extends StatefulWidget {
  final String label;
  final String tooltip;
  final bool selected;
  final VoidCallback? onTap;
  final bool pressEffect;

  const _ModeButton({
    required this.label,
    required this.tooltip,
    required this.selected,
    this.onTap,
    this.pressEffect = false,
  });

  @override
  State<_ModeButton> createState() => _ModeButtonState();
}

class _ModeButtonState extends State<_ModeButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final pressed = widget.pressEffect && _pressed;
    return Tooltip(
      message: widget.tooltip,
      child: InkWell(
        onTap: widget.onTap,
        onHighlightChanged: widget.pressEffect
            ? (value) => setState(() => _pressed = value)
            : null,
        borderRadius: BorderRadius.circular(6),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 80),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, pressed ? 1.5 : 0, 0),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: widget.selected
                ? Colors.blueAccent.withValues(alpha: 0.2)
                : (pressed
                      ? Colors.blueAccent.withValues(alpha: 0.18)
                      : Colors.transparent),
            border: Border.all(
              color: widget.selected
                  ? Colors.blueAccent
                  : (pressed
                        ? Colors.blueAccent
                        : (enabled ? Colors.white24 : Colors.white12)),
            ),
            borderRadius: BorderRadius.circular(6),
            boxShadow: pressed
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.35),
                      offset: const Offset(0, 2),
                      blurRadius: 2,
                    ),
                  ],
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: widget.selected
                  ? Colors.blueAccent
                  : (enabled ? Colors.white54 : Colors.white24),
              fontSize: 11,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
      ),
    );
  }
}

/// Decimal places shown for the numeric channel parameters.
const int _channelParameterFractionDigits = 2;

String _formatVoltage(double? value) => value == null
    ? '—'
    : formatMeasurementValue(
        value,
        'V',
        fractionDigits: _channelParameterFractionDigits,
      );

String _formatFrequency(double? value) => value == null
    ? '—'
    : formatMeasurementValue(
        value,
        'Hz',
        fractionDigits: _channelParameterFractionDigits,
      );

String _formatSeconds(double? value) => value == null
    ? '—'
    : formatTime(value, fractionDigits: _channelParameterFractionDigits);

String _formatPercent(double? value) =>
    value == null ? '—' : '${value.toStringAsFixed(1)} %';

String _formatArea(double? value) => value == null
    ? '—'
    : formatMeasurementValue(
        value,
        'V·s',
        fractionDigits: _channelParameterFractionDigits,
      );

String _formatPhase(double? value) =>
    value == null ? '—' : '${value.toStringAsFixed(1)}°';
