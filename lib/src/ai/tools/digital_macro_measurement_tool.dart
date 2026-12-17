/// Digital Agent tool that delegates a digital measurement sequence to the
/// Macro Agent.
///
/// The Digital Agent passes an explicit plan; the Macro Agent composes and
/// runs a macro script that reads the native `PAVA` quantities; the host
/// converts the typed arrays into point rows. The tool returns those rows so
/// the Digital Agent can attach them as `sweepPoints`.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../macro/macro_measurement_runner.dart';
import '../cancellation.dart';
import 'digital_macro_measurement_plan.dart';

/// Runs one normalized digital plan through the Macro Agent.
typedef DigitalMacroMeasurementPlanProvider =
    Future<MacroMeasurementRunResult> Function({
      required Map<String, Object?> envelope,
      required MacroMeasurementRunSpec spec,
      required bool autonomous,
      CancellationToken? cancelToken,
    });

/// Registers the `macro_agent` tool on the Digital Agent.
Tool<Map<String, dynamic>> createDigitalMacroMeasurementAgentTool({
  required DigitalMacroMeasurementPlanProvider runPlan,
  required bool Function() autonomous,
  required bool Function() isCancelled,
  required CancellationToken? Function() cancelToken,
  required void Function(Map<String, dynamic> result) onResult,
  bool Function()? canCall,
  void Function()? countCall,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'macro_agent',
    description:
        'Delegates an explicit multi-point digital measurement sequence to '
        'the Macro Agent. Use it for an amplitude sweep (explicit amplitude '
        'list at a fixed frequency), for a sequence that must be repeatable '
        'as a macro, or when measure_digital_frequency_series is unavailable. '
        'For an explicit frequency list that only needs the standard nine '
        'metrics (pkpk, top, base, max, min, rise, fall, freq, duty), use '
        'measure_digital_frequency_series instead and never call both for the '
        'same list. Pass the COMPLETE explicit value list (2-50 values) that '
        'you computed from the request; never let the macro choose the '
        'spacing. Default to linear spacing; use logarithmic only when the '
        'user asks for it. Do not use it for a single-value measurement or '
        'for a continuous sweep. This path needs autonomous permission; '
        'without it return a requestedAction instead of calling. The result '
        'contains `points` (one row per planned point with frequencyHz or '
        'amplitudeVpp, the requested metrics in `measurements`, `valid` and '
        '`note`), `summary`, `missingMetrics` and `warnings`. Call it at most '
        'twice per analysis.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['frequency_sweep', 'amplitude_sweep'],
          'description':
              'frequency_sweep measures the metrics at each frequency; '
              'amplitude_sweep measures them at each generator amplitude at a '
              'fixed frequency.',
        },
        'frequenciesHz': {
          'type': 'array',
          'items': {'type': 'number'},
          'minItems': 2,
          'maxItems': 50,
          'description':
              'The complete explicit frequency list for a frequency sweep, '
              'strictly ascending. Compute it from the user request; default '
              'to linear spacing and include both endpoints.',
        },
        'amplitudesVpp': {
          'type': 'array',
          'items': {'type': 'number'},
          'minItems': 2,
          'maxItems': 50,
          'description':
              'The complete explicit generator amplitude list in Vpp for an '
              'amplitude sweep, strictly ascending.',
        },
        'amplitudeSweepFrequencyHz': {
          'type': 'number',
          'description': 'The fixed generator frequency of an amplitude sweep.',
        },
        'metrics': {
          'type': 'array',
          'items': {
            'type': 'string',
            'enum': [
              'pkpk',
              'top',
              'base',
              'max',
              'min',
              'rise',
              'fall',
              'freq',
              'duty',
            ],
          },
          'minItems': 1,
          'description':
              'The digital metrics measured at every point. pkpk/top/base/'
              'max/min are voltages in V, rise/fall are times in s, freq is '
              'in Hz and duty in percent.',
        },
        'channel': {
          'type': 'string',
          'enum': ['ch1', 'ch2', 'ch3', 'ch4'],
          'description':
              'The scope channel that carries the digital signal. Use the '
              'requested channel; ch1 when the request does not name one.',
        },
        'generator': {
          'type': 'object',
          'properties': {
            'mode': {
              'type': 'string',
              'enum': ['current', 'configure'],
              'description':
                  'current keeps the configured waveform, amplitude and offset '
                  'and changes only the frequency or amplitude. configure '
                  'requires waveform and amplitudeVpp.',
            },
            'waveform': {
              'type': 'string',
              'enum': ['sine', 'square', 'triangle', 'ramp', 'pulse'],
            },
            'amplitudeVpp': {'type': 'number'},
            'offsetV': {'type': 'number'},
            'channel': {
              'type': 'string',
              'enum': ['ch1', 'ch2'],
            },
          },
          'required': ['mode', 'channel'],
        },
        'settleSeconds': {
          'type': 'number',
          'minimum': 0.2,
          'maximum': 10,
          'description':
              'Settling time after each generator/timebase change. Default 1.',
        },
      },
      'required': ['mode', 'metrics', 'channel', 'generator'],
    }),
    onCall: (args) async {
      final logger = AppLogger(agentName: agentName, toolName: 'macro_agent');
      if (!autonomous()) {
        return <String, dynamic>{
          'ok': false,
          'error_code': 'NEEDS_AUTONOMY',
          'error':
              'The macro measurement sequence needs autonomous permission.',
          'requestedAction': <String, dynamic>{
            'type': 'sequence',
            'description':
                'Run a generator-driven digital measurement sequence with '
                'the Macro Agent.',
          },
        };
      }
      if (canCall?.call() == false) {
        return <String, dynamic>{
          'ok': false,
          'error_code': 'TOOL_LIMIT',
          'error':
              'macro_agent can be called at most twice per digital analysis.',
        };
      }

      final DigitalMacroMeasurementPlan plan;
      try {
        plan = normalizeDigitalMacroMeasurementPlan(args);
      } on MacroMeasurementPlanException catch (error) {
        logger.logToolCall(
          input: {'mode': args['mode'], 'metrics': args['metrics']},
          output: {'ok': false, 'error_code': error.code},
        );
        return <String, dynamic>{
          'ok': false,
          'error_code': error.code,
          'error': error.message,
          if (error.needsInput != null) 'needsInput': error.needsInput,
        };
      }

      if (isCancelled()) {
        return <String, dynamic>{
          'ok': false,
          'error': 'The macro measurement sequence was cancelled.',
        };
      }

      countCall?.call();
      try {
        final run = await runPlan(
          envelope: plan.toEnvelope(),
          spec: plan.toRunSpec(),
          autonomous: true,
          cancelToken: cancelToken(),
        );
        final result = buildDigitalMacroMeasurementToolResult(
          plan: plan,
          run: run,
        );
        onResult(result);
        logger.logToolCall(
          input: {
            'mode': plan.mode.wireName,
            'point_count': plan.xValues.length,
            'metrics': <String>[
              for (final metric in plan.metrics) metric.wireName,
            ],
          },
          output: {
            'ok': result['ok'],
            'measured_points': result['measuredPoints'],
            'missing_metrics': (result['missingMetrics'] as List).length,
          },
        );
        return result;
      } on Object catch (error) {
        logger.error('Macro measurement sequence failed: $error');
        return <String, dynamic>{
          'ok': false,
          'error_code': 'MACRO_RUN_FAILED',
          'error': 'The macro measurement sequence failed: $error',
        };
      }
    },
  );
}
