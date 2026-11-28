import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:flutter/foundation.dart';

import '../../app/app_paths.dart';
import '../../core/logger.dart';
import '../skills/skill.dart';
import 'memory_entry.dart';
import 'memory_parser.dart';
import 'memory_prompt.dart';
import 'memory_store.dart';
import 'memory_tools.dart';

/// Operations used by the memory tools.
///
/// The controller implements this interface; tests can provide a light fake or
/// use [MemoryController.forTesting].
abstract class MemoryAccess {
  /// Saves or updates one entry in the `local` or `global` scope.
  Future<MemoryEntry> save({
    required String? agentKey,
    required String scope,
    required String title,
    required String content,
    String? id,
  });

  /// Reads entries from the `local`, `global` or `all` scope.
  Future<List<MemoryEntry>> read({
    required String? agentKey,
    required String scope,
  });

  /// Deletes one entry or every entry in the `local` or `global` scope.
  Future<List<String>> delete({
    required String? agentKey,
    required String scope,
    String? id,
    required bool all,
    required bool confirm,
  });
}

/// Owns persistent memory and exposes it to the dartantic agents.
class MemoryController implements AgentMemoryProvider, MemoryAccess {
  MemoryController._();

  /// Shared instance used by the app.
  static final MemoryController instance = MemoryController._();

  /// Creates a controller with a prepared store for tests.
  @visibleForTesting
  factory MemoryController.forTesting(MemoryStore store) {
    final controller = MemoryController._();
    controller._store = store;
    controller._initialized = true;
    return controller;
  }

  MemoryStore? _store;
  Map<String, List<MemoryEntry>> _entriesByScope =
      <String, List<MemoryEntry>>{};
  final Map<String, List<Tool>> _toolCache = <String, List<Tool>>{};
  bool _initialized = false;
  Future<void>? _initialization;

  /// Whether memory has been loaded successfully.
  bool get initialized => _initialized;

  /// Loads memory and installs the provider.
  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      final store = MemoryStore(AppPaths.memoryDirectory);
      final scopes = <String>[globalMemoryScope, ...skillAgentKeys];
      await store.ensureScopes(scopes);
      _store = store;
      _entriesByScope = await store.loadAll(scopes);
      Agent.memoryProvider = this;
      _initialized = true;
      final entries = _entriesByScope.values.fold<int>(
        0,
        (sum, list) => sum + list.length,
      );
      await AppLogger(
        agentName: 'Memory',
        toolName: 'startup',
      ).log('AI memory initialized: scopes=${scopes.length}, entries=$entries');
    } catch (error) {
      _initialized = false;
      await AppLogger(
        agentName: 'Memory',
        toolName: 'startup',
      ).error('AI memory initialization failed: $error');
      rethrow;
    }
  }

  @override
  String buildInstructions(String? agentKey) {
    if (!_initialized) return '';
    final global = _entriesByScope[globalMemoryScope] ?? const <MemoryEntry>[];
    final local = agentKey == null || agentKey.isEmpty
        ? const <MemoryEntry>[]
        : _entriesByScope[agentKey] ?? const <MemoryEntry>[];
    return buildMemoryInstructions(
      agentKey: agentKey,
      globalEntries: global,
      localEntries: local,
    );
  }

  @override
  List<Tool> toolsFor(String? agentKey) {
    if (!_initialized) return const <Tool>[];
    final cacheKey = agentKey ?? '';
    return _toolCache.putIfAbsent(
      cacheKey,
      () => buildMemoryTools(memory: this, agentKey: agentKey),
    );
  }

  @override
  Future<MemoryEntry> save({
    required String? agentKey,
    required String scope,
    required String title,
    required String content,
    String? id,
  }) async {
    final actualScope = _requireActualScope(scope, agentKey);
    final store = _requireStore();
    await AppLogger(agentName: 'Memory', toolName: 'memory_save').log(
      'Save request: agent=${agentKey ?? '-'}, requested=$scope, '
      'stored=$actualScope',
    );
    final entry = await store.save(
      scope: actualScope,
      title: title,
      content: content,
      id: id,
    );
    await _reloadScope(actualScope);
    await AppLogger(
      agentName: 'Memory',
      toolName: 'memory_save',
    ).log('Saved $actualScope/${entry.id} ("${entry.title}")');
    return entry;
  }

  @override
  Future<List<MemoryEntry>> read({
    required String? agentKey,
    required String scope,
  }) async {
    final store = _requireStore();
    final scopes = _readScopes(scope, agentKey);
    final result = <MemoryEntry>[];
    for (final actualScope in scopes) {
      final entries = await store.loadScope(actualScope);
      _entriesByScope[actualScope] = entries;
      result.addAll(entries);
    }
    return result;
  }

  @override
  Future<List<String>> delete({
    required String? agentKey,
    required String scope,
    String? id,
    required bool all,
    required bool confirm,
  }) async {
    final actualScope = _requireActualScope(scope, agentKey);
    if (all && !confirm) {
      throw MemoryFormatException(
        'Set confirm=true only after the user explicitly asked to delete all '
        'memory in this scope.',
      );
    }
    final store = _requireStore();
    final deleted = await store.delete(scope: actualScope, id: id, all: all);
    await _reloadScope(actualScope);
    await AppLogger(agentName: 'Memory', toolName: 'memory_delete').log(
      'Deleted ${deleted.length} entr${deleted.length == 1 ? 'y' : 'ies'} '
      'from $actualScope${deleted.isEmpty ? '' : ': ${deleted.join(', ')}'}',
    );
    return deleted;
  }

  MemoryStore _requireStore() {
    final store = _store;
    if (store == null) {
      throw MemoryFormatException('Persistent memory is not initialized.');
    }
    return store;
  }

  String _requireActualScope(String scope, String? agentKey) {
    if (scope == globalMemoryLabel) return globalMemoryScope;
    if (scope == localMemoryLabel) {
      if (agentKey == null || agentKey.isEmpty) {
        throw MemoryFormatException(
          'Local memory is not available for this agent.',
        );
      }
      return agentKey;
    }
    throw MemoryFormatException(
      'Unknown memory scope "$scope". Use "local" or "global".',
    );
  }

  List<String> _readScopes(String scope, String? agentKey) {
    if (scope == globalMemoryLabel) return <String>[globalMemoryScope];
    if (scope == allMemoryLabel) {
      return <String>[
        globalMemoryScope,
        if (agentKey != null && agentKey.isNotEmpty) agentKey,
      ];
    }
    return <String>[_requireActualScope(scope, agentKey)];
  }

  Future<void> _reloadScope(String scope) async {
    final store = _store;
    if (store == null) return;
    _entriesByScope[scope] = await store.loadScope(scope);
  }
}
