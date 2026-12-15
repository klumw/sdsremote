/// Cross-window bridge for the shared lab-note tools.
///
/// The main window owns the Lab Notes editor state and registers
/// [LabNoteBridgeHost] on a unidirectional channel. The calculator and
/// signal-generator child engines use [LabNoteBridgeClient] to read and
/// append the same note from their AI assistants.
library;

import 'dart:async';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/services.dart';

import '../ai/tools/lab_note_tool.dart';

/// Unidirectional method channel handled by the main window.
const String labNoteBridgeChannel = 'sdsremote/labnote/bridge';

/// Method names understood by [LabNoteBridgeHost].
class LabNoteBridgeMethods {
  const LabNoteBridgeMethods._();

  static const String read = 'readLabNote';
  static const String append = 'appendLabNote';
}

/// Main-window handler backed by the live Lab Notes editor state.
class LabNoteBridgeHost {
  LabNoteBridgeHost({required this.readNote, required this.appendNote});

  final LabNoteReader readNote;
  final LabNoteAppendProvider appendNote;

  static const WindowMethodChannel _channel = WindowMethodChannel(
    labNoteBridgeChannel,
    mode: ChannelMode.unidirectional,
  );

  bool _registered = false;

  /// Registers the method-call handler (idempotent).
  Future<void> register() async {
    if (_registered) return;
    await _channel.setMethodCallHandler(_handleCall);
    _registered = true;
  }

  /// Removes the handler. Called when the application shuts down.
  Future<void> dispose() async {
    if (!_registered) return;
    _registered = false;
    try {
      await _channel.setMethodCallHandler(null);
    } catch (_) {
      // Engine may already be shutting down.
    }
  }

  Future<dynamic> _handleCall(MethodCall call) async {
    switch (call.method) {
      case LabNoteBridgeMethods.read:
        final note = await readNote();
        if (note == null) {
          return <String, dynamic>{
            'error':
                'No lab note is loaded or created. Ask the user to open Lab '
                'Notes and create or load a note first.',
          };
        }
        return <String, dynamic>{
          'name': note.name,
          'text': note.text,
          'characters': note.text.length,
        };
      case LabNoteBridgeMethods.append:
        final arguments = call.arguments;
        final raw = arguments is Map ? arguments['text'] : null;
        final text = raw is String ? raw.trim() : '';
        if (text.isEmpty) {
          return <String, dynamic>{'error': 'The text to append is empty.'};
        }
        return await appendNote(text);
      default:
        throw MissingPluginException('Not implemented: ${call.method}');
    }
  }
}

/// Child-engine client for the lab-note bridge.
///
/// Read and append errors are returned as `null` / structured error maps so
/// the deterministic lab-note tools keep their contract when the main window
/// is not reachable.
class LabNoteBridgeClient {
  const LabNoteBridgeClient();

  static const WindowMethodChannel _channel = WindowMethodChannel(
    labNoteBridgeChannel,
    mode: ChannelMode.unidirectional,
  );

  Future<Map<String, dynamic>?> _invoke(
    String method, [
    Map<String, dynamic>? arguments,
  ]) async {
    try {
      final response = await _channel.invokeMethod<dynamic>(method, arguments);
      if (response is Map) {
        return Map<String, dynamic>.from(response);
      }
      return null;
    } on Object {
      return null;
    }
  }

  /// Reads the current lab note from the main window.
  ///
  /// Returns null when no note exists or the main window did not answer.
  Future<({String name, String text})?> readNote() async {
    final response = await _invoke(LabNoteBridgeMethods.read);
    if (response == null || response['error'] != null) return null;
    final text = response['text'];
    if (text is! String) return null;
    final name = response['name'];
    return (name: name is String ? name : '', text: text);
  }

  /// Appends [text] to the current lab note in the main window.
  Future<Map<String, dynamic>> appendNote(String text) async {
    final response = await _invoke(LabNoteBridgeMethods.append, {'text': text});
    if (response == null) {
      return <String, dynamic>{
        'error':
            'The lab note is not available because the main window did not '
            'respond.',
      };
    }
    return response;
  }
}
