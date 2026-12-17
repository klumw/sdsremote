import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../agents/instrument_agent.dart';

/// Creates the tool that wraps the VXI-11 instrument agent.
///
/// The [vxiAgent] is captured in the closure so the tool can delegate
/// prompts to the instrument agent.
///
/// [description] overrides the shared description for agents with a narrower
/// instrument scope, for example the Digital Panel agent.
Tool<Map<String, dynamic>> createScpiAgentTool(
  InstrumentAgent vxiAgent, {
  String agentName = 'unknown',
  String? description,
}) {
  final waveformRefreshDescription = vxiAgent.hasWaveformRefresh
      ? 'A successful scope setting change automatically refreshes the '
            'waveform acquisition; the result then contains `waveformUpdate` '
            'with the new measurements. Use that update instead of acquiring '
            'again.'
      : 'A successful scope setting change does not refresh a waveform; the '
            'result contains no `waveformUpdate`. Report the set value and '
            'query current values through this tool instead.';
  return Tool<Map<String, dynamic>>(
    name: 'scpi_instrument_agent',
    description:
        description ??
        'Send SCPI commands and queries to the connected instrument or the '
            'separate signal generator. Use this tool when you need to interact '
            'with an instrument. Describe what you want to do in natural language; '
            'the instrument agent selects the device, validates the command '
            'against the active device profile and handles the communication. '
            'Do not use it for app-computed measurements from the acquisition; '
            'prefer the matching measurement specialist for measured values. Use '
            'it for live register/status values and settings the analysis '
            'pipeline does not provide. '
            'Read-only queries of the signal generator\'s current settings, '
            'outputs, limits and connection state are always allowed. The '
            'generator is a separate device; if a request could refer to either '
            'the generator or the oscilloscope, ask which device and channel are '
            'meant first. '
            '$waveformRefreshDescription',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'prompt': {
          'type': 'string',
          'description':
              'Describe what you want to do with the instrument in natural '
              'language, e.g. "Send the command C1:TRA OFF" or '
              '"Query the device identification with *IDN?"',
        },
      },
      'required': ['prompt'],
    }),
    onCall: (args) async {
      final prompt = args['prompt'] as String;
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'scpi_instrument_agent',
      );
      final response = await vxiAgent.send(prompt);
      final waveformUpdate = vxiAgent.lastWaveformUpdate;
      final output = <String, dynamic>{
        'response': response,
        'waveformUpdate': ?waveformUpdate,
      };
      logger.logToolCall(input: args, output: output);
      return output;
    },
  );
}
