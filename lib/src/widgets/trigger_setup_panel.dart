/// Trigger setup popup of the digital panel.
///
/// Core controls are always visible; the advanced group follows the selected
/// type. The dialog is purely presentational: reading, applying and `SET50`
/// run through the callbacks supplied by the home page, which owns the
/// transport.
///
/// Noise reject and force trigger are not offered: the SDS1104X-E exposes no
/// SCPI command for noise reject, and `*TRG` answers -113 "Undefined header"
/// on firmware 8.1.6.1.37R17.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../trigger/decode_scpi.dart';
import '../trigger/trigger_driver.dart';
import '../trigger/trigger_models.dart';
import 'section_frame.dart';
import 'trigger_controls.dart';
import 'trigger_pattern_editor.dart';
import 'trigger_serial_editor.dart';

/// Opens the trigger setup popup.
Future<void> showTriggerSetupPanel(
  BuildContext context, {
  required TriggerSnapshot snapshot,
  required Future<TriggerSnapshot> Function() onLoad,
  required Future<TriggerApplyResult> Function(TriggerConfig config) onApply,
  required Future<bool> Function() onSet50,
  Future<void> Function()? onOpenAdvanced,
  Future<DecodeEnableResult> Function(SerialTriggerConfig serial)?
  onEnableDecode,
  TriggerLevelBounds Function(TriggerSource source)? levelBoundsFor,
  TriggerLevelBounds? thresholdBounds,
  List<String?> channelLabels = const <String?>[],
  int analogChannelCount = 4,
  bool digitalChannelsAvailable = true,
  bool isOnline = true,
  Duration pollInterval = const Duration(seconds: 3),
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (context) => TriggerSetupPanel(
      snapshot: snapshot,
      onLoad: onLoad,
      onApply: onApply,
      onSet50: onSet50,
      onOpenAdvanced: onOpenAdvanced,
      onEnableDecode: onEnableDecode,
      levelBoundsFor: levelBoundsFor,
      thresholdBounds: thresholdBounds,
      channelLabels: channelLabels,
      analogChannelCount: analogChannelCount,
      digitalChannelsAvailable: digitalChannelsAvailable,
      isOnline: isOnline,
      pollInterval: pollInterval,
    ),
  );
}

/// Popup that edits every trigger parameter the panel supports.
class TriggerSetupPanel extends StatefulWidget {
  const TriggerSetupPanel({
    super.key,
    required this.snapshot,
    required this.onLoad,
    required this.onApply,
    required this.onSet50,
    this.onOpenAdvanced,
    this.onEnableDecode,
    this.levelBoundsFor,
    this.thresholdBounds,
    this.channelLabels = const <String?>[],
    this.analogChannelCount = 4,
    this.digitalChannelsAvailable = true,
    this.isOnline = true,
    this.pollInterval = const Duration(seconds: 3),
  });

  static const double dialogWidth = 760;
  static const double dialogHeight = 640;
  static const double contentPadding = 16;

  final TriggerSnapshot snapshot;
  final Future<TriggerSnapshot> Function() onLoad;
  final Future<TriggerApplyResult> Function(TriggerConfig config) onApply;
  final Future<bool> Function() onSet50;

  /// Opens the advanced-trigger dialog (pulse, slope, interval, runt,
  /// dropout, video, window). Null hides the action (offline or tests).
  final Future<void> Function()? onOpenAdvanced;

  /// Configures and switches on the scope's native decode for [serial].
  ///
  /// Null hides the action in the serial editor (offline or busy).
  final Future<DecodeEnableResult> Function(SerialTriggerConfig serial)?
  onEnableDecode;

  final TriggerLevelBounds Function(TriggerSource source)? levelBoundsFor;
  final TriggerLevelBounds? thresholdBounds;

  /// User labels of D0–D15 from the digital panel.
  final List<String?> channelLabels;

  /// Number of analog channels of the connected instrument (2 or 4).
  final int analogChannelCount;

  /// Whether the instrument exposes the digital lines D0–D15.
  final bool digitalChannelsAvailable;

