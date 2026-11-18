/// Tools for the signal-generator waveform designer.
///
/// The tools separate deterministic validation/preview from the hardware
/// upload. The agent must preview a design before it may apply it. A design
/// can be a formula or a hand-drawn waveform supplied by the chat UI.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../signal_generator/arbitrary_waveform.dart';

/// Returns the live signal-generator context for the designer.
typedef ArbContextProvider = Map<String, dynamic> Function();

/// Returns the current hand-drawn waveform, if one is attached.
typedef ArbDrawingProvider = List<double>? Function();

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
    'useDrawing': {'type': 'boolean'},
    'smoothDrawing': {'type': 'boolean'},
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
  'required': ['frequencyHz', 'amplitudeVpp', 'offsetV'],
});

Map<String, dynamic> _toolError(
  String operation,
  String code,
  String message,
) => {
  'ok': false,
  'operation': operation,
  'error_code': code,
  'error': message,
};

({ArbDesignRequest? design, String? errorCode, String? error}) _resolveDesign(
  Map<String, dynamic> args,
  ArbDrawingProvider readDrawing,
  bool Function() isDrawingAttached,
  bool Function() smoothDrawingRequested,
) {
  final request = ArbDesignRequest.fromJson(args);
  final explicitUseDrawing = args['useDrawing'];
  final useDrawing =
      explicitUseDrawing == true ||
      (explicitUseDrawing != false && isDrawingAttached());
  if (useDrawing) {
    final drawing = readDrawing();
    if (drawing == null || drawing.length < 2) {
      return (
        design: null,
        errorCode: 'NO_DRAWING',
        error:
            'No hand-drawn waveform is attached. Ask the user to draw one '
            'first.',
      );
    }
    final smooth = smoothDrawingRequested() || args['smoothDrawing'] == true;
    return (
      design: request.copyWith(drawnSamples: drawing, smoothDrawing: smooth),
      errorCode: null,
      error: null,
    );
  }
  if (request.formula.trim().isEmpty) {
    return (
      design: null,
      errorCode: 'FORMULA_REQUIRED',
      error: 'Provide a formula or set useDrawing=true.',
    );
  }
  return (
    design: request.copyWith(smoothDrawing: false),
    errorCode: null,
    error: null,
  );
}

Tool<Map<String, dynamic>> createArbWaveformContextTool({
  required ArbContextProvider readContext,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'read_signal_generator_context',
    description:
        'Return the connected generator family, model, selected channel, '
        'current channel settings, arbitrary-waveform capabilities, documented '
        'limits and whether a hand-drawn waveform is attached. Read-only; call '
        'it when those values are needed.',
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
  required ArbDrawingProvider readDrawing,
  required bool Function() isDrawingAttached,
  required bool Function() smoothDrawingRequested,
  String agentName = 'unknown',
  ArbToolResultCallback? onToolResult,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'preview_arbitrary_waveform',
    description:
        'Validate a waveform formula or a hand-drawn waveform and return its '
        'normalized statistics, warnings and a short preview. Set '
        'useDrawing=true to use the waveform the user drew in the chat and '
        'smoothDrawing=true to clean it into one continuous curve. This '
        'never changes the generator. Always preview a design before applying '
        'it.',
    inputSchema: _designSchema(),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'preview_arbitrary_waveform',
      );
      final resolved = _resolveDesign(
        args,
        readDrawing,
        isDrawingAttached,
        smoothDrawingRequested,
      );
      final design = resolved.design;
      final result = design == null
          ? _toolError('preview', resolved.errorCode!, resolved.error!)
          : preview(design);
      onToolResult?.call(result);
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

Tool<Map<String, dynamic>> createArbWaveformApplyTool({
  required ArbApplyProvider apply,
  required ArbDrawingProvider readDrawing,
  required bool Function() isDrawingAttached,
  required bool Function() smoothDrawingRequested,
  required bool Function() isApplyAllowed,
  required bool Function(String signature) hasPreview,
  String agentName = 'unknown',
  ArbToolResultCallback? onToolResult,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'apply_arbitrary_waveform',
    description:
        'Upload and apply a previously previewed arbitrary waveform. Set '
        'useDrawing=true to use the waveform the user drew in the chat and '
        'smoothDrawing=true to clean it into one continuous curve. Only call '
        'this when the latest user request explicitly asks to generate, '
        'output, apply or upload the waveform. Payloads without that intent '
        'must be submitted as a design for the user to apply.',
    inputSchema: _designSchema(),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'apply_arbitrary_waveform',
      );
      final resolved = _resolveDesign(
        args,
        readDrawing,
        isDrawingAttached,
        smoothDrawingRequested,
      );
      final design = resolved.design;
      Map<String, dynamic> result;
      if (design == null) {
        result = _toolError('apply', resolved.errorCode!, resolved.error!);
      } else if (!isApplyAllowed()) {
        result = _toolError(
          'apply',
          'CONFIRM_REQUIRED',
          'The latest request does not explicitly ask to apply the waveform. '
              'Submit the design and tell the user to press Upload & Apply.',
        );
      } else if (!hasPreview(design.signature)) {
        result = _toolError(
          'apply',
          'PREVIEW_REQUIRED',
          'Preview this exact design before applying it.',
        );
      } else {
        result = await apply(design);
      }
      onToolResult?.call(result);
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}

Tool<Map<String, dynamic>> createSubmitArbWaveformDesignTool({
  required void Function(Map<String, dynamic> submission) onSubmission,
  required ArbDrawingProvider readDrawing,
  required bool Function() isDrawingAttached,
  required bool Function() smoothDrawingRequested,
  String agentName = 'unknown',
  ArbToolResultCallback? onToolResult,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'submit_waveform_design',
    description:
        'Submit the final waveform design exactly once. Include a formula or '
        'set useDrawing=true for a hand-drawn waveform; set '
        'smoothDrawing=true to return the drawing as a cleaned, continuous '
        'curve. Include all generator settings, a short summary, warnings and '
        'whether the design was applied. The desktop UI renders this as a '
        'design card with Load and Upload & Apply actions.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': <String, dynamic>{
        'summary': {'type': 'string'},
        'formula': {'type': 'string'},
        'useDrawing': {'type': 'boolean'},
        'smoothDrawing': {'type': 'boolean'},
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
      'required': ['summary', 'frequencyHz', 'amplitudeVpp', 'offsetV'],
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'submit_waveform_design',
      );
      final resolved = _resolveDesign(
        args,
        readDrawing,
        isDrawingAttached,
        smoothDrawingRequested,
      );
      final design = resolved.design;
      final result = design == null
          ? _toolError('submit', resolved.errorCode!, resolved.error!)
          : <String, dynamic>{
              'ok': true,
              'operation': 'submit',
              ...args,
              ...design.toJson(),
            };
      onSubmission(result);
      onToolResult?.call(result);
      await logger.logToolCall(input: args, output: result);
      return result;
    },
  );
}
