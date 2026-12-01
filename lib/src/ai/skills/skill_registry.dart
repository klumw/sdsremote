import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../../app/app_paths.dart';
import 'skill.dart';
import 'skill_parser.dart';

/// Loads bundled and user skills from folder structures.
///
/// Bundled skills live under `assets/skills/<scope>/<id>/SKILL.md`; user
/// skills live under `<app data>/skills/<scope>/<id>/SKILL.md`. A user skill
/// with the same scope and id replaces the bundled one.
class SkillRegistry {
  SkillRegistry._(this._skillsByScope, this.warnings);

  /// Skills grouped by scope (`global` or an agent key).
  final Map<String, List<Skill>> _skillsByScope;

  /// Non-fatal problems found while loading.
  final List<String> warnings;

  static const String _assetPrefix = 'assets/skills/';
  static const int _maxResourceBytes = 64 * 1024;

  static const Set<String> _textResourceExtensions = <String>{
    'md',
    'txt',
    'json',
    'yaml',
    'yml',
    'csv',
    'xml',
    'ini',
    'cfg',
    'log',
  };

  /// Creates an empty registry.
  static SkillRegistry empty() => SkillRegistry._(const {}, const []);

  /// Creates a registry from already parsed skills (used by tests).
  factory SkillRegistry.fromSkills(Iterable<Skill> skills) {
    final grouped = <String, List<Skill>>{};
    for (final skill in skills) {
      grouped.putIfAbsent(skill.scope, () => <Skill>[]).add(skill);
    }
    for (final list in grouped.values) {
      list.sort((a, b) => a.id.compareTo(b.id));
    }
    return SkillRegistry._(grouped, const []);
  }

  /// All scope keys that currently contain at least one skill.
  List<String> get scopes {
    final result = _skillsByScope.keys.toList()..sort();
    // Keep `global` first for display.
    result.sort((a, b) {
      if (a == globalSkillScope) return -1;
      if (b == globalSkillScope) return 1;
      return a.compareTo(b);
    });
    return result;
  }

  /// Skills in [scope], sorted by id.
  List<Skill> skillsForScope(String scope) =>
      _skillsByScope[scope] ?? const <Skill>[];

  /// Every loaded skill, sorted by scope and id.
  List<Skill> get allSkills {
    final result = <Skill>[
      for (final scope in scopes) ...skillsForScope(scope),
    ];
    return result;
  }

  /// Finds a skill by [scope] and [id].
  Skill? find(String scope, String id) {
    for (final skill in skillsForScope(scope)) {
      if (skill.id == id) return skill;
    }
    return null;
  }

  /// Skills visible to [agentKey]: global skills plus agent-specific ones.
  ///
  /// An agent-specific skill with the same id as a global skill shadows it.
  List<Skill> skillsForAgent(String? agentKey) {
    final merged = <String, Skill>{};
    for (final skill in skillsForScope(globalSkillScope)) {
      merged[skill.id] = skill;
    }
    if (agentKey != null && agentKey.isNotEmpty) {
      for (final skill in skillsForScope(agentKey)) {
        merged[skill.id] = skill;
      }
    }
    final result = merged.values.toList()..sort((a, b) => a.id.compareTo(b.id));
    return result;
  }

  /// Loads bundled and user skills.
  ///
  /// [userSkillsDirectory] overrides the user skills root, which lets tests
  /// load user skills from a temporary directory.
  static Future<SkillRegistry> load({Directory? userSkillsDirectory}) async {
    final warnings = <String>[];
    final merged = <String, Map<String, Skill>>{};

    await _loadBundled(merged, warnings);
    await _loadUser(
      userSkillsDirectory ?? AppPaths.skillsDirectory,
      merged,
      warnings,
    );

    final byScope = <String, List<Skill>>{};
    for (final entry in merged.entries) {
      final skills = entry.value.values.toList()
        ..sort((a, b) => a.id.compareTo(b.id));
      byScope[entry.key] = List<Skill>.unmodifiable(skills);
    }
    return SkillRegistry._(
      Map<String, List<Skill>>.unmodifiable(byScope),
      List<String>.unmodifiable(warnings),
    );
  }

  static void _put(Map<String, Map<String, Skill>> merged, Skill skill) {
    merged.putIfAbsent(skill.scope, () => <String, Skill>{})[skill.id] = skill;
  }

