/// Digital Panel input form tool: shows a bundled form with native chat
/// widgets and returns the answers to the model.
///
/// The Waveform Agent's `present_input_form` takes its canonical form from a
/// planner session. This variant lets an agent define the form itself: the
/// model supplies the translated title, labels, help texts and option labels,
/// the host renders the same [MeasurementFormPrompt] widget the Waveform Agent
/// uses and the answers go back to the model.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../measurement_form.dart';
import '../planner/models/input_form.dart';

/// Creates the generic `present_input_form` tool.
Tool<Map<String, dynamic>> createInputFormTool({
  MeasurementFormProvider? requestForm,
  String agentName = 'unknown',
  void Function()? onLongRunningStart,
  void Function()? onLongRunningEnd,
}) {
  var formCounter = 0;
  return Tool<Map<String, dynamic>>(
    name: 'present_input_form',
    description:
        'Shows a bundled input form with native chat widgets (text, number, '
        'yes/no, single choice, multiple choice) above the chat input line and '
        'waits for the user. Use it whenever a request needs more than one '
        'value or a typed value, for example a complete trigger setup, a line '
        'or channel selection or several correction values; prefer it over a '
        'series of plain-text questions. Do not use it to authorize an '
        'instrument change: a form collects values only; ask for the change '
        'confirmation with request_user_choice afterwards. Define stable '
        'machine keys and option values and suitable types, units and ranges; '
        'translate only the title, labels, help texts and option labels. On '
        'submission the result contains submitted true and the answers map '
        '(key -> value). cancelled means the user dismissed the form. Never '
        'invent answers; use only the returned values.',
    inputSchema: Schema.fromMap(<String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'title': <String, dynamic>{
          'type': 'string',
          'description': 'Translated form title.',
        },
        'questions': <String, dynamic>{
          'type': 'array',
          'minItems': 1,
          'maxItems': hardMaxFormQuestions,
          'items': <String, dynamic>{
            'type': 'object',
            'properties': <String, dynamic>{
              'key': <String, dynamic>{
                'type': 'string',
                'description':
                    'Stable machine key; returned in the answers map.',
              },
              'label': <String, dynamic>{
                'type': 'string',
                'description': 'Translated question label.',
              },
              'type': <String, dynamic>{
                'type': 'string',
                'enum': const <String>[
                  'text',
                  'number',
                  'boolean',
                  'single_choice',
                  'multi_choice',
                ],
                'description': 'Input control type.',
              },
              'help': <String, dynamic>{
                'type': 'string',
                'description': 'Optional translated help text.',
              },
              'options': <String, dynamic>{
                'type': 'array',
                'items': <String, dynamic>{
                  'type': 'object',
                  'properties': <String, dynamic>{
                    'value': <String, dynamic>{
                      'type': 'string',
                      'description': 'Machine value returned in the answers.',
                    },
                    'label': <String, dynamic>{
                      'type': 'string',
                      'description': 'Translated option label.',
                    },
                  },
                  'required': const <String>['value', 'label'],
                },
                'description':
                    'Options of a single_choice or multi_choice question.',
              },
              'unit': <String, dynamic>{
                'type': 'string',
                'description': 'Optional unit shown next to a number field.',
              },
              'min': <String, dynamic>{
                'type': 'number',
                'description': 'Optional inclusive minimum of a number.',
              },
              'max': <String, dynamic>{
                'type': 'number',
                'description': 'Optional inclusive maximum of a number.',
              },
              'default': <String, dynamic>{
                'description': 'Optional default answer.',
              },
              'required': <String, dynamic>{
                'type': 'boolean',
                'description':
                    'Whether an answer is required before submission. '
                    'Defaults to true.',
              },
            },
            'required': const <String>['key', 'label', 'type'],
          },
        },
      },
      'required': const <String>['title', 'questions'],
    }),
    onCall: (args) async {
      final logger = AppLogger(
        agentName: agentName,
        toolName: 'present_input_form',
      );
      if (requestForm == null) {
        const result = <String, dynamic>{
          'error':
              'Input forms are not available in this context. Ask the '
              'questions as plain chat text instead.',
        };
        await logger.logToolCall(input: args, output: result);
        return result;
      }

      final InputForm form;
      try {
        form = _formFromArgs(args, ++formCounter);
      } on Object catch (error) {
        final result = <String, dynamic>{'error': 'Invalid input form: $error'};
        await logger.logToolCall(input: args, output: result);
        return result;
      }

      onLongRunningStart?.call();
      try {
        final MeasurementFormResult result = await requestForm(form);
        final Map<String, dynamic> output = result.cancelled
            ? <String, dynamic>{'submitted': false, 'cancelled': true}
            : <String, dynamic>{
                'submitted': true,
                'cancelled': false,
                'answers': result.answers,
              };
        logger.log(
          'Input form ${form.formId}: submitted=${output['submitted']} '
          'answerCount=${result.answers.length}',
        );
        await logger.logToolCall(input: args, output: output);
        return output;
      } finally {
        onLongRunningEnd?.call();
      }
    },
  );
}

