import 'dart:convert';
import 'dart:io';

import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:flutter/foundation.dart';

import '../../app/app_paths.dart';
import '../../app/app_preferences.dart';
import '../../core/logger.dart';
import 'example_skill.dart';
import 'skill.dart';
import 'skill_prompt.dart';
import 'skill_registry.dart';
import 'skill_tools.dart';

/// Owns the loaded skills and the per-skill disabled state.
///
/// The controller implements [AgentSkillProvider], so the patched dartantic
/// [Agent] queries it for every request. Per-skill toggles take effect
/// immediately without recreating agents. The skill system itself is always
/// enabled.
class SkillsController extends ChangeNotifier implements AgentSkillProvider {
  SkillsController._();

  /// Shared instance used by the app.
  static final SkillsController instance = SkillsController._();

  /// Creates a controller with a prepared registry for widget tests.
  @visibleForTesting
  factory SkillsController.forTesting({SkillRegistry? registry}) {
    final controller = SkillsController._();
    controller._registry = registry ?? SkillRegistry.empty();
    controller._initialized = true;
    return controller;
  }

  static const String _disabledPreference = 'skills_disabled';

  SkillRegistry _registry = SkillRegistry.empty();
  Set<String> _disabledSkillKeys = <String>{};
  bool _initialized = false;
  String? _lastError;
  Future<void>? _initialization;
  final Map<String, List<Tool>> _toolCache = <String, List<Tool>>{};

  /// Whether [initialize] has completed.
  bool get initialized => _initialized;

  /// Last load error, if any.
  String? get lastError => _lastError;

  /// The loaded registry, including disabled skills.
  SkillRegistry get registry => _registry;

  /// Directory where users add their own skills.
  Directory get userSkillsDirectory => AppPaths.skillsDirectory;

  /// Loads preferences and skills and installs the provider.
  Future<void> initialize() => _initialization ??= _initialize();

  Future<void> _initialize() async {
    try {
      _disabledSkillKeys = _decodeDisabled(
        await AppPreferences.getString(_disabledPreference),
      );
    } catch (error) {
      _lastError = 'Skills preferences could not be loaded: $error';
    }

    await _ensureUserLayout();
    await _loadRegistry();
    Agent.skillProvider = this;
    _initialized = true;
    notifyListeners();
  }

  /// Reloads skills from the bundled assets and the user directory.
  Future<void> reload() async {
    await _loadRegistry();
    notifyListeners();
  }

  /// Enables or disables one skill.
  Future<void> setSkillEnabled(Skill skill, bool value) async {
    final changed = value
        ? _disabledSkillKeys.remove(skill.key)
        : _disabledSkillKeys.add(skill.key);
    if (!changed) return;
    _toolCache.clear();
    notifyListeners();
    final sorted = _disabledSkillKeys.toList()..sort();
    try {
      await AppPreferences.setString(_disabledPreference, jsonEncode(sorted));
    } catch (error) {
      await AppLogger(
        agentName: 'Skills',
        toolName: 'setSkillEnabled',
      ).error('Could not persist $_disabledPreference: $error');
    }
  }

  /// Whether [skill] is currently enabled.
  bool isSkillEnabled(Skill skill) => !_disabledSkillKeys.contains(skill.key);

  /// All skills of [scope], including disabled ones, for the settings dialog.
  List<Skill> skillsForScope(String scope) => _registry.skillsForScope(scope);

  /// All scopes that contain at least one skill, `global` first.
  List<String> get scopes => _registry.scopes;

  /// Resolves an enabled skill for [agentKey] and [id].
  Skill? resolveSkill(String? agentKey, String id) {
    for (final skill in _skillsForAgent(agentKey)) {
      if (skill.id == id) return skill;
    }
    return null;
  }

  /// Ids of all enabled skills available to [agentKey].
  List<String> availableSkillIds(String? agentKey) => _skillsForAgent(
    agentKey,
  ).map((skill) => skill.id).toList(growable: false);

  @override
  String buildCatalog(String? agentKey) =>
      buildSkillCatalogText(_skillsForAgent(agentKey));

