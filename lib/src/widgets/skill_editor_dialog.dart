import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/skills/skill.dart';
import '../ai/skills/skill_linter.dart';
import '../ai/skills/skill_parser.dart';
import '../ai/skills/skills_controller.dart';
import 'section_frame.dart';

/// Opens the editor for the `SKILL.md` file of a user skill.
///
/// [initialContent] creates the skill on save instead of editing an existing
/// file; pass the template of a new user skill there.
Future<void> showSkillEditorDialog(
  BuildContext context,
  SkillsController controller,
  Skill skill, {
  String? initialContent,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => SkillEditorDialog(
      controller: controller,
      skill: skill,
      initialContent: initialContent,
    ),
  );
}

/// Opens the delete confirmation for a user skill.
Future<void> showDeleteSkillDialog(
  BuildContext context,
  SkillsController controller,
  Skill skill,
) {
  return showDialog<void>(
    context: context,
    builder: (context) =>
        DeleteSkillDialog(controller: controller, skill: skill),
  );
}

/// Lets the user edit the raw `SKILL.md` content of a user skill.
///
/// The file is read when the dialog opens. Saving validates the frontmatter
/// and the body with [SkillParser], writes the file and reloads the registry,
/// so the skill list picks up the change immediately.
class SkillEditorDialog extends StatefulWidget {
  const SkillEditorDialog({
    super.key,
    required this.controller,
    required this.skill,
    this.initialContent,
  });

  /// Controller that owns the user skill.
  final SkillsController controller;

  /// The user skill being edited.
  final Skill skill;

  /// Template shown instead of a file read when a new skill is created.
  ///
  /// When set, the skill does not exist yet and is written on save.
  final String? initialContent;

  @override
  State<SkillEditorDialog> createState() => _SkillEditorDialogState();
}

class _SkillEditorDialogState extends State<SkillEditorDialog> {
  static const Color _panel = Color(0xFF1E1E1E);
  static const Color _surface = Color(0xFF252525);
  static const Color _line = Colors.white24;

  TextEditingController? _content;
  List<SkillLintIssue> _issues = const <SkillLintIssue>[];
  bool _loading = true;
  bool _saving = false;
  String? _readError;
  String? _saveError;

  bool get _hasLintErrors =>
      _issues.any((issue) => issue.severity == SkillLintSeverity.error);

  bool get _isNew => widget.initialContent != null;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialContent;
    if (initial != null) {
      _content = TextEditingController(text: initial);
      _issues = SkillLinter.lint(content: initial, id: widget.skill.id);
      _loading = false;
    } else {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _content?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final text = await widget.controller.readUserSkillContent(widget.skill);
      if (!mounted) return;
      setState(() {
        _content = TextEditingController(text: text);
        _issues = SkillLinter.lint(content: text, id: widget.skill.id);
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _readError = 'The SKILL.md file could not be read: $error';
      });
    }
  }

  void _onContentChanged(String text) {
    setState(() {
      _issues = SkillLinter.lint(content: text, id: widget.skill.id);
      _saveError = null;
    });
  }

  Future<void> _save() async {
    final content = _content?.text ?? '';
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      if (_isNew) {
        await widget.controller.createUserSkill(widget.skill, content);
      } else {
        await widget.controller.saveUserSkill(widget.skill, content);
      }
      if (!mounted) return;
      Navigator.of(context).pop();
    } on SkillFormatException catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'SKILL.md is not valid: ${error.message}';
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = 'The skill could not be saved: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('skill-editor-dialog'),
        width: 860,
        height: 680,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
        ),
        child: Column(
          children: [
            _buildHeader(context),
            Expanded(child: _buildBody(context)),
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
          const Icon(Icons.edit_outlined, color: Colors.cyanAccent, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Edit skill',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                Text(
                  widget.skill.key,
                  style: const TextStyle(color: Colors.white60, fontSize: 12),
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
              onPressed: _saving ? null : () => Navigator.of(context).pop(),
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
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.cyanAccent),
      );
    }
    if (_readError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          _readError!,
          key: const ValueKey('skill-editor-error'),
          style: const TextStyle(color: Colors.redAccent, fontSize: 12),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: SectionFrame(
              title: 'SKILL.md',
              surfaceColor: _surface,
              borderColor: _line,
              titleColor: Colors.cyanAccent,
              child: SizedBox.expand(
                child: TextField(
                  key: const ValueKey('skill-editor-field'),
                  controller: _content,
                  expands: true,
                  maxLines: null,
                  minLines: null,
                  enabled: !_saving,
                  onChanged: _onContentChanged,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontFamily: 'monospace',
                    height: 1.4,
                  ),
                  cursorColor: Colors.cyanAccent,
                  decoration: const InputDecoration(
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          _buildLintPanel(),
          if (_saveError != null) ...[
            const SizedBox(height: 8),
            Text(
              _saveError!,
              key: const ValueKey('skill-editor-error'),
              style: const TextStyle(color: Colors.redAccent, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLintPanel() {
    return Container(
      key: const ValueKey('skill-editor-lint'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: _panel,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: _line),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 84),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_issues.isEmpty)
                const Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline,
                      color: Colors.greenAccent,
                      size: 14,
                    ),
                    SizedBox(width: 6),
                    Text(
                      'No problems found.',
                      style: TextStyle(color: Colors.greenAccent, fontSize: 11),
                    ),
                  ],
                )
              else
                for (final issue in _issues)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(
                          issue.severity == SkillLintSeverity.error
                              ? Icons.error_outline
                              : Icons.warning_amber_outlined,
                          color: issue.severity == SkillLintSeverity.error
                              ? Colors.redAccent
                              : Colors.orangeAccent,
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            issue.line == null
                                ? issue.message
                                : 'Line ${issue.line}: ${issue.message}',
                            style: TextStyle(
                              color: issue.severity == SkillLintSeverity.error
                                  ? Colors.redAccent
                                  : Colors.orangeAccent,
                              fontSize: 11,
                            ),
                          ),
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
              'YAML frontmatter with name and description, then the Markdown '
              'instructions. SAVE stays disabled while the checker reports '
              'errors.',
              style: TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ),
          _DialogActionButton(
            key: const ValueKey('skill-editor-cancel'),
            label: 'CANCEL',
            onPressed: _saving ? null : () => Navigator.of(context).pop(),
          ),
          const SizedBox(width: 8),
          _DialogActionButton(
            key: const ValueKey('skill-editor-save'),
            label: _saving ? 'SAVING' : 'SAVE',
            onPressed: _saving || _content == null || _hasLintErrors
                ? null
                : () => unawaited(_save()),
          ),
        ],
      ),
    );
  }
}

