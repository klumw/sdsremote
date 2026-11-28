import 'package:dartantic_ai/dartantic_ai.dart';

import 'skill.dart';

/// Resolves a skill for an agent scope.
typedef SkillLookup = Skill? Function(String? agentKey, String id);

/// Lists the skill ids available to an agent scope.
typedef SkillIdsLookup = List<String> Function(String? agentKey);

/// Builds the skill-loading tools for [agentKey].
///
/// The tools are stateless wrappers around [resolveSkill] and
/// [availableSkillIds], so the provider can rebuild them whenever the skill
/// registry changes.
List<Tool<Map<String, dynamic>>> buildSkillTools({
  required SkillLookup resolveSkill,
  required SkillIdsLookup availableSkillIds,
  required String? agentKey,
}) {
  return <Tool<Map<String, dynamic>>>[
    _buildLoadSkillTool(
      resolveSkill: resolveSkill,
      availableSkillIds: availableSkillIds,
      agentKey: agentKey,
    ),
    _buildReadSkillResourceTool(
      resolveSkill: resolveSkill,
      availableSkillIds: availableSkillIds,
      agentKey: agentKey,
    ),
  ];
}

Tool<Map<String, dynamic>> _buildLoadSkillTool({
  required SkillLookup resolveSkill,
  required SkillIdsLookup availableSkillIds,
  required String? agentKey,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'load_skill',
    description:
        'Load the full instructions of an agent skill listed in the system '
        'prompt. Call this before performing a task that a skill covers, then '
        'follow the returned instructions.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'skill': {
          'type': 'string',
          'description':
              'The id of the skill to load, for example '
              '"waveform-analysis".',
        },
      },
      'required': ['skill'],
    }),
    onCall: (args) async {
      final id = _stringArgument(args, 'skill');
      if (id == null) {
        return <String, dynamic>{'error': 'Missing skill id.'};
      }
      final skill = resolveSkill(agentKey, id);
      if (skill == null) {
        return <String, dynamic>{
          'error': 'Skill "$id" is not available.',
          'available_skills': availableSkillIds(agentKey),
        };
      }
      return <String, dynamic>{
        'skill': skill.id,
        'name': skill.name,
        'instructions': skill.body,
        if (skill.allowedTools.isNotEmpty) 'allowed_tools': skill.allowedTools,
        if (skill.resources.isNotEmpty)
          'resources': skill.resources.keys.toList(growable: false),
      };
    },
  );
}

Tool<Map<String, dynamic>> _buildReadSkillResourceTool({
  required SkillLookup resolveSkill,
  required SkillIdsLookup availableSkillIds,
  required String? agentKey,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'read_skill_resource',
    description:
        'Read a text resource file that belongs to an agent skill. Paths are '
        'relative to the skill folder and are listed by the `load_skill` '
        'result.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'skill': {
          'type': 'string',
          'description': 'The id of the skill that owns the resource.',
        },
        'path': {
          'type': 'string',
          'description':
              'Path relative to the skill folder, for example '
              '"references.md".',
        },
      },
      'required': ['skill', 'path'],
    }),
    onCall: (args) async {
      final id = _stringArgument(args, 'skill');
      final path = _stringArgument(args, 'path');
      if (id == null || path == null) {
        return <String, dynamic>{
          'error': 'Both "skill" and "path" are required.',
        };
      }
      final skill = resolveSkill(agentKey, id);
      if (skill == null) {
        return <String, dynamic>{
          'error': 'Skill "$id" is not available.',
          'available_skills': availableSkillIds(agentKey),
        };
      }
      final relativePath = _normalizeResourcePath(path);
      if (relativePath == null) {
        return <String, dynamic>{
          'error': 'Invalid resource path "$path".',
          'available_resources': skill.resources.keys.toList(growable: false),
        };
      }
      final content = skill.resources[relativePath];
      if (content == null) {
        return <String, dynamic>{
          'error': 'Resource "$path" was not found in skill "$id".',
          'available_resources': skill.resources.keys.toList(growable: false),
        };
      }
      return <String, dynamic>{
        'skill': skill.id,
        'path': relativePath,
        'content': content,
      };
    },
  );
}

String? _stringArgument(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

/// Returns a safe relative resource path, or null for absolute paths and
/// paths that try to escape the skill folder.
String? _normalizeResourcePath(String path) {
  final normalized = path.replaceAll('\\', '/').trim();
  if (normalized.isEmpty) return null;
  if (normalized.startsWith('/')) return null;
  if (RegExp(r'^[A-Za-z]:/').hasMatch(normalized)) return null;
  final segments = normalized.split('/');
  if (segments.any((segment) => segment.isEmpty || segment == '..')) {
    return null;
  }
  if (segments.any((segment) => segment == '.')) return null;
  return segments.join('/');
}
