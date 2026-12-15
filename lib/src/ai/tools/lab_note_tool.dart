import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';

/// Supplies the lab note currently loaded or created in the Lab Notes editor.
///
/// Returns `null` when no lab note exists. The provider may be asynchronous
/// for frontends that reach the main window through a cross-window bridge.
typedef LabNoteReader = FutureOr<({String name, String text})?> Function();

/// Appends [text] to the current lab note and returns the operation result.
typedef LabNoteAppendProvider =
    FutureOr<Map<String, dynamic>> Function(String text);

/// Creates the deterministic `read_lab_note` tool.
///
/// The tool performs no AI/LLM work itself: the provider hands over the note
/// that is currently loaded or created in the app. Without a note it returns
/// a structured error instead of inventing content.
Tool<Map<String, dynamic>> createReadLabNoteTool({
  LabNoteReader? readNote,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'read_lab_note',
    description:
        'Returns the lab note currently loaded or created in the Lab Notes '
        'editor: its file base name and the complete Markdown text. Use it '
        'when the user asks what the current lab note says, asks you to '
        'summarize, quote or build on its content, or before you append to '
        'it. Returns an error when no lab note exists; never invent note '
        'content.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': <String, dynamic>{},
    }),
    onCall: (args) async {
      final logger = AppLogger(agentName: agentName, toolName: 'read_lab_note');
      final reader = readNote;
      final note = reader == null ? null : await reader();
      final result = note == null
          ? <String, dynamic>{
              'error':
                  'No lab note is loaded or created. Ask the user to open Lab '
                  'Notes and create or load a note first.',
            }
          : <String, dynamic>{
              'name': note.name,
              'text': note.text,
              'characters': note.text.length,
            };
      logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

/// Creates the deterministic `append_lab_note` tool.
///
/// The tool appends Markdown text to the current lab note through the
/// provider. It never creates a note on its own: without an existing note it
/// returns a structured error.
Tool<Map<String, dynamic>> createAppendLabNoteTool({
  LabNoteAppendProvider? appendNote,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'append_lab_note',
    description:
        'Appends Markdown text to the lab note currently loaded or created '
        'in the Lab Notes editor. Use it only when the user explicitly asks '
        'to add, append or record something in the current lab note. The '
        'existing text is kept and the addition starts on a new paragraph. '
        'Returns the note name and the new length, or an error when no lab '
        'note exists or the text is empty. Never claim an addition that this '
        'tool did not confirm.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'text': {
          'type': 'string',
          'description':
              'Markdown text to append to the current lab note. Keep it '
              'concise and factual; use only values from the chat or from '
              'tool results.',
        },
      },
      'required': ['text'],
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'append_lab_note',
      );
      final raw = args['text'];
      final text = raw is String ? raw.trim() : '';
      final provider = appendNote;
      final Map<String, dynamic> result;
      if (text.isEmpty) {
        result = <String, dynamic>{'error': 'The text to append is empty.'};
      } else if (provider == null) {
        result = <String, dynamic>{
          'error': 'Lab note editing is not available in this session.',
        };
      } else {
        result = await provider(text);
      }
      logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}
