/// AI tool that fits a channel's vertical scale to the ADC range.
///
/// The tool is a thin wrapper around the host's vertical-scale fit provider.
/// The provider owns the SCPI access and the re-acquisition; this file only
/// validates the arguments, logs the call and forwards it.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';

/// Fits one channel's vertical scale to the ADC range and re-acquires.
///
/// The provider returns the resulting state as a JSON-safe map. When
/// [channel] is omitted, the provider uses the first acquired channel.
typedef VerticalScaleFitProvider =
    Future<Map<String, dynamic>> Function({String? channel});

/// Creates the `fit_vertical_scale` tool for the audio and digital agents.
Tool<Map<String, dynamic>> createFitVerticalScaleTool({
  VerticalScaleFitProvider? fit,
  String agentName = 'unknown',
}) {
  final provider = fit;
  return Tool<Map<String, dynamic>>(
    name: 'fit_vertical_scale',
    description:
        'Fits the vertical scale of one acquired channel to the ADC range '
        'before a waveform-shape conclusion. It measures the channel several '
        'times, applies a coarse 1-2-5 step (and, when needed, the offset), '
        'then tries the exact intermediate V/div and verifies the read-back '
        'until the waveform uses most of the ADC range without touching the '
        'ADC rails. It then re-acquires and returns the fresh measurements. '
        'It never changes the timebase, trigger or acquisition mode. Use it '
        'whenever '
        'the current capture uses too little of the ADC range (a quantised '
        'sine can look like a square wave) and for every measurement that '
        'must keep the current timebase. Use Auto Setup (ASET) instead only '
        'when the measurement may change the timebase. The tool changes '
        'instrument state, so it needs autonomous permission; without '
        'permission return a requestedAction. Optional argument: channel '
        '(ch1-ch4); omit it to use the first acquired channel. Returns '
        '`changed`, the new and previous V/div and offset, `adcUsagePercent`, '
        '`adcUsageReliable`, `atFinestSafeScale` (true means the fitted V/div '
        'is the finest 1-2-5 step that keeps the waveform inside the ADC '
        'range; do not propose a finer step), `timebaseChanged` (always '
        'false), the applied steps and, when the scale changed, the fresh '
        'acquisition summary in `measurements`.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'channel': {
          'type': 'string',
          'enum': ['ch1', 'ch2', 'ch3', 'ch4'],
          'description':
              'Acquired channel to fit. Omit it to use the first channel '
              'that has waveform data.',
        },
      },
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'fit_vertical_scale',
      );
      final channel = _stringArg(args, 'channel');
      final result = provider == null
          ? <String, dynamic>{
              'error':
                  'Vertical-scale fitting is not available in this context.',
            }
          : await provider(channel: channel);
      logger.logToolCall(
        input: {'channel': channel},
        output: {
          if (result['channel'] != null) 'channel': result['channel'],
          if (result['changed'] != null) 'changed': result['changed'],
          if (result['adcUsagePercent'] != null)
            'adcUsagePercent': result['adcUsagePercent'],
          if (result['adcUsageReliable'] != null)
            'adcUsageReliable': result['adcUsageReliable'],
          if (result['error'] != null) 'error': result['error'],
        },
      );
      return result;
    },
  );
}

String? _stringArg(Map<String, dynamic> args, String key) {
  final value = args[key];
  if (value is String) {
    final trimmed = value.trim();
    return trimmed.isEmpty ? null : trimmed;
  }
  return null;
}
