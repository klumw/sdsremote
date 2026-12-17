import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../devices/device_agent_context.dart';
import '../../instrument/dart_vxi11.dart';
import '../../instrument/scpi_parser.dart';
import 'agent_command_policy.dart';

/// Blocklist applied to every agent SCPI call.
///
/// The policy is deliberately used here and not in the transport: the macro
/// player, the Control Panel's direct front-panel handlers and the
/// application's own drivers do not go through this tool.
const AgentCommandPolicy _agentCommandPolicy = AgentCommandPolicy();

/// Callback invoked whenever a SCPI command is sent to the device via the
/// vxi11 tool. Receives the command string and the operation type
/// (`"write"` or `"query"`).
typedef ScpiCommandCallback = void Function(String command, String operation);

/// Refreshes the waveform acquisition after a successful scope write.
///
/// Returns a JSON-safe update that is attached to the tool result under
/// `waveformUpdate`. The write itself stays successful when the refresh fails.
typedef ScopeWriteHandler =
    Future<Map<String, dynamic>> Function(String command);

/// Builds the VXI-11 transport. Overridable in tests.
typedef Vxi11InstrumentBuilder = Vxi11Instrument Function(String host);

/// Returns the application's already-open instrument, or null when none is
/// available.
///
/// The SDS1000X-E firmware answers queries on a second VXI-11 link with I/O
/// timeouts, so AI tools must reuse the connection the application already
/// holds instead of opening their own. The provider returns null before the
/// first connect; the tool then opens and closes its own link.
typedef SharedInstrumentProvider = Future<Vxi11Instrument?> Function();

/// A static callback that is invoked for every SCPI command sent through
/// the vxi11 tool. Set this from the macro recorder to capture AI-driven
/// SCPI commands into the recorded macro.
ScpiCommandCallback? onScpiCommandSent;

