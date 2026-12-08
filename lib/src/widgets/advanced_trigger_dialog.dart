import 'package:flutter/material.dart';

import '../instrument/advanced_trigger_driver.dart';
import '../instrument/advanced_trigger_settings.dart';
import '../trigger/trigger_models.dart';
import 'section_frame.dart';

/// Opens the native advanced-trigger dialog.
///
/// [fallback] supplies the values for fields the instrument does not report
/// (for example the levels in video mode) and the starting type when the scope
/// currently uses a trigger this dialog does not model.
Future<void> showAdvancedTriggerDialog(
  BuildContext context, {
  required AdvancedTriggerGateway gateway,
  required AdvancedTriggerSettings fallback,
  double levelToleranceVolts = 0.03,
  int analogChannelCount = 4,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => AdvancedTriggerDialog(
      gateway: gateway,
      fallback: fallback,
      levelToleranceVolts: levelToleranceVolts,
      analogChannelCount: analogChannelCount,
    ),
  );
}

/// Dialog for pulse, slope, interval, runt, dropout, video and window triggers.
class AdvancedTriggerDialog extends StatefulWidget {
  const AdvancedTriggerDialog({
    super.key,
    required this.gateway,
    required this.fallback,
    this.levelToleranceVolts = 0.03,
    this.analogChannelCount = 4,
  });

  final AdvancedTriggerGateway gateway;
  final AdvancedTriggerSettings fallback;
  final double levelToleranceVolts;

  /// Number of analog channels of the connected instrument (2 or 4).
  final int analogChannelCount;

  @override
  State<AdvancedTriggerDialog> createState() => _AdvancedTriggerDialogState();
}

/// Time unit of a trigger-time text field.
enum _TimeUnit {
  nanoseconds('ns', 1e-9),
  microseconds('µs', 1e-6),
  milliseconds('ms', 1e-3),
  seconds('s', 1);

  const _TimeUnit(this.label, this.factor);

  final String label;
  final double factor;
}

class _AdvancedTriggerDialogState extends State<AdvancedTriggerDialog> {
  final TextEditingController _level1Controller = TextEditingController();
  final TextEditingController _level2Controller = TextEditingController();
  final TextEditingController _windowHeightController = TextEditingController();
  final TextEditingController _time1Controller = TextEditingController();
  final TextEditingController _time2Controller = TextEditingController();
  final TextEditingController _videoLineController = TextEditingController();

  AdvancedTriggerType _type = AdvancedTriggerType.slope;
  TriggerSource _source = TriggerSource.ch1;
  TriggerMode _mode = TriggerMode.auto;
  TriggerCoupling _coupling = TriggerCoupling.dc;
  TriggerSlope _slope = TriggerSlope.rising;
  AdvancedTriggerCondition _condition = AdvancedTriggerCondition.less;
  _TimeUnit _time1Unit = _TimeUnit.microseconds;
  _TimeUnit _time2Unit = _TimeUnit.microseconds;
  String _videoStandard = videoStandards.first;
  String _videoSync = videoSyncModes.first;
  int _videoField = 0;

  bool _loading = true;
  bool _applying = false;
  String? _loadError;
  String? _message;
  Color _messageColor = Colors.greenAccent;
  String _activeTypeToken = '';
  List<String> _warnings = const <String>[];

  @override
  void initState() {
    super.initState();
    _applySettings(widget.fallback);
    _load();
  }

