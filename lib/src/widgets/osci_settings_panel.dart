import 'package:flutter/material.dart';

import '../calculator/calculator_shortcut.dart';
import '../screenshot/screenshot_destination.dart';
import '../screenshot/screenshot_shortcut.dart';
import '../signal_generator/signal_generator_shortcut.dart';

/// Fixed width of the settings panel, shared with the centering code.
const double settingsPanelWidth = 520;

/// Approximate height used to center the settings panel.
///
/// The rendered height follows the content; this value only positions the
/// panel and matches the two-column layout closely enough for centering.
const double settingsPanelApproximateHeight = 700;

/// Callbacks for the settings panel to communicate with the parent state.
class SettingsPanelCallbacks {
  final void Function(
    String ip,
    String provider,
    String token,
    String model,
    bool isUsb,
  )
  onSave;
  final void Function() onClose;
  final void Function(Offset delta) onDrag;

  SettingsPanelCallbacks({
    required this.onSave,
    required this.onClose,
    required this.onDrag,
  });
}

/// A draggable settings panel for device configuration.
class SettingsPanel extends StatefulWidget {
  final Offset offset;
  final String ipAddress;
  final bool isUsb;
  final String signalGenerator;
  final ValueChanged<String> onSignalGeneratorChanged;
  final String signalGeneratorShortcut;
  final ValueChanged<String>? onSignalGeneratorShortcutChanged;
  final String calculatorShortcut;
  final ValueChanged<String>? onCalculatorShortcutChanged;
  final String screenshotShortcut;
  final ValueChanged<String>? onScreenshotShortcutChanged;
  final String screenshotDestination;
  final ValueChanged<String>? onScreenshotDestinationChanged;
  final List<String> providerNames;
  final String selectedProvider;
  final String aiApiToken;
  final String llmModel;
  final bool saveWithParams;
  final bool askForFilenamePrefix;
  final SettingsPanelCallbacks callbacks;
  final ValueChanged<bool> onSaveWithParamsChanged;
  final ValueChanged<bool> onAskForFilenamePrefixChanged;

  const SettingsPanel({
    super.key,
    required this.offset,
    required this.ipAddress,
    required this.isUsb,
    required this.signalGenerator,
    required this.onSignalGeneratorChanged,
    this.signalGeneratorShortcut = 'ctrl_j',
    this.onSignalGeneratorShortcutChanged,
    this.calculatorShortcut = 'ctrl_r',
    this.onCalculatorShortcutChanged,
    this.screenshotShortcut = 'ctrl_shift_s',
    this.onScreenshotShortcutChanged,
    this.screenshotDestination = 'file',
    this.onScreenshotDestinationChanged,
    required this.providerNames,
    required this.selectedProvider,
    required this.aiApiToken,
    required this.llmModel,
    required this.saveWithParams,
    required this.askForFilenamePrefix,
    required this.callbacks,
    required this.onSaveWithParamsChanged,
    required this.onAskForFilenamePrefixChanged,
  });

  @override
  State<SettingsPanel> createState() => _SettingsPanelState();
}

class _SettingsPanelState extends State<SettingsPanel> {
  late TextEditingController _ipController;
  late TextEditingController _aiApiTokenController;
  late TextEditingController _llmModelController;
  String? _selectedProvider;
  late bool _isUsb;
  late String _signalGenerator;
  late String _signalGeneratorShortcut;
  late String _calculatorShortcut;
  late String _screenshotShortcut;
  late String _screenshotDestination;

  @override
  void initState() {
    super.initState();
    _isUsb = widget.isUsb;
    _ipController = TextEditingController(text: widget.ipAddress);
    _aiApiTokenController = TextEditingController(text: widget.aiApiToken);
    _llmModelController = TextEditingController(text: widget.llmModel);
    _selectedProvider = widget.selectedProvider.isNotEmpty
        ? widget.selectedProvider
        : null;
    _signalGenerator = widget.signalGenerator;
    _signalGeneratorShortcut = SignalGeneratorShortcut.fromPreference(
      widget.signalGeneratorShortcut,
    ).id;
    _calculatorShortcut = CalculatorShortcut.fromPreference(
      widget.calculatorShortcut,
    ).id;
    _screenshotShortcut = ScreenshotShortcut.fromPreference(
      widget.screenshotShortcut,
    ).id;
    _screenshotDestination = ScreenshotDestination.fromPreference(
      widget.screenshotDestination,
    ).id;
  }

