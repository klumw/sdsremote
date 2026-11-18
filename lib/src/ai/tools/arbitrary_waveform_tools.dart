/// Tools for the signal-generator waveform designer.
///
/// The tools separate deterministic validation/preview from the hardware
/// upload. The agent must preview a design before it may apply it.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../signal_generator/arbitrary_waveform.dart';

/// Returns the live signal-generator context for the designer.
typedef ArbContextProvider = Map<String, dynamic> Function();

/// Validates and synthesizes a design without touching hardware.
typedef ArbPreviewProvider =
    Map<String, dynamic> Function(ArbDesignRequest request);

/// Uploads and applies a design to the connected generator.
typedef ArbApplyProvider =
    Future<Map<String, dynamic>> Function(ArbDesignRequest request);

/// Callback used by the chat controller to collect structured results.
typedef ArbToolResultCallback = void Function(Map<String, dynamic> result);

/// Schema shared by the preview and apply tools.
Schema _designSchema() => Schema.fromMap({
  'type': 'object',
  'properties': <String, dynamic>{
    'channel': {'type': 'integer', 'minimum': 1, 'maximum': 2},
    'slot': {'type': 'integer', 'minimum': 1},
    'formula': {'type': 'string'},
    'frequencyHz': {'type': 'number'},
    'amplitudeVpp': {'type': 'number'},
    'offsetV': {'type': 'number'},
    'phaseDeg': {'type': 'number'},
    'dcMode': {
      'type': 'string',
      'enum': ['remove', 'keep'],
    },
    'normalization': {
      'type': 'string',
      'enum': ['peak', 'none'],
    },
  },
  'required': ['formula', 'frequencyHz', 'amplitudeVpp', 'offsetV'],
});

Tool<Map<String, dynamic>> createArbWaveformContextTool({
  required ArbContextProvider readContext,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'read_signal_generator_context',
    description:
        'Return the connected generator family, model, selected channel, '
        'current channel settings, arbitrary-waveform capabilities and '
        'documented limits. Read-only; call it when those values are needed.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': <String, dynamic>{},
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'read_signal_generator_context',
      );
      final result = readContext();
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

Tool<Map<String, dynamic>> createArbWaveformPreviewTool({
  required ArbPreviewProvider preview,
  String agentName = 'unknown',
  ArbToolResultCallback? onToolResult,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'preview_arbitrary_waveform',
    description:
        'Validate a waveform formula and return its normalized statistics, '
        'warnings and a short preview. This never changes the generator. '
        'Always preview a design before applying it.',
    inputSchema: _designSchema(),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'preview_arbitrary_waveform',
      );
      final request = ArbDesignRequest.fromJson(args);
      final result = preview(request);
      onToolResult?.call(result);
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

Tool<Map<String, dynamic>> createArbWaveformApplyTool({
  required ArbApplyProvider apply,
  required bool Function() isApplyAllowed,
  required bool Function(String signature) hasPreview,
  String agentName = 'unknown',
  ArbToolResultCallback? onToolResult,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'apply_arbitrary_waveform',
    description:
        'Upload and apply a previously previewed arbitrary waveform. Only call '
        'this when the latest user request explicitly asks to generate, '
        'output, apply or upload the waveform. Payloads without that intent '
        'must be submitted as a design for the user to apply.',
    inputSchema: _designSchema(),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'apply_arbitrary_waveform',
      );
      final request = ArbDesignRequest.fromJson(args);
      Map<String, dynamic> result;
      if (!isApplyAllowed()) {
        result = {
          'ok': false,
          'operation': 'apply',
          'error_code': 'CONFIRM_REQUIRED',
          'error':
              'The latest request does not explicitly ask to apply the '
              'waveform. Submit the design and tell the user to press '
              'Upload & Apply.',
        };
      } else if (!hasPreview(request.signature)) {
        result = {
          'ok': false,
          'operation': 'apply',
          'error_code': 'PREVIEW_REQUIRED',
          'error': 'Preview this exact design before applying it.',
        };
      } else {
        result = await apply(request);
      }
      onToolResult?.call(result);
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

Tool<Map<String, dynamic>> createSubmitArbWaveformDesignTool({
  required void Function(Map<String, dynamic> submission) onSubmission,
  String agentName = 'unknown',
  ArbToolResultCallback? onToolResult,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'submit_waveform_design',
    description:
        'Submit the final waveform design exactly once. Include the formula, '
        'all generator settings, a short summary, warnings and whether the '
        'design was applied. The desktop UI renders this as a design card '
        'with Load and Upload & Apply actions.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': <String, dynamic>{
        'summary': {'type': 'string'},
        'formula': {'type': 'string'},
        'channel': {'type': 'integer', 'minimum': 1, 'maximum': 2},
        'slot': {'type': 'integer', 'minimum': 1},
        'frequencyHz': {'type': 'number'},
        'amplitudeVpp': {'type': 'number'},
        'offsetV': {'type': 'number'},
        'phaseDeg': {'type': 'number'},
        'dcMode': {
          'type': 'string',
          'enum': ['remove', 'keep'],
        },
        'normalization': {
          'type': 'string',
          'enum': ['peak', 'none'],
        },
        'warnings': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'assumptions': {
          'type': 'array',
          'items': {'type': 'string'},
        },
        'applied': {'type': 'boolean'},
        'needsInput': {'type': 'string'},
        'requestedAction': {'type': 'string'},
        'error': {'type': 'string'},
      },
      'required': [
        'summary',
        'formula',
        'frequencyHz',
        'amplitudeVpp',
        'offsetV',
      ],
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'submit_waveform_design',
      );
      final result = <String, dynamic>{
        'ok': true,
        'operation': 'submit',
        ...args,
      };
      onSubmission(result);
      onToolResult?.call(result);
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}
