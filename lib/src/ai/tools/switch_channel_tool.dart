import 'package:dartantic_ai/dartantic_ai.dart';

import '../../app/app_config.dart' show channelCountFromChs;
import '../../core/logger.dart';
import '../../devices/device_agent_context.dart';
import '../../instrument/dart_vxi11.dart';
import '../../instrument/scpi_parser.dart';
import 'acquire_waveform_tool.dart';
import 'vxi11_tool.dart';

/// Creates the deterministic `switch_channel` tool for the Waveform Agent.
///
/// The tool owns the whole channel switch: it enables the target channel,
/// moves the trigger source while preserving the current trigger type and
/// holdoff, and disables the other displayed channels. Every step is verified
/// with a read-back; the old channel is never disabled before the target
/// channel is confirmed on.
Tool<Map<String, dynamic>> createSwitchChannelTool({
  required String? host,
  required DeviceAgentContext? deviceContext,
  ScpiCommandCallback? onCommandSent,
  WaveformAcquisitionProvider? acquireWaveform,
  Vxi11InstrumentBuilder? instrumentBuilder,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'switch_channel',
    description:
        'Switch the oscilloscope display to one channel in one deterministic, '
        'verified sequence. The tool enables the target channel, verifies it '
        'with a read-back, sets the trigger source to it while preserving the '
        'current trigger type and holdoff, verifies the trigger source, and '
        'then disables the other displayed channels. Use it for every channel '
        'switch instead of sending C<channel>:TRA or TRSE commands yourself. '
        'It returns the verified final state, every command it sent, and any '
        'partial failure. For a standalone channel-switch request, state the '
        'complete change (target channel, trigger source, other channels) and '
        'ask once in plain chat before calling. A channel switch required by '
        'a measurement the user requested is authorized by that request and '
        'needs no separate confirmation.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'channel': {
          'type': 'integer',
          'minimum': 1,
          'maximum': 4,
          'description':
              'Target analog channel (1-4). The tool enables it and makes it '
              'the trigger source unless switchTriggerSource is false.',
        },
        'keepOtherChannels': {
          'type': 'boolean',
          'description':
              'When true, other displayed channels stay on. Defaults to '
              'false: every other displayed channel is switched off.',
        },
        'switchTriggerSource': {
          'type': 'boolean',
          'description':
              'When true (default), the trigger source is set to the target '
              'channel. Set false only when the user explicitly wants the '
              'trigger source left unchanged.',
        },
      },
      'required': ['channel'],
    }),
    onCall: (args) => _switchChannel(
      args: Map<String, Object?>.from(args),
      host: host,
      deviceContext: deviceContext,
      onCommandSent: onCommandSent,
      acquireWaveform: acquireWaveform,
      instrumentBuilder: instrumentBuilder,
      agentName: agentName,
    ),
  );
}