  static Future<void> _loadBundled(
    Map<String, Map<String, Skill>> merged,
    List<String> warnings,
  ) async {
    AssetManifest manifest;
    try {
      manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    } catch (error) {
      warnings.add('Bundled skills unavailable: $error');
      return;
    }

    final assets = manifest
        .listAssets()
        .where((path) => path.startsWith(_assetPrefix))
        .toList(growable: false);

    for (final skillFile in assets.where(
      (path) => path.endsWith('/SKILL.md'),
    )) {
      final relative = skillFile.substring(_assetPrefix.length);
      final segments = relative.split('/');
      if (segments.length != 3) {
        warnings.add(
          'Bundled skill "$skillFile" must follow '
          '<scope>/<id>/SKILL.md.',
        );
        continue;
      }
      final scope = segments[0];
      final id = segments[1];
      if (scope != globalSkillScope && !skillAgentKeys.contains(scope)) {
        warnings.add('Bundled skill "$scope/$id" uses an unknown scope.');
        continue;
      }

      final directory = '$_assetPrefix$scope/$id/';
      final resourceAssets = assets.where(
        (path) => path.startsWith(directory) && path != skillFile,
      );
      try {
        final content = await rootBundle.loadString(skillFile);
        final resources = await _readBundledResources(
          resourceAssets,
          directory,
        );
        final skill = SkillParser.parse(
          content: content,
          id: id,
          scope: scope,
          source: SkillSource.bundled,
          location: skillFile,
          resources: resources,
        );
        _put(merged, skill);
      } catch (error) {
        warnings.add('Bundled skill "$scope/$id" skipped: $error');
      }
    }
  }

  static Future<Map<String, String>> _readBundledResources(
    Iterable<String> assets,
    String directory,
  ) async {
    final resources = <String, String>{};
    for (final asset in assets) {
      final name = asset.substring(directory.length);
      if (!_isTextResource(name)) continue;
      try {
        final data = await rootBundle.load(asset);
        if (data.lengthInBytes > _maxResourceBytes) continue;
        resources[name] = utf8.decode(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          allowMalformed: true,
        );
      } catch (_) {
        // Skip unreadable resources; the skill itself remains usable.
      }
    }
    return resources;
  }

  static Future<void> _loadUser(
    Directory root,
    Map<String, Map<String, Skill>> merged,
    List<String> warnings,
  ) async {
    if (!await root.exists()) return;

    final List<FileSystemEntity> entities;
    try {
      entities = await root.list(recursive: true, followLinks: false).toList();
    } catch (error) {
      warnings.add('User skills directory could not be read: $error');
      return;
    }

    final skillFiles = entities.whereType<File>().where(
      (file) => _fileName(file.path) == 'SKILL.md',
    );
    for (final file in skillFiles) {
      final relative = _relativePath(root.path, file.path);
      if (relative == null) continue;
      final segments = relative.split(Platform.pathSeparator);
      if (segments.length != 3) {
        warnings.add(
          'User skill "$relative" must follow <scope>/<id>/SKILL.md.',
        );
        continue;
      }
      final scope = segments[0];
      final id = segments[1];
      if (scope != globalSkillScope && !skillAgentKeys.contains(scope)) {
        warnings.add('User skill "$scope/$id" uses an unknown scope.');
        continue;
      }
      try {
        final content = await file.readAsString();
        final resources = await _readUserResources(file.parent);
        final skill = SkillParser.parse(
          content: content,
          id: id,
          scope: scope,
          source: SkillSource.user,
          location: file.path,
          resources: resources,
        );
        _put(merged, skill);
      } catch (error) {
        warnings.add('User skill "$scope/$id" skipped: $error');
      }
    }
  }

  static Future<Map<String, String>> _readUserResources(Directory dir) async {
    final resources = <String, String>{};
    try {
      await for (final entity in dir.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final relative = _relativePath(dir.path, entity.path);
        if (relative == null || relative == 'SKILL.md') continue;
        if (!_isTextResource(relative)) continue;
        try {
          if (await entity.length() > _maxResourceBytes) continue;
          final key = relative.replaceAll(Platform.pathSeparator, '/');
          resources[key] = await entity.readAsString();
        } catch (_) {
          // Skip unreadable resources.
        }
      }
    } catch (_) {
      // Return the resources read so far.
    }
    return resources;
  }

  static bool _isTextResource(String name) {
    final dot = name.lastIndexOf('.');
    if (dot < 0 || dot == name.length - 1) return false;
    return _textResourceExtensions.contains(
      name.substring(dot + 1).toLowerCase(),
    );
  }

  static String _fileName(String path) {
    final segments = path.split(RegExp(r'[\\/]'));
    return segments.isEmpty ? path : segments.last;
  }

  static String? _relativePath(String root, String path) {
    final normalizedRoot = root.endsWith(Platform.pathSeparator)
        ? root
        : '$root${Platform.pathSeparator}';
    if (!path.startsWith(normalizedRoot)) return null;
    return path.substring(normalizedRoot.length);
  }
}
