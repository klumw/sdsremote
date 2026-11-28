import 'dart:io';

import '../../core/logger.dart';
import 'memory_entry.dart';
import 'memory_parser.dart';

/// Stores persistent memory as `<root>/<scope>/<id>/MEMORY.md`.
class MemoryStore {
  MemoryStore(this.root);

  /// Root directory that contains the scope folders.
  final Directory root;

  /// File name inside every memory entry folder.
  static const String fileName = 'MEMORY.md';

  /// Maximum total characters of all entries in one scope.
  ///
  /// Memory is injected into every request, so the limit keeps the system
  /// prompt bounded. The limit counts titles and bodies.
  static const int maxScopeCharacters = 16 * 1024;

  static final RegExp _scopePattern = RegExp(r'^[a-z0-9][a-z0-9._-]{0,63}$');

  /// Creates the root and one folder per scope.
  Future<void> ensureScopes(Iterable<String> scopes) async {
    await root.create(recursive: true);
    for (final scope in scopes) {
      _validateScope(scope);
      await Directory(_scopePath(scope)).create(recursive: true);
    }
  }

  /// Loads every entry of [scopes].
  Future<Map<String, List<MemoryEntry>>> loadAll(
    Iterable<String> scopes,
  ) async {
    final result = <String, List<MemoryEntry>>{};
    for (final scope in scopes) {
      result[scope] = await loadScope(scope);
    }
    return result;
  }

  /// Loads all entries of one scope, newest first.
  Future<List<MemoryEntry>> loadScope(String scope) async {
    _validateScope(scope);
    final directory = Directory(_scopePath(scope));
    if (!await directory.exists()) return const <MemoryEntry>[];

    final entries = <MemoryEntry>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! Directory) continue;
      final id = _fileName(entity.path);
      if (!MemoryParser.isValidId(id)) continue;
      final file = File('${entity.path}${Platform.pathSeparator}$fileName');
      if (!await file.exists()) continue;
      try {
        final content = await file.readAsString();
        final stat = await file.stat();
        entries.add(
          MemoryParser.parse(
            content: content,
            id: id,
            scope: scope,
            fallbackTimestamp: stat.modified,
          ),
        );
      } catch (error) {
        await AppLogger(
          agentName: 'Memory',
          toolName: 'load',
        ).warning('Memory entry "$scope/$id" skipped: $error');
      }
    }

    entries.sort((a, b) {
      final aTime = a.updated;
      final bTime = b.updated;
      if (aTime == null && bTime == null) return a.title.compareTo(b.title);
      if (aTime == null) return 1;
      if (bTime == null) return -1;
      final byTime = bTime.compareTo(aTime);
      return byTime != 0 ? byTime : a.title.compareTo(b.title);
    });
    return entries;
  }

  /// Saves or updates one memory entry.
  ///
  /// [id] defaults to a slug derived from [title]. When the derived id already
  /// exists, its content is updated and its creation time is preserved.
  Future<MemoryEntry> save({
    required String scope,
    required String title,
    required String content,
    String? id,
    DateTime? now,
  }) async {
    _validateScope(scope);
    final normalizedTitle = title.trim().replaceAll(RegExp(r'\s+'), ' ');
    if (normalizedTitle.isEmpty) {
      throw MemoryFormatException('The memory title is empty.');
    }
    if (normalizedTitle.length > MemoryParser.maxTitleCharacters) {
      throw MemoryFormatException(
        'The memory title exceeds ${MemoryParser.maxTitleCharacters} '
        'characters.',
      );
    }
    final normalizedContent = content.trim();
    if (normalizedContent.isEmpty) {
      throw MemoryFormatException('The memory content is empty.');
    }
    if (normalizedContent.length > MemoryParser.maxContentCharacters) {
      throw MemoryFormatException(
        'The memory content exceeds '
        '${MemoryParser.maxContentCharacters} characters.',
      );
    }

    final entryId = id == null || id.trim().isEmpty
        ? MemoryParser.slugifyTitle(normalizedTitle)
        : id.trim();
    if (!MemoryParser.isValidId(entryId)) {
      throw MemoryFormatException('Invalid memory entry id "$entryId".');
    }

    final entries = await loadScope(scope);
    var created = now ?? DateTime.now().toUtc();
    var used = 0;
    for (final entry in entries) {
      if (entry.id == entryId) {
        created = entry.created ?? created;
        continue;
      }
      used += entry.title.length + entry.content.length + 64;
    }
    final added = normalizedTitle.length + normalizedContent.length + 64;
    if (used + added > maxScopeCharacters) {
      throw MemoryFormatException(
        'The "$scope" memory would exceed $maxScopeCharacters characters. '
        'Delete or shorten existing entries first.',
      );
    }

    final updated = now ?? DateTime.now().toUtc();
    final entryDir = Directory(_entryPath(scope, entryId));
    await entryDir.create(recursive: true);
    final file = File('${entryDir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsString(
      MemoryParser.render(
        title: normalizedTitle,
        content: normalizedContent,
        created: created,
        updated: updated,
      ),
    );

    return MemoryParser.parse(
      content: await file.readAsString(),
      id: entryId,
      scope: scope,
      fallbackTimestamp: updated,
    );
  }

  /// Deletes one entry or every entry of [scope].
  Future<List<String>> delete({
    required String scope,
    String? id,
    bool all = false,
  }) async {
    _validateScope(scope);
    if (all) {
      final entries = await loadScope(scope);
      final deleted = <String>[];
      for (final entry in entries) {
        await _deleteEntry(scope, entry.id);
        deleted.add(entry.id);
      }
      return deleted;
    }

    if (id == null || id.trim().isEmpty) {
      throw MemoryFormatException(
        'Provide an entry id or set all=true to delete the whole scope.',
      );
    }
    final entryId = id.trim();
    if (!MemoryParser.isValidId(entryId)) {
      throw MemoryFormatException('Invalid memory entry id "$entryId".');
    }
    final file = File(
      '${_entryPath(scope, entryId)}${Platform.pathSeparator}$fileName',
    );
    if (!await file.exists()) {
      throw MemoryFormatException(
        'Memory entry "$entryId" was not found in scope "$scope".',
      );
    }
    await _deleteEntry(scope, entryId);
    return <String>[entryId];
  }

  Future<void> _deleteEntry(String scope, String id) async {
    final entryDir = Directory(_entryPath(scope, id));
    final file = File('${entryDir.path}${Platform.pathSeparator}$fileName');
    if (await file.exists()) {
      await file.delete();
    }
    try {
      await entryDir.delete();
    } catch (_) {
      // The folder still contains unknown files; leave it in place.
    }
  }

  String _scopePath(String scope) =>
      '${root.path}${Platform.pathSeparator}$scope';

  String _entryPath(String scope, String id) =>
      '${_scopePath(scope)}${Platform.pathSeparator}$id';

  void _validateScope(String scope) {
    if (!_scopePattern.hasMatch(scope)) {
      throw MemoryFormatException('Invalid memory scope "$scope".');
    }
  }

  static String _fileName(String path) {
    final segments = path.split(RegExp(r'[\\/]'));
    return segments.isEmpty ? path : segments.last;
  }
}
