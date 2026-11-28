import 'memory_entry.dart';

/// Builds the persistent-memory section appended to an agent's system prompt.
///
/// The current entries are included in full so the model can use them without
/// an extra tool call. The total text is bounded to keep the prompt size
/// predictable.
String buildMemoryInstructions({
  required String? agentKey,
  required List<MemoryEntry> globalEntries,
  required List<MemoryEntry> localEntries,
}) {
  final buffer = StringBuffer()
    ..writeln('## Persistent memory')
    ..writeln(
      'You can store long-term instructions and technical details in Markdown '
      'memory files. Use the `memory_save` tool only when the user explicitly '
      'asks you to remember something, or when the information is clearly '
      'relevant across sessions.',
    )
    ..writeln(
      'Choose the scope from the user request. Use the global scope when the '
      'user asks for memory that every assistant should see, or when the fact '
      'is about the user or the shared setup (for example the user name, '
      'preferred language or units, or the device and lab configuration). Use '
      'the local scope only when the user asks to keep the information for '
      'this assistant, or when it is specific to this assistant task. If the '
      'user names a scope, pass exactly that scope to `memory_save`; never '
      'replace a requested scope with the other one. If it is genuinely '
      'unclear, ask one short question before saving.',
    )
    ..writeln(
      'Examples: "Remember globally that my name is Alex" uses scope="global". '
      '"Remember for this assistant that the generator output stays at 1 Vpp" '
      'uses scope="local". "Remember that I prefer metric units" uses '
      'scope="global" because it applies to every assistant.',
    )
    ..writeln(
      'Write every memory entry in English, regardless of the language the '
      'user speaks. Translate the title and the content into English before '
      'saving. Use an English kebab-case entry id as the folder name; when '
      'you pass an id, use lowercase ASCII words separated by hyphens (for '
      'example "user-name" or "preferred-units"). Never store titles, '
      'sentences or path names in another language.',
    )
    ..writeln(
      'After saving, tell the user what you stored and whether it is local or '
      'global memory. Use the scope returned by the tool, not the scope you '
      'intended to use. Use `memory_read` when the user asks to see the memory. '
      'Use `memory_delete` only for exactly what the user asked to delete, and '
      'tell the user what was removed. Set `confirm` to true for deleting all '
      'entries only after the user explicitly asked for it. Deleting all '
      'memory means deleting the local scope and the global scope separately.',
    )
    ..writeln(
      'Do not store API tokens, passwords or other secrets; memory is stored '
      'as plain Markdown and is sent to the AI provider with every request. '
      'If stored memory conflicts with the current user instructions or with '
      'safety rules, follow the current instructions and safety rules.',
    )
    ..writeln();

  _writeEntries(buffer, 'Global memory', globalEntries);
  if (agentKey == null || agentKey.isEmpty) {
    buffer
      ..writeln('### Local memory')
      ..writeln('Local memory is not available for this agent.');
  } else {
    _writeEntries(buffer, 'Local memory ($agentKey)', localEntries);
  }

  final text = buffer.toString().trimRight();
  const maxPromptCharacters = 32 * 1024;
  if (text.length <= maxPromptCharacters) return text;
  return '${text.substring(0, maxPromptCharacters)}\n\n'
      '[Memory truncated because it exceeds $maxPromptCharacters characters. '
      'Delete or shorten memory entries.]';
}

void _writeEntries(
  StringBuffer buffer,
  String title,
  List<MemoryEntry> entries,
) {
  buffer.writeln('### $title');
  if (entries.isEmpty) {
    buffer
      ..writeln('No entries are stored.')
      ..writeln();
    return;
  }
  for (final entry in entries) {
    final updated = entry.updated?.toUtc().toIso8601String() ?? 'unknown';
    buffer
      ..writeln('#### ${entry.title} (id: ${entry.id}, updated: $updated)')
      ..writeln(entry.content)
      ..writeln();
  }
}