  final bool isOnline;
  final Duration pollInterval;

  @override
  State<TriggerSetupPanel> createState() => _TriggerSetupPanelState();
}

class _TriggerSetupPanelState extends State<TriggerSetupPanel> {
  late TriggerConfig _draft;
  late TriggerConfig _lastLoaded;

  /// Level that must stay representable on the slider.
  ///
  /// The level read from the instrument can lie outside the channel range
  /// (for example after a vertical-scale change). The slider then widens to
  /// include it instead of clamping it, so it shows the value that is actually
  /// on the scope and Apply is not blocked.
  double? _levelAnchorVolts;
  late List<String> _warnings;
  late String _activeTypeToken;
  late bool _readOnly;

  bool _busy = false;
  bool _polling = false;
  bool _dirty = false;
  bool _externalChange = false;
  int _pollFailures = 0;
  String? _status;
  List<String> _errors = const <String>[];

  Timer? _pollTimer;

  /// Analog channels that can be used as trigger sources.
  int get _availableAnalogCount => widget.analogChannelCount < 1
      ? 1
      : (widget.analogChannelCount > PatternChannel.analog.length
            ? PatternChannel.analog.length
            : widget.analogChannelCount);

  TriggerConfig _restrictTriggerConfig(TriggerConfig config) =>
      config.restrictToChannels(
        analogChannelCount: _availableAnalogCount,
        digitalChannelsAvailable: widget.digitalChannelsAvailable,
      );

