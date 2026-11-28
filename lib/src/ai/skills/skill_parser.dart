import 'package:yaml/yaml.dart';

import 'skill.dart';

/// Thrown when a `SKILL.md` file cannot be parsed.
class SkillFormatException implements Exception {
  SkillFormatException(this.message);

  /// Human-readable reason for the failure.
  final String message;

  @override
  String toString() => message;
}

/// Parses one `SKILL.md` file into a [Skill].
class SkillParser {
  SkillParser._();

  /// Maximum length of a skill body, in characters.
  static const int maxBodyCharacters = 64 * 1024;

  /// Maximum length of the description shown in the skill catalog.
  static const int maxDescriptionCharacters = 500;

  static final RegExp _idPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

  /// Validates a folder-derived skill id.
  static bool isValidId(String id) => _idPattern.hasMatch(id);

  /// Parses [content] from a `SKILL.md` file.
  ///
  /// [id] is the folder name, [scope] is `global` or an agent key, and
  /// [location] describes where the file came from for diagnostics.
  static Skill parse({
    required String content,
    required String id,
    required String scope,
    required SkillSource source,
    required String location,
    Map<String, String> resources = const <String, String>{},
  }) {
    if (!isValidId(id)) {
      throw SkillFormatException(
        'Invalid skill folder name "$id". Use lower-case letters, digits, '
        'dots, dashes and underscores, starting with a letter or digit.',
      );
    }

    final normalized = content
        .replaceFirst(String.fromCharCode(0xFEFF), '')
        .replaceAll('\r\n', '\n');
    final lines = normalized.split('\n');
    final frontMatter = <dynamic, dynamic>{};

    var bodyStart = 0;
    if (lines.isNotEmpty && lines.first.trim() == '---') {
      var end = -1;
      for (var index = 1; index < lines.length; index++) {
        if (lines[index].trim() == '---') {
          end = index;
          break;
        }
      }
      if (end == -1) {
        throw SkillFormatException(
          'Missing closing "---" after the frontmatter.',
        );
      }
      final yamlText = lines.sublist(1, end).join('\n');
      try {
        final parsed = loadYaml(yamlText);
        if (parsed != null && parsed is! Map) {
          throw SkillFormatException('The frontmatter must be a YAML map.');
        }
        if (parsed is Map) frontMatter.addAll(parsed);
      } on YamlException catch (error) {
        throw SkillFormatException('Invalid YAML frontmatter: $error');
      }
      bodyStart = end + 1;
    }

    final body = lines.sublist(bodyStart).join('\n').trim();
    if (body.isEmpty) {
      throw SkillFormatException('The skill body is empty.');
    }
    if (body.length > maxBodyCharacters) {
      throw SkillFormatException(
        'The skill body exceeds $maxBodyCharacters characters.',
      );
    }

    final rawName = frontMatter['name'];
    final name = rawName is String && rawName.trim().isNotEmpty
        ? rawName.trim().replaceAll(RegExp(r'\s+'), ' ')
        : id;

    final rawDescription = frontMatter['description'];
    if (rawDescription is! String || rawDescription.trim().isEmpty) {
      throw SkillFormatException(
        'The frontmatter must contain a non-empty "description".',
      );
    }
    final description = rawDescription.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (description.length > maxDescriptionCharacters) {
      throw SkillFormatException(
        'The description exceeds $maxDescriptionCharacters characters.',
      );
    }

    final rawAllowedTools = frontMatter['allowed-tools'];
    final allowedTools = rawAllowedTools is List
        ? rawAllowedTools
              .whereType<String>()
              .map((value) => value.trim())
              .where((value) => value.isNotEmpty)
              .toList(growable: false)
        : const <String>[];

    return Skill(
      id: id,
      scope: scope,
      source: source,
      name: name,
      description: description,
      body: body,
      allowedTools: allowedTools,
      resources: Map.unmodifiable(resources),
      location: location,
    );
  }
}
