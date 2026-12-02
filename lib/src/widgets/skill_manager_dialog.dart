import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/skills/skill.dart';
import '../ai/skills/skill_template.dart';
import '../ai/skills/skills_controller.dart';
import 'new_user_skill_dialog.dart';
import 'section_frame.dart';
import 'skill_editor_dialog.dart';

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

/// Lets the user inspect and enable or disable the loaded AI skills.
///
/// The skill system itself is always enabled. The source filter narrows the
/// list to bundled skills, user skills or all skills; the scope filter narrows
/// it to one scope (global or a single agent); the switch on each row still
/// enables or disables that individual skill.
class SkillManagerDialog extends StatefulWidget {
  const SkillManagerDialog({super.key, required this.controller});

  /// Controller that owns the loaded skills.
  final SkillsController controller;

  @override
  State<SkillManagerDialog> createState() => _SkillManagerDialogState();
}

/// Source filter of the skill list.
enum _SkillSourceFilter { all, bundled, user }

class _SkillManagerDialogState extends State<SkillManagerDialog> {
  static const Color _panel = Color(0xFF1E1E1E);
  static const Color _surface = Color(0xFF252525);
  static const Color _line = Colors.white24;

  SkillsController get controller => widget.controller;

  _SkillSourceFilter _sourceFilter = _SkillSourceFilter.all;
  String? _scopeFilter;

  bool _matchesSource(Skill skill) {
    switch (_sourceFilter) {
      case _SkillSourceFilter.all:
        return true;
      case _SkillSourceFilter.bundled:
        return skill.source == SkillSource.bundled;
      case _SkillSourceFilter.user:
        return skill.source == SkillSource.user;
    }
  }

  bool _matchesFilter(Skill skill, String? scopeFilter) {
    if (!_matchesSource(skill)) return false;
    return scopeFilter == null || skill.scope == scopeFilter;
  }

  List<String> _scopesForSourceFilter() {
    return controller.scopes
        .where((scope) => controller.skillsForScope(scope).any(_matchesSource))
        .toList(growable: false);
  }

