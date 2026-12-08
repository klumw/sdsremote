import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';

/// Supplies the previous captures from the waveform history browser for the
/// AI tool.
///
/// The map is keyed by channel (`ch1` … `ch4`). Each value lists the stored
/// previous acquisitions of that channel newest first, as serialized
/// measurement summaries. Channels without stored entries are omitted.
typedef WaveformHistoryProvider =
    Map<String, List<Map<String, dynamic>>> Function();

/// Creates the `read_waveform_history` tool for the Waveform Agent.
Tool<Map<String, dynamic>> createWaveformHistoryTool({
  WaveformHistoryProvider? readHistory,
  String agentName = 'unknown',
}) {
  final provider = readHistory;
  return Tool<Map<String, dynamic>>(
    name: 'read_waveform_history',
    description:
        'Returns previous waveform captures from the waveform history '
        'browser: up to four previous acquisitions per channel, newest first. '
        'Entry number 1 is the most recent previous acquisition; the current '
        'acquisition is not part of the history, use read_waveform_summary for '
        'it. Each entry contains the automatic time-domain measurements and '
        'the V/div and offset it was captured with. Use it to compare recent '
        'measurements or when the user refers to an earlier acquisition. '
        'Spectrum metrics are not stored per acquisition; use '
        'read_spectrum_summary for the current acquisition. Returns an error '
        'if no previous acquisition is stored yet or the user cleared the '
        'history in the waveform history browser.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': <String, dynamic>{},
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'read_waveform_history',
      );
      final history =
          provider?.call() ?? const <String, List<Map<String, dynamic>>>{};
      final channels = <String, List<Map<String, dynamic>>>{
        for (final entry in history.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value,
      };
      final Map<String, dynamic> result;
      if (channels.isEmpty) {
        result = <String, dynamic>{
          'error':
              'No waveform measurement history is stored. The waveform '
              'history browser keeps the previous captures; acquire a '
              'waveform first and never quote values from a cleared history.',
        };
      } else {
        var count = 0;
        for (final entries in channels.values) {
          if (entries.length > count) count = entries.length;
        }
        result = <String, dynamic>{'count': count, 'channels': channels};
      }
      logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}
