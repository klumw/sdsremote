import 'package:flutter/material.dart';

import '../ai/skills/skills_controller.dart';
import '../screenshot/screenshot_destination.dart';
import 'skill_manager_dialog.dart';

/// Fixed width of the settings panel, shared with the centering code.
const double settingsPanelWidth = 520;

/// Approximate height used to center the settings panel.
///
/// The rendered height follows the content; this value only positions the
/// panel and matches the two-column layout closely enough for centering.
const double settingsPanelApproximateHeight = 600;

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
  final VoidCallback onOpenShortcuts;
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

  /// Controller used by the SKILLS button.
  ///
  /// Defaults to [SkillsController.instance] when omitted, which keeps the
  /// panel usable in widget tests without an initialized skill registry.
  final SkillsController? skillsController;

  const SettingsPanel({
    super.key,
    required this.offset,
    required this.ipAddress,
    required this.isUsb,
    required this.signalGenerator,
    required this.onSignalGeneratorChanged,
    required this.onOpenShortcuts,
    this.screenshotDestination = 'file',
    this.onScreenshotDestinationChanged,
    required this.providerNames,
    required this.selectedProvider,
    required this.aiApiToken,
    required this.llmModel,
    required this.saveWithParams,
    required this.askForFilenamePrefix,
    this.skillsController,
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
                                  Transform.scale(
                                    scale: 0.7,
                                    child: Switch(
                                      value: widget.saveWithParams,
                                      onChanged: widget.onSaveWithParamsChanged,
                                      activeThumbColor: Colors.cyanAccent,
                                    ),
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
                                  Transform.scale(
                                    scale: 0.7,
                                    child: Switch(
                                      value: widget.askForFilenamePrefix,
                                      onChanged:
                                          widget.onAskForFilenamePrefixChanged,
                                      activeThumbColor: Colors.cyanAccent,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('open-shortcuts-button'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.cyanAccent,
                                  side: const BorderSide(
                                    color: Colors.cyanAccent,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: widget.onOpenShortcuts,
                                icon: const Icon(Icons.keyboard, size: 20),
                                label: const Text(
                                  'SHORTCUTS',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: OutlinedButton.icon(
                                key: const ValueKey('open-skills-button'),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: Colors.cyanAccent,
                                  side: const BorderSide(
                                    color: Colors.cyanAccent,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 14,
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                ),
                                onPressed: () => showSkillManagerDialog(
                                  context,
                                  widget.skillsController ??
                                      SkillsController.instance,
                                ),
                                icon: const Icon(Icons.psychology, size: 20),
                                label: const Text(
                                  'SKILLS',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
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
