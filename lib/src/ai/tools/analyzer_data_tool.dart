/// AnalyzerData tool: read the D0–D15 and CH1–CH4 data lines and their
/// relationships.
///
/// The tool is a thin wrapper around the host's analyzer provider. The host
/// owns the current digital acquisition and the user-assigned line labels;
/// this file only validates arguments, logs the call and forwards the
/// request. The tool is read-only and never changes the acquisition.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';

/// Query kinds of the `analyzer_data` tool.
enum AnalyzerDataAction {
  /// Acquisition metadata, channel labels, signal statistics and the protocol
  /// decode overview.
  summary('summary'),

  /// Transition times of selected data lines.
  transitions('transitions'),

  /// Levels of the target lines at every edge of a reference line.
  levels('levels'),

  /// The current protocol decode with decoded frames and values.
  decode('decode');

  const AnalyzerDataAction(this.value);

  /// Wire value accepted by the tool schema.
  final String value;

  /// Parses a wire value; unknown values fall back to [summary].
  static AnalyzerDataAction parse(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final action in values) {
      if (action.value == normalized) return action;
    }
    return AnalyzerDataAction.summary;
  }
}

/// One request to the host's analyzer provider.
class AnalyzerDataRequest {
  const AnalyzerDataRequest({
    required this.action,
    this.channels = const <String>[],
    this.referenceChannel,
    this.targetChannels = const <String>[],
    this.edge = 'both',
    this.startSeconds,
    this.endSeconds,
    this.maxItems = 100,
    this.windowSeconds = 0,
  });

  final AnalyzerDataAction action;

  /// Data lines selected for [AnalyzerDataAction.transitions].
  final List<String> channels;

  /// Reference line for [AnalyzerDataAction.levels].
  final String? referenceChannel;

  /// Target lines for [AnalyzerDataAction.levels].
  final List<String> targetChannels;

  /// Edge polarity for the reference line: rising, falling or both.
  final String edge;

  /// Optional start of the analysis window in seconds.
  final double? startSeconds;

  /// Optional end of the analysis window in seconds.
  final double? endSeconds;

  /// Maximum number of returned entries.
  final int maxItems;

  /// Window around each reference edge for the levels action, in seconds.
  final double windowSeconds;
}

/// Loads the requested analyzer data from the host.
typedef AnalyzerDataProvider =
    Future<Map<String, dynamic>> Function(AnalyzerDataRequest request);

