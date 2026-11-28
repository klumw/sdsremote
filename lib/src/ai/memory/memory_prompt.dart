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
      'relevant across sessions. Prefer the local scope; use the global scope '
      'only when the user asks for it or the information applies to every '
      'assistant.',
    )
    ..writeln(
      'After saving, tell the user what you stored and whether it is local or '
      'global memory. Use `memory_read` when the user asks to see the memory. '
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
