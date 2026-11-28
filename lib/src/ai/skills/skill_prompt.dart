import 'skill.dart';

/// Builds the compact skill catalog appended to an agent's system prompt.
///
/// Only the id, name and description are included. The full instructions are
/// loaded on demand through the `load_skill` tool.
String buildSkillCatalogText(List<Skill> skills) {
  if (skills.isEmpty) return '';
  final buffer = StringBuffer()
    ..writeln('## Agent skills')
    ..writeln(
      'The following skills contain detailed, task-specific instructions. '
      'When a request matches a skill, call the `load_skill` tool with the '
      'skill id before acting, and follow the returned instructions. Use '
      '`read_skill_resource` to read a file listed by the loaded skill.',
    )
    ..writeln();
  for (final skill in skills) {
    buffer.writeln('- `${skill.id}` (${skill.name}): ${skill.description}');
  }
  return buffer.toString().trimRight();
}
