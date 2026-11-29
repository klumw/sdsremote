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
      'memory files. Use the `memory_save` tool when the user explicitly asks '
      'you to remember something, or when the information is a durable fact '
      'about the user or the setup that applies to future sessions (for '
      'example the user name or a recurring basic device configuration).',
    )
    ..writeln(
      'Choose the scope before saving:\n'
      '- Use the global scope for general facts about the user and the shared '
      'setup: the user name, preferred language or units, and recurring basic '
      'device or lab configurations that apply to every assistant.\n'
      '- Always use the local scope for durable facts that belong to this '
      "assistant's workspace only, for example recurring waveform measurement "
      'settings, Digital Panel wiring or labels, or workflow conventions of '
      'this assistant. Never store workspace-specific facts globally.\n'
      'If the user names a scope, pass exactly that scope to `memory_save`; '
      'never replace a requested scope with the other one. Pass the scope '
      'explicitly and do not rely on the default, which is global and would '
      'be wrong for workspace-specific facts. If the scope is genuinely '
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
      'user speaks. Use an English lowercase kebab-case id as the folder name '
      '(for example "user-name" or "preferred-units"). Never store titles, '
      'sentences or path names in another language.',
    )
    ..writeln(
      'After saving, always tell the user what you stored and in which memory: '
      'summarize the title/content and name the scope as local or global. If '
      'you are an internal sub-agent that does not talk to the user, include '
      'the stored entry and its scope in your result or structured submission '
      'so the parent agent can tell the user. Use '
      'the scope returned by the tool, not the scope you intended to use. Use '
      '`memory_read` when the user asks to see the memory. Use `memory_delete` '
      'only for exactly what the user asked to delete, and tell the user what '
      'was removed and from which scope. Set `confirm` to true for deleting '
      'all entries only after the user explicitly asked for it. Deleting all '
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
