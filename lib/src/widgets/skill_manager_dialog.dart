import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/skills/skill.dart';
import '../ai/skills/skills_controller.dart';
import 'section_frame.dart';

/// Opens the skill manager dialog.
Future<void> showSkillManagerDialog(
  BuildContext context,
  SkillsController controller,
) {
  return showDialog<void>(
    context: context,
    builder: (context) => SkillManagerDialog(controller: controller),
  );
}

/// Lets the user enable filesystem-backed AI skills and inspect their scopes.
class SkillManagerDialog extends StatelessWidget {
  const SkillManagerDialog({super.key, required this.controller});

  /// Controller that owns the loaded skills.
  final SkillsController controller;

  static const Color _panel = Color(0xFF172A45);
  static const Color _surface = Color(0xFF0E1E35);
  static const Color _line = Color(0xFF475569);

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        width: 820,
        height: 640,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: _line),
        ),
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(
              child: AnimatedBuilder(
                animation: controller,
                builder: (context, _) => _buildBody(context),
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
        border: Border(bottom: BorderSide(color: _line)),
      ),
      child: Row(
        children: [
          const Icon(Icons.psychology, color: Colors.cyanAccent, size: 20),
          const SizedBox(width: 8),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI Skills',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Task instructions loaded on demand by the AI assistants',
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

  Widget _buildBody(BuildContext context) {
    final scopes = controller.scopes;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SectionFrame(
            title: 'Skills',
            child: Row(
              children: [
                Transform.scale(
                  scale: 0.7,
                  child: Switch(
                    key: const ValueKey('skills-enabled-switch'),
                    value: controller.enabled,
                    activeThumbColor: Colors.cyanAccent,
                    onChanged: (value) =>
                        unawaited(controller.setEnabled(value)),
                  ),
                ),
                const SizedBox(width: 4),
                const Expanded(
                  child: Text(
                    'Enable AI skills',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ),
                _buildActionButton(
                  icon: Icons.refresh,
                  label: 'RELOAD',
                  onPressed: () => unawaited(controller.reload()),
                ),
                const SizedBox(width: 8),
                _buildActionButton(
                  icon: Icons.folder_open,
                  label: 'OPEN FOLDER',
                  onPressed: () =>
                      unawaited(controller.openUserSkillsDirectory()),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          _buildPathHint(),
          if (controller.lastError != null) ...[
            const SizedBox(height: 10),
            Text(
              controller.lastError!,
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
          if (controller.registry.warnings.isNotEmpty) ...[
            const SizedBox(height: 10),
            Text(
              '${controller.registry.warnings.length} skill folder(s) were '
              'skipped. See the application log for details.',
              style: const TextStyle(color: Colors.orangeAccent, fontSize: 12),
            ),
          ],
          if (scopes.isEmpty) ...[
            const SizedBox(height: 16),
            const Text(
              'No skills found. Add a folder with a SKILL.md file below the '
              'skills directory, then press RELOAD.',
              style: TextStyle(color: Colors.white70, fontSize: 13),
            ),
          ] else
            for (final scope in scopes) ...[
              const SizedBox(height: 10),
              _buildScopeSection(scope),
            ],
        ],
      ),
    );
  }

  Widget _buildPathHint() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'User skills directory',
          style: TextStyle(color: Colors.white60, fontSize: 11),
        ),
        const SizedBox(height: 2),
        SelectableText(
          controller.userSkillsDirectory.path,
          style: const TextStyle(color: Colors.white70, fontSize: 11),
        ),
      ],
    );
  }

  Widget _buildScopeSection(String scope) {
    final skills = controller.skillsForScope(scope);
    return SectionFrame(
      title: _scopeLabel(scope),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var index = 0; index < skills.length; index++) ...[
            if (index > 0) const Divider(color: _line, height: 12),
            _buildSkillRow(skills[index]),
          ],
        ],
      ),
    );
  }

  Widget _buildSkillRow(Skill skill) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Transform.scale(
          scale: 0.7,
          child: Switch(
            key: ValueKey<String>('skill-switch-${skill.key}'),
            value: controller.isSkillEnabled(skill),
            activeThumbColor: Colors.cyanAccent,
            onChanged: controller.enabled
                ? (value) => unawaited(controller.setSkillEnabled(skill, value))
                : null,
          ),
        ),
        const SizedBox(width: 4),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      skill.name,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _buildBadge(skill.id, Colors.cyanAccent),
                  const SizedBox(width: 4),
                  _buildBadge(skill.sourceLabel, Colors.white54),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                skill.description,
                style: const TextStyle(color: Colors.white70, fontSize: 12),
              ),
              if (skill.resources.isNotEmpty)
                Text(
                  '${skill.resources.length} resource'
                  '${skill.resources.length == 1 ? '' : 's'}',
                  style: const TextStyle(color: Colors.white38, fontSize: 11),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildBadge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 180),
        child: Text(
          text,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(color: color, fontSize: 10),
        ),
      ),
    );
  }

  Widget _buildActionButton({
    required IconData icon,
    required String label,
    required VoidCallback onPressed,
  }) {
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.cyanAccent,
        backgroundColor: _surface,
        side: const BorderSide(color: _line),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6)),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
              'Skills are stored as <scope>/<skill-id>/SKILL.md. A user skill '
              'replaces a bundled skill with the same scope and id. Start a '
              'new chat after changing skills.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.cyanAccent,
              backgroundColor: _surface,
              side: const BorderSide(color: _line),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(6),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
  }

  String _scopeLabel(String scope) {
    if (scope == globalSkillScope) return 'Global';
    return scope
        .split('_')
        .map(
          (part) => part.isEmpty
              ? part
              : '${part[0].toUpperCase()}${part.substring(1)}',
        )
        .join(' ');
  }
}