/// Creates a VXI-11 tool that allows the AI agent to send SCPI commands
/// and queries to a remote instrument.
///
/// The tool provides two operations:
/// - `write`: Send a SCPI command (no response expected)
/// - `query`: Send a SCPI query and read the response
///
/// Usage by the AI agent:
/// - "Send the command C1:TRA OFF to the device"
/// - "Query the device identification with *IDN?"
Tool<Map<String, dynamic>> createVxi11Tool({
  required String host,
  String agentName = 'unknown',
  ScpiCommandCallback? onCommandSent,
  DeviceCommandGate? commandGate,
  ScopeWriteHandler? afterWrite,
  Vxi11InstrumentBuilder? instrumentBuilder,
  SharedInstrumentProvider? sharedInstrument,
}) {
  return Tool<Map<String, dynamic>>(
    name: 'vxi11',
    description:
        'Send SCPI commands and queries to a VXI-11 instrument. '
        'Use "write" to send a command (no response), '
        'or "query" to send a query and get a response. '
        'Every command is validated against the active device profile before '
        'it is sent; a rejected command returns success=false and an '
        'error_code. A fixed safety blocklist rejects destructive commands '
        'such as *RST, *CAL?, CONET, STPN/RCPN, *SAV/*RCL, EMOD, CHDR OFF, '
        'OUTP ... ON, VOLTPRT OFF, SYNC ON and the destructive \$\$SY_FP '
        'controls (Default, Auto Setup, Run/Stop, the trigger mode keys, '
        'channel on/off and the channel voltage/position knobs); they return '
        'error_code AGENT_SAFETY_BLOCKED and must not be retried with an '
        'alias. Other \$\$SY_FP controls, including menus and softkeys, remain '
        'allowed. Trace-visibility writes (C<n>:TRA ON/OFF) are read back and '
        'repeated up to two attempts; inspect verified, attempts and read_back '
        'in the result and do not send an extra TRA? query or repeat the write '
        'yourself. An unconfirmed state returns success=false. After a '
        'successful write (a scope setting change) the tool automatically '
        'refreshes the waveform acquisition and returns the result as '
        'waveformUpdate; a failed refresh does not undo the write. '
        'The configured device IP is $host and is always used.',
    inputSchema: Schema.fromMap({
      'type': 'object',
      'properties': {
        'operation': {
          'type': 'string',
          'enum': ['write', 'query'],
          'description':
              '"write" sends a command without expecting a response. '
              '"query" sends a command and reads the response.',
        },
        'command': {
          'type': 'string',
          'description':
              'The SCPI command or query to send, e.g. "C1:TRA OFF" or "*IDN?"',
        },
      },
      'required': ['operation', 'command'],
    }),
    onCall: (args) async {
      final operation = args['operation'] as String;
      final command = args['command'] as String;
      final effectiveHost = host;

      final logger = AppLogger(agentName: agentName, toolName: 'vxi11');

      // Validate before any callback or transport work: a blocked command must
      // not be recorded into a macro and must never reach the device.
      final validation = commandGate?.validate(
        command,
        isQuery: operation == 'query',
      );
      if (validation != null && !validation.isValid) {
        final rejection = {
          'success': false,
          'operation': operation,
          'command': command,
          ...validation.error!.toJson(),
          'host': effectiveHost,
        };
        logger.warning(
          'SCPI $operation rejected by the device profile: ${validation.error}',
        );
        logger.logToolCall(input: args, output: rejection);
        return rejection;
      }

      // The blocklist applies only to the agent path. It runs after the
      // profile validation so unknown commands keep their profile error, and
      // before the recorder callback so a blocked command is never recorded
      // or sent.
      final safetyRejection = _agentCommandPolicy.evaluate(
        command: command,
        isQuery: operation == 'query',
        resolvedCommandId: validation?.command?.commandId,
      );
      if (safetyRejection != null) {
        final rejection = {
          'success': false,
          'operation': operation,
          'command': command,
          ...safetyRejection.toJson(),
          'host': effectiveHost,
        };
        logger.warning(
          'SCPI $operation blocked by the agent safety policy: $command '
          '(${safetyRejection.message})',
        );
        logger.logToolCall(input: args, output: rejection);
        return rejection;
      }

      // Notify the macro recorder (if any) that a SCPI command is being sent.
      onScpiCommandSent?.call(command, operation);
      // Notify the owning feature (for example the Control Panel's screen
      // refresh) without disturbing the global recorder callback.
      onCommandSent?.call(command, operation);

      final Vxi11Instrument? shared = await sharedInstrument?.call();
      final instrument =
          shared ??
          instrumentBuilder?.call(effectiveHost) ??
          Vxi11Instrument(effectiveHost, sourceLabel: 'AI-tool($agentName)');
      final bool ownsInstrument = shared == null;

      try {
        if (ownsInstrument) {
          await instrument.open(timeoutSeconds: 10.0);
        }

        Map<String, dynamic> result;
        switch (operation) {
          case 'write':
            final traceWrite = _parseTraceWrite(
              command,
              validation?.command?.commandId,
            );
            if (traceWrite == null) {
              await instrument.writeString(command);
              // Keep scope changes visible at the default log level: the
              // waveform refresh and the agent's later reasoning depend on
              // the exact value that was sent.
              logger.log('SCPI write: $command (host: $effectiveHost)');
              result = {
                'success': true,
                'operation': 'write',
                'command': command,
                'response': null,
                if (validation != null && validation.warnings.isNotEmpty)
                  'warnings': validation.warnings,
                'host': effectiveHost,
              };
            } else {
              final verification = await _writeVerifiedTrace(
                instrument: instrument,
                command: command,
                traceWrite: traceWrite,
                logger: logger,
                host: effectiveHost,
              );
              if (!verification.verified) {
                final failure = <String, dynamic>{
                  'success': false,
                  'operation': 'write',
                  'command': command,
                  'error':
                      'Channel ${traceWrite.channel} did not report '
                      '${traceWrite.on ? 'ON' : 'OFF'} after '
                      '${verification.attempts} attempts; the last read-back '
                      'was ${verification.readBack ?? 'unreadable'}.',
                  'attempts': verification.attempts,
                  if (verification.readBack != null)
                    'read_back': verification.readBack,
                  if (validation != null && validation.warnings.isNotEmpty)
                    'warnings': validation.warnings,
                  'host': effectiveHost,
                };
                logger.warning(
                  'SCPI write not verified: $command '
                  '(${failure['error']}, host: $effectiveHost)',
                );
                logger.logToolCall(input: args, output: failure);
                return failure;
              }
              result = {
                'success': true,
                'operation': 'write',
                'command': command,
                'response': null,
                'verified': true,
                'attempts': verification.attempts,
                if (validation != null && validation.warnings.isNotEmpty)
                  'warnings': validation.warnings,
                'host': effectiveHost,
              };
            }

          case 'query':
            // One atomic transaction: no other instrument instance can send
            // a command between the write and the read. Splitting them lets
            // another instance steal the response, after which the USBTMC
            // b-tag sequence desynchronises.
            final response = await instrument.queryString(
              command,
              maxLen: 4096,
            );
            result = {
              'success': true,
              'operation': 'query',
              'command': command,
              'response': response,
              if (validation != null && validation.warnings.isNotEmpty)
                'warnings': validation.warnings,
              'host': effectiveHost,
            };

          default:
            throw ArgumentError('Unknown operation: $operation');
        }

        // A successful write is an active scope setting change. Refresh the
        // waveform acquisition so every agent works with the new state. A
        // failed refresh must not turn the successful write into an error.
        if (operation == 'write' &&
            afterWrite != null &&
            _changesScopeState(command)) {
          try {
            final update = await afterWrite(command);
            result = <String, dynamic>{...result, 'waveformUpdate': update};
          } on Object catch (error) {
            result = <String, dynamic>{
              ...result,
              'waveformUpdate': <String, dynamic>{
                'error': 'The waveform refresh failed ($error).',
              },
            };
          }
        }

        logger.logToolCall(input: args, output: result);
        return result;
      } catch (e) {
        final errorResult = {
          'success': false,
          'operation': operation,
          'command': command,
          'error': e.toString(),
          'host': effectiveHost,
        };
        // Keep failures visible at the default log level: the agent's
        // read_log_file tool can then analyze what went wrong, and the log
        // still shows the cause after the chat is closed.
        logger.warning(
          'SCPI $operation failed: $command - $e (host: $effectiveHost)',
        );
        logger.logToolCall(input: args, output: errorResult);
        return errorResult;
      } finally {
        if (ownsInstrument) await instrument.close();
      }
    },
  );
}

