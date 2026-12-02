import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/skills/skill.dart';
import '../ai/skills/skill_parser.dart';
import '../ai/skills/skills_controller.dart';
import 'section_frame.dart';

/// Asks for the agent scope and the folder name of a new user skill.
///
/// Returns the prepared [Skill] when the user continues; the file itself is
/// created by the editor when the user saves. Returns `null` on cancel.
Future<Skill?> showNewUserSkillDialog(
  BuildContext context,
  SkillsController controller,
) {
  return showDialog<Skill?>(
    context: context,
    builder: (context) => NewUserSkillDialog(controller: controller),
  );
}

/// Collects the scope and the name of a new user skill.
class NewUserSkillDialog extends StatefulWidget {
  const NewUserSkillDialog({super.key, required this.controller});

  /// Controller that owns the user skills.
  final SkillsController controller;

  @override
  State<NewUserSkillDialog> createState() => _NewUserSkillDialogState();
}

class _NewUserSkillDialogState extends State<NewUserSkillDialog> {
  static const Color _panel = Color(0xFF1E1E1E);
  static const Color _surface = Color(0xFF252525);
  static const Color _line = Colors.white24;

  final TextEditingController _name = TextEditingController();
  String _scope = globalSkillScope;
  bool _continuing = false;
  String? _error;

  List<String> get _scopes => <String>[globalSkillScope, ...skillAgentKeys];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    final id = _name.text.trim();
    if (id.isEmpty) {
      setState(() => _error = 'Enter a skill name.');
      return;
    }
    if (!SkillParser.isValidId(id)) {
      setState(
        () => _error =
            'Use lower-case letters, digits, dots, dashes and underscores, '
            'starting with a letter or digit.',
      );
      return;
    }
    setState(() {
      _continuing = true;
      _error = null;
    });
    try {
      final exists = await widget.controller.userSkillExists(_scope, id);
      if (!mounted) return;
      if (exists) {
        setState(() {
          _continuing = false;
          _error =
              'A skill "$id" already exists for ${skillScopeLabel(_scope)}.';
        });
        return;
      }
      Navigator.of(context).pop(
        Skill(
          id: id,
          scope: _scope,
          source: SkillSource.user,
          name: id,
          description: '',
          body: '',
          location: widget.controller.userSkillFile(_scope, id).path,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _continuing = false;
        _error = 'The skill name could not be checked: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('new-user-skill-dialog'),
        width: 560,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(context),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _section('Agent', _buildScopeDropdown()),
                  const SizedBox(height: 16),
                  _section('Skill name', _buildNameField()),
                  const SizedBox(height: 6),
                  const Text(
                    'Lower-case letters, digits, dots, dashes and underscores.',
                    style: TextStyle(color: Colors.white54, fontSize: 11),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      _error!,
                      key: const ValueKey('new-skill-error'),
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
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
          const Icon(
            Icons.note_add_outlined,
            color: Colors.cyanAccent,
            size: 20,
          ),
          const SizedBox(width: 8),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'New user skill',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  'Choose an assistant and a folder name for the skill.',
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
              onPressed: _continuing ? null : () => Navigator.of(context).pop(),
              icon: const Icon(Icons.close, color: Colors.white70, size: 20),
              constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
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

  Widget _buildScopeDropdown() {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: _surface,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _line),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          key: const ValueKey('new-skill-scope'),
          value: _scope,
          isExpanded: true,
          dropdownColor: _surface,
          borderRadius: BorderRadius.circular(6),
          iconEnabledColor: Colors.cyanAccent,
          style: const TextStyle(color: Colors.white70, fontSize: 12),
          items: <DropdownMenuItem<String>>[
            for (final scope in _scopes)
              DropdownMenuItem<String>(
                value: scope,
                child: Text(
                  skillScopeLabel(scope),
                  key: ValueKey('new-skill-scope-$scope'),
                ),
              ),
          ],
          onChanged: _continuing
              ? null
              : (value) {
                  if (value == null) return;
                  setState(() => _scope = value);
                },
        ),
      ),
    );
  }

  Widget _buildNameField() {
    return TextField(
      key: const ValueKey('new-skill-name'),
      controller: _name,
      autofocus: true,
      enabled: !_continuing,
      onSubmitted: (_) => unawaited(_continue()),
      style: const TextStyle(color: Colors.white, fontSize: 13),
      cursorColor: Colors.cyanAccent,
      decoration: const InputDecoration(
        border: InputBorder.none,
        isDense: true,
        hintText: 'e.g. measurement-checklist',
        hintStyle: TextStyle(color: Colors.white24, fontSize: 13),
        contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 10),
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
              'The editor opens with a template; the skill is created when '
              'you save.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          _buildButton(
            key: const ValueKey('new-skill-cancel'),
            label: 'CANCEL',
            onPressed: _continuing ? null : () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 8),
          _buildButton(
            key: const ValueKey('new-skill-continue'),
            label: _continuing ? 'CHECKING' : 'CONTINUE',
            onPressed: _continuing ? null : () => unawaited(_continue()),
          ),
        ],
      ),
    );
  }

  Widget _buildButton({
    required Key key,
    required String label,
    required VoidCallback? onPressed,
  }) {
    return OutlinedButton(
      key: key,
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.cyanAccent,
        side: const BorderSide(color: Colors.cyanAccent),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
