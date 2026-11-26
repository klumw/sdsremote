/// Arbitrary-waveform formula editor and AI assistant dialog.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ai/ai_settings.dart';
import '../ai/arbitrary_waveform_chat_controller.dart';
import '../app/app_preferences.dart';
import '../signal_generator/arbitrary_waveform.dart';
import '../signal_generator/arbitrary_waveform_controller.dart';
import '../signal_generator/siggen_window_client.dart';
import '../signal_generator/siggen_window_controller.dart';
import '../signal_generator/siggen_window_protocol.dart';
import 'arbitrary_waveform_chat_panel.dart';
import 'arbitrary_waveform_preview.dart';

enum ArbDialogTab { formula, assistant }

Future<void> showArbitraryWaveformDialog(
  BuildContext context, {
  required SignalGeneratorPanelController panelController,
  required SigGenWindowClient client,
  ArbDialogTab initialTab = ArbDialogTab.formula,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (context) => ArbitraryWaveformDialog(
      panelController: panelController,
      client: client,
      initialTab: initialTab,
    ),
  );
}

class ArbitraryWaveformDialog extends StatefulWidget {
  const ArbitraryWaveformDialog({
    super.key,
    required this.panelController,
    required this.client,
    this.initialTab = ArbDialogTab.formula,
  });

  final SignalGeneratorPanelController panelController;
  final SigGenWindowClient client;
  final ArbDialogTab initialTab;

  @override
  State<ArbitraryWaveformDialog> createState() =>
      _ArbitraryWaveformDialogState();
}