/// A profile-resolved trace-visibility write such as `C1:TRA ON`.
class _TraceWrite {
  const _TraceWrite(this.channel, this.on);

  final int channel;
  final bool on;

  String get query => 'C$channel:TRA?';
}

/// Parses a profile-resolved trace-visibility write.
///
/// Only commands the active profile resolves to the `tra` command id are
/// recognised, so the retry rule is never applied to an unvalidated header.
_TraceWrite? _parseTraceWrite(String command, String? resolvedCommandId) {
  if (resolvedCommandId != 'tra') return null;
  final match = RegExp(
    r'^\s*:?(?:C|CH)([1-4])\s*:\s*TR(?:A|ACE)\s+(ON|OFF|1|0)\s*$',
    caseSensitive: false,
  ).firstMatch(command);
  if (match == null) return null;
  final state = match.group(2)!.toUpperCase();
  return _TraceWrite(int.parse(match.group(1)!), state == 'ON' || state == '1');
}

/// Writes a trace-visibility change, reads the state back and repeats the
/// write once when the channel still reports the old state.
///
/// The SDS1000X-E profile documents that `TRA ON` can be acknowledged while
/// the channel is still off and that the command must be repeated until the
/// read-back matches. The deterministic `switch_channel` tool applies the
/// same two-attempt rule.
Future<({bool verified, int attempts, String? readBack})> _writeVerifiedTrace({
  required Vxi11Instrument instrument,
  required String command,
  required _TraceWrite traceWrite,
  required AppLogger logger,
  required String host,
}) async {
  const maxAttempts = 2;
  String? readBack;
  bool? observed;
  var attempts = 0;
  while (attempts < maxAttempts) {
    attempts++;
    await instrument.writeString(command);
    logger.log(
      'SCPI write: $command (host: $host, attempt $attempts/$maxAttempts)',
    );
    try {
      readBack = (await instrument.queryString(
        traceWrite.query,
        maxLen: 4096,
      )).trim();
      observed = ScpiParser.tryParseStatus(readBack);
    } on Object catch (error) {
      readBack = null;
      observed = null;
      logger.warning('SCPI trace verification failed for $command: $error');
    }
    if (observed == traceWrite.on) {
      if (attempts > 1) {
        logger.log(
          'SCPI write confirmed after repeat: $command '
          '(read-back: $readBack, host: $host)',
        );
      }
      return (verified: true, attempts: attempts, readBack: readBack);
    }
  }
  return (verified: false, attempts: attempts, readBack: readBack);
}

/// Whether [command] changes a scope setting or state.
///
/// Status and synchronization commands do not change a setting, so they need
/// no waveform refresh.
bool _changesScopeState(String command) {
  final normalized = command.trim().toUpperCase();
  if (normalized.isEmpty) return false;
  return normalized != '*CLS' && normalized != '*OPC' && normalized != '*WAI';
}