/// Asks whether the folder of a user skill should be deleted.
class DeleteSkillDialog extends StatefulWidget {
  const DeleteSkillDialog({
    super.key,
    required this.controller,
    required this.skill,
  });

  /// Controller that owns the user skill.
  final SkillsController controller;

  /// The user skill being deleted.
  final Skill skill;

  @override
  State<DeleteSkillDialog> createState() => _DeleteSkillDialogState();
}

class _DeleteSkillDialogState extends State<DeleteSkillDialog> {
  static const Color _panel = Color(0xFF1E1E1E);
  static const Color _surface = Color(0xFF252525);
  static const Color _line = Colors.white24;

  bool _deleting = false;
  String? _error;

  Future<void> _delete() async {
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await widget.controller.deleteUserSkill(widget.skill);
      if (!mounted) return;
      Navigator.of(context).pop();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _deleting = false;
        _error = 'The skill could not be deleted: $error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.all(24),
      child: Container(
        key: const ValueKey('skill-delete-dialog'),
        width: 480,
        decoration: BoxDecoration(
          color: _panel,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Colors.cyanAccent, width: 1.5),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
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
                    Icons.delete_outline,
                    color: Colors.redAccent,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Delete skill',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Delete "${widget.skill.name}" '
                    '(${widget.skill.key})?',
                    style: const TextStyle(color: Colors.white, fontSize: 13),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'The skill folder with SKILL.md and its resources is '
                    'removed from the user skills directory. This cannot be '
                    'undone.',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      key: const ValueKey('skill-delete-error'),
                      style: const TextStyle(
                        color: Colors.redAccent,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: _line)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _DialogActionButton(
                    key: const ValueKey('skill-delete-cancel'),
                    label: 'CANCEL',
                    onPressed: _deleting
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                  const SizedBox(width: 8),
                  _DialogActionButton(
                    key: const ValueKey('skill-delete-confirm'),
                    label: _deleting ? 'DELETING' : 'DELETE',
                    color: Colors.redAccent,
                    onPressed: _deleting ? null : () => unawaited(_delete()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Rounded dialog action button shared by the skill dialogs.
class _DialogActionButton extends StatelessWidget {
  const _DialogActionButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.color = Colors.cyanAccent,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        textStyle: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11),
      ),
      onPressed: onPressed,
      child: Text(label),
    );
  }
}
