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
import 'audio_tools.dart' show macroAudioAnalysisToolNames;
import 'macro_audio_analysis_plan.dart';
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
        'Agent. Use it for an explicit frequency or amplitude list (1-50 '
        'values) or a start/stop range with a point count when at least one '
        'non-level metric is requested, more than one distinct metric (for '
        'example gain and THD, gain and phase, or a THD-only list) must be '
        'measured at every point, or the sequence should be repeatable as a '
        'macro. The tool returns the complete point rows and host-side sweep '
        'analysis (gain peak/-3 dB/bandwidth/Q/unity crossover, phase range '
        'and group delay, amplitude gain variation/1 dB compression/THD versus '
        'level and level min/max/mean), and the host restores the scope and '
        'generator state after the run. Prefer measure_frequency_series for a '
        'plain level-only list, analyze_frequency_sweep for a standard Bode '
        'response and measure_amplitude_sweep for a standard amplitude sweep; '
        'never combine macro_agent with one of them for the same sequence. '
        'Pass either the COMPLETE explicit value list in measurement order or '
        'a start/stop range with pointCount and spacing; default spacing is '
        'linear, use logarithmic only when the user asks for it. Gain, phase, '
        'delay, input_thd and input_dc require distinct outputChannel and '
        'inputChannel. If the user did not name the input channel for a '
        'reference metric, or did not name the generator waveform/amplitude/'
        'offset and did not say to keep the current settings, do not guess: '
        'submit needsInput instead of calling this tool. The result contains '
        '`points` (one row per planned point with frequencyHz or amplitudeVpp, '
        'the requested metrics, derived gainRatio/gainLinear, delaySeconds, '
        'voutVppRmsRatio, valid and note), `analysis`, `summary`, '
        '`missingMetrics` and `warnings`. For a read-only single-acquisition '
        'analysis use mode audio_analysis with an analyses list of '
        '{tool, arguments} entries; it runs the chosen single-acquisition '
        'audio tools on one fresh acquisition snapshot, changes no scope or '
        'generator setting, needs no autonomous permission, and returns the '
        'structured results in analyses. Call it at most twice per analysis.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'mode': {
          'type': 'string',
          'enum': ['frequency_sweep', 'amplitude_sweep', 'audio_analysis'],
          'description':
              'frequency_sweep measures the metrics at each frequency; '
              'amplitude_sweep measures them at each generator amplitude at a '
              'fixed frequency; audio_analysis runs read-only single-'
              'acquisition analyses from the analyses list on one snapshot.',
        },
        'analyses': {
          'type': 'array',
          'minItems': 1,
          'maxItems': 50,
          'description':
              'Read-only single-acquisition analyses for mode audio_analysis. '
              'Each entry names an audio analysis tool and its arguments; all '
              'entries run on one fresh acquisition snapshot without changing '
              'scope or generator settings.',
          'items': {
            'type': 'object',
            'properties': {
              'tool': {'type': 'string', 'enum': macroAudioAnalysisToolNames},
              'arguments': {
                'type': 'object',
                'description':
                    'Tool arguments as key/value pairs with string, number or '
                    'boolean values, for example {"channel": "ch1"}.',
              },
            },
            'required': ['tool'],
          },
        },
        'frequenciesHz': {
          'type': 'array',
          'items': {'type': 'number'},
          'minItems': 1,
          'maxItems': 50,
          'description':
              'The complete explicit frequency list for a frequency sweep, '
              'in measurement order (values may be in any order). Compute it '
              'from the user request or use startFrequencyHz/stopFrequencyHz '
              'with pointCount and spacing.',
        },
        'startFrequencyHz': {
          'type': 'number',
          'description':
              'Start frequency of a range-derived frequency sweep; use with '
              'stopFrequencyHz, pointCount and optional spacing.',
        },
        'stopFrequencyHz': {
          'type': 'number',
          'description':
              'Stop frequency of a range-derived frequency sweep; use with '
              'startFrequencyHz and pointCount.',
        },
        'amplitudesVpp': {
          'type': 'array',
          'items': {'type': 'number'},
          'minItems': 1,
          'maxItems': 50,
          'description':
              'The complete explicit generator amplitude list in Vpp for an '
              'amplitude sweep, in measurement order.',
        },
        'startAmplitudeVpp': {
          'type': 'number',
          'description':
              'Start amplitude of a range-derived amplitude sweep; use with '
              'stopAmplitudeVpp, amplitudeSweepFrequencyHz and pointCount.',
        },
        'stopAmplitudeVpp': {
          'type': 'number',
          'description':
              'Stop amplitude of a range-derived amplitude sweep; use with '
              'startAmplitudeVpp and pointCount.',
        },
        'pointCount': {
          'type': 'integer',
          'minimum': 2,
          'maximum': 50,
          'description':
              'Number of points of a range-derived sweep (both endpoints '
              'included). Not used with an explicit value list.',
        },
        'spacing': {
          'type': 'string',
          'enum': ['linear', 'logarithmic'],
          'description':
              'Spacing of a range-derived sweep. Default linear; use '
              'logarithmic only when the user asks for it.',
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
              'phase',
              'delay',
              'thd',
              'input_thd',
              'thd_n',
              'sinad',
              'snr',
              'level_vpp',
              'level_rms',
              'crest_factor',
              'fundamental',
              'output_dc',
              'input_dc',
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
              'Required for gain, phase, delay, input_thd and input_dc and '
              'must differ from outputChannel.',
        },
        'includeLevels': {
          'type': 'boolean',
          'description':
              'Also append vinVpp, vinRms, voutVpp, voutRms, vinDcV and '
              'voutDcV per point.',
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
            'waveform': {'type': 'string', 'enum': macroPlanGeneratorWaveforms},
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
      'required': ['mode'],
    }),
    onCall: (args) async {
      final logger = AppLogger(agentName: agentName, toolName: 'macro_agent');
      final modeText = (args['mode'] as String?)?.trim().toLowerCase();
      if (modeText == MacroMeasurementMode.audioAnalysis.wireName) {
        final AudioMacroAnalysisPlan plan;
        try {
          plan = normalizeAudioMacroAnalysisPlan(args);
        } on MacroMeasurementPlanException catch (error) {
          logger.logToolCall(
            input: {'mode': args['mode'], 'analyses': args['analyses']},
            output: {'ok': false, 'error_code': error.code},
          );
          return <String, dynamic>{
            'ok': false,
            'error_code': error.code,
            'error': error.message,
            if (error.needsInput != null) 'needsInput': error.needsInput,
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
        if (isCancelled()) {
          return <String, dynamic>{
            'ok': false,
            'error': 'The audio analysis sequence was cancelled.',
          };
        }
        countCall?.call();
        try {
          final run = await runPlan(
            envelope: plan.toEnvelope(),
            spec: plan.toRunSpec(),
            autonomous: autonomous(),
            cancelToken: cancelToken(),
          );
          final result = buildAudioAnalysisToolResult(plan: plan, run: run);
          onResult(result);
          logger.logToolCall(
            input: {
              'mode': MacroMeasurementMode.audioAnalysis.wireName,
              'analysis_count': plan.analyses.length,
            },
            output: {
              'ok': result['ok'],
              'executed_count': result['executedCount'],
            },
          );
          return result;
        } on Object catch (error) {
          logger.error('Audio analysis sequence failed: $error');
          return <String, dynamic>{
            'ok': false,
            'error_code': 'MACRO_RUN_FAILED',
            'error': 'The audio analysis sequence failed: $error',
          };
        }
      }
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
