import 'package:flutter/material.dart';

import '../ai/skills/skills_controller.dart';
import 'section_frame.dart';
import 'skill_manager_dialog.dart';

/// AI settings returned by the AI configuration dialog.
class AiConfigurationResult {
  const AiConfigurationResult({
    required this.providerName,
    required this.apiToken,
    required this.modelName,
  });

  /// Provider name as listed in the provider dropdown, or an empty string
  /// when no provider is selected.
  final String providerName;

  /// Raw API token entered by the user.
  final String apiToken;

  /// Model name without the provider prefix, e.g. `deepseek-flash`.
  final String modelName;
}

/// Opens the dialog that configures the AI provider, token, model, MCP server
/// and skills.
///
/// Returns the edited values when the user presses SAVE, or null when the
/// dialog is cancelled or dismissed.
Future<AiConfigurationResult?> showAiConfigurationDialog(
  BuildContext context, {
  required List<String> providerNames,
  required String providerName,
  required String apiToken,
  required String modelName,
  SkillsController? skillsController,
  VoidCallback? onOpenMcpConfiguration,
}) {
  return showDialog<AiConfigurationResult>(
    context: context,
    barrierColor: Colors.black54,
    builder: (_) => AiConfigurationDialog(
      providerNames: providerNames,
      providerName: providerName,
      apiToken: apiToken,
      modelName: modelName,
      skillsController: skillsController,
      onOpenMcpConfiguration: onOpenMcpConfiguration,
    ),
  );
}

/// Configures the AI provider, the API token, the model, the MCP server and
/// the AI skills.
class AiConfigurationDialog extends StatefulWidget {
  const AiConfigurationDialog({
    super.key,
    required this.providerNames,
    required this.providerName,
    required this.apiToken,
    required this.modelName,
    this.skillsController,
    this.onOpenMcpConfiguration,
  });

  /// Names shown in the provider dropdown.
  final List<String> providerNames;

  /// Currently selected provider, or an empty string when none is selected.
  final String providerName;

  /// Current API token.
  final String apiToken;

  /// Current model name without the provider prefix.
  final String modelName;

  /// Controller that owns the loaded skills.
  ///
  /// Defaults to [SkillsController.instance] when omitted, which keeps the
  /// dialog usable in widget tests without an initialized skill registry.
  final SkillsController? skillsController;

  /// Opens the MCP server configuration dialog when MCP is available.
  final VoidCallback? onOpenMcpConfiguration;

  @override
  State<AiConfigurationDialog> createState() => _AiConfigurationDialogState();
}

class _AiConfigurationDialogState extends State<AiConfigurationDialog> {
  static const Color _panel = Color(0xFF1E1E1E);
  static const Color _surface = Color(0xFF252525);
  static const Color _line = Colors.white24;

  late final TextEditingController _tokenController;
  late final TextEditingController _modelController;
  late final SkillsController _skillsController;
  String? _selectedProvider;

  @override
  void initState() {
    super.initState();
    _tokenController = TextEditingController(text: widget.apiToken);
    _modelController = TextEditingController(text: widget.modelName);
    _skillsController = widget.skillsController ?? SkillsController.instance;
    // A stored provider that is missing from the list must not keep the
    // dropdown from rendering; the user can select a listed provider again.
    _selectedProvider = widget.providerNames.contains(widget.providerName)
        ? widget.providerName
        : null;
  }

  @override
  void dispose() {
    _tokenController.dispose();
    _modelController.dispose();
    super.dispose();
  }

