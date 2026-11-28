import 'dart:io';

/// Folder id of the example skill seeded into the user skills folder.
const String exampleUserSkillId = 'example-skill';

/// Skill scope of the example skill. It belongs to the AI Chat.
const String exampleUserSkillScope = 'frontend_agent';

/// Content of the example `SKILL.md` file.
///
/// The skill demonstrates the file format and a simple instruction style. It
/// is written to the user skills folder when that folder is prepared, and user
/// edits are never overwritten.
const String exampleUserSkillContent = '''
---
name: Example skill
description: Example of a custom skill for the AI Chat; summarizes the current oscilloscope setup and shows the file format.
allowed-tools:
  - scpi_instrument_agent
  - search_agent
---

# Example skill

This is an example skill. SDS-Remote created it automatically in your user
skills folder, and you can edit, copy or replace it with your own
instructions.

Use this skill when the user asks for a short summary of the current
oscilloscope setup.

1. Read the enabled channels plus the timebase, trigger and acquisition
   settings through `scpi_instrument_agent`.
2. Answer with a compact table that has the columns Setting, Channel 1 and
   Channel 2.
3. Include only settings that are active. Never invent values; when a query
   fails, say that the value could not be read.
4. Close with one sentence that names the next useful step for the current
   setup.

Keep the answer short. Adapt the table and the steps to your own preferences.
''';

/// Creates the example skill below [skillsRoot] when it is missing.
///
/// Returns `true` when the file was written and `false` when it already
/// existed. Existing files, including user edits, are never overwritten.
Future<bool> ensureExampleUserSkill(Directory skillsRoot) async {
  final separator = Platform.pathSeparator;
  final directory = Directory(
    '${skillsRoot.path}$separator$exampleUserSkillScope'
    '$separator$exampleUserSkillId',
  );
  final file = File('${directory.path}${separator}SKILL.md');
  if (await file.exists()) return false;
  await directory.create(recursive: true);
  await file.writeAsString(exampleUserSkillContent);
  return true;
}
