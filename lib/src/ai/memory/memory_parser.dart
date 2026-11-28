import 'package:yaml/yaml.dart';

import 'memory_entry.dart';

/// Thrown when a memory file cannot be parsed or validated.
class MemoryFormatException implements Exception {
  MemoryFormatException(this.message);

  /// Human-readable reason for the failure.
  final String message;

  @override
  String toString() => message;
}

/// Parses and renders `MEMORY.md` files.
class MemoryParser {
  MemoryParser._();

  /// Maximum body length of one memory entry, in characters.
  static const int maxContentCharacters = 4 * 1024;

  /// Maximum title length, in characters.
  static const int maxTitleCharacters = 200;

  static final RegExp _idPattern = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

  /// Validates a memory entry folder name.
  static bool isValidId(String id) => _idPattern.hasMatch(id);

  /// Derives a stable folder id from [title].
  static String slugifyTitle(String title) {
    final slug = title
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    if (slug.isEmpty) return 'note';
    return slug.length <= 64 ? slug : slug.substring(0, 64);
  }

  /// Parses one memory file.
  ///
  /// [fallbackTimestamp] is used for entries without date frontmatter, usually
  /// the file modification time.
  static MemoryEntry parse({
    required String content,
    required String id,
    required String scope,
    DateTime? fallbackTimestamp,
  }) {
    if (!isValidId(id)) {
      throw MemoryFormatException('Invalid memory entry id "$id".');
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
        throw MemoryFormatException(
          'Missing closing "---" after the memory frontmatter.',
        );
      }
      try {
        final parsed = loadYaml(lines.sublist(1, end).join('\n'));
        if (parsed != null && parsed is! Map) {
          throw MemoryFormatException('The memory frontmatter must be a map.');
        }
        if (parsed is Map) frontMatter.addAll(parsed);
      } on YamlException catch (error) {
        throw MemoryFormatException('Invalid YAML frontmatter: $error');
      }
      bodyStart = end + 1;
    }

    final body = lines.sublist(bodyStart).join('\n').trim();
    if (body.isEmpty) {
      throw MemoryFormatException('The memory entry body is empty.');
    }
    if (body.length > maxContentCharacters) {
      throw MemoryFormatException(
        'The memory entry exceeds $maxContentCharacters characters.',
      );
    }

    final rawTitle = frontMatter['title'];
    final title = rawTitle is String && rawTitle.trim().isNotEmpty
        ? rawTitle.trim().replaceAll(RegExp(r'\s+'), ' ')
        : id;
    if (title.length > maxTitleCharacters) {
      throw MemoryFormatException(
        'The memory title exceeds $maxTitleCharacters characters.',
      );
    }

    return MemoryEntry(
      id: id,
      scope: scope,
      title: title,
      content: body,
      created: _parseDate(frontMatter['created']) ?? fallbackTimestamp,
      updated: _parseDate(frontMatter['updated']) ?? fallbackTimestamp,
    );
  }

  /// Renders a memory file with frontmatter and body.
  static String render({
    required String title,
    required String content,
    required DateTime created,
    required DateTime updated,
  }) {
    final buffer = StringBuffer()
      ..writeln('---')
      ..writeln('title: ${_yamlString(title)}')
      ..writeln('created: ${_yamlString(created.toUtc().toIso8601String())}')
      ..writeln('updated: ${_yamlString(updated.toUtc().toIso8601String())}')
      ..writeln('---')
      ..writeln()
      ..writeln(content.trim());
    return buffer.toString();
  }

  static DateTime? _parseDate(Object? value) {
    if (value is DateTime) return value;
    if (value is! String) return null;
    return DateTime.tryParse(value);
  }

  static String _yamlString(String value) {
    final escaped = value
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"')
        .replaceAll('\n', '\\n');
    return '"$escaped"';
  }
}