class _ArbitraryWaveformDialogState extends State<ArbitraryWaveformDialog>
    with TickerProviderStateMixin {
  /// Distance between the dialog and the window edges.
  static const double _dialogInset = 12;

  /// Height the dialog keeps when the window cannot provide its full height.
  static const double _minimumDialogHeight = 320;

  late TabController _tabs;
  late final ArbitraryWaveformController _arb;
  late final ArbitraryWaveformChatController _chat;
  late final TextEditingController _formula;
  late final TextEditingController _frequency;
  late final TextEditingController _amplitude;
  late final TextEditingController _offset;
  late final TextEditingController _phase;

  late int _slot;
  late ArbDcMode _dcMode;
  late ArbNormalization _normalization;
  StreamSubscription<SigGenAiSettings?>? _aiSettingsSubscription;
  bool _hasPushedAiSettings = false;
  bool _aiEnabled = false;
  String? _inputError;

  SignalGeneratorPanelController get _panel => widget.panelController;

  int get _channel => _panel.selectedChannel;

  @override
  void initState() {
    super.initState();
    _aiEnabled = widget.client.latestAiSettings?.isConfigured == true;
    _tabs = TabController(
      length: _aiEnabled ? 2 : 1,
      vsync: this,
      initialIndex: _aiEnabled && widget.initialTab == ArbDialogTab.assistant
          ? 1
          : 0,
    );

    final confirmed = _panel.generator.channel(_channel);
    final draft = _panel.draft;
    final initial = ArbDesignRequest(
      channel: _channel,
      slot: confirmed.arbitrarySlot ?? 1,
      formula: 'sin(2*pi*f*t)',
      frequencyHz: draft.frequencyHz ?? confirmed.frequencyHz,
      amplitudeVpp: draft.amplitudeVpp ?? confirmed.amplitudeVpp,
      offsetV: draft.offsetV ?? confirmed.offsetV,
      phaseDeg: draft.phaseDeg ?? confirmed.phaseDeg,
      dcMode: ArbDcMode.remove,
      normalization: ArbNormalization.peak,
    );
    _slot = initial.slot;
    _dcMode = initial.dcMode;
    _normalization = initial.normalization;
    _arb = ArbitraryWaveformController(
      client: widget.client,
      deviceInfo: _panel.deviceInfo,
      initial: initial,
    )..addListener(_onArbChanged);
    _chat = ArbitraryWaveformChatController();

    _formula = TextEditingController(text: initial.formula);
    _frequency = TextEditingController(
      text: _formatNumber(initial.frequencyHz),
    );
    _amplitude = TextEditingController(
      text: _formatNumber(initial.amplitudeVpp),
    );
    _offset = TextEditingController(text: _formatNumber(initial.offsetV));
    _phase = TextEditingController(text: _formatNumber(initial.phaseDeg));

    _bindAiSettings();
  }

  /// Subscribes to AI settings pushed by the main window. The pushed value is
  /// authoritative; the preferences are only a fallback before the first
  /// push arrives.
  void _bindAiSettings() {
    final latest = widget.client.latestAiSettings;
    if (latest != null) {
      _applyPushedAiSettings(latest);
    } else {
      unawaited(_loadAiSettings());
    }
    _aiSettingsSubscription = widget.client.aiSettings.listen(
      _applyPushedAiSettings,
    );
  }

  void _applyPushedAiSettings(SigGenAiSettings? settings) {
    if (!mounted) return;
    _hasPushedAiSettings = true;
    if (settings == null || !settings.isConfigured) {
      _configureChat(null);
      return;
    }
    _configureChat(
      AiSettings(
        apiKeyName: settings.apiKeyName,
        apiToken: settings.apiToken,
        model: settings.model,
      ),
    );
  }

  void _configureChat(AiSettings? settings) {
    final enabled = settings?.isConfigured == true;
    if (enabled != _aiEnabled) {
      _setAiEnabled(enabled);
    }
    _chat.configure(
      settings,
      readContext: _buildContext,
      preview: _arb.previewDesign,
      apply: (request) => _arb.uploadDesign(request, updateEditorState: false),
    );
  }

  /// The assistant tab only exists while AI is configured. Removing it from
  /// the tab controller also removes the page from the tab view, so the chat
  /// cannot be reached while AI is disabled.
  void _setAiEnabled(bool enabled) {
    if (_aiEnabled == enabled) return;
    final old = _tabs;
    _aiEnabled = enabled;
    _tabs = TabController(
      length: enabled ? 2 : 1,
      vsync: this,
      initialIndex: 0,
    );
    if (mounted) setState(() {});
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  @override
  void dispose() {
    _tabs.dispose();
    _arb.removeListener(_onArbChanged);
    _arb.dispose();
    _chat.dispose();
    _aiSettingsSubscription?.cancel();
    _aiSettingsSubscription = null;
    for (final controller in [
      _formula,
      _frequency,
      _amplitude,
      _offset,
      _phase,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  void _onArbChanged() {
    if (!mounted) return;
    setState(() {});
  }

  Future<void> _loadAiSettings({bool force = false}) async {
    AppPreferences.invalidateCache();
    final provider = await AppPreferences.getString('ai_provider') ?? '';
    final token = await AppPreferences.getString('ai_api_token') ?? '';
    final model = await AppPreferences.getString('llm_model') ?? '';
    final settings =
        provider.trim().isNotEmpty &&
            token.trim().length >= 8 &&
            model.trim().isNotEmpty
        ? AiSettings.fromProviderConfig(
            providerName: provider,
            apiToken: token,
            modelName: model,
          )
        : null;
    if (!mounted) return;
    if (_hasPushedAiSettings && !force) return;
    _configureChat(settings);
  }

  Map<String, dynamic> _buildContext() {
    final generator = _panel.generator;
    final confirmed = generator.channel(_channel);
    final draft = _panel.draft;
    return {
      'connected': generator.connected,
      'mutable': generator.mutable,
      'family': generator.family.name,
      'model': generator.modelName,
      'channel': _channel,
      'output': generator.outputFor(_channel),
      'current': <String, dynamic>{
        'waveform': confirmed.waveform.name,
        'arbitrary_slot': confirmed.arbitrarySlot,
        'frequency_hz': confirmed.frequencyHz,
        'amplitude_vpp': confirmed.amplitudeVpp,
        'offset_v': confirmed.offsetV,
        'phase_deg': confirmed.phaseDeg,
      },
      'draft': <String, dynamic>{
        'formula': _formula.text,
        'slot': _slot,
        'frequency_hz': draft.frequencyHz,
        'amplitude_vpp': draft.amplitudeVpp,
        'offset_v': draft.offsetV,
        'phase_deg': draft.phaseDeg,
      },
      'arbitrary': _arb.capabilities.toJson(),
      'drawing': <String, dynamic>{
        'available': _chat.hasDrawing,
        'points': _chat.drawingSamples?.length ?? 0,
        'smooth_requested': _chat.smoothDrawing,
      },
      'limits': <String, dynamic>{
        'min_frequency_hz': _panel.limits.minFrequencyHz,
        'max_frequency_hz': _arb.capabilities.maxFrequencyHz,
        'max_amplitude_vpp': generator.modelMHz == null
            ? null
            : _panel.deviceInfo.maxAmplitudeVpp(confirmed.frequencyHz),
        'min_offset_v': _panel.deviceInfo.minOffsetVAt(confirmed.frequencyHz),
        'max_offset_v': _panel.deviceInfo.maxOffsetVAt(confirmed.frequencyHz),
      },
      'formula': <String, dynamic>{
        'variables': ['t', 'x', 'f'],
        'constants': ['pi', 'tau'],
        'functions': [
          'sin',
          'cos',
          'tan',
          'asin',
          'acos',
          'atan',
          'atan2',
          'sinh',
          'cosh',
          'tanh',
          'exp',
          'ln',
          'log',
          'log10',
          'log2',
          'sqrt',
          'cbrt',
          'abs',
          'sign',
          'floor',
          'ceil',
          'round',
          'trunc',
          'frac',
          'min',
          'max',
          'mod',
          'clamp',
          'hypot',
        ],
      },
    };
  }

  void _applyFieldsToRequest() {
    final frequency = _parseNumber(_frequency.text);
    final amplitude = _parseNumber(_amplitude.text);
    final offset = _parseNumber(_offset.text);
    final phase = _parseNumber(_phase.text);
    if (frequency == null ||
        amplitude == null ||
        offset == null ||
        phase == null) {
      setState(() {
        _inputError =
            'Enter valid numbers for frequency, amplitude, offset and phase.';
      });
      return;
    }
    setState(() => _inputError = null);
    _arb.setRequest(
      ArbDesignRequest(
        channel: _channel,
        slot: _slot,
        formula: _formula.text,
        frequencyHz: frequency,
        amplitudeVpp: amplitude,
        offsetV: offset,
        phaseDeg: phase,
        dcMode: _dcMode,
        normalization: _normalization,
      ),
    );
  }

  void _loadDesign(ArbDesignRequest request) {
    final adjusted = request.copyWith(channel: _channel);
    _formula.text = adjusted.formula;
    _frequency.text = _formatNumber(adjusted.frequencyHz);
    _amplitude.text = _formatNumber(adjusted.amplitudeVpp);
    _offset.text = _formatNumber(adjusted.offsetV);
    _phase.text = _formatNumber(adjusted.phaseDeg);
    setState(() {
      _slot = adjusted.slot;
      _dcMode = adjusted.dcMode;
      _normalization = adjusted.normalization;
      _inputError = null;
    });
    _arb.loadDesign(adjusted);
    _tabs.animateTo(0);
  }

  Future<bool> _confirmOutputOn(int channel) async {
    if (!_panel.generator.outputFor(channel)) return true;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Output is on'),
        content: const Text(
          'Uploading a new arbitrary waveform while the output is on can '
          'produce a short glitch. Continue?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Continue'),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  Future<void> _upload() async {
    if (_inputError != null || !_arb.canUpload) return;
    if (!await _confirmOutputOn(_arb.request.channel) || !mounted) return;
    final result = await _arb.uploadAndApply();
    if (!mounted) return;
    if (result['ok'] == true) {
      Navigator.of(context).pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Use the available window height instead of a fixed dialog height, so
    // the formula editor and the waveform preview do not have to scroll on
    // the usual signal-generator window sizes. The height follows the window
    // when it is resized while the dialog is open.
    final windowSize = MediaQuery.sizeOf(context);
    final dialogHeight = math.max(
      _minimumDialogHeight,
      windowSize.height - 2 * _dialogInset,
    );
    return PopScope(
      canPop: !_arb.uploading,
      child: Dialog(
        insetPadding: const EdgeInsets.all(_dialogInset),
        backgroundColor: const Color(0xFF0B1A2F),
        child: SizedBox(
          key: const Key('arb-dialog-frame'),
          width: 720,
          height: dialogHeight,
          child: Column(
            children: [
              _buildHeader(),
              TabBar(
                controller: _tabs,
                labelColor: Colors.cyanAccent,
                unselectedLabelColor: Colors.white54,
                indicatorColor: Colors.cyanAccent,
                tabs: [
                  const Tab(text: 'FORMULA'),
                  if (_aiEnabled) const Tab(text: 'WAVEFORM ASSISTANT'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  controller: _tabs,
                  physics: _aiEnabled
                      ? null
                      : const NeverScrollableScrollPhysics(),
                  children: [
                    _buildFormulaTab(),
                    if (_aiEnabled)
                      ArbitraryWaveformChatPanel(
                        controller: _chat,
                        onLoadDesign: _loadDesign,
                        onApplyDesign: (request) async {
                          final adjusted = request.copyWith(channel: _channel);
                          if (!await _confirmOutputOn(adjusted.channel)) {
                            return false;
                          }
                          final result = await _arb.uploadDesign(
                            adjusted,
                            updateEditorState: false,
                          );
                          if (!mounted) return false;
                          return result['ok'] == true;
                        },
                        onClose: () => _tabs.animateTo(0),
                        onReloadSettings: () =>
                            unawaited(_loadAiSettings(force: true)),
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

  Widget _buildHeader() {
    final generator = _panel.generator;
    final channelColor = _channel == 1
        ? Colors.yellow
        : const Color(0xFFFF20FF);
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
      color: const Color(0xFF10233D),
      child: Row(
        children: [
          Icon(Icons.show_chart, color: channelColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'ARBITRARY WAVEFORM',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.0,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'CH$_channel · ${generator.modelName ?? generator.family.name}'
                  ' · ${_arb.capabilities.pointsPerSlot} points'
                  ' · ${_arb.capabilities.slotCount} slots',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Close',
            icon: const Icon(Icons.close, color: Colors.white70),
            onPressed: _arb.uploading
                ? null
                : () => Navigator.of(context).pop(),
          ),
        ],
      ),
    );
  }

  Widget _buildFormulaTab() {
    final generator = _panel.generator;
    final editingEnabled = !_arb.uploading;
    final uploadEnabled =
        generator.connected &&
        generator.mutable &&
        editingEnabled &&
        _inputError == null &&
        _arb.canUpload;
    final result = _arb.result;
    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          sliver: SliverFillRemaining(
            // Fills the tab height so the action row sits at the bottom edge;
            // scrolls instead when the window is too short for the content.
            hasScrollBody: false,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!generator.connected)
                  _banner(
                    'Signal generator offline — preview is available, upload is '
                    'disabled.',
                    Colors.redAccent,
                  ),
                if (generator.connected && !generator.mutable)
                  _banner(
                    'Bode sweep running — settings cannot be changed.',
                    Colors.orangeAccent,
                  ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 150,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          DropdownButtonFormField<int>(
                            key: ValueKey('arb-slot-$_slot'),
                            initialValue: _slot,
                            decoration: const InputDecoration(
                              labelText: 'Slot',
                              isDense: true,
                            ),
                            dropdownColor: const Color(0xFF1E1E1E),
                            items: [
                              for (
                                var slot = 1;
                                slot <= _arb.capabilities.slotCount;
                                slot++
                              )
                                DropdownMenuItem(
                                  value: slot,
                                  child: Text('Slot $slot'),
                                ),
                            ],
                            onChanged: editingEnabled
                                ? (value) {
                                    if (value == null) return;
                                    setState(() => _slot = value);
                                    _applyFieldsToRequest();
                                  }
                                : null,
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '${_arb.capabilities.bits}-bit table · '
                            'max ${_formatHz(_arb.capabilities.maxFrequencyHz)}',
                            style: const TextStyle(
                              color: Colors.white54,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('arb-formula-field'),
                        controller: _formula,
                        minLines: 2,
                        maxLines: 4,
                        enabled: editingEnabled,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          color: Colors.white,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Formula',
                          hintText: 'sin(2*pi*f*t) + 0.2*sin(6*pi*f*t)',
                          helperText:
                              't = seconds in one period, x = phase 0…1, f = fundamental '
                              'Hz. Angles are radians.',
                          helperMaxLines: 2,
                          border: OutlineInputBorder(),
                        ),
                        onChanged: (_) => _applyFieldsToRequest(),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _example('Sine', 'sin(2*pi*f*t)'),
                    _example('Sine + 3rd', 'sin(2*pi*f*t) + 0.2*sin(6*pi*f*t)'),
                    _example('Square', 'sign(sin(2*pi*f*t))'),
                    _example(
                      'Triangle',
                      'sin(2*pi*f*t) - 1/9*sin(6*pi*f*t) + 1/25*sin(10*pi*f*t)',
                    ),
                    // Exact rising sawtooth: x runs 0…1 over one period, so
                    // this is a linear ramp with a single jump per period. The
                    // former three-term sine series (sin + sin2/2 + sin3/3) is
                    // heavily rippled by Gibbs ringing and runs in the
                    // opposite direction.
                    _example('Sawtooth', '2*x - 1'),
                    _example('AM', '(1 + 0.5*sin(2*pi*f*t)) * sin(20*pi*f*t)'),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _numberField(
                        _frequency,
                        'Frequency (Hz)',
                        editingEnabled,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _numberField(
                        _amplitude,
                        'Amplitude (Vpp)',
                        editingEnabled,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _numberField(
                        _offset,
                        'Offset (V)',
                        editingEnabled,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _numberField(_phase, 'Phase (°)', editingEnabled),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          _switchItem(
                            'Remove DC',
                            _dcMode == ArbDcMode.remove,
                            editingEnabled
                                ? (value) {
                                    setState(() {
                                      _dcMode = value
                                          ? ArbDcMode.remove
                                          : ArbDcMode.keep;
                                    });
                                    _applyFieldsToRequest();
                                  }
                                : null,
                          ),
                          _switchItem(
                            'Normalize to peak',
                            _normalization == ArbNormalization.peak,
                            editingEnabled
                                ? (value) {
                                    setState(() {
                                      _normalization = value
                                          ? ArbNormalization.peak
                                          : ArbNormalization.none;
                                    });
                                    _applyFieldsToRequest();
                                  }
                                : null,
                          ),
                          Text(
                            _normalization == ArbNormalization.peak
                                ? 'Amplitude = total Vpp'
                                : 'Raw shape; amplitude is not total Vpp',
                            style: const TextStyle(
                              color: Colors.white38,
                              fontSize: 11,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton.icon(
                      onPressed: editingEnabled
                          ? () {
                              Clipboard.setData(
                                ClipboardData(text: _formula.text),
                              );
                            }
                          : null,
                      icon: const Icon(Icons.copy, size: 18),
                      label: const Text('COPY FORMULA'),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        minimumSize: const Size(0, 40),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Expanded(
                  child: ArbWaveformPreview(
                    key: const Key('arb-preview'),
                    samples: result?.normalizedSamples ?? const <double>[],
                    color: _channel == 1
                        ? Colors.yellow
                        : const Color(0xFFFF20FF),
                  ),
                ),
                if (result != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Peak ${result.stats.peak.toStringAsFixed(3)} · '
                    'RMS ${result.stats.rms.toStringAsFixed(3)} · '
                    'Crest ${result.stats.crestFactor.toStringAsFixed(2)} · '
                    'Fundamental ${result.stats.fundamentalVpp.toStringAsFixed(2)} '
                    'Vpp · THD ${result.stats.thdPercent.toStringAsFixed(1)} %',
                    style: const TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  for (final warning in result.warnings)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        '• $warning',
                        style: const TextStyle(
                          color: Colors.orangeAccent,
                          fontSize: 11,
                        ),
                      ),
                    ),
                ],
                if (_inputError != null || _arb.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _inputError ?? _arb.error!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (_arb.message != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _arb.message!,
                    style: TextStyle(
                      color: _arb.messageIsError
                          ? Colors.redAccent
                          : Colors.greenAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (_arb.uploading) ...[
                  const SizedBox(height: 10),
                  const LinearProgressIndicator(minHeight: 3),
                ],
                const SizedBox(height: 12),
                Row(
                  children: [
                    ElevatedButton.icon(
                      key: const Key('arb-upload-button'),
                      onPressed: uploadEnabled ? _upload : null,
                      icon: const Icon(Icons.upload, size: 18),
                      label: const Text('UPLOAD & APPLY'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.cyan.shade800,
                        foregroundColor: Colors.white,
                      ),
                    ),
                    const Spacer(),
                    ElevatedButton.icon(
                      onPressed: _arb.uploading
                          ? null
                          : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close, size: 18),
                      label: const Text('CLOSE'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.cyan.shade800,
                        foregroundColor: Colors.white,
                      ),
                    ),
                  ],
                ),
                // Bottom inset of the tab padding, kept inside the fill so the
                // action row stays 16 px above the panel edge.
                const SizedBox(height: 16),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _example(String label, String formula) {
    return ActionChip(
      label: Text(label),
      onPressed: () {
        _formula.text = formula;
        _applyFieldsToRequest();
      },
    );
  }

  Widget _numberField(
    TextEditingController controller,
    String label,
    bool enabled,
  ) {
    return TextField(
      controller: controller,
      enabled: enabled,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) => _applyFieldsToRequest(),
    );
  }

  Widget _switchItem(String label, bool value, ValueChanged<bool>? onChanged) {
    // Label on the left of the compact cyan switch; both option switches
    // share one row via the surrounding Wrap.
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
        ),
        Transform.scale(
          scale: 0.7,
          child: Switch(
            value: value,
            activeThumbColor: Colors.cyanAccent,
            onChanged: onChanged,
          ),
        ),
      ],
    );
  }

  Widget _banner(String text, Color color) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(text, style: TextStyle(color: color, fontSize: 11)),
    );
  }

  static double? _parseNumber(String text) {
    final normalized = text.trim().replaceAll(',', '.');
    if (normalized.isEmpty) return null;
    final value = double.tryParse(normalized);
    return value == null || !value.isFinite ? null : value;
  }

  static String _formatNumber(double value) {
    final text = value.toStringAsFixed(6);
    if (!text.contains('.')) return text;
    return text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  static String _formatHz(double hz) {
    if (hz >= 1e6) return '${_formatNumber(hz / 1e6)} MHz';
    if (hz >= 1e3) return '${_formatNumber(hz / 1e3)} kHz';
    return '${_formatNumber(hz)} Hz';
  }
}