  @override
  void didUpdateWidget(SettingsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.isUsb != widget.isUsb) {
      _isUsb = widget.isUsb;
    }
    if (oldWidget.signalGenerator != widget.signalGenerator) {
      _signalGenerator = widget.signalGenerator;
    }
    if (oldWidget.signalGeneratorShortcut != widget.signalGeneratorShortcut) {
      _signalGeneratorShortcut = SignalGeneratorShortcut.fromPreference(
        widget.signalGeneratorShortcut,
      ).id;
    }
    if (oldWidget.calculatorShortcut != widget.calculatorShortcut) {
      _calculatorShortcut = CalculatorShortcut.fromPreference(
        widget.calculatorShortcut,
      ).id;
    }
    if (oldWidget.screenshotShortcut != widget.screenshotShortcut) {
      _screenshotShortcut = ScreenshotShortcut.fromPreference(
        widget.screenshotShortcut,
      ).id;
    }
    if (oldWidget.screenshotDestination != widget.screenshotDestination) {
      _screenshotDestination = ScreenshotDestination.fromPreference(
        widget.screenshotDestination,
      ).id;
    }
    if (oldWidget.ipAddress != widget.ipAddress) {
      _ipController.text = widget.ipAddress;
    }
    if (oldWidget.aiApiToken != widget.aiApiToken) {
      _aiApiTokenController.text = widget.aiApiToken;
    }
    if (oldWidget.llmModel != widget.llmModel) {
      _llmModelController.text = widget.llmModel;
    }
    if (oldWidget.selectedProvider != widget.selectedProvider) {
      _selectedProvider = widget.selectedProvider.isNotEmpty
          ? widget.selectedProvider
          : null;
    }
  }

  @override
  void dispose() {
    _ipController.dispose();
    _aiApiTokenController.dispose();
    _llmModelController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Positioned(
      left: widget.offset.dx,
      top: widget.offset.dy,
      child: Material(
        elevation: 20,
        color: Colors.transparent,
        child: Container(
          key: const ValueKey('settings-panel'),
          width: settingsPanelWidth,
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E1E).withValues(alpha: 0.95),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: Colors.cyanAccent, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.5),
                blurRadius: 20,
                spreadRadius: 5,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Header (also the drag handle)
              GestureDetector(
                onPanUpdate: (details) =>
                    widget.callbacks.onDrag(details.delta),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 12,
                  ),
                  decoration: const BoxDecoration(
                    color: Color(0xFF252525),
                    borderRadius: BorderRadius.only(
                      topLeft: Radius.circular(16),
                      topRight: Radius.circular(16),
                    ),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Row(
                        children: [
                          Icon(
                            Icons.settings,
                            color: Colors.cyanAccent,
                            size: 20,
                          ),
                          SizedBox(width: 8),
                          Text(
                            'Device Configuration',
                            style: TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                      IconButton(
                        icon: const Icon(
                          Icons.close,
                          color: Colors.white60,
                          size: 20,
                        ),
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(),
                        onPressed: widget.callbacks.onClose,
                      ),
                    ],
                  ),
                ),
              ),
              // Body
              Padding(
                padding: const EdgeInsets.all(20),
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height - 160,
                  ),
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildConnectionModeDropdown()),
                            const SizedBox(width: 16),
                            Expanded(
                              child: ExcludeFocus(
                                excluding: _isUsb,
                                child: Visibility(
                                  key: const ValueKey('ip-address-visibility'),
                                  visible: !_isUsb,
                                  maintainSize: true,
                                  maintainAnimation: true,
                                  maintainState: true,
                                  child: _buildSettingsField(
                                    _ipController,
                                    'Oscilloscope IP Address',
                                    enabled: !_isUsb,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildSignalGeneratorDropdown()),
                            const SizedBox(width: 16),
                            Expanded(
                              child: ExcludeFocus(
                                excluding: _signalGenerator == 'none',
                                child: Visibility(
                                  key: const ValueKey(
                                    'signal-generator-window-visibility',
                                  ),
                                  visible: _signalGenerator != 'none',
                                  maintainSize: true,
                                  maintainAnimation: true,
                                  maintainState: true,
                                  child:
                                      _buildSignalGeneratorShortcutDropdown(),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildCalculatorShortcutDropdown(),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildScreenshotShortcutDropdown()),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildScreenshotDestinationDropdown(),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: _buildProviderDropdown()),
                            const SizedBox(width: 16),
                            Expanded(
                              child: _buildSettingsField(
                                _aiApiTokenController,
                                'AI API Token',
                                hint: 'Your Provider API token',
                                obscureText: true,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        _buildSettingsField(
                          _llmModelController,
                          'LLM Model',
                          hint: 'e.g. gpt-4o',
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  const Flexible(
                                    child: Text(
                                      'Save csv data',
                                      textAlign: TextAlign.end,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  Switch(
                                    value: widget.saveWithParams,
                                    onChanged: widget.onSaveWithParamsChanged,
                                    activeThumbColor: Colors.cyanAccent,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  const Flexible(
                                    child: Text(
                                      'Ask for filename on save',
                                      textAlign: TextAlign.end,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: Colors.white70,
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                  Switch(
                                    value: widget.askForFilenamePrefix,
                                    onChanged:
                                        widget.onAskForFilenamePrefixChanged,
                                    activeThumbColor: Colors.cyanAccent,
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.cyan[800],
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 16),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(8),
                            ),
                          ),
                          onPressed: () => widget.callbacks.onSave(
                            _ipController.text,
                            _selectedProvider ?? '',
                            _aiApiTokenController.text,
                            _llmModelController.text,
                            _isUsb,
                          ),
                          child: const Text(
                            'SAVE CONFIGURATION',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildProviderDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _selectedProvider,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: 'AI Provider',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: 'Select AI Provider',
        hintStyle: const TextStyle(color: Colors.white24, fontSize: 13),
        labelStyle: const TextStyle(color: Colors.white70, fontSize: 14),
        enabledBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white24),
        ),
        focusedBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.cyanAccent),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      dropdownColor: const Color(0xFF252525),
      style: const TextStyle(color: Colors.white, fontSize: 14),
      iconEnabledColor: Colors.cyanAccent,
      items: widget.providerNames.map((name) {
        return DropdownMenuItem<String>(value: name, child: Text(name));
      }).toList(),
      onChanged: (v) {
        setState(() => _selectedProvider = v);
      },
    );
  }

  Widget _buildConnectionModeDropdown() {
    return DropdownButtonFormField<String>(
      initialValue: _isUsb ? 'USB' : 'Network',
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Oscilloscope Connection Mode',
        floatingLabelBehavior: FloatingLabelBehavior.always,
        enabledBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white24),
        ),
        focusedBorder: OutlineInputBorder(
          borderSide: BorderSide(color: Colors.cyanAccent),
        ),
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      ),
      dropdownColor: const Color(0xFF252525),
      style: const TextStyle(color: Colors.white, fontSize: 14),
      iconEnabledColor: Colors.cyanAccent,
      items: const [
        DropdownMenuItem<String>(value: 'Network', child: Text('Network')),
        DropdownMenuItem<String>(value: 'USB', child: Text('USB')),
      ],
      onChanged: (v) {
        setState(() => _isUsb = v == 'USB');
      },
    );
  }

  Widget _buildSignalGeneratorShortcutDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Signal Generator Window',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('signal-generator-shortcut-$_signalGeneratorShortcut'),
          initialValue: _signalGeneratorShortcut,
          isExpanded: true,
          dropdownColor: const Color(0xFF252525),
          decoration: const InputDecoration(
            labelText: 'Window shortcut',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(color: Colors.white70, fontSize: 14),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.cyanAccent),
            ),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          items: [
            for (final preset in SignalGeneratorShortcut.presets)
              DropdownMenuItem<String>(
                value: preset.id,
                child: Text(preset.label),
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            final shortcut = SignalGeneratorShortcut.byId(value);
            setState(() => _signalGeneratorShortcut = shortcut.id);
            widget.onSignalGeneratorShortcutChanged?.call(shortcut.id);
          },
        ),
      ],
    );
  }

  Widget _buildCalculatorShortcutDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Calculator',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('calculator-shortcut-$_calculatorShortcut'),
          initialValue: _calculatorShortcut,
          isExpanded: true,
          dropdownColor: const Color(0xFF252525),
          decoration: const InputDecoration(
            labelText: 'Window shortcut',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(color: Colors.white70, fontSize: 14),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.cyanAccent),
            ),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          items: [
            for (final preset in CalculatorShortcut.presets)
              DropdownMenuItem<String>(
                value: preset.id,
                child: Text(preset.label),
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            final shortcut = CalculatorShortcut.byId(value);
            setState(() => _calculatorShortcut = shortcut.id);
            widget.onCalculatorShortcutChanged?.call(shortcut.id);
          },
        ),
      ],
    );
  }

  Widget _buildScreenshotShortcutDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Screenshot Hotkey',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('screenshot-shortcut-$_screenshotShortcut'),
          initialValue: _screenshotShortcut,
          isExpanded: true,
          dropdownColor: const Color(0xFF252525),
          decoration: const InputDecoration(
            labelText: 'Shortcut',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(color: Colors.white70, fontSize: 14),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.cyanAccent),
            ),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          items: [
            for (final preset in ScreenshotShortcut.presets)
              DropdownMenuItem<String>(
                value: preset.id,
                child: Text(preset.label),
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            final shortcut = ScreenshotShortcut.byId(value);
            setState(() => _screenshotShortcut = shortcut.id);
            widget.onScreenshotShortcutChanged?.call(shortcut.id);
          },
        ),
      ],
    );
  }

  Widget _buildScreenshotDestinationDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Screenshot Target',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('screenshot-destination-$_screenshotDestination'),
          initialValue: _screenshotDestination,
          isExpanded: true,
          dropdownColor: const Color(0xFF252525),
          decoration: const InputDecoration(
            labelText: 'Target',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(color: Colors.white70, fontSize: 14),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.cyanAccent),
            ),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          items: [
            for (final destination in ScreenshotDestination.values)
              DropdownMenuItem<String>(
                value: destination.id,
                child: Text(destination.label),
              ),
          ],
          onChanged: (value) {
            if (value == null) return;
            final destination = ScreenshotDestination.fromPreference(value);
            setState(() => _screenshotDestination = destination.id);
            widget.onScreenshotDestinationChanged?.call(destination.id);
          },
        ),
      ],
    );
  }

  Widget _buildSettingsField(
    TextEditingController controller,
    String label, {
    String? hint,
    TextInputType? keyboardType,
    bool obscureText = false,
    bool enabled = true,
  }) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      enabled: enabled,
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        hintText: hint,
        hintStyle: const TextStyle(color: Colors.white24, fontSize: 13),
        labelStyle: const TextStyle(color: Colors.white70, fontSize: 14),
        enabledBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white24),
        ),
        focusedBorder: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.cyanAccent),
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 14,
        ),
      ),
      keyboardType: keyboardType,
      style: const TextStyle(color: Colors.white, fontSize: 14),
    );
  }

  Widget _buildSignalGeneratorDropdown() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Signal Generator',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: Colors.white,
            fontSize: 14,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          key: ValueKey('signal-generator-$_signalGenerator'),
          initialValue: _signalGenerator,
          isExpanded: true,
          dropdownColor: const Color(0xFF252525),
          decoration: const InputDecoration(
            labelText: 'Device',
            floatingLabelBehavior: FloatingLabelBehavior.always,
            labelStyle: TextStyle(color: Colors.white70, fontSize: 14),
            enabledBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderSide: BorderSide(color: Colors.cyanAccent),
            ),
            contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          ),
          items: const [
            DropdownMenuItem<String>(
              value: 'none',
              child: Text('No Signal Generator'),
            ),
            DropdownMenuItem<String>(value: 'jds6600', child: Text('JDS6600')),
            DropdownMenuItem<String>(value: 'fy6900', child: Text('FY6900')),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() => _signalGenerator = value);
            widget.onSignalGeneratorChanged(value);
          },
        ),
      ],
    );
  }
}
