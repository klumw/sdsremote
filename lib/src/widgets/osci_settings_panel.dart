import 'package:flutter/material.dart';

import '../screenshot/screenshot_destination.dart';
import 'section_frame.dart';

/// Fixed width of the settings panel, shared with the centering code.
const double settingsPanelWidth = 520;

/// Approximate height used to center the device configuration panel.
///
/// The rendered height follows the content; this value only positions the
/// panel and matches the two-column layout closely enough for centering. The
/// AI settings live in their own dialog and are not part of this height.
const double settingsPanelApproximateHeight = 450;

/// Callbacks for the settings panel to communicate with the parent state.
class SettingsPanelCallbacks {
  final void Function(String ip, bool isUsb) onSave;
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

  /// Opens the AI configuration dialog for provider, token, model and skills.
  final VoidCallback onOpenAiConfiguration;

  /// Opens the MCP server configuration dialog when MCP is available.
  final VoidCallback? onOpenMcpConfiguration;
  final String screenshotDestination;
  final ValueChanged<String>? onScreenshotDestinationChanged;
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
    required this.onOpenShortcuts,
    required this.onOpenAiConfiguration,
    this.onOpenMcpConfiguration,
    this.screenshotDestination = 'file',
    this.onScreenshotDestinationChanged,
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
  late bool _isUsb;
  late String _signalGenerator;
  late String _screenshotDestination;

  @override
  void initState() {
    super.initState();
    _isUsb = widget.isUsb;
    _ipController = TextEditingController(text: widget.ipAddress);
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
  }

  @override
  void dispose() {
    _ipController.dispose();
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
                        SectionFrame(
                          surfaceColor: const Color(0xFF181818),
                          borderColor: Colors.white24,
                          child: Row(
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
                                        onChanged:
                                            widget.onSaveWithParamsChanged,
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
                                        onChanged: widget
                                            .onAskForFilenamePrefixChanged,
                                        activeThumbColor: Colors.cyanAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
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
                                key: const ValueKey(
                                  'open-ai-configuration-button',
                                ),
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
                                onPressed: widget.onOpenAiConfiguration,
                                icon: const Icon(Icons.smart_toy, size: 20),
                                label: const Text(
                                  'AI CONFIGURATION',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (widget.onOpenMcpConfiguration != null) ...[
                          const SizedBox(height: 12),
                          OutlinedButton.icon(
                            key: const ValueKey(
                              'open-mcp-configuration-button',
                            ),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: Colors.cyanAccent,
                              side: const BorderSide(color: Colors.cyanAccent),
                              padding: const EdgeInsets.symmetric(vertical: 14),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            onPressed: widget.onOpenMcpConfiguration,
                            icon: const Icon(Icons.hub, size: 20),
                            label: const Text(
                              'MCP SERVER',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                        ],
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
    bool enabled = true,
  }) {
    return TextField(
      controller: controller,
      enabled: enabled,
      decoration: InputDecoration(
        labelText: label,
        floatingLabelBehavior: FloatingLabelBehavior.always,
        labelStyle: const TextStyle(color: Colors.white70, fontSize: 14),
        // Keep the outline and the height when the field is disabled (USB
        // mode hides the IP address).
        border: const OutlineInputBorder(
          borderSide: BorderSide(color: Colors.white24),
        ),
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