Future<Map<String, dynamic>> _switchChannel({
  required Map<String, Object?> args,
  required String? host,
  required DeviceAgentContext? deviceContext,
  required ScpiCommandCallback? onCommandSent,
  required WaveformAcquisitionProvider? acquireWaveform,
  required Vxi11InstrumentBuilder? instrumentBuilder,
  required String agentName,
}) async {
  final logger = AppLogger(agentName: agentName, toolName: 'switch_channel');
  final input = Map<String, dynamic>.from(args);
  final rawChannel = args['channel'];
  final target = rawChannel is num ? rawChannel.toInt() : null;
  final keepOtherChannels = args['keepOtherChannels'] == true;
  final switchTriggerSource = args['switchTriggerSource'] != false;

  Map<String, dynamic> fail(String message, {String? step}) {
    return <String, dynamic>{
      'success': false,
      'targetChannel': target,
      'error': message,
      'failedStep': ?step,
    };
  }

  if (target == null || target < 1 || target > 4) {
    final result = fail('channel must be an integer between 1 and 4.');
    await logger.logToolCall(input: input, output: result);
    return result;
  }
  if (host == null || host.trim().isEmpty) {
    final result = fail('No VXI-11 host is configured; nothing was changed.');
    await logger.logToolCall(input: input, output: result);
    return result;
  }
  if (deviceContext == null) {
    final result = fail(
      'No device profile is loaded; the channel was not switched.',
    );
    await logger.logToolCall(input: input, output: result);
    return result;
  }

  final allowedChannels =
      deviceContext.profile.syntax.sourceChannelAllowedValues;
  if (allowedChannels.isNotEmpty && !allowedChannels.contains(target)) {
    final result = fail(
      'Channel $target is not supported by profile '
      '"${deviceContext.profileId}". Supported channels: '
      '${allowedChannels.join(', ')}.',
    );
    await logger.logToolCall(input: input, output: result);
    return result;
  }

  final gate = DeviceCommandGate(deviceContext, true);
  final instrument =
      instrumentBuilder?.call(host) ??
      Vxi11Instrument(host, sourceLabel: 'AI-tool($agentName)');
  final steps = <Map<String, dynamic>>[];
  final warnings = <String>[];
  var currentStep = 'initialize';
  var opened = false;
  var triggerSourceChanged = false;

  Future<String> read(String command) async {
    final validation = gate.validate(command, isQuery: true);
    if (validation != null && !validation.isValid) {
      throw _SwitchFailure(validation.error!.message);
    }
    onScpiCommandSent?.call(command, 'query');
    onCommandSent?.call(command, 'query');
    return instrument.queryString(command, maxLen: 4096);
  }

  Future<void> send(String command) async {
    final validation = gate.validate(command, isQuery: false);
    if (validation != null && !validation.isValid) {
      throw _SwitchFailure(validation.error!.message);
    }
    onScpiCommandSent?.call(command, 'write');
    onCommandSent?.call(command, 'write');
    await instrument.writeString(command);
    logger.log('SCPI write: $command (host: $host)');
  }

  Future<bool> readTrace(int channel) async =>
      ScpiParser.parseStatus(await read('C$channel:TRA?'));

  Future<({bool ok, int attempts})> ensureTrace(int channel, bool on) async {
    final command = 'C$channel:TRA ${on ? 'ON' : 'OFF'}';
    for (var attempt = 1; attempt <= 2; attempt++) {
      await send(command);
      if (await readTrace(channel) == on) {
        return (ok: true, attempts: attempt);
      }
    }
    return (ok: false, attempts: 2);
  }

  Future<({bool ok, int attempts})> ensureTriggerSource(
    String command,
    int channel,
  ) async {
    for (var attempt = 1; attempt <= 2; attempt++) {
      await send(command);
      final raw = await read('TRSE?');
      if (ScpiParser.parseTriggerSourceChannel(raw) == 'ch$channel') {
        return (ok: true, attempts: attempt);
      }
    }
    return (ok: false, attempts: 2);
  }

  try {
    await instrument.open(timeoutSeconds: 10.0);
    opened = true;

    currentStep = 'read_channel_count';
    var channelCount = allowedChannels.isEmpty
        ? 4
        : allowedChannels.reduce((a, b) => a > b ? a : b);
    try {
      final parsed = channelCountFromChs(await read('CHS?'));
      if (parsed != null && parsed > 0) {
        channelCount = parsed.clamp(1, channelCount);
      }
    } on Object catch (error) {
      warnings.add(
        'CHS? could not be read; using the profile channel list '
        '($channelCount). $error',
      );
    }

    currentStep = 'read_trigger_source';
    String? triggerType;
    String? currentTriggerSource;
    if (switchTriggerSource) {
      final raw = await read('TRSE?');
      final typeMatch = RegExp(
        r'^\s*TRSE\s+([A-Za-z]+)',
        caseSensitive: false,
      ).firstMatch(raw);
      if (typeMatch == null) {
        return fail(
          'The TRSE? response has no TRSE trigger type: "$raw". The channel '
          'was not switched.',
          step: currentStep,
        );
      }
      final sourceMatch = RegExp(
        r'\bSR\s*,\s*([^,\s]+)',
        caseSensitive: false,
      ).firstMatch(raw);
      if (sourceMatch == null) {
        return fail(
          'The TRSE? response has no SR source: "$raw". The channel was not '
          'switched.',
          step: currentStep,
        );
      }
      triggerType = typeMatch.group(1)!.toUpperCase();
      currentTriggerSource = sourceMatch.group(1)!.toUpperCase();
      if (triggerType == 'TV' || triggerType == 'SERIAL') {
        return fail(
          'Changing the trigger source for $triggerType triggers is not '
          'supported by the active device profile; nothing was changed.',
          step: currentStep,
        );
      }
    }

    currentStep = 'read_target_state';
    final targetWasOn = await readTrace(target);

    currentStep = 'enable_target';
    if (targetWasOn) {
      steps.add(<String, dynamic>{
        'step': 'enable_target',
        'command': 'C$target:TRA ON',
        'skipped': true,
        'verified': true,
      });
    } else {
      final enabled = await ensureTrace(target, true);
      steps.add(<String, dynamic>{
        'step': 'enable_target',
        'command': 'C$target:TRA ON',
        'verified': enabled.ok,
        'attempts': enabled.attempts,
      });
      if (!enabled.ok) {
        return fail(
          'Channel $target did not report ON after two attempts; the trigger '
          'source and the other channels were left unchanged.',
          step: currentStep,
        );
      }
    }

    if (switchTriggerSource) {
      currentStep = 'set_trigger_source';
      if (currentTriggerSource == 'C$target') {
        steps.add(<String, dynamic>{
          'step': 'set_trigger_source',
          'command': null,
          'skipped': true,
          'verified': true,
        });
      } else {
        final command = 'TRSE $triggerType,SR,C$target';
        final changed = await ensureTriggerSource(command, target);
        triggerSourceChanged = changed.ok;
        steps.add(<String, dynamic>{
          'step': 'set_trigger_source',
          'command': command,
          'verified': changed.ok,
          'attempts': changed.attempts,
        });
        if (!changed.ok) {
          return fail(
            'The trigger source did not report C$target after two attempts; '
            'the other channels were left unchanged.',
            step: currentStep,
          );
        }
      }
    }

    final failedDisables = <int>[];
    if (!keepOtherChannels) {
      currentStep = 'disable_other_channels';
      for (var channel = 1; channel <= channelCount; channel++) {
        if (channel == target) continue;
        bool wasOn;
        try {
          wasOn = await readTrace(channel);
        } on Object catch (error) {
          warnings.add(
            'Channel $channel state could not be read; it was left '
            'unchanged. $error',
          );
          continue;
        }
        if (!wasOn) continue;
        final disabled = await ensureTrace(channel, false);
        steps.add(<String, dynamic>{
          'step': 'disable_channel',
          'command': 'C$channel:TRA OFF',
          'verified': disabled.ok,
          'attempts': disabled.attempts,
        });
        if (!disabled.ok) failedDisables.add(channel);
      }
    }

    currentStep = 'verify_final_state';
    final finalChannels = <String, bool?>{};
    for (var channel = 1; channel <= channelCount; channel++) {
      try {
        finalChannels['CH$channel'] = await readTrace(channel);
      } on Object catch (error) {
        finalChannels['CH$channel'] = null;
        warnings.add('Final state of CH$channel could not be read. $error');
      }
    }
    String? finalTriggerSource;
    if (switchTriggerSource) {
      try {
        finalTriggerSource = ScpiParser.parseTriggerSourceChannel(
          await read('TRSE?'),
        );
      } on Object catch (error) {
        warnings.add('Final trigger source could not be read. $error');
      }
    }

    Map<String, dynamic>? waveformUpdate;
    if (acquireWaveform != null && finalChannels['CH$target'] == true) {
      try {
        waveformUpdate = await acquireWaveform(delaySeconds: 0);
      } on Object catch (error) {
        waveformUpdate = <String, dynamic>{
          'error': 'The waveform refresh failed ($error).',
        };
        warnings.add('The waveform refresh failed. $error');
      }
    }

    final result = <String, dynamic>{
      'success': failedDisables.isEmpty,
      'targetChannel': target,
      'triggerSourceChanged': triggerSourceChanged,
      'finalState': <String, dynamic>{
        'channels': finalChannels,
        'triggerSource': finalTriggerSource,
      },
      'steps': steps,
      'warnings': warnings,
      if (failedDisables.isNotEmpty) ...<String, dynamic>{
        'partial': true,
        'error':
            'Channel $target is on and the trigger source is set, but the '
            'following channels did not report OFF after two attempts: '
            '${failedDisables.join(', ')}.',
      },
      'waveformUpdate': ?waveformUpdate,
    };
    await logger.logToolCall(input: input, output: result);
    return result;
  } on Object catch (error) {
    final result = <String, dynamic>{
      'success': false,
      'targetChannel': target,
      'error': '$error',
      'failedStep': currentStep,
      'steps': steps,
      'warnings': warnings,
    };
    await logger.logToolCall(input: input, output: result);
    return result;
  } finally {
    if (opened) {
      try {
        await instrument.close();
      } catch (_) {
        // A failed close must not mask the switch result.
      }
    }
  }
}

class _SwitchFailure implements Exception {
  const _SwitchFailure(this.message);

  final String message;

  @override
  String toString() => message;
}