  @override
  List<Tool> toolsFor(String? agentKey) {
    if (_skillsForAgent(agentKey).isEmpty) return const <Tool>[];
    final cacheKey = agentKey ?? '';
    return _toolCache.putIfAbsent(
      cacheKey,
      () => buildSkillTools(
        resolveSkill: resolveSkill,
        availableSkillIds: availableSkillIds,
        agentKey: agentKey,
      ),
    );
  }

  /// Opens the user skills directory in the system file manager.
  Future<void> openUserSkillsDirectory() async {
    final directory = userSkillsDirectory;
    try {
      await AppPaths.ensureDirectoryExists(directory);
      if (Platform.isLinux) {
        await Process.start('xdg-open', <String>[
          directory.path,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isWindows) {
        await Process.start('explorer', <String>[
          directory.path,
        ], mode: ProcessStartMode.detached);
      } else if (Platform.isMacOS) {
        await Process.start('open', <String>[
          directory.path,
        ], mode: ProcessStartMode.detached);
      }
    } catch (error) {
      await AppLogger(
        agentName: 'Skills',
        toolName: 'openDirectory',
      ).error('Could not open ${directory.path}: $error');
    }
  }

  List<Skill> _skillsForAgent(String? agentKey) {
    return _registry
        .skillsForAgent(agentKey)
        .where((skill) => !_disabledSkillKeys.contains(skill.key))
        .toList(growable: false);
  }

  Future<void> _loadRegistry() async {
    try {
      _registry = await SkillRegistry.load();
      _lastError = null;
      for (final warning in _registry.warnings) {
        await AppLogger(agentName: 'Skills', toolName: 'load').warning(warning);
      }
    } catch (error) {
      _registry = SkillRegistry.empty();
      _lastError = 'Skills could not be loaded: $error';
      await AppLogger(agentName: 'Skills', toolName: 'load').error(_lastError!);
    }
    _toolCache.clear();
  }

  Set<String> _decodeDisabled(String? stored) {
    if (stored == null || stored.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(stored);
      if (decoded is! List) return <String>{};
      return decoded.whereType<String>().toSet();
    } catch (_) {
      return <String>{};
    }
  }

  Future<void> _ensureUserLayout() async {
    try {
      final root = await AppPaths.ensureDirectoryExists(userSkillsDirectory);
      await AppPaths.ensureDirectoryExists(
        Directory('${root.path}${Platform.pathSeparator}$globalSkillScope'),
      );
      for (final agentKey in skillAgentKeys) {
        await AppPaths.ensureDirectoryExists(
          Directory('${root.path}${Platform.pathSeparator}$agentKey'),
        );
      }
      final readme = File('${root.path}${Platform.pathSeparator}README.md');
      if (!await readme.exists()) {
        await readme.writeAsString(_userSkillsReadme);
      }
      final createdExample = await ensureExampleUserSkill(root);
      if (createdExample) {
        await AppLogger(
          agentName: 'Skills',
          toolName: 'layout',
        ).debug('Created the example skill in ${userSkillsDirectory.path}.');
      }
    } catch (error) {
      await AppLogger(
        agentName: 'Skills',
        toolName: 'layout',
      ).error('Could not prepare the user skill directories: $error');
    }
  }

  static const String _userSkillsReadme = '''
# SDS-Remote AI skills

Each skill is a folder that contains a `SKILL.md` file:

```
skills/
  global/<skill-id>/SKILL.md          available to every agent
  waveform_agent/<skill-id>/SKILL.md  only for the Waveform Agent
  digital_agent/<skill-id>/SKILL.md   only for the Digital Agent
  ...
```

SDS-Remote creates the example skill in `frontend_agent/example-skill/`
automatically. You can edit, copy or replace it with your own instructions.

## SKILL.md format

```markdown
---
name: Human readable name
description: One sentence that tells the model when to use this skill.
allowed-tools:
  - optional_tool_name
---

Full instructions in Markdown. The body is loaded on demand through the
`load_skill` tool.
```

Additional text files in the skill folder are resources. Read them with the
`read_skill_resource` tool. Supported extensions: md, txt, json, yaml, yml,
csv, xml, ini, cfg and log.

Agent-specific skills use the agent key as the folder name. A user skill with
the same scope and id as a bundled skill replaces the bundled one.
''';
}
