import 'package:dartantic_ai/dartantic_ai.dart';

import 'memory_controller.dart';
import 'memory_entry.dart';
import 'memory_parser.dart';

/// Builds the memory tools for [agentKey].
List<Tool<Map<String, dynamic>>> buildMemoryTools({
  required MemoryAccess memory,
  required String? agentKey,
}) {
  return <Tool<Map<String, dynamic>>>[
    _buildSaveTool(memory: memory, agentKey: agentKey),
    _buildReadTool(memory: memory, agentKey: agentKey),
    _buildDeleteTool(memory: memory, agentKey: agentKey),
  ];
}

Tool<Map<String, dynamic>> _buildSaveTool({
  required MemoryAccess memory,
  required String? agentKey,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'memory_save',
    description:
        'Persist a long-term instruction or technical detail in Markdown '
        'memory. Use it when the user explicitly asks you to remember '
        'something, or when the information is a durable fact about the user '
        'or the setup that applies to future sessions, such as the user name '
        'or a recurring basic device configuration. The global scope is the default for general facts about '
        'the user and the shared setup, such as the user name, language, '
        'units, or recurring basic device or lab configurations like probe '
        'attenuation and standard channel or trigger settings. Always use the '
        'local scope for durable facts specific to this assistant workspace, '
        'such as recurring waveform measurement settings, Digital Panel '
        'wiring or labels, or this assistant workflow conventions. When the '
        'user names a scope, pass exactly that scope. Pass the scope '
        'explicitly for workspace-specific facts instead of relying on the '
        'global default. Write the title and '
        'content in English even when the user speaks another language. The '
        'entry id is the English kebab-case folder name and defaults to the '
        'slug of the title. After saving, tell the user what you stored and '
        'whether it is local or global memory, using the scope returned by '
        'the tool. Internal sub-agents that do not talk to the user include '
        'the saved entry and scope in their result so the parent can inform '
        'the user. Never store API tokens, passwords or other secrets.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'scope': {
          'type': 'string',
          'enum': [globalMemoryLabel, localMemoryLabel],
          'description':
              'Use "global" (the default) for user-level facts and recurring '
              'basic device or lab configurations shared by every assistant, '
              'or "local" for durable facts of this assistant workspace only.',
        },
        'title': {
          'type': 'string',
          'description':
              'A short English title for the memory entry. The entry folder '
              'name is derived from it.',
        },
        'content': {
          'type': 'string',
          'description':
              'The English Markdown instructions or technical details to '
              'remember.',
        },
        'id': {
          'type': 'string',
          'description':
              'Optional existing entry id to update, or an English lowercase '
              'kebab-case path name for a new entry.',
        },
      },
      'required': ['title', 'content'],
    }),
    onCall: (args) async {
      final scope = _stringArgument(args, 'scope') ?? globalMemoryLabel;
      final title = _stringArgument(args, 'title');
      final content = _stringArgument(args, 'content');
      if (title == null || content == null) {
        return <String, dynamic>{
          'error': '"title" and "content" are required.',
        };
      }
      try {
        final entry = await memory.save(
          agentKey: agentKey,
          scope: scope,
          title: title,
          content: content,
          id: _stringArgument(args, 'id'),
        );
        return <String, dynamic>{
          'saved': true,
          'scope': entry.scopeLabel,
          'id': entry.id,
          'title': entry.title,
          'message':
              'Memory saved. Tell the user what was stored and in which '
              'memory (local or global), using the returned scope.',
        };
      } on MemoryFormatException catch (error) {
        return <String, dynamic>{'error': error.message};
      } catch (error) {
        return <String, dynamic>{'error': 'Memory could not be saved: $error'};
      }
    },
  );
}

Tool<Map<String, dynamic>> _buildReadTool({
  required MemoryAccess memory,
  required String? agentKey,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'memory_read',
    description:
        'Read the stored memory. Use this when the user asks to see their '
        'local or global memory, or before changing existing entries. Returns '
        'the entry ids that can be used for updates or deletion.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'scope': {
          'type': 'string',
          'enum': [localMemoryLabel, globalMemoryLabel, allMemoryLabel],
          'description':
              'Use "local", "global" or "all" (global plus local for this '
              'assistant).',
        },
      },
      'required': ['scope'],
    }),
    onCall: (args) async {
      final scope = _stringArgument(args, 'scope');
      if (scope == null) {
        return <String, dynamic>{'error': '"scope" is required.'};
      }
      try {
        final entries = await memory.read(agentKey: agentKey, scope: scope);
        return <String, dynamic>{
          'scope': scope,
          'entries': [
            for (final entry in entries)
              <String, dynamic>{
                'scope': entry.scopeLabel,
                'id': entry.id,
                'title': entry.title,
                'content': entry.content,
                'updated': entry.updated?.toUtc().toIso8601String(),
              },
          ],
        };
      } on MemoryFormatException catch (error) {
        return <String, dynamic>{'error': error.message};
      } catch (error) {
        return <String, dynamic>{'error': 'Memory could not be read: $error'};
      }
    },
  );
}

Tool<Map<String, dynamic>> _buildDeleteTool({
  required MemoryAccess memory,
  required String? agentKey,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'memory_delete',
    description:
        'Delete stored memory. Use this only when the user explicitly asks '
        'to delete memory. Provide an entry id to delete one entry, or set '
        'all=true with confirm=true to delete every entry in the scope. Never '
        'delete memory that the user did not ask to delete. Tell the user '
        'what was removed.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'scope': {
          'type': 'string',
          'enum': [localMemoryLabel, globalMemoryLabel],
          'description': 'The memory scope to delete from.',
        },
        'id': {
          'type': 'string',
          'description': 'The entry id to delete. Omit it when deleting all.',
        },
        'all': {
          'type': 'boolean',
          'description':
              'Set to true to delete every entry in the scope. Requires '
              'confirm=true.',
        },
        'confirm': {
          'type': 'boolean',
          'description':
              'Set to true only after the user explicitly asked to delete all '
              'memory in this scope.',
        },
      },
      'required': ['scope'],
    }),
    onCall: (args) async {
      final scope = _stringArgument(args, 'scope');
      final id = _stringArgument(args, 'id');
      final all = _boolArgument(args, 'all') ?? false;
      final confirm = _boolArgument(args, 'confirm') ?? false;
      if (scope == null) {
        return <String, dynamic>{'error': '"scope" is required.'};
      }
      if (all && id != null) {
        return <String, dynamic>{
          'error': 'Provide either "id" or "all=true", not both.',
        };
      }
      if (!all && id == null) {
        return <String, dynamic>{
          'error': 'Provide an entry "id" or set "all=true".',
        };
      }
      try {
        final deleted = await memory.delete(
          agentKey: agentKey,
          scope: scope,
          id: id,
          all: all,
          confirm: confirm,
        );
        return <String, dynamic>{
          'deleted': deleted,
          'scope': scope,
          'message':
              'Memory deleted. Tell the user what was removed and from which '
              'memory (local or global).',
        };
      } on MemoryFormatException catch (error) {
        return <String, dynamic>{'error': error.message};
      } catch (error) {
        return <String, dynamic>{
          'error': 'Memory could not be deleted: $error',
        };
      }
    },
  );
}

String? _stringArgument(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

bool? _boolArgument(Map<String, dynamic> args, String key) {
  final value = args[key];
  return value is bool ? value : null;
}
