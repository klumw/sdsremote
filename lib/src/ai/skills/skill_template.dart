/// Builds the starting `SKILL.md` content for a new user skill.
///
/// The template shows the file structure: the YAML frontmatter with name,
/// description and an optional tool list, followed by the Markdown
/// instructions. [id] is the skill folder name.
String buildUserSkillTemplate({required String id}) {
  final name = _displayName(id);
  return '''
---
name: $name
description: One sentence that tells the AI assistant when to use this skill.
# allowed-tools:
#   - search_agent
---

# $name

Describe the task this skill supports and what a good answer looks like.

## When to use

- Use this skill when ...

## Instructions

1. First step ...
2. Second step ...

## Notes

- Replace these example lines with your own instructions.
''';
}

/// Turns a skill folder name into a readable name, `my-skill` -> `My Skill`.
String _displayName(String id) {
  return id
      .split(RegExp(r'[-_.]+'))
      .where((part) => part.isNotEmpty)
      .map(
        (part) =>
            '${part[0].toUpperCase()}${part.length == 1 ? '' : part.substring(1)}',
      )
      .join(' ');
}
