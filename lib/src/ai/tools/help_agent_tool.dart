/// Tool that lets another agent delegate application questions to the
/// manual-based [HelpAgent].
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../agents/help_agent.dart';

/// Creates the `help_agent` tool.
///
/// The [helpAgent] holds the complete SDS-Remote manual in its system prompt,
/// so it can answer operation questions about the Digital Panel and the rest
/// of the application. It does not measure, read the acquisition or change the
/// instrument.
Tool<Map<String, dynamic>> createHelpAgentTool(
  HelpAgent helpAgent, {
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'help_agent',
    description:
        'Answers questions about SDS-Remote from the user manual, including '
        'the Digital Panel: how to enable digital mode, select D0-D15, set '
        'the logic threshold, use markers and the bus display, and what each '
        'panel control does. Use it for application operation and documented '
        'behaviour questions. It does not measure the signal, read the '
        'current acquisition or change the instrument; use analyzer_data, '
        'analyzer_measure and scpi_instrument_agent for those.',
    inputSchema: Schema.fromMap(<String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'query': <String, dynamic>{
          'type': 'string',
          'description':
              'A focused question about the application or the Digital '
              'Panel, for example "How do I set the logic threshold for '
              'D8-D15?" or "What does the Decode section change?".',
        },
      },
      'required': <String>['query'],
    }),
    onCall: (args) async {
      final query = (args['query'] as String?)?.trim() ?? '';
      final logger = AppLogger(agentName: agentName, toolName: 'help_agent');
      if (query.isEmpty) {
        return <String, dynamic>{'error': 'The help query is empty.'};
      }
      try {
        final response = (await helpAgent.send(query)).trim();
        logger.logToolCall(
          input: {'query': query},
          output: {'response': response},
        );
        if (response.isEmpty) {
          return <String, dynamic>{
            'error': 'The help agent returned no answer.',
          };
        }
        return <String, dynamic>{'response': response};
      } on Object catch (error) {
        logger.error('help_agent failed: $error');
        return <String, dynamic>{'error': 'help_agent failed: $error'};
      }
    },
  );
}