InputForm _formFromArgs(Map<String, dynamic> args, int counter) {
  final title = _requiredString(args['title'], 'title');
  final rawQuestions = args['questions'];
  if (rawQuestions is! List || rawQuestions.isEmpty) {
    throw const FormatException('questions must contain at least one entry');
  }
  if (rawQuestions.length > hardMaxFormQuestions) {
    throw FormatException(
      'at most $hardMaxFormQuestions questions are allowed',
    );
  }
  final questions = <InputQuestion>[];
  for (var index = 0; index < rawQuestions.length; index++) {
    final raw = rawQuestions[index];
    if (raw is! Map) {
      throw FormatException('questions[$index] must be an object');
    }
    final map = <String, dynamic>{
      for (final entry in raw.entries) '${entry.key}': entry.value,
    };
    final type = InputQuestionType.fromWire(map['type']);
    final options = _optionsFromArgs(map['options'], type, index);
    questions.add(
      InputQuestion(
        key: _requiredString(map['key'], 'questions[$index].key'),
        label: _requiredString(map['label'], 'questions[$index].label'),
        help: _optionalString(map['help']),
        type: type,
        options: options,
        unit: _optionalString(map['unit']),
        min: _optionalNumber(map['min']),
        max: _optionalNumber(map['max']),
        defaultValue: _jsonSafeDefault(map['default']),
        required: map['required'] != false,
      ),
    );
  }
  return InputForm(
    formId: 'digital_form_$counter',
    title: title,
    questions: questions,
  );
}

List<InputOption>? _optionsFromArgs(
  Object? raw,
  InputQuestionType type,
  int index,
) {
  final needsOptions =
      type == InputQuestionType.singleChoice ||
      type == InputQuestionType.multiChoice;
  if (raw == null) {
    if (needsOptions) {
      throw FormatException(
        'questions[$index].options is required for ${type.wireName}',
      );
    }
    return null;
  }
  if (raw is! List || raw.isEmpty) {
    throw FormatException(
      'questions[$index].options must be a non-empty array',
    );
  }
  return <InputOption>[
    for (var optionIndex = 0; optionIndex < raw.length; optionIndex++)
      if (raw[optionIndex] is Map)
        InputOption(
          value: _requiredString(
            (raw[optionIndex] as Map)['value'],
            'questions[$index].options[$optionIndex].value',
          ),
          label: _requiredString(
            (raw[optionIndex] as Map)['label'],
            'questions[$index].options[$optionIndex].label',
          ),
        )
      else
        throw FormatException(
          'questions[$index].options[$optionIndex] must be an object',
        ),
  ];
}

Object? _jsonSafeDefault(Object? value) {
  if (value == null || value is String || value is num || value is bool) {
    return value;
  }
  if (value is List) {
    return <Object?>[
      for (final entry in value)
        if (entry is String || entry is num || entry is bool) entry,
    ];
  }
  return null;
}

String _requiredString(Object? value, String field) {
  final text = _optionalString(value);
  if (text == null) throw FormatException('$field is required');
  return text;
}

String? _optionalString(Object? value) {
  if (value is! String) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

double? _optionalNumber(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
}