  @override
  void dispose() {
    _level1Controller.dispose();
    _level2Controller.dispose();
    _windowHeightController.dispose();
    _time1Controller.dispose();
    _time2Controller.dispose();
    _videoLineController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
      _message = null;
    });
    try {
      final snapshot = await widget.gateway.read(widget.fallback);
      if (!mounted) return;
      setState(() {
        _activeTypeToken = snapshot.activeTypeToken;
        _warnings = snapshot.warnings;
        _applySettings(snapshot.settings ?? widget.fallback);
        _loading = false;
        if (snapshot.settings == null && snapshot.activeTypeToken.isNotEmpty) {
          _message =
              'The scope currently uses a ${snapshot.activeTypeToken} trigger. '
              'Apply replaces it with the settings below.';
          _messageColor = Colors.amberAccent;
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = 'Could not read the advanced trigger: $error';
      });
    }
  }

  void _applySettings(AdvancedTriggerSettings settings) {
    _type = settings.type;
    final List<TriggerSource> sources = _sourceItems;
    _source = sources.contains(settings.source)
        ? settings.source
        : sources.first;
    _mode = settings.mode;
    _coupling = settings.coupling;
    _slope = settings.slope == TriggerSlope.either
        ? TriggerSlope.rising
        : settings.slope;
    _condition = settings.condition;
    _level1Controller.text = _formatValue(settings.level1Volts);
    _level2Controller.text = _formatValue(settings.level2Volts);
    _windowHeightController.text = _formatValue(settings.windowHeightVolts);
    _time1Unit = _bestUnit(settings.time1Seconds);
    _time1Controller.text = _formatValue(
      settings.time1Seconds / _time1Unit.factor,
    );
    _time2Unit = _bestUnit(settings.time2Seconds);
    _time2Controller.text = _formatValue(
      settings.time2Seconds / _time2Unit.factor,
    );
    _videoStandard = videoStandards.contains(settings.videoStandard)
        ? settings.videoStandard
        : videoStandards.first;
    _videoSync = videoSyncModes.contains(settings.videoSync)
        ? settings.videoSync
        : videoSyncModes.first;
    _videoLineController.text = '${settings.videoLine ?? 1}';
    _videoField = videoFields.contains(settings.videoField)
        ? settings.videoField!
        : 0;
  }

  static _TimeUnit _bestUnit(double seconds) {
    if (seconds >= 1) return _TimeUnit.seconds;
    if (seconds >= 1e-3) return _TimeUnit.milliseconds;
    if (seconds >= 1e-6) return _TimeUnit.microseconds;
    return _TimeUnit.nanoseconds;
  }

  static String _formatValue(double value) {
    if (value == 0) return '0';
    final String text = value.toStringAsFixed(6);
    var trimmed = text.replaceFirst(RegExp(r'0+$'), '');
    if (trimmed.endsWith('.')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  double? _parse(TextEditingController controller) =>
      double.tryParse(controller.text.trim().replaceAll(',', '.'));

  AdvancedTriggerSettings? _buildSettings() {
    final level1 = _parse(_level1Controller);
    final level2 = _parse(_level2Controller);
    final windowHeight = _parse(_windowHeightController);
    final time1 = _parse(_time1Controller);
    final time2 = _parse(_time2Controller);
    if (level1 == null ||
        level2 == null ||
        windowHeight == null ||
        time1 == null ||
        time2 == null) {
      setState(() {
        _message = 'Enter numeric values for all levels and times.';
        _messageColor = Colors.redAccent;
      });
      return null;
    }
    final line = int.tryParse(_videoLineController.text.trim());
    final settings = AdvancedTriggerSettings(
      type: _type,
      source: _source,
      mode: _mode,
      coupling: _coupling,
      slope: _slope,
      level1Volts: level1,
      level2Volts: level2,
      condition: _condition,
      time1Seconds: time1 * _time1Unit.factor,
      time2Seconds: time2 * _time2Unit.factor,
      windowHeightVolts: windowHeight,
      videoStandard: _videoStandard,
      videoSync: _videoSync,
      videoLine: _videoSync == 'SELECT' ? line : null,
      videoField: _videoSync == 'SELECT' ? _videoField : 0,
    );
    final validation = settings.validate();
    if (validation != null) {
      setState(() {
        _message = validation;
        _messageColor = Colors.redAccent;
      });
      return null;
    }
    return settings;
  }

  Future<void> _apply() async {
    final settings = _buildSettings();
    if (settings == null) return;
    setState(() {
      _applying = true;
      _message = null;
    });
    try {
      final result = await widget.gateway.apply(
        settings,
        levelToleranceVolts: widget.levelToleranceVolts,
      );
      if (!mounted) return;
      setState(() {
        _applying = false;
        _warnings = result.warnings;
        final verified = result.verified?.settings;
        if (verified != null) _applySettings(verified);
        if (result.errors.isNotEmpty) {
          _message = result.errors.join('\n');
          _messageColor = Colors.redAccent;
        } else if (result.warnings.isNotEmpty) {
          _message = 'Applied with warnings:\n${result.warnings.join('\n')}';
          _messageColor = Colors.amberAccent;
        } else {
          _message = 'Advanced trigger applied.';
          _messageColor = Colors.greenAccent;
        }
      });
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _applying = false;
        _message = 'Could not apply the trigger: $error';
        _messageColor = Colors.redAccent;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFF475569)),
      ),
      title: const Text(
        'Advanced Trigger',
        style: TextStyle(
          color: Colors.white,
          fontSize: 18,
          fontWeight: FontWeight.bold,
        ),
      ),
      content: SizedBox(
        width: 600,
        child: _loading
            ? const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            : _loadError != null
            ? _buildLoadError()
            : SingleChildScrollView(child: _buildForm()),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      actions: <Widget>[
        TextButton(
          onPressed: _applying ? null : _load,
          child: const Text('Refresh'),
        ),
        TextButton(
          onPressed: _applying ? null : () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
        FilledButton(
          onPressed: _loading || _applying ? null : _apply,
          child: _applying
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Apply'),
        ),
      ],
    );
  }

  Widget _buildLoadError() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Text(
            _loadError!,
            style: const TextStyle(color: Colors.redAccent, fontSize: 13),
          ),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _load, child: const Text('Retry')),
        ],
      ),
    );
  }

  Widget _buildForm() {
    final bool video = _type.isVideo;
    final bool window = _type.isWindow;
    final bool showTimes = _type.usesTimes;
    final bool twoTimes = _type.usesCondition && _condition.usesTwoTimes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (_activeTypeToken.isNotEmpty) ...<Widget>[
          Text(
            'Scope reports: $_activeTypeToken',
            style: const TextStyle(color: Colors.white38, fontSize: 11),
          ),
          const SizedBox(height: 8),
        ],
        SectionFrame(
          title: 'Trigger',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              _label('Type'),
              _dropdownBox<AdvancedTriggerType>(
                value: _type,
                items: <DropdownMenuItem<AdvancedTriggerType>>[
                  for (final type in AdvancedTriggerType.values)
                    DropdownMenuItem<AdvancedTriggerType>(
                      value: type,
                      child: Text(type.label),
                    ),
                ],
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _type = value;
                    if (value.isVideo && !_sourceItems.contains(_source)) {
                      _source = _sourceItems.first;
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
              _label('Source'),
              _dropdownBox<TriggerSource>(
                value: _sourceItems.contains(_source)
                    ? _source
                    : TriggerSource.ch1,
                items: <DropdownMenuItem<TriggerSource>>[
                  for (final source in _sourceItems)
                    DropdownMenuItem<TriggerSource>(
                      value: source,
                      child: Text(source.label),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _source = value);
                },
              ),
              const SizedBox(height: 8),
              _label('Mode'),
              _dropdownBox<TriggerMode>(
                value: _mode,
                items: <DropdownMenuItem<TriggerMode>>[
                  for (final mode in TriggerMode.values)
                    DropdownMenuItem<TriggerMode>(
                      value: mode,
                      child: Text(mode.label),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _mode = value);
                },
              ),
              if (!video) ...<Widget>[
                const SizedBox(height: 8),
                _label('Coupling'),
                _dropdownBox<TriggerCoupling>(
                  value: _coupling,
                  items: <DropdownMenuItem<TriggerCoupling>>[
                    for (final coupling in TriggerCoupling.values)
                      DropdownMenuItem<TriggerCoupling>(
                        value: coupling,
                        child: Text(coupling.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _coupling = value);
                  },
                ),
              ],
              if (!video && !window) ...<Widget>[
                const SizedBox(height: 8),
                _label('Slope / polarity'),
                _dropdownBox<TriggerSlope>(
                  value: _slope,
                  items: const <DropdownMenuItem<TriggerSlope>>[
                    DropdownMenuItem<TriggerSlope>(
                      value: TriggerSlope.rising,
                      child: Text('Rising / positive'),
                    ),
                    DropdownMenuItem<TriggerSlope>(
                      value: TriggerSlope.falling,
                      child: Text('Falling / negative'),
                    ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _slope = value);
                  },
                ),
              ],
              if (_type.usesCondition) ...<Widget>[
                const SizedBox(height: 8),
                _label('Condition'),
                _dropdownBox<AdvancedTriggerCondition>(
                  value: _condition,
                  items: <DropdownMenuItem<AdvancedTriggerCondition>>[
                    for (final condition in AdvancedTriggerCondition.values)
                      DropdownMenuItem<AdvancedTriggerCondition>(
                        value: condition,
                        child: Text(condition.label),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _condition = value);
                  },
                ),
              ],
            ],
          ),
        ),
        if (showTimes) ...<Widget>[
          const SizedBox(height: 10),
          SectionFrame(
            title: 'Times',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _timeRow(
                  label: _type == AdvancedTriggerType.dropout
                      ? 'Dropout'
                      : 'Time 1',
                  controller: _time1Controller,
                  unit: _time1Unit,
                  onUnitChanged: (unit) {
                    if (unit != null) setState(() => _time1Unit = unit);
                  },
                ),
                if (twoTimes)
                  _timeRow(
                    label: 'Time 2',
                    controller: _time2Controller,
                    unit: _time2Unit,
                    onUnitChanged: (unit) {
                      if (unit != null) setState(() => _time2Unit = unit);
                    },
                  ),
              ],
            ),
          ),
        ],
        if (!video) ...<Widget>[
          const SizedBox(height: 10),
          SectionFrame(
            title: 'Levels',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _numberRow(
                  label: window
                      ? 'Center'
                      : (_type.usesDualLevels ? 'High level' : 'Level'),
                  controller: _level1Controller,
                  suffix: 'V',
                ),
                if (_type.usesDualLevels)
                  _numberRow(
                    label: 'Low level',
                    controller: _level2Controller,
                    suffix: 'V',
                  ),
                if (window)
                  _numberRow(
                    label: 'Height',
                    controller: _windowHeightController,
                    suffix: 'V',
                  ),
              ],
            ),
          ),
        ],
        if (video) ...<Widget>[
          const SizedBox(height: 10),
          SectionFrame(
            title: 'Video',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _label('Standard'),
                _dropdownBox<String>(
                  value: _videoStandard,
                  items: <DropdownMenuItem<String>>[
                    for (final standard in videoStandards)
                      DropdownMenuItem<String>(
                        value: standard,
                        child: Text(standard),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _videoStandard = value);
                  },
                ),
                const SizedBox(height: 8),
                _label('Sync'),
                _dropdownBox<String>(
                  value: _videoSync,
                  items: <DropdownMenuItem<String>>[
                    for (final sync in videoSyncModes)
                      DropdownMenuItem<String>(
                        value: sync,
                        child: Text(
                          sync == 'ANY' ? 'Any line' : 'Selected line',
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) setState(() => _videoSync = value);
                  },
                ),
                if (_videoSync == 'SELECT') ...<Widget>[
                  const SizedBox(height: 8),
                  _numberRow(
                    label: 'Line',
                    controller: _videoLineController,
                    suffix: '',
                    integer: true,
                  ),
                  const SizedBox(height: 8),
                  _label('Field'),
                  _dropdownBox<int>(
                    value: videoFields.contains(_videoField) ? _videoField : 0,
                    items: <DropdownMenuItem<int>>[
                      for (final field in videoFields)
                        DropdownMenuItem<int>(
                          value: field,
                          child: Text('Field $field'),
                        ),
                    ],
                    onChanged: (value) {
                      if (value != null) setState(() => _videoField = value);
                    },
                  ),
                ],
              ],
            ),
          ),
        ],
        if (_warnings.isNotEmpty) ...<Widget>[
          const SizedBox(height: 10),
          Text(
            _warnings.join('\n'),
            style: const TextStyle(color: Colors.amberAccent, fontSize: 11),
          ),
        ],
        if (_message != null) ...<Widget>[
          const SizedBox(height: 10),
          Text(_message!, style: TextStyle(color: _messageColor, fontSize: 12)),
        ],
      ],
    );
  }

  List<TriggerSource> get _availableAnalogSources {
    final int count = widget.analogChannelCount < 1
        ? 1
        : (widget.analogChannelCount > TriggerSource.channels.length
              ? TriggerSource.channels.length
              : widget.analogChannelCount);
    return TriggerSource.channels.take(count).toList(growable: false);
  }

  List<TriggerSource> get _sourceItems => _type.isVideo
      ? _availableAnalogSources
      : <TriggerSource>[
          ..._availableAnalogSources,
          TriggerSource.external,
          TriggerSource.external5,
        ];

  Widget _label(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Text(
        text,
        style: const TextStyle(
          color: Colors.white54,
          fontSize: 11,
          fontWeight: FontWeight.bold,
        ),
      ),
    );
  }

  Widget _timeRow({
    required String label,
    required TextEditingController controller,
    required _TimeUnit unit,
    required ValueChanged<_TimeUnit?> onUnitChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          Expanded(child: _textField(controller, '')),
          const SizedBox(width: 8),
          SizedBox(
            width: 86,
            child: _dropdownBox<_TimeUnit>(
              value: unit,
              items: <DropdownMenuItem<_TimeUnit>>[
                for (final candidate in _TimeUnit.values)
                  DropdownMenuItem<_TimeUnit>(
                    value: candidate,
                    child: Text(candidate.label),
                  ),
              ],
              onChanged: onUnitChanged,
            ),
          ),
        ],
      ),
    );
  }

  Widget _numberRow({
    required String label,
    required TextEditingController controller,
    required String suffix,
    bool integer = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: <Widget>[
          SizedBox(
            width: 70,
            child: Text(
              label,
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          Expanded(child: _textField(controller, suffix, integer: integer)),
        ],
      ),
    );
  }

  Widget _textField(
    TextEditingController controller,
    String suffix, {
    bool integer = false,
  }) {
    return TextField(
      controller: controller,
      keyboardType: TextInputType.numberWithOptions(
        decimal: !integer,
        signed: !integer,
      ),
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: InputDecoration(
        isDense: true,
        suffixText: suffix.isEmpty ? null : suffix,
        suffixStyle: const TextStyle(color: Colors.white38, fontSize: 11),
        filled: true,
        fillColor: const Color(0xFF172A45),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 10,
        ),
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
    );
  }

  Widget _dropdownBox<T>({
    required T value,
    required List<DropdownMenuItem<T>> items,
    required ValueChanged<T?>? onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF172A45).withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF475569)),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<T>(
          value: value,
          isExpanded: true,
          dropdownColor: const Color(0xFF1E293B),
          style: const TextStyle(color: Colors.white, fontSize: 13),
          onChanged: onChanged,
          items: items,
        ),
      ),
    );
  }
}