  Future<void> _createUserSkill() async {
    final skill = await showNewUserSkillDialog(context, controller);
    if (skill == null || !mounted) return;
    await showSkillEditorDialog(
      context,
      controller,
      skill,
      initialContent: buildUserSkillTemplate(id: skill.id),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('skill-manager-dialog'),
        width: 820,
        height: 640,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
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
        color: _surface,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(16),
          topRight: Radius.circular(16),
        ),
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
    final allSkills = controller.registry.allSkills;
    final scopes = _scopesForSourceFilter();
    final scopeFilter = scopes.contains(_scopeFilter) ? _scopeFilter : null;
    final visibleCount = allSkills
        .where((skill) => _matchesFilter(skill, scopeFilter))
        .length;
    final visibleScopes = scopes
        .where(
          (scope) => controller
              .skillsForScope(scope)
              .any((skill) => _matchesFilter(skill, scopeFilter)),
        )
        .toList(growable: false);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 0),
          child: _section(
            'Skills',
            Row(
              children: [
                const Icon(Icons.filter_list, color: Colors.white54, size: 16),
                const SizedBox(width: 6),
                const Text(
                  'Source',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
                const SizedBox(width: 6),
                Flexible(flex: 4, child: _buildSourceFilter()),
                const SizedBox(width: 12),
                const Text(
                  'Scope',
                  style: TextStyle(color: Colors.white60, fontSize: 11),
                ),
                const SizedBox(width: 6),
                Flexible(
                  flex: 6,
                  child: _buildScopeFilter(scopes, scopeFilter),
                ),
                const SizedBox(width: 8),
                Text(
                  '$visibleCount of ${allSkills.length}',
                  style: const TextStyle(color: Colors.white54, fontSize: 11),
                ),
                const Spacer(),
                _buildActionButton(
                  icon: Icons.add,
                  label: 'NEW USER SKILL',
                  onPressed: () => unawaited(_createUserSkill()),
                ),
                const SizedBox(width: 8),
                _buildActionButton(
                  icon: Icons.refresh,
                  label: 'RELOAD',
                  onPressed: () => unawaited(controller.reload()),
                ),
              ],
            ),
          ),
        ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _buildPathHint(),
                if (controller.lastError != null) ...[
                  const SizedBox(height: 10),
                  Text(
                    controller.lastError!,
                    style: const TextStyle(
                      color: Colors.redAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (controller.registry.warnings.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    '${controller.registry.warnings.length} skill folder(s) '
                    'were skipped. See the application log for details.',
                    style: const TextStyle(
                      color: Colors.orangeAccent,
                      fontSize: 12,
                    ),
                  ),
                ],
                if (allSkills.isEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'No skills found. Add a folder with a SKILL.md file below '
                    'the skills directory, then press RELOAD.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ] else if (visibleScopes.isEmpty) ...[
                  const SizedBox(height: 16),
                  const Text(
                    'No skills match the filter.',
                    style: TextStyle(color: Colors.white70, fontSize: 13),
                  ),
                ] else
                  for (final scope in visibleScopes) ...[
                    const SizedBox(height: 10),
                    _buildScopeSection(scope, scopeFilter),
                  ],
              ],
            ),
          ),
        ),
      ],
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

  Widget _buildSourceFilter() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<_SkillSourceFilter>(
          key: const ValueKey('skills-source-filter'),
          value: _sourceFilter,
          isExpanded: true,
          dropdownColor: _surface,
          borderRadius: BorderRadius.circular(6),
          iconEnabledColor: Colors.cyanAccent,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
          items: const [
            DropdownMenuItem<_SkillSourceFilter>(
              value: _SkillSourceFilter.all,
              child: Text(
                'All skills',
                key: ValueKey('skills-filter-all'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DropdownMenuItem<_SkillSourceFilter>(
              value: _SkillSourceFilter.bundled,
              child: Text(
                'Bundled',
                key: ValueKey('skills-filter-bundled'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            DropdownMenuItem<_SkillSourceFilter>(
              value: _SkillSourceFilter.user,
              child: Text(
                'User',
                key: ValueKey('skills-filter-user'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
          onChanged: (value) {
            if (value == null) return;
            setState(() {
              _sourceFilter = value;
              if (!_scopesForSourceFilter().contains(_scopeFilter)) {
                _scopeFilter = null;
              }
            });
          },
        ),
      ),
    );
  }

  Widget _buildScopeFilter(List<String> scopes, String? scopeFilter) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String?>(
          key: const ValueKey('skills-scope-filter'),
          value: scopeFilter,
          isExpanded: true,
          dropdownColor: _surface,
          borderRadius: BorderRadius.circular(6),
          iconEnabledColor: Colors.cyanAccent,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
          items: <DropdownMenuItem<String?>>[
            const DropdownMenuItem<String?>(
              value: null,
              child: Text(
                'All Skills',
                key: ValueKey('skills-scope-all'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            for (final scope in scopes)
              DropdownMenuItem<String?>(
                value: scope,
                child: Text(
                  skillScopeLabel(scope),
                  key: ValueKey('skills-scope-$scope'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (value) => setState(() => _scopeFilter = value),
        ),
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

  Widget _buildScopeSection(String scope, String? scopeFilter) {
    final skills = controller
        .skillsForScope(scope)
        .where((skill) => _matchesFilter(skill, scopeFilter))
        .toList(growable: false);
    return _section(
      skillScopeLabel(scope),
      Column(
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
            onChanged: (value) =>
                unawaited(controller.setSkillEnabled(skill, value)),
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
        if (skill.source == SkillSource.user) ...[
          const SizedBox(width: 8),
          _buildRowIconButton(
            key: ValueKey('skill-edit-${skill.key}'),
            tooltip: 'Edit skill',
            icon: Icons.edit_outlined,
            color: Colors.cyanAccent,
            onPressed: () =>
                unawaited(showSkillEditorDialog(context, controller, skill)),
          ),
          const SizedBox(width: 4),
          _buildRowIconButton(
            key: ValueKey('skill-delete-${skill.key}'),
            tooltip: 'Delete skill',
            icon: Icons.delete_outline,
            color: Colors.redAccent,
            onPressed: () =>
                unawaited(showDeleteSkillDialog(context, controller, skill)),
          ),
        ],
      ],
    );
  }

  Widget _buildRowIconButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required Color color,
    required VoidCallback onPressed,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _line),
      ),
      child: IconButton(
        key: key,
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 16, color: color),
        constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
        padding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
      ),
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
              'Skills are stored as <scope>/<skill-id>/SKILL.md. A user skill '
              'replaces a bundled skill with the same scope and id. Start a '
              'new chat after changing skills.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.cyanAccent,
              side: const BorderSide(color: Colors.cyanAccent),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('CLOSE'),
          ),
        ],
      ),
    );
  }
}
