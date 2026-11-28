/// Folder that contains memory available to every agent.
const String globalMemoryScope = 'global';

/// Tool argument that selects the current agent's memory.
const String localMemoryLabel = 'local';

/// Tool argument that selects the global memory.
const String globalMemoryLabel = 'global';

/// Tool argument that selects all memory visible to the agent.
const String allMemoryLabel = 'all';

/// One persistent memory entry loaded from `memory/<scope>/<id>/MEMORY.md`.
class MemoryEntry {
  const MemoryEntry({
    required this.id,
    required this.scope,
    required this.title,
    required this.content,
    this.created,
    this.updated,
  });

  /// Folder name of the entry, unique within [scope].
  final String id;

  /// Actual scope key: `global` or an agent key such as `waveform_agent`.
  final String scope;

  /// Display title from the frontmatter, or [id] when it is omitted.
  final String title;

  /// Markdown body without the frontmatter.
  final String content;

  /// Creation timestamp from the frontmatter, when available.
  final DateTime? created;

  /// Last-update timestamp from the frontmatter, when available.
  final DateTime? updated;

  /// Unique key across scopes.
  String get key => '$scope/$id';

  /// Whether the entry belongs to every agent.
  bool get isGlobal => scope == globalMemoryScope;

  /// Label used in tool results.
  String get scopeLabel => isGlobal ? globalMemoryLabel : localMemoryLabel;
}
