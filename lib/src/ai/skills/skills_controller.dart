import 'dart:convert';
import 'dart:io';

import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:flutter/foundation.dart';

import '../../app/app_paths.dart';
import '../../app/app_preferences.dart';
import '../../core/logger.dart';
import 'example_skill.dart';
import 'skill.dart';
import 'skill_parser.dart';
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
  ///
  /// [userSkillsDirectory] overrides the user skills root so tests can use a
  /// temporary directory instead of the application data folder.
  @visibleForTesting
  factory SkillsController.forTesting({
    SkillRegistry? registry,
    Directory? userSkillsDirectory,
  }) {
    final controller = SkillsController._();
    controller._registry = registry ?? SkillRegistry.empty();
    controller._userSkillsDirectoryOverride = userSkillsDirectory;
    controller._initialized = true;
    return controller;
  }

  static const String _disabledPreference = 'skills_disabled';

  SkillRegistry _registry = SkillRegistry.empty();
  Set<String> _disabledSkillKeys = <String>{};
  Directory? _userSkillsDirectoryOverride;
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
  Directory get userSkillsDirectory =>
      _userSkillsDirectoryOverride ?? AppPaths.skillsDirectory;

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
    // Keep the skill tools registered even when no skill is currently enabled
    // for the agent. Removing them would change the tool definitions at the
    // start of the prompt cache prefix and invalidate the cached system
    // prompt for the whole agent session.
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

  /// Reads the raw `SKILL.md` content of a user skill.
  Future<String> readUserSkillContent(Skill skill) =>
      _userSkillFile(skill).readAsString();

  /// Validates and saves [content] as the `SKILL.md` of a user skill.
  ///
  /// Throws a [SkillFormatException] when [content] does not form a valid
  /// skill, and a [StateError] when [skill] is not a user skill inside the
  /// user skills directory. The registry is reloaded after a successful save.
  Future<void> saveUserSkill(Skill skill, String content) async {
    final file = _userSkillFile(skill);
    SkillParser.parse(
      content: content,
      id: skill.id,
      scope: skill.scope,
      source: SkillSource.user,
      location: file.path,
    );
    await file.writeAsString(content, flush: true);
    await reload();
  }

  /// Validates [content] and creates a new user skill folder with it.
  ///
  /// Throws a [SkillFormatException] when [content] does not form a valid
  /// skill and a [StateError] when [skill] is not a user skill, is outside the
  /// user skills directory or already exists. The registry is reloaded after a
  /// successful save.
  Future<void> createUserSkill(Skill skill, String content) async {
    final file = _userSkillFile(skill);
    final directory = file.parent;
    if (await directory.exists()) {
      throw StateError('User skill "${skill.key}" already exists.');
    }
    SkillParser.parse(
      content: content,
      id: skill.id,
      scope: skill.scope,
      source: SkillSource.user,
      location: file.path,
    );
    await directory.create(recursive: true);
    await file.writeAsString(content, flush: true);
    await reload();
  }

  /// Deletes the folder of a user skill and reloads the registry.
  ///
  /// The folder contains `SKILL.md` and the skill resources. Throws a
  /// [StateError] when [skill] is not a user skill inside the user skills
  /// directory.
  Future<void> deleteUserSkill(Skill skill) async {
    final directory = _userSkillFile(skill).parent;
    if (await directory.exists()) {
      await directory.delete(recursive: true);
    }
    await reload();
  }

  /// Path of `<user skills>/<scope>/<id>/SKILL.md`.
  File userSkillFile(String scope, String id) => File(
    '${_userSkillDirectory(scope, id).path}${Platform.pathSeparator}SKILL.md',
  );

  /// Whether a user skill folder exists for [scope] and [id].
  Future<bool> userSkillExists(String scope, String id) =>
      _userSkillDirectory(scope, id).exists();

  Directory _userSkillDirectory(String scope, String id) => Directory(
    '${userSkillsDirectory.absolute.path}${Platform.pathSeparator}$scope'
    '${Platform.pathSeparator}$id',
  );

  File _userSkillFile(Skill skill) {
    if (skill.source != SkillSource.user) {
      throw StateError('Skill "${skill.key}" is not a user skill.');
    }
    final expected = userSkillFile(skill.scope, skill.id);
    if (File(skill.location).absolute.path != expected.absolute.path) {
      throw StateError(
        'Skill "${skill.key}" is outside the user skills directory.',
      );
    }
    return expected;
  }

  List<Skill> _skillsForAgent(String? agentKey) {
    return _registry
        .skillsForAgent(agentKey)
        .where((skill) => !_disabledSkillKeys.contains(skill.key))
        .toList(growable: false);
  }

  Future<void> _loadRegistry() async {
    try {
      _registry = await SkillRegistry.load(
        userSkillsDirectory: userSkillsDirectory,
      );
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
  digital_agent/<skill-id>/SKILL.md   only for the Digital Signal Agent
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
