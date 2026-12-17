/// Audio Agent tool that delegates a measurement sequence to the Macro Agent.
///
/// The Audio Agent passes an explicit plan; the Macro Agent composes and runs a
/// macro script; the host converts the typed arrays into point rows. The tool
/// returns those rows so the Audio Agent can attach them as `sweepPoints`.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../../core/logger.dart';
import '../../../macro/macro_measurement_runner.dart';
import '../../cancellation.dart';
import 'macro_measurement_plan.dart';

/// Runs one normalized plan through the Macro Agent.
typedef MacroMeasurementPlanProvider =
    Future<MacroMeasurementRunResult> Function({
      required Map<String, Object?> envelope,
      required MacroMeasurementRunSpec spec,
      required bool autonomous,
      CancellationToken? cancelToken,
    });

/// Registers the `macro_agent` tool on the Audio Agent.
Tool<Map<String, dynamic>> createMacroMeasurementAgentTool({
  required MacroMeasurementPlanProvider runPlan,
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
        'Delegates an explicit multi-point measurement sequence to the Macro '
        'Agent. Use it for an explicit frequency or amplitude list (or a range '
        'with a point count) when at least one non-level metric is requested, '
        'more than one distinct metric (for example gain and THD) must be '
        'measured at every point, or the sequence should be repeatable as a '
        'macro. Do not use it for a level-only frequency list (use '
        'measure_frequency_series), a single-value measurement, a continuous '
        'frequency response or Bode response that needs phase, group delay, '
        '-3 dB bandwidth or Q (use analyze_frequency_sweep), or a fixed-frequency '
        'amplitude sweep asking for compression, gain variation or '
        'THD-versus-level (use measure_amplitude_sweep). '
        'Pass the COMPLETE explicit value list (2-50 values) that you computed '
        'from the request; never let the macro choose the spacing. Default to '
        'linear spacing; use logarithmic only when the user asks for it. '
        'Gain requires distinct outputChannel and inputChannel. If the user did '
        'not name the gain input channel, or did not name the generator '
        'waveform/amplitude/offset and did not say to keep the current '
        'settings, do not guess: submit needsInput instead of calling this '
        'tool. The result contains `points` (one row per planned point with '
        'frequencyHz or amplitudeVpp, gainDb, gainRatio, thdPercent, '
        'thdPlusNoisePercent, sinadDb, snrDb, level values, valid and note), '
        '`summary`, `missingMetrics` and `warnings`. Call it at most twice per '
        'analysis and never together with a sweep tool for the same sequence.',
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
              'gain',
              'thd',
              'thd_n',
              'sinad',
              'snr',
              'level_vpp',
              'level_rms',
            ],
          },
          'minItems': 1,
          'description': 'The metrics measured at every point.',
        },
        'outputChannel': {
          'type': 'string',
          'enum': ['ch1', 'ch2', 'ch3', 'ch4'],
          'description':
              'The channel that carries the DUT output. All output metrics '
              'are measured on this channel.',
        },
        'inputChannel': {
          'type': 'string',
          'enum': ['ch1', 'ch2', 'ch3', 'ch4'],
          'description':
              'The channel that carries the DUT input/generator signal. '
              'Required for gain and must differ from outputChannel.',
        },
        'includeLevels': {
          'type': 'boolean',
          'description':
              'Also append vinVpp, vinRms, voutVpp and voutRms per point.',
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
              'enum': ['sine', 'square', 'triangle', 'sawtooth'],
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
      'required': ['mode', 'metrics', 'outputChannel', 'generator'],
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
            'type': 'sweep',
            'description':
                'Run a generator-driven measurement sequence with the '
                'Macro Agent.',
          },
        };
      }
      if (canCall?.call() == false) {
        return <String, dynamic>{
          'ok': false,
          'error_code': 'TOOL_LIMIT',
          'error':
              'macro_agent can be called at most twice per audio analysis.',
        };
      }

      final MacroMeasurementPlan plan;
      try {
        plan = normalizeMacroMeasurementPlan(args);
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
        final result = buildMacroMeasurementToolResult(plan: plan, run: run);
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