/// Creates the `analyzer_data` tool.
Tool<Map<String, dynamic>> createAnalyzerDataTool({
  AnalyzerDataProvider? provider,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'analyzer_data',
    description:
        'Reads the available lines of the current acquisition (D0-D15 and the '
        'analog channels CH1-CH4 on four-channel instruments, CH1-CH2 on '
        'two-channel instruments) and their user labels. Use it before any '
        'protocol analysis, to inspect the available lines and to examine the '
        'relationship between signals. Actions: '
        '"summary" — acquisition metadata, one entry per line with its label, '
        'edge counts, frequency, period, duty cycle, idle-high percentage and '
        'boundary truncation flags, plus the protocol decode overview. Call '
        'it first for every protocol or analysis question; use '
        'analyzer_measure for detailed statistics, a time window, edge '
        'polarity or precise delays instead of repeating summary values; '
        '"transitions" — transition sample indices and times of the selected '
        'lines. Supports edge polarity, an optional time window and max_items; '
        'use it for a raw multi-line edge overview and analyzer_measure '
        'edge_times for single-line edge timing or missing-edge diagnosis; '
        '"levels" — the level of each target line at every edge of a '
        'reference line, plus the nearest-edge statistics when window_seconds '
        'is greater than 0. Use it to check whether data changes on a clock '
        'edge, whether a chip-select is active during a transfer, or whether a '
        'line is stable at the sample edge. For signed delay statistics use '
        'analyzer_measure edge_delay or edge_delta. levels uses the whole '
        'record and ignores start_seconds/end_seconds; '
        '"decode" — the current I2S, I2C, SPI, UART, CAN 2.0 or CAN FD decode '
        'with frame count, frame rate, word length, decoded values, decoder '
        'warnings, the CAN line mode (single or differential) and a boundary '
        'object that marks signals truncated by the capture window. Use it '
        'only when the summary decode overview is not enough; it uses the '
        'whole record. '
        'A line argument accepts the Dn or CHn name, a user label or a '
        'protocol role from the current decode. This tool is read-only; it '
        'never changes the acquisition. Values come from the last acquisition, '
        'not from the live instrument. If the scope changed outside the '
        'assistant, ask the user to press Refresh in the Digital Panel. Writes '
        'made through the assistant schedule a background refresh; re-read '
        'only when the acquisition metadata shows a newer capture.',
    inputSchema: Schema.fromMap(<String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'action': <String, dynamic>{
          'type': 'string',
          'enum': const ['summary', 'transitions', 'levels', 'decode'],
          'description':
              'Query to run. Defaults to "summary". Use "summary" first, then '
              'the specific action for the question.',
        },
        'channels': <String, dynamic>{
          'type': 'array',
          'items': <String, dynamic>{'type': 'string'},
          'description':
              'Data lines for the transitions action, for example '
              '["D0", "D1", "CH1"] or their labels ["CS", "MOSI"]. Accepts '
              'Dn, CHn, user labels or protocol roles. Omit it to use every '
              'line with data.',
        },
        'reference_channel': <String, dynamic>{
          'type': 'string',
          'description':
              'Reference line for the levels action, for example "D1", the '
              'line label "SCLK" or a protocol role. The levels are reported '
              'at the edges of this line. If omitted, the first line with '
              'data is used.',
        },
        'target_channels': <String, dynamic>{
          'type': 'array',
          'items': <String, dynamic>{'type': 'string'},
          'description':
              'Target lines for the levels action, for example ["D2", "D3"] '
              'or their labels ["MOSI", "MISO"]. Omit it to use every other '
              'line with data.',
        },
        'edge': <String, dynamic>{
          'type': 'string',
          'enum': const ['rising', 'falling', 'both'],
          'description':
              'Edge polarity for the transitions and levels actions. Defaults '
              'to "both".',
        },
        'start_seconds': <String, dynamic>{
          'type': 'number',
          'description':
              'Only for the transitions action: start of the analysis window '
              'in seconds, relative to the acquisition start. levels and '
              'decode ignore this field.',
        },
        'end_seconds': <String, dynamic>{
          'type': 'number',
          'description':
              'Only for the transitions action: end of the analysis window in '
              'seconds, relative to the acquisition start. levels and decode '
              'ignore this field.',
        },
        'window_seconds': <String, dynamic>{
          'type': 'number',
          'minimum': 0,
          'description':
              'Only for the levels action: window around each reference edge '
              'in seconds for counting target edges. Defaults to 0, which '
              'reports levels only.',
        },
        'max_items': <String, dynamic>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 500,
          'description':
              'Maximum number of returned entries per line for transitions, '
              'reference edges for levels, or decoded items for decode. '
              'Defaults to 100.',
        },
      },
    }),
    onCall: (args) async {
      final logger = AppLogger(agentName: agentName, toolName: 'analyzer_data');
      logger.log(
        'Call: action=${args['action']} channels=${args['channels']} '
        'reference=${args['reference_channel']} '
        'targets=${args['target_channels']} edge=${args['edge']}',
      );
      Map<String, dynamic> result;
      if (provider == null) {
        result = <String, dynamic>{
          'error': 'The digital analyzer is not available in this context.',
        };
      } else {
        try {
          result = await provider(_requestFromArgs(args));
        } on Object catch (error) {
          result = <String, dynamic>{'error': 'analyzer_data failed: $error'};
        }
      }
      logger.log(
        'Result: action=${result['action']} error=${result['error'] ?? '-'} '
        'activeLines=${result['activeLines']} '
        'decoded=${result['decoded']}',
      );
      logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

AnalyzerDataRequest _requestFromArgs(Map<String, dynamic> args) {
  return AnalyzerDataRequest(
    action: AnalyzerDataAction.parse(_string(args['action'])),
    channels: _stringList(args['channels']),
    referenceChannel: _string(args['reference_channel']),
    targetChannels: _stringList(args['target_channels']),
    edge: _edge(args['edge']),
    startSeconds: _number(args['start_seconds']),
    endSeconds: _number(args['end_seconds']),
    maxItems: _integer(args['max_items'], fallback: 100).clamp(1, 500),
    windowSeconds: _number(args['window_seconds']) ?? 0,
  );
}

String? _string(Object? value) {
  if (value is num) return value.toString();
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _edge(Object? value) {
  final edge = _string(value)?.toLowerCase();
  return edge == 'rising' || edge == 'falling' ? edge! : 'both';
}

double? _number(Object? value) {
  if (value is num) return value.toDouble();
  if (value is String) return double.tryParse(value.trim());
  return null;
}

int _integer(Object? value, {required int fallback}) {
  if (value is num) return value.toInt();
  if (value is String) return int.tryParse(value.trim()) ?? fallback;
  return fallback;
}

List<String> _stringList(Object? value) {
  if (value is List) {
    return <String>[
      for (final entry in value)
        if (_string(entry) != null) _string(entry)!,
    ];
  }
  final single = _string(value);
  return single == null ? const <String>[] : <String>[single];
}
