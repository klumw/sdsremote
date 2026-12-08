/// AnalyzerMeasure tool: measure times between edges of the D0–D15 and
/// CH1–CH4 lines.
///
/// The tool is a thin wrapper around the host's analyzer provider. The host
/// owns the current digital acquisition; this file only validates arguments,
/// logs the call and forwards the request. The tool is read-only and never
/// changes the acquisition.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';

/// Measurement kinds of the `analyzer_measure` tool.
enum AnalyzerMeasureAction {
  /// Edge times of one line.
  edgeTimes('edge_times'),

  /// Time between one selected edge of line A and the nearest edge of line B.
  edgeDelta('edge_delta'),

  /// Signed delay of every edge of line A to the nearest edge of line B.
  edgeDelay('edge_delay'),

  /// High and low pulse widths of one line.
  pulseWidth('pulse_width'),

  /// Period statistics of one line.
  period('period');

  const AnalyzerMeasureAction(this.value);

  /// Wire value accepted by the tool schema.
  final String value;

  /// Parses a wire value; unknown values fall back to [edgeTimes].
  static AnalyzerMeasureAction parse(String? value) {
    final normalized = value?.trim().toLowerCase();
    for (final action in values) {
      if (action.value == normalized) return action;
    }
    return AnalyzerMeasureAction.edgeTimes;
  }
}

/// One request to the host's analyzer measurement provider.
class AnalyzerMeasureRequest {
  const AnalyzerMeasureRequest({
    required this.action,
    this.channel,
    this.channelB,
    this.edge = 'rising',
    this.edgeB = 'rising',
    this.edgeIndex = 0,
    this.startSeconds,
    this.endSeconds,
    this.maxItems = 100,
  });

  final AnalyzerMeasureAction action;

  /// Line A, or the only line for single-line actions.
  final String? channel;

  /// Line B for the cross-line actions.
  final String? channelB;

  /// Edge polarity of line A.
  final String edge;

  /// Edge polarity of line B.
  final String edgeB;

  /// Zero-based index of the line A edge for [AnalyzerMeasureAction.edgeDelta].
  final int edgeIndex;

  /// Optional start of the analysis window in seconds.
  final double? startSeconds;

  /// Optional end of the analysis window in seconds.
  final double? endSeconds;

  /// Maximum number of returned entries.
  final int maxItems;
}

/// Runs the requested measurement for the host.
typedef AnalyzerMeasureProvider =
    Future<Map<String, dynamic>> Function(AnalyzerMeasureRequest request);