  void _save() {
    Navigator.of(context).pop(
      AiConfigurationResult(
        providerName: _selectedProvider ?? '',
        apiToken: _tokenController.text.trim(),
        modelName: _modelController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenSize = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('ai-configuration-dialog'),
        width: 560,
        constraints: BoxConstraints(maxHeight: screenSize.height - 96),
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _buildHeader(context),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 20, 16, 18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _section('AI Provider', _buildProviderDropdown()),
                    const SizedBox(height: 18),
                    _section('AI API Token', _buildTokenField()),
                    const SizedBox(height: 18),
                    _section('LLM Model', _buildModelField()),
                    if (widget.onOpenMcpConfiguration != null) ...[
                      const SizedBox(height: 18),
                      _buildMcpServerSection(),
                    ],
                    const SizedBox(height: 18),
                    _buildSkillsSection(),
                  ],
                ),
              ),
            ),
            _buildFooter(context),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
      decoration: const BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
        ),
      ),
      child: Row(
        children: [
          const Icon(Icons.smart_toy, color: Colors.cyanAccent, size: 20),
          const SizedBox(width: 8),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Configuration',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Provider, credentials, model, MCP server and skills for the '
                  'AI assistants',
                  style: TextStyle(color: Colors.white60, fontSize: 12),
                ),
              ],
            ),
          ),
          Container(
            decoration: BoxDecoration(
              color: _surface,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: _line),
            ),
            child: IconButton(
              tooltip: 'Close',
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white70, size: 20),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildProviderDropdown() {
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        key: const ValueKey('ai-provider-dropdown'),
        value: _selectedProvider,
        isExpanded: true,
        hint: const Text(
          'Select AI Provider',
          style: TextStyle(color: Colors.white24, fontSize: 13),
        ),
        dropdownColor: _surface,
        style: const TextStyle(color: Colors.white, fontSize: 13),
        iconEnabledColor: Colors.cyanAccent,
        items: [
          for (final name in widget.providerNames)
            DropdownMenuItem<String>(value: name, child: Text(name)),
        ],
        onChanged: (value) => setState(() => _selectedProvider = value),
      ),
    );
  }

  Widget _buildTokenField() {
    return TextField(
      key: const ValueKey('ai-api-token-field'),
      controller: _tokenController,
      obscureText: true,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: const InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: 'Your provider API token',
        hintStyle: TextStyle(color: Colors.white24, fontSize: 13),
        contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      ),
    );
  }

  Widget _buildModelField() {
    return TextField(
      key: const ValueKey('llm-model-field'),
      controller: _modelController,
      style: const TextStyle(color: Colors.white, fontSize: 13),
      decoration: const InputDecoration(
        isDense: true,
        border: InputBorder.none,
        hintText: 'e.g. deepseek-flash',
        hintStyle: TextStyle(color: Colors.white24, fontSize: 13),
        contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
      ),
    );
  }

  Widget _buildMcpServerSection() {
    return _section(
      'MCP Server',
      Row(
        children: [
          const Expanded(
            child: Text(
              'The MCP server lets external AI assistants operate SDS-Remote.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ),
          _buildActionButton(
            key: const ValueKey('open-mcp-configuration-button'),
            icon: Icons.hub,
            label: 'MCP SERVER',
            onPressed: widget.onOpenMcpConfiguration!,
          ),
        ],
      ),
    );
  }

  Widget _buildSkillsSection() {
    return AnimatedBuilder(
      animation: _skillsController,
      builder: (context, _) {
        final skillCount = _skillsController.registry.allSkills.length;
        return _section(
          'Skills',
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Skills add instructions the assistants load on demand.',
                      style: TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                  _buildActionButton(
                    key: const ValueKey('ai-manage-skills-button'),
                    icon: Icons.psychology,
                    label: 'MANAGE SKILLS',
                    onPressed: () =>
                        showSkillManagerDialog(context, _skillsController),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                '$skillCount skill${skillCount == 1 ? '' : 's'} loaded.',
                style: const TextStyle(color: Colors.white54, fontSize: 11),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _section(String title, Widget child) {
    return SectionFrame(
      title: title,
      surfaceColor: _surface,
      borderColor: _line,
      titleColor: Colors.cyanAccent,
      child: child,
    );
  }

  Widget _buildActionButton({
    Key? key,
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      key: key,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.cyanAccent,
        side: const BorderSide(color: Colors.cyanAccent),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      ),
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(
        label,
        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          const Expanded(
            child: Text(
              'AI settings are stored in the application preferences. They '
              'apply after SAVE.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          OutlinedButton(
            key: const ValueKey('ai-configuration-cancel-button'),
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.cyanAccent,
              side: const BorderSide(color: Colors.cyanAccent),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CANCEL'),
          ),
          const SizedBox(width: 8),
          ElevatedButton(
            key: const ValueKey('ai-configuration-save-button'),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyan[800],
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: _save,
            child: const Text('SAVE'),
          ),
        ],
      ),
    );
  }
}