  @override
  void initState() {
    super.initState();
    _draft = _restrictTriggerConfig(widget.snapshot.config);
    _lastLoaded = _draft;
    _levelAnchorVolts = _draft.levelVolts;
    _warnings = List<String>.of(widget.snapshot.warnings);
    _activeTypeToken = widget.snapshot.activeTypeToken;
    _readOnly = !widget.snapshot.isEditable;
    if (widget.pollInterval > Duration.zero) {
      _pollTimer = Timer.periodic(widget.pollInterval, (_) => _poll());
    }
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TriggerLevelBounds levelBounds = _levelBounds;
    final bool sourceHasLevel = _sourceHasLevel(_draft.source);
    final List<TriggerValidationError> validation = _draft.validate(
      levelBounds: _draft.type == TriggerType.edge && sourceHasLevel
          ? levelBounds
          : null,
      thresholdBounds: widget.thresholdBounds,
    );
    final bool canApply =
        !_busy && widget.isOnline && !_readOnly && validation.isEmpty;

    return Dialog(
      insetPadding: const EdgeInsets.all(12),
      backgroundColor: const Color(0xFF0B1A2F),
      child: SizedBox(
        width: TriggerSetupPanel.dialogWidth,
        height: TriggerSetupPanel.dialogHeight,
        child: Column(
          children: [
            _buildHeader(),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(
                  TriggerSetupPanel.contentPadding,
                  TriggerSetupPanel.contentPadding,
                  TriggerSetupPanel.contentPadding,
                  8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildTriggerGroup(),
                    if (_externalChange) ...[
                      const SizedBox(height: triggerSectionGap),
                      _buildExternalChangeBanner(),
                    ],
                    if (_readOnly) ...[
                      const SizedBox(height: triggerSectionGap),
                      _buildReadOnlyBanner(),
                    ],
                    if (_draft.type == TriggerType.edge) ...[
                      const SizedBox(height: triggerSectionGap),
                      if (sourceHasLevel) ...[
                        _buildLevelGroup(levelBounds),
                        const SizedBox(height: triggerSectionGap),
                      ],
                      _buildEdgeGroup(),
                    ],
                    if (_draft.type == TriggerType.pattern) ...[
                      const SizedBox(height: triggerSectionGap),
                      _buildPatternGroup(),
                    ],
                    if (_draft.type == TriggerType.serial) ...[
                      const SizedBox(height: triggerSectionGap),
                      _buildSerialGroup(),
                    ],
                  ],
                ),
              ),
            ),
            _buildFooter(validation, canApply),
          ],
        ),
      ),
    );
  }

  // ------------------------------------------------------------- sections

  Widget _buildHeader() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      color: const Color(0xFF10233D),
      child: Row(
        children: [
          const Icon(Icons.bolt, color: Colors.cyanAccent, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'TRIGGER SETUP',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _draft.summaryLabel,
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          if (_busy)
            const Padding(
              padding: EdgeInsets.only(right: 8),
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          TriggerActionButton(
            key: const ValueKey('trigger-refresh'),
            label: 'Refresh',
            icon: Icons.refresh,
            onPressed: _busy || !widget.isOnline ? null : _reload,
          ),
          IconButton(
            key: const ValueKey('trigger-close'),
            onPressed: () => Navigator.of(context).maybePop(),
            icon: const Icon(Icons.close, size: 20, color: Colors.white70),
            tooltip: 'Close',
          ),
        ],
      ),
    );
  }

  Widget _buildTriggerGroup() {
    return _buildSection(
      'Trigger',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final type in TriggerType.values)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TriggerActionButton(
                    key: ValueKey('trigger-type-${type.name}'),
                    label: type.label,
                    selected: _draft.type == type,
                    onPressed: _busy
                        ? null
                        : () => _setDraft(
                            _draft.copyWith(type: type),
                            clearsReadOnly: true,
                          ),
                  ),
                ),
              if (widget.onOpenAdvanced != null)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TriggerActionButton(
                    key: const ValueKey('trigger-advanced'),
                    label: 'Advanced…',
                    icon: Icons.tune,
                    onPressed: _busy || !widget.isOnline
                        ? null
                        : () => unawaited(_openAdvanced()),
                  ),
                ),
              if (_draft.type == TriggerType.serial) ...[
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Copies the trigger to decode bus 1 and switches the '
                    'scope decode on. Enable Display once in the scope '
                    'Decode menu.',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      color: Colors.white38,
                      fontSize: 10,
                      height: 1.3,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                TriggerActionButton(
                  key: const ValueKey('trigger-serial-enable-decode'),
                  label: 'Enable Decode',
                  icon: Icons.account_tree_outlined,
                  onPressed: _busy || !widget.isOnline
                      ? null
                      : () => unawaited(_enableDecode()),
                ),
              ],
            ],
          ),
          const SizedBox(height: triggerRowGap + 4),
          TriggerDropdownRow<TriggerMode>(
            key: const ValueKey('trigger-mode'),
            label: 'Mode',
            value: _draft.mode,
            items: TriggerMode.values,
            labelOf: (mode) => mode.label,
            enabled: !_busy,
            onChanged: (mode) {
              if (mode == null) return;
              _setDraft(_draft.copyWith(mode: mode));
            },
          ),
        ],
      ),
    );
  }

  Widget _buildLevelGroup(TriggerLevelBounds bounds) {
    return _buildSection(
      'Level',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: SliderTheme(
                  data: triggerSliderTheme(context),
                  child: Slider(
                    key: const ValueKey('trigger-level'),
                    value: _draft.levelVolts.clamp(
                      bounds.minVolts,
                      bounds.maxVolts,
                    ),
                    min: bounds.minVolts,
                    max: bounds.maxVolts,
                    label: formatVoltsLabel(
                      _draft.levelVolts.clamp(bounds.minVolts, bounds.maxVolts),
                    ),
                    onChanged: _busy
                        ? null
                        : (value) =>
                              _setDraft(_draft.copyWith(levelVolts: value)),
                  ),
                ),
              ),
              SizedBox(
                width: triggerLabelWidth,
                child: Text(
                  formatVoltsLabel(
                    _draft.levelVolts.clamp(bounds.minVolts, bounds.maxVolts),
                  ),
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: Colors.cyanAccent,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerRight,
            child: TriggerActionButton(
              key: const ValueKey('trigger-set50'),
              label: 'Set 50 %',
              onPressed: _busy || !widget.isOnline ? null : _set50,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEdgeGroup() {
    final bool sourceHasLevel = _sourceHasLevel(_draft.source);
    return _buildSection(
      'Edge',
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TriggerDropdownRow<TriggerSource>(
            key: const ValueKey('trigger-source'),
            label: 'Source',
            value: _draft.source,
            items: _edgeSources,
            labelOf: _edgeSourceLabel,
            enabled: !_busy,
            onChanged: (source) {
              if (source == null) return;
              final bool hasLevel = _sourceHasLevel(source);
              // LINE and the digital lines have no level, slope or coupling;
              // reset the hidden fields so a stale value cannot block Apply.
              _setDraft(
                _draft.copyWith(
                  source: source,
                  slope: hasLevel ? null : TriggerSlope.rising,
                  coupling: hasLevel ? null : TriggerCoupling.dc,
                  levelVolts: hasLevel ? null : 0,
                ),
              );
            },
          ),
          if (sourceHasLevel)
            TriggerDropdownRow<TriggerSlope>(
              key: const ValueKey('trigger-slope'),
              label: 'Slope',
              value: _draft.slope,
              items: TriggerSlope.values,
              labelOf: (slope) => slope.label,
              enabled: !_busy,
              onChanged: (slope) {
                if (slope == null) return;
                _setDraft(_draft.copyWith(slope: slope));
              },
            ),
          if (sourceHasLevel)
            TriggerDropdownRow<TriggerCoupling>(
              key: const ValueKey('trigger-coupling'),
              label: 'Coupling',
              value: _draft.coupling,
              items: TriggerCoupling.values,
              labelOf: (coupling) => coupling.label,
              enabled: !_busy,
              onChanged: (coupling) {
                if (coupling == null) return;
                _setDraft(_draft.copyWith(coupling: coupling));
              },
            ),
          const SizedBox(height: triggerSectionGap),
          _buildHoldoffGroup(),
        ],
      ),
    );
  }

  Widget _buildHoldoffGroup() {
    final (double min, double max) = _draft.holdoffRange;
    final double seconds = _draft.holdoffSeconds ?? 1e-6;
    final double normalized = _normalizeHoldoff(seconds, min, max);
    return SectionFrame(
      title: 'Hold-off',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Enabled',
                  style: TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ),
              Transform.scale(
                scale: 0.7,
                child: Switch(
                  key: const ValueKey('trigger-holdoff-switch'),
                  value: _draft.holdoffEnabled,
                  activeThumbColor: Colors.cyanAccent,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  onChanged: _busy
                      ? null
                      : (enabled) => _setDraft(
                          enabled
                              ? _draft.copyWith(holdoffSeconds: seconds)
                              : _draft.copyWith(clearHoldoff: true),
                        ),
                ),
              ),
            ],
          ),
          if (_draft.holdoffEnabled)
            Row(
              children: [
                Expanded(
                  child: SliderTheme(
                    data: triggerSliderTheme(context),
                    child: Slider(
                      key: const ValueKey('trigger-holdoff-slider'),
                      value: normalized,
                      label: formatHoldoffLabel(seconds),
                      onChanged: _busy
                          ? null
                          : (value) => _setDraft(
                              _draft.copyWith(
                                holdoffSeconds: _denormalizeHoldoff(
                                  value,
                                  min,
                                  max,
                                ),
                              ),
                            ),
                    ),
                  ),
                ),
                SizedBox(
                  width: triggerLabelWidth,
                  child: Text(
                    formatHoldoffLabel(seconds),
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      color: Colors.cyanAccent,
                      fontSize: 13,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPatternGroup() {
    return _buildSection(
      'Pattern',
      TriggerPatternEditor(
        config: _draft,
        channelLabels: widget.channelLabels,
        analogChannelCount: _availableAnalogCount,
        digitalChannelsAvailable: widget.digitalChannelsAvailable,
        onChanged: _busy ? (_) {} : _setDraft,
      ),
    );
  }

  Widget _buildSerialGroup() {
    return _buildSection(
      'Serial',
      TriggerSerialEditor(
        config: _draft,
        onChanged: _busy ? (_) {} : _setDraft,
        channelLabels: widget.channelLabels,
        analogChannelCount: _availableAnalogCount,
        digitalChannelsAvailable: widget.digitalChannelsAvailable,
      ),
    );
  }

  Widget _buildExternalChangeBanner() {
    return _buildBanner(
      color: Colors.orangeAccent,
      text:
          'The instrument settings changed on the front panel. Your edits are '
          'kept; reload to see the new values.',
      action: TriggerActionButton(
        label: 'Reload',
        onPressed: _busy ? null : _reload,
      ),
    );
  }

  Widget _buildReadOnlyBanner() {
    return _buildBanner(
      color: Colors.orangeAccent,
      text:
          'The scope is using a ${_activeTypeLabel()} trigger, which this '
          'panel cannot edit. Use Advanced Trigger to edit it, or choose a '
          'type above to replace it.',
    );
  }

  Widget _buildBanner({
    required Color color,
    required String text,
    Widget? action,
  }) {
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.6)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: TextStyle(color: color, fontSize: 11, height: 1.3),
            ),
          ),
          if (action != null) ...[const SizedBox(width: 8), action],
        ],
      ),
    );
  }

  Widget _buildFooter(List<TriggerValidationError> validation, bool canApply) {
    final List<String> problems = <String>[
      for (final error in validation) error.message,
      ..._errors,
    ];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      color: const Color(0xFF10233D),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final problem in problems.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                problem,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ),
          for (final warning in _warnings.take(4))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(
                warning,
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 10,
                ),
              ),
            ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  _status ?? (_dirty ? 'Not applied' : 'Synchronised'),
                  style: TextStyle(
                    color: _dirty ? Colors.orangeAccent : Colors.white54,
                    fontSize: 10,
                  ),
                ),
              ),
              TriggerActionButton(
                key: const ValueKey('trigger-cancel'),
                label: 'Close',
                onPressed: () => Navigator.of(context).maybePop(),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('trigger-apply'),
                onPressed: canApply ? _apply : null,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF172A45),
                  foregroundColor: Colors.cyanAccent,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(6),
                    side: const BorderSide(color: Color(0xFF475569)),
                  ),
                ),
                child: const Text('Apply', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSection(String title, Widget child) {
    return SectionFrame(title: title, child: child);
  }

  // ---------------------------------------------------------------- state

  String _activeTypeLabel() =>
      _activeTypeToken.isEmpty ? 'unknown' : _activeTypeToken;

  /// Whether [source] has a trigger level, slope and coupling.
  static bool _sourceHasLevel(TriggerSource source) =>
      source.isAnalogChannel ||
      source == TriggerSource.external ||
      source == TriggerSource.external5;

  /// Trigger sources available on the connected instrument.
  List<TriggerSource> get _edgeSources => <TriggerSource>[
    ...TriggerSource.channels.take(_availableAnalogCount),
    TriggerSource.external,
    TriggerSource.external5,
    TriggerSource.line,
    if (widget.digitalChannelsAvailable) ...TriggerSource.digital,
  ];

  /// Source label with the digital-panel label of a D0-D15 line.
  String _edgeSourceLabel(TriggerSource source) {
    final int? channel = source.digitalChannel;
    if (channel == null) return source.label;
    final String? label = _channelLabel(channel);
    return label == null ? source.label : '${source.label} · $label';
  }

  /// Label of a digital line, or null when none was set.
  String? _channelLabel(int channel) {
    if (channel < 0 || channel >= widget.channelLabels.length) return null;
    final String? label = widget.channelLabels[channel]?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  TriggerLevelBounds get _levelBounds {
    final TriggerLevelBounds? derived = widget.levelBoundsFor?.call(
      _draft.source,
    );
    final TriggerLevelBounds base =
        derived ?? const TriggerLevelBounds(minVolts: -10, maxVolts: 10);
    final double? anchor = _levelAnchorVolts;
    if (anchor == null || base.contains(anchor)) return base;
    // Widen the range so the current level stays visible and settable.
    return TriggerLevelBounds(
      minVolts: math.min(base.minVolts, anchor),
      maxVolts: math.max(base.maxVolts, anchor),
      initialVolts: anchor,
    );
  }

  /// Config from [snapshot], keeping digital pattern states the firmware does
  /// not report back.
  ///
  /// `TRPA?` may return only the four analog pairs even when it accepted
  /// digital states; without this the next poll would visibly reset the
  /// digital rows to don't-care.
  /// Config from [snapshot], keeping the pattern states the panel already has.
  ///
  /// The analog states are read once when the panel opens ([keepAnalog] false
  /// adopts a fresh read, used by Refresh). Polling passes [keepAnalog] true so
  /// the user's C1–C4 selection is not replaced every few seconds. Digital
  /// states are never taken from the instrument: it does not report them, and
  /// the app keeps the last values it wrote.
  TriggerConfig _adoptConfig(
    TriggerSnapshot snapshot, {
    bool keepAnalog = true,
  }) {
    final TriggerConfig config = _restrictTriggerConfig(snapshot.config);
    if (config.type != TriggerType.pattern ||
        _draft.type != TriggerType.pattern) {
      return config;
    }
    TriggerConfig merged = config;
    if (keepAnalog) {
      for (final channel in PatternChannel.analog.take(_availableAnalogCount)) {
        merged = merged.withPatternState(channel, _draft.stateFor(channel));
      }
    }
    if (widget.digitalChannelsAvailable) {
      for (final channel in PatternChannel.digital) {
        merged = merged.withPatternState(channel, _draft.stateFor(channel));
      }
    }
    return _restrictTriggerConfig(merged);
  }

  void _setDraft(TriggerConfig next, {bool clearsReadOnly = false}) {
    final TriggerConfig restricted = _restrictTriggerConfig(next);
    setState(() {
      _draft = restricted;
      _dirty = restricted != _lastLoaded;
      if (clearsReadOnly) _readOnly = false;
      _externalChange = false;
      _errors = const <String>[];
      _status = null;
    });
  }

  Future<void> _reload() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const <String>[];
    });
    try {
      final TriggerSnapshot snapshot = await widget.onLoad();
      if (!mounted) return;
      final TriggerConfig adopted = _adoptConfig(snapshot, keepAnalog: false);
      setState(() {
        _draft = adopted;
        _lastLoaded = adopted;
        _levelAnchorVolts = adopted.levelVolts;
        _warnings = List<String>.of(snapshot.warnings);
        _activeTypeToken = snapshot.activeTypeToken;
        _readOnly = !snapshot.isEditable;
        _dirty = false;
        _externalChange = false;
        _pollFailures = 0;
        _status = 'Reloaded from the instrument';
        _busy = false;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _errors = <String>['Reload failed: $error'];
        _busy = false;
      });
    }
  }

  Future<void> _apply() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _errors = const <String>[];
      _status = null;
    });
    try {
      final TriggerApplyResult result = await widget.onApply(_draft);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _warnings = List<String>.of(result.warnings);
        if (result.success) {
          _adoptApplyResult(result);
          _status = 'Applied';
        } else {
          _errors = List<String>.of(result.errors);
          // The instrument may clamp or refuse the level: show the value it
          // actually reports instead of the one that was sent.
          final TriggerConfig? verified = result.verified?.config;
          if (verified != null && verified.type == TriggerType.edge) {
            _draft = _draft.copyWith(levelVolts: verified.levelVolts);
            _levelAnchorVolts = verified.levelVolts;
          }
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = <String>['Apply failed: $error'];
      });
    }
  }

  /// Adopts a successful apply into the draft and the synchronised state.
  void _adoptApplyResult(TriggerApplyResult result) {
    final TriggerConfig verified = _restrictTriggerConfig(
      result.verified?.config ?? _draft,
    );
    // Keep the pattern the user set: the read-back cannot represent the
    // digital states and may report stale analog ones.
    final TriggerConfig adopted = _restrictTriggerConfig(
      verified.type == TriggerType.pattern
          ? verified.copyWith(pattern: _draft.pattern)
          : verified,
    );
    _draft = adopted;
    _lastLoaded = adopted;
    _levelAnchorVolts = adopted.levelVolts;
    _activeTypeToken = result.verified?.activeTypeToken ?? _activeTypeToken;
    _dirty = false;
    _externalChange = false;
  }

  Future<void> _set50() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bool ok = await widget.onSet50();
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _busy = false;
          _errors = <String>['The instrument rejected SET50.'];
        });
        return;
      }
      final TriggerSnapshot snapshot = await widget.onLoad();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = 'Level centred';
        _warnings = List<String>.of(snapshot.warnings);
        // Only take the level; the rest of the draft may be edited.
        _draft = _draft.copyWith(levelVolts: snapshot.config.levelVolts);
        _levelAnchorVolts = snapshot.config.levelVolts;
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = <String>['SET50 failed: $error'];
      });
    }
  }

  Future<void> _openAdvanced() async {
    final callback = widget.onOpenAdvanced;
    if (callback == null || _busy) return;
    await callback();
    if (!mounted) return;
    await _reload();
  }

  Future<void> _enableDecode() async {
    final callback = widget.onEnableDecode;
    if (callback == null || _busy) return;
    setState(() {
      _busy = true;
      _errors = const <String>[];
      _status = null;
    });
    try {
      // The scope copies its active trigger to the decode bus, so an edited
      // draft is applied first; otherwise the decode would use stale settings.
      if (_dirty) {
        final TriggerApplyResult applied = await widget.onApply(_draft);
        if (!mounted) return;
        _warnings = List<String>.of(applied.warnings);
        if (!applied.success) {
          setState(() {
            _busy = false;
            _errors = List<String>.of(applied.errors);
          });
          return;
        }
        _adoptApplyResult(applied);
      }
      final DecodeEnableResult result = await callback(_draft.serial);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _warnings = List<String>.of(result.warnings);
        if (result.success) {
          _status =
              'Decode enabled on the scope (bus ${DecodeScpi.busNumber}, '
              '${_draft.serial.bus.label})';
        } else {
          _errors = List<String>.of(result.errors);
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _errors = <String>['Decode enable failed: $error'];
      });
    }
  }

  Future<void> _poll() async {
    if (_busy || _polling || !widget.isOnline || !mounted) return;
    _polling = true;
    try {
      final TriggerSnapshot snapshot = await widget.onLoad();
      // An apply may have started while this read was in flight; its result
      // must not overwrite the applied state.
      if (!mounted || _busy) return;
      _pollFailures = 0;
      if (!snapshot.isEditable) {
        setState(() {
          _activeTypeToken = snapshot.activeTypeToken;
          _warnings = List<String>.of(snapshot.warnings);
        });
        return;
      }
      if (_dirty) {
        if (snapshot.config != _lastLoaded) {
          setState(() => _externalChange = true);
        }
        return;
      }
      final TriggerConfig adopted = _adoptConfig(snapshot);
      setState(() {
        _draft = adopted;
        _lastLoaded = adopted;
        _levelAnchorVolts = adopted.levelVolts;
        _warnings = List<String>.of(snapshot.warnings);
        _activeTypeToken = snapshot.activeTypeToken;
        _readOnly = !snapshot.isEditable;
        _externalChange = false;
      });
    } on Object {
      _pollFailures++;
      if (_pollFailures == 2 && mounted) {
        setState(() {
          _warnings = <String>[
            ..._warnings,
            'Lost sync with the instrument; use Refresh.',
          ];
        });
      }
    } finally {
      _polling = false;
    }
  }

  static double _normalizeHoldoff(double seconds, double min, double max) {
    final double clamped = seconds.clamp(min, max);
    return (math.log(clamped / min) / math.log(max / min)).clamp(0, 1);
  }

  static double _denormalizeHoldoff(
    double normalized,
    double min,
    double max,
  ) => min * math.pow(max / min, normalized);
}