/// Creates the `analyzer_measure` tool.
Tool<Map<String, dynamic>> createAnalyzerMeasureTool({
  AnalyzerMeasureProvider? provider,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'analyzer_measure',
    description:
        'Measures timing on the data lines D0-D15 and the analog channels '
        'CH1-CH4 of the current acquisition. A line can be named by its Dn '
        'or CHn name or by its user label. All times are in seconds and refer '
        'to the acquisition start, '
        'which may be negative; the result reports the effective timing '
        'resolution, so state it when it limits the answer. Actions: '
        '"edge_times" — times of the requested edges on one line. When no '
        'edge is found in a time window, the result reports '
        'edgesOutsideWindowCount and the acquisition range; retry without the '
        'window before concluding that the line has no edges. '
        '"edge_delta" — signed time between one selected edge of line A and '
        'the nearest edge of line B (positive: B later than A, negative: B '
        'earlier); use it to measure the offset of two edges; '
        '"edge_delay" — signed delay of every edge of line A to the nearest '
        'edge of line B, with mean, min, max, standard deviation and the '
        'count of B-before-A / B-after-A pairs; use it for signal delays, '
        'clock-to-data offsets and runtime differences; '
        '"pulse_width" — high and low pulse widths with statistics and duty '
        'cycle; '
        '"period" — period and frequency statistics. '
        'The tool is read-only. It measures the last acquisition; ask the '
        'user to refresh the Digital Panel when the data is stale.',
    inputSchema: Schema.fromMap(<String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'action': <String, dynamic>{
          'type': 'string',
          'enum': const [
            'edge_times',
            'edge_delta',
            'edge_delay',
            'pulse_width',
            'period',
          ],
          'description': 'Measurement to run. Defaults to "edge_times".',
        },
        'channel': <String, dynamic>{
          'type': 'string',
          'description':
              'Line A or the single line to measure, for example "D1", "1", '
              '"CH1" or the line label "CS". Required for every action.',
        },
        'channel_b': <String, dynamic>{
          'type': 'string',
          'description':
              'Line B for "edge_delta" and "edge_delay", for example "D2", '
              '"CH2" or the line label "MOSI".',
        },
        'edge': <String, dynamic>{
          'type': 'string',
          'enum': const ['rising', 'falling', 'both'],
          'description':
              'Edge polarity of line A. Defaults to "rising"; "both" is only '
              'valid for "edge_times".',
        },
        'edge_b': <String, dynamic>{
          'type': 'string',
          'enum': const ['rising', 'falling'],
          'description':
              'Edge polarity of line B for the cross-line actions. Defaults '
              'to "rising".',
        },
        'edge_index': <String, dynamic>{
          'type': 'integer',
          'minimum': 0,
          'description':
              'Zero-based index of the line A edge used by "edge_delta". '
              'Defaults to 0 (the first edge in the window).',
        },
        'start_seconds': <String, dynamic>{
          'type': 'number',
          'description':
              'Optional start of the analysis window in seconds, relative to '
              'the acquisition start (which may be negative). Omit it to use '
              'the whole record.',
        },
        'end_seconds': <String, dynamic>{
          'type': 'number',
          'description':
              'Optional end of the analysis window in seconds, relative to '
              'the acquisition start (which may be negative). Omit it to use '
              'the whole record.',
        },
        'max_items': <String, dynamic>{
          'type': 'integer',
          'minimum': 1,
          'maximum': 1000,
          'description':
              'Maximum number of analyzed line A edges for "edge_times" and '
              '"edge_delay". Defaults to 100.',
        },
      },
      'required': ['channel'],
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'analyzer_measure',
      );
      logger.log(
        'Call: channel=${args['channel']} channel_b=${args['channel_b']} '
        'action=${args['action']} edge=${args['edge']} '
        'start=${args['start_seconds']} end=${args['end_seconds']}',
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
          result = <String, dynamic>{
            'error': 'analyzer_measure failed: $error',
          };
        }
      }
      logger.log(
        'Result: line=${result['line']} label=${result['label']} '
        'action=${result['action']} edgeCount=${result['edgeCount']} '
        'transitionCount=${result['transitionCount']} '
        'error=${result['error'] ?? '-'}',
      );
      logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

AnalyzerMeasureRequest _requestFromArgs(Map<String, dynamic> args) {
  final action = AnalyzerMeasureAction.parse(_string(args['action']));
  final edge = _edge(args['edge'], fallback: 'rising', allowBoth: true);
  return AnalyzerMeasureRequest(
    action: action,
    channel: _string(args['channel']),
    channelB: _string(args['channel_b']),
    edge: action == AnalyzerMeasureAction.edgeTimes
        ? edge
        : (edge == 'both' ? 'rising' : edge),
    edgeB: _edge(args['edge_b'], fallback: 'rising', allowBoth: false),
    edgeIndex: _integer(args['edge_index'], fallback: 0).clamp(0, 1000000),
    startSeconds: _number(args['start_seconds']),
    endSeconds: _number(args['end_seconds']),
    maxItems: _integer(args['max_items'], fallback: 100).clamp(1, 1000),
  );
}

String? _string(Object? value) {
  if (value is num) return value.toString();
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _edge(
  Object? value, {
  required String fallback,
  required bool allowBoth,
}) {
  final edge = _string(value)?.toLowerCase();
  if (edge == 'rising' || edge == 'falling') return edge!;
  if (edge == 'both' && allowBoth) return 'both';
  return fallback;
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
