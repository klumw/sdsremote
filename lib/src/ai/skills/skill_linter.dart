import 'package:yaml/yaml.dart';

import 'skill_parser.dart';

/// Severity of a `SKILL.md` lint issue.
enum SkillLintSeverity {
  /// The file cannot be saved with this content.
  error,

  /// The file can be saved, but the content is unusual or incomplete.
  warning,
}

/// One problem found in a `SKILL.md` file.
class SkillLintIssue {
  const SkillLintIssue(this.severity, this.message, {this.line});

  /// Whether the issue blocks saving.
  final SkillLintSeverity severity;

  /// English description shown in the editor.
  final String message;

  /// 1-based line number, or `null` when the issue concerns the whole file.
  final int? line;

  @override
  String toString() => '${severity.name}: $message';
}

/// Checks `SKILL.md` content and reports every problem it can find.
///
/// The checks mirror [SkillParser], which is the authority used when a skill
/// is saved: the linter reports all issues at once, while the parser throws on
/// the first one. A file without lint errors parses successfully.
class SkillLinter {
  SkillLinter._();

  /// Frontmatter keys the application evaluates.
  static const Set<String> knownFrontmatterKeys = <String>{
    'name',
    'description',
    'allowed-tools',
  };

  /// Lints [content] of the skill with the folder name [id].
  static List<SkillLintIssue> lint({
    required String content,
    required String id,
  }) {
    final issues = <SkillLintIssue>[];

    if (!SkillParser.isValidId(id)) {
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.error,
          'Invalid skill folder name "$id". Use lower-case letters, digits, '
          'dots, dashes and underscores.',
        ),
      );
    }

    final normalized = content
        .replaceFirst(String.fromCharCode(0xFEFF), '')
        .replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');

    if (lines.first.trim() != '---') {
      issues.add(
        const SkillLintIssue(
          SkillLintSeverity.error,
          'The file must start with a "---" frontmatter line.',
          line: 1,
        ),
      );
      return issues;
    }

    var closing = -1;
    for (var index = 1; index < lines.length; index++) {
      if (lines[index].trim() == '---') {
        closing = index;
        break;
      }
    }
    if (closing == -1) {
      issues.add(
        const SkillLintIssue(
          SkillLintSeverity.error,
          'The frontmatter is missing its closing "---" line.',
          line: 1,
        ),
      );
      return issues;
    }

    var frontMatter = <dynamic, dynamic>{};
    var yamlValid = true;
    final yamlText = lines.sublist(1, closing).join('\n');
    try {
      final parsed = loadYaml(yamlText);
      if (parsed != null && parsed is! Map) {
        yamlValid = false;
        issues.add(
          SkillLintIssue(
            SkillLintSeverity.error,
            'The frontmatter must be a YAML map.',
            line: 1,
          ),
        );
      } else if (parsed is Map) {
        frontMatter = parsed;
      }
    } on YamlException catch (error) {
      yamlValid = false;
      final span = error.span;
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.error,
          'Invalid YAML frontmatter: ${error.message}',
          line: span == null ? null : span.start.line + 2,
        ),
      );
    }
    if (!yamlValid) return issues;

    final rawDescription = frontMatter['description'];
    final descriptionLine = _keyLine(lines, closing, 'description');
    if (rawDescription is! String || rawDescription.trim().isEmpty) {
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.error,
          'The frontmatter must contain a non-empty "description".',
          line: descriptionLine ?? 1,
        ),
      );
    } else {
      final description = rawDescription.trim().replaceAll(RegExp(r'\s+'), ' ');
      if (description.length > SkillParser.maxDescriptionCharacters) {
        issues.add(
          SkillLintIssue(
            SkillLintSeverity.error,
            'The description exceeds '
            '${SkillParser.maxDescriptionCharacters} characters.',
            line: descriptionLine,
          ),
        );
      }
    }

    final rawName = frontMatter['name'];
    if (rawName == null) {
      issues.add(
        const SkillLintIssue(
          SkillLintSeverity.warning,
          'The frontmatter has no "name"; the skill id is shown instead.',
          line: 1,
        ),
      );
    } else if (rawName is! String || rawName.trim().isEmpty) {
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.warning,
          'The frontmatter "name" must be a non-empty text value.',
          line: _keyLine(lines, closing, 'name') ?? 1,
        ),
      );
    }

    final rawAllowedTools = frontMatter['allowed-tools'];
    if (rawAllowedTools != null) {
      final allowedToolsLine = _keyLine(lines, closing, 'allowed-tools');
      if (rawAllowedTools is! List) {
        issues.add(
          SkillLintIssue(
            SkillLintSeverity.warning,
            '"allowed-tools" must be a list of tool names.',
            line: allowedToolsLine,
          ),
        );
      } else if (rawAllowedTools.any(
        (value) => value is! String || value.trim().isEmpty,
      )) {
        issues.add(
          SkillLintIssue(
            SkillLintSeverity.warning,
            '"allowed-tools" must contain only non-empty tool names.',
            line: allowedToolsLine,
          ),
        );
      }
    }

    final unknownKeys = frontMatter.keys
        .where((key) => key is! String || !knownFrontmatterKeys.contains(key))
        .map((key) => key.toString())
        .toList(growable: false);
    if (unknownKeys.isNotEmpty) {
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.warning,
          'Unknown frontmatter '
          'key${unknownKeys.length == 1 ? '' : 's'}: '
          '${unknownKeys.join(', ')}.',
          line: 1,
        ),
      );
    }

    final body = lines.sublist(closing + 1).join('\n').trim();
    if (body.isEmpty) {
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.error,
          'The skill body is empty. Add the instructions below the '
          'frontmatter.',
          line: closing + 1,
        ),
      );
    } else if (body.length > SkillParser.maxBodyCharacters) {
      issues.add(
        SkillLintIssue(
          SkillLintSeverity.error,
          'The skill body exceeds '
          '${SkillParser.maxBodyCharacters} characters.',
          line: closing + 2,
        ),
      );
    }

    return issues;
  }

  /// 1-based file line of the frontmatter entry [key], or `null`.
  ///
  /// [closing] is the 0-based index of the closing `---` line.
  static int? _keyLine(List<String> lines, int closing, String key) {
    final pattern = RegExp('^\\s*${RegExp.escape(key)}\\s*:');
    for (var index = 1; index < closing; index++) {
      if (pattern.hasMatch(lines[index])) return index + 1;
    }
    return null;
  }
}
