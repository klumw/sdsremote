/// TriggerSettings tool: read and write the trigger configuration of the
/// Trigger Setup window.
///
/// The tool is a thin wrapper around the host's trigger reader and writer. The
/// host owns the TriggerDriver, the online state and the persistence; this
/// file parses partial changes into a [TriggerConfig], validates them and
/// forwards the configuration. A write is verified by the host with a
/// read-back and returns the values the instrument reported.
library;

import 'package:dartantic_ai/dartantic_ai.dart';

import '../../core/logger.dart';
import '../../trigger/trigger_driver.dart';
import '../../trigger/trigger_models.dart';

/// Reads the current trigger configuration from the instrument.
typedef TriggerSettingsReader = Future<TriggerSnapshot> Function();

/// Applies [config] on the instrument and verifies it with a read-back.
typedef TriggerSettingsWriter =
    Future<TriggerApplyResult> Function(TriggerConfig config);

/// Creates the `trigger_settings` tool.
Tool<Map<String, dynamic>> createTriggerSettingsTool({
  TriggerSettingsReader? read,
  TriggerSettingsWriter? write,
  String agentName = 'unknown',
}) {
  return Tool<Map<String, dynamic>>(
    name: 'trigger_settings',
    description:
        'Reads and writes the trigger configuration of the Trigger Setup '
        'window (TRIGGER SETUP) in the Digital Panel. Start with action "read" '
        'for every trigger status question. It returns the trigger type, '
        'mode, source, slope, coupling, level, hold-off, pattern and the '
        'settings of the selected serial bus as configured in the panel. The '
        'read is not necessarily the state that is currently active on the '
        'oscilloscope: the trigger pattern can be read only for the analog '
        'channels CH1-CH4 (CH1-CH2 on a two-channel instrument), not for the '
        'digital inputs D0-D15, so the pattern object of a read contains only '
        'the channels the instrument reported; the instrument does not report '
        'which serial bus is active, so the serial bus is an application-side '
        'selection; and the SPI data pattern cannot be read back. Query the '
        'scope through scpi_instrument_agent with one targeted query only for '
        'values the read cannot include (digital pattern states D0-D15, SPI '
        'data pattern) or for other live register settings outside the '
        'trigger configuration. The Advanced… trigger types (Pulse, Slope, '
        'Interval, Runt, Dropout, Video and Window) cannot be read or edited '
        'field by field through this tool: a read of such an active type '
        'reports editable false. To change their parameters, point the user to '
        'the Advanced… dialog in the TRIGGER SETUP window. To replace an '
        'active advanced trigger with Edge, Pattern or Serial, include "type" '
        'in a confirmed write. The Enable Decode switch is not part of this '
        'tool either; point the user to the TRIGGER SETUP window. Action '
        '"write" merges the fields you pass into the current configuration, '
        'validates them, applies them and returns the values read back from '
        'the instrument; omitted fields keep their value. Digital pattern '
        'states that were sent but cannot be verified appear under '
        'patternDigitalNotVerified; report them as sent but unverified. The '
        'serial trigger supports I2C, SPI, UART, CAN 2.0 and LIN; CAN FD and '
        'I2S are decode-only and have no serial trigger. Use it for every '
        'trigger change and for questions about the Trigger Setup window. A '
        'write changes instrument state, so ask the user for a yes/no '
        'confirmation with request_user_choice first.',
    inputSchema: Schema.fromMap(<String, dynamic>{
      'type': 'object',
      'properties': <String, dynamic>{
        'action': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['read', 'write'],
          'description':
              'Use "read" to get the current trigger settings. Use "write" '
              'to change them.',
        },
        'type': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['edge', 'pattern', 'serial'],
          'description':
              'Trigger type to select. Edge uses one source with a level, '
              'slope and coupling; pattern combines channel states; serial '
              'configures an I2C, SPI, UART, CAN 2.0 or LIN trigger. CAN FD '
              'and I2S are decode-only and have no serial trigger.',
        },
        'mode': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['auto', 'normal', 'single'],
          'description': 'Acquisition trigger mode.',
        },
        'source': <String, dynamic>{
          'type': 'string',
          'description':
              'Edge trigger source: CH1-CH4, EX, EX5, LINE or D0-D15. On a '
              'two-channel instrument only CH1-CH2, EX, EX5 and LINE are '
              'available. Level, slope and coupling apply to CH1-CH4, EX and '
              'EX5 only.',
        },
        'slope': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['rising', 'falling', 'either'],
          'description':
              'Edge slope. "either" is the window trigger and needs an '
              'analog source.',
        },
        'coupling': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['dc', 'ac', 'lf_reject', 'hf_reject'],
          'description': 'Trigger comparator coupling.',
        },
        'level_volts': <String, dynamic>{
          'type': 'number',
          'description':
              'Trigger level in volts. Applies to CH1-CH4, EX and EX5 only. '
              'Values off the instrument grid are snapped and read back.',
        },
        'holdoff_seconds': <String, dynamic>{
          'type': 'number',
          'minimum': 0,
          'description':
              'Hold-off in seconds. Use 0 to switch the hold-off off. Omit '
              'the field to keep the current hold-off. Edge triggers accept '
              '80 ns to 1.5 s, pattern and serial triggers 2 ns to 4.2 s.',
        },
        'pattern': <String, dynamic>{
          'type': 'object',
          'description':
              'Pattern states for the pattern trigger. Keys are CH1-CH4 and '
              'D0-D15 on four-channel instruments, CH1-CH2 on two-channel '
              'instruments; values are "high", "low" or "dontCare". A read '
              'returns only CH1-CH4 (CH1-CH2 on two-channel instruments); the '
              'digital inputs D0-D15 cannot be read from the instrument. '
              'Channels that are not named keep the state from the read; '
              'digital channels the instrument does not report are written as '
              'dontCare. At least one channel must be high or low.',
        },
        'pattern_logic': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['and', 'or', 'nand', 'nor'],
          'description': 'Logic combination of the pattern trigger.',
        },
        'serial_bus': <String, dynamic>{
          'type': 'string',
          'enum': const <String>['i2c', 'spi', 'uart', 'can', 'lin'],
          'description':
              'Serial bus to edit. The instrument cannot report which bus is '
              'active, so the selection is explicit. Omit it to keep the '
              'current bus.',
        },
        'serial': <String, dynamic>{
          'type': 'object',
          'description':
              'Serial trigger settings of the selected bus. Only the fields '
              'that belong to that bus are used; omitted fields keep their '
              'value. Sources accept CH1-CH4 or D0-D15 on four-channel '
              'instruments, CH1-CH2 on two-channel instruments.',
          'properties': <String, dynamic>{
            'scl': <String, dynamic>{
              'type': 'string',
              'description': 'I2C serial clock source.',
            },
            'sda': <String, dynamic>{
              'type': 'string',
              'description': 'I2C serial data source.',
            },
            'clk': <String, dynamic>{
              'type': 'string',
              'description': 'SPI clock source.',
            },
            'mosi': <String, dynamic>{
              'type': 'string',
              'description': 'SPI MOSI source.',
            },
            'miso': <String, dynamic>{
              'type': 'string',
              'description': 'SPI MISO source.',
            },
            'chip_select': <String, dynamic>{
              'type': 'string',
              'description': 'SPI chip-select source.',
            },
            'rx': <String, dynamic>{
              'type': 'string',
              'description': 'UART RX source.',
            },
            'tx': <String, dynamic>{
              'type': 'string',
              'description': 'UART TX source.',
            },
            'can_h': <String, dynamic>{
              'type': 'string',
              'description': 'CAN2.0 CANH source.',
            },
            'source': <String, dynamic>{
              'type': 'string',
              'description': 'LIN source.',
            },
            'condition': <String, dynamic>{
              'type': 'string',
              'description':
                  'Bus condition. I2C: start, stop, restart, noAck, eeprom, '
                  'address7, address10, dataLength. UART: start, stop, data, '
                  'error. CAN: start, remote, id, idAndData, error. LIN: '
                  'break, id, idAndData, dataError.',
            },
            'address': <String, dynamic>{
              'type': 'integer',
              'description': 'I2C address.',
            },
            'address_length': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['7bit', '10bit'],
              'description': 'I2C address width.',
            },
            'data_length': <String, dynamic>{
              'type': 'integer',
              'description': 'I2C, SPI or UART word length.',
            },
            'data': <String, dynamic>{
              'type': 'integer',
              'description': 'I2C, UART, CAN or LIN data value.',
            },
            'data2': <String, dynamic>{
              'type': 'integer',
              'description': 'I2C, CAN or LIN second data value.',
            },
            'qualifier': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['equal', 'more', 'less'],
              'description': 'I2C or UART data qualifier.',
            },
            'read_write': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['dontCare', 'read', 'write'],
              'description': 'I2C read/write qualifier.',
            },
            'chip_select_type': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['cs', 'ncs', 'timeout'],
              'description': 'SPI chip-select type.',
            },
            'clock_timeout_seconds': <String, dynamic>{
              'type': 'number',
              'description':
                  'SPI clock timeout in seconds, used with chip_select_type '
                  '"timeout".',
            },
            'trigger_on': <String, dynamic>{
              'type': 'string',
              'description':
                  'SPI trigger line (mosi or miso) or UART trigger line '
                  '(rx or tx).',
            },
            'bit_order': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['msb', 'lsb'],
              'description': 'SPI or UART bit order.',
            },
            'clock_edge': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['rising', 'falling'],
              'description': 'SPI clock edge.',
            },
            'data_pattern': <String, dynamic>{
              'type': 'string',
              'description':
                  'SPI per-bit pattern such as "101X". An empty string '
                  'clears it. The instrument cannot read it back.',
            },
            'baud_rate': <String, dynamic>{
              'type': 'integer',
              'description': 'UART, CAN or LIN baud rate in bit/s.',
            },
            'parity': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['none', 'odd', 'even'],
              'description': 'UART parity.',
            },
            'idle': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['low', 'high'],
              'description': 'UART idle polarity.',
            },
            'stop_bits': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['1', '1.5', '2'],
              'description': 'UART stop-bit length.',
            },
            'id': <String, dynamic>{
              'type': 'integer',
              'description': 'CAN or LIN identifier.',
            },
            'id_length': <String, dynamic>{
              'type': 'string',
              'enum': const <String>['11bit', '29bit'],
              'description': 'CAN identifier width.',
            },
          },
        },
      },
      'required': const <String>['action'],
    }),
    onCall: (args) =>
        _run(args: args, read: read, write: write, agentName: agentName),
  );
}

Future<Map<String, dynamic>> _run({
  required Map<String, dynamic> args,
  required TriggerSettingsReader? read,
  required TriggerSettingsWriter? write,
  required String agentName,
}) async {
  final logger = AppLogger(agentName: agentName, toolName: 'trigger_settings');
  final String action = _string(args['action'])?.toLowerCase() ?? 'read';
  logger.log('Call: action=$action');
  Map<String, dynamic> result;
  try {
    switch (action) {
      case 'read':
        result = await _read(read);
      case 'write':
        result = await _write(args, read: read, write: write);
      default:
        result = <String, dynamic>{
          'success': false,
          'error': 'Unknown action "$action". Use "read" or "write".',
        };
    }
  } on Object catch (error) {
    result = <String, dynamic>{
      'success': false,
      'error': 'trigger_settings failed: $error',
    };
  }
  logger.log(
    'Result: action=$action success=${result['success']} '
    'error=${result['error'] ?? '-'}',
  );
  logger.logToolCall(input: args, output: result);
  return result;
}

Future<Map<String, dynamic>> _read(TriggerSettingsReader? read) async {
  if (read == null) return _unavailable('read');
  final TriggerSnapshot snapshot = await read();
  return <String, dynamic>{
    'success': true,
    'action': 'read',
    'settings': _configJson(snapshot.config, snapshot: snapshot),
    'activeTypeToken': snapshot.activeTypeToken,
    'editable': snapshot.isEditable,
    if (snapshot.warnings.isNotEmpty) 'warnings': snapshot.warnings,
  };
}

Future<Map<String, dynamic>> _write(
  Map<String, dynamic> args, {
  required TriggerSettingsReader? read,
  required TriggerSettingsWriter? write,
}) async {
  if (read == null || write == null) return _unavailable('write');

  final TriggerSnapshot snapshot = await read();
  final List<String> errors = <String>[];
  final List<String> warnings = <String>[...snapshot.warnings];
  final String? requestedType = _string(args['type']);
  if (!snapshot.isEditable && requestedType == null) {
    return <String, dynamic>{
      'success': false,
      'action': 'write',
      'error':
          'The instrument is using the ${snapshot.activeTypeLabel} trigger, '
          'which the Trigger Setup window cannot edit. Pass "type" (edge, '
          'pattern or serial) to replace it.',
      'settings': _configJson(snapshot.config),
    };
  }

  TriggerConfig config = snapshot.config;

  if (requestedType != null) {
    final TriggerType? type = _enumValue<TriggerType>(
      requestedType,
      TriggerType.values,
      (value) => value.scpiToken,
      (value) => value.label,
    );
    if (type == null) {
      errors.add(
        'Unknown trigger type "$requestedType". Use edge, pattern or serial.',
      );
    } else {
      config = config.copyWith(type: type);
    }
  }

  final String? rawMode = _string(args['mode']);
  if (rawMode != null) {
    final TriggerMode? mode = _enumValue<TriggerMode>(
      rawMode,
      TriggerMode.values,
      (value) => value.scpiToken,
      (value) => value.label,
    );
    if (mode == null) {
      errors.add('Unknown mode "$rawMode". Use auto, normal or single.');
    } else {
      config = config.copyWith(mode: mode);
    }
  }

  final String? rawSource = _string(args['source']);
  if (rawSource != null) {
    final TriggerSource? source = _parseTriggerSource(rawSource);
    if (source == null) {
      errors.add(
        'Unknown trigger source "$rawSource". Use CH1-CH4, EX, EX5, LINE or '
        'D0-D15.',
      );
    } else {
      final bool hasLevel = _sourceHasLevel(source);
      // Match the Trigger Setup window: LINE and the digital lines have no
      // level, slope or coupling, so the hidden fields are reset instead of
      // keeping a value the instrument cannot apply.
      config = config.copyWith(
        source: source,
        slope: hasLevel ? config.slope : TriggerSlope.rising,
        coupling: hasLevel ? config.coupling : TriggerCoupling.dc,
        levelVolts: hasLevel ? config.levelVolts : 0,
      );
    }
  }

  final bool sourceHasLevel = _sourceHasLevel(config.source);

  final String? rawSlope = _string(args['slope']);
  if (rawSlope != null) {
    final TriggerSlope? slope = _enumValue<TriggerSlope>(
      rawSlope,
      TriggerSlope.values,
      (value) => value.scpiToken,
      (value) => value.label,
    );
    if (slope == null) {
      errors.add('Unknown slope "$rawSlope". Use rising, falling or either.');
    } else if (!sourceHasLevel) {
      warnings.add(
        'The slope applies only to CH1-CH4, EX and EX5; it was ignored for '
        '${config.source.label}.',
      );
    } else {
      config = config.copyWith(slope: slope);
    }
  }

  final String? rawCoupling = _string(args['coupling']);
  if (rawCoupling != null) {
    final TriggerCoupling? coupling = _enumValue<TriggerCoupling>(
      rawCoupling,
      TriggerCoupling.values,
      (value) => value.scpiToken,
      (value) => value.label,
    );
    if (coupling == null) {
      errors.add(
        'Unknown coupling "$rawCoupling". Use dc, ac, lf_reject or '
        'hf_reject.',
      );
    } else if (!sourceHasLevel) {
      warnings.add(
        'The coupling applies only to CH1-CH4, EX and EX5; it was ignored '
        'for ${config.source.label}.',
      );
    } else {
      config = config.copyWith(coupling: coupling);
    }
  }

  if (args['level_volts'] != null) {
    final double? level = _number(args['level_volts']);
    if (level == null) {
      errors.add('level_volts must be a number.');
    } else if (!sourceHasLevel) {
      warnings.add(
        'The trigger level applies only to CH1-CH4, EX and EX5; it was '
        'ignored for ${config.source.label}.',
      );
    } else {
      config = config.copyWith(levelVolts: level);
    }
  }

  if (args['holdoff_seconds'] != null) {
    final double? holdoff = _number(args['holdoff_seconds']);
    if (holdoff == null || holdoff < 0) {
      errors.add(
        'holdoff_seconds must be a non-negative number; use 0 to switch the '
        'hold-off off.',
      );
    } else if (holdoff == 0) {
      config = config.copyWith(clearHoldoff: true);
    } else {
      config = config.copyWith(holdoffSeconds: holdoff);
    }
  }

  final Map<String, dynamic>? rawPattern = _map(args['pattern']);
  if (rawPattern != null) {
    for (final entry in rawPattern.entries) {
      final PatternChannel? channel = _parsePatternChannel(entry.key);
      if (channel == null) {
        errors.add(
          'Unknown pattern channel "${entry.key}". Use CH1-CH4 or D0-D15.',
        );
        continue;
      }
      final PatternState? state = _parsePatternState(entry.value);
      if (state == null) {
        errors.add(
          'Unknown pattern state "${entry.value}" for ${entry.key}. Use '
          'high, low or dontCare.',
        );
        continue;
      }
      config = config.withPatternState(channel, state);
    }
  }

  final String? rawPatternLogic = _string(args['pattern_logic']);
  if (rawPatternLogic != null) {
    final PatternLogic? logic = _enumValue<PatternLogic>(
      rawPatternLogic,
      PatternLogic.values,
      (value) => value.scpiToken,
      (value) => value.label,
    );
    if (logic == null) {
      errors.add(
        'Unknown pattern_logic "$rawPatternLogic". Use and, or, nand or nor.',
      );
    } else {
      config = config.copyWith(patternLogic: logic);
    }
  }

  final String? rawSerialBus = _string(args['serial_bus']);
  SerialBus? serialBus;
  if (rawSerialBus != null) {
    serialBus = _enumValue<SerialBus>(
      rawSerialBus,
      SerialBus.values,
      (value) => value.label,
      (value) => value.label,
    );
    if (serialBus == null) {
      errors.add(
        'Unknown serial_bus "$rawSerialBus". Use i2c, spi, uart, can or lin.',
      );
    }
  }

  SerialTriggerConfig? serial;
  bool serialChanged = false;
  if (serialBus != null && serialBus != config.serial.bus) {
    serial = _defaultSerialFor(serialBus);
    serialChanged = true;
  }
  final Map<String, dynamic>? rawSerial = _map(args['serial']);
  if (rawSerial != null) {
    serial = _applySerialChanges(serial ?? config.serial, rawSerial, errors);
    serialChanged = true;
  }
  if (serialChanged && serial != null) {
    config = config.copyWith(serial: serial);
    if (config.type != TriggerType.serial) {
      warnings.add(
        'The serial settings were stored but only take effect when the '
        'trigger type is serial.',
      );
    }
  }

  if (errors.isNotEmpty) {
    return <String, dynamic>{
      'success': false,
      'action': 'write',
      'settings': _configJson(config),
      'errors': errors,
      if (warnings.isNotEmpty) 'warnings': warnings,
    };
  }

  final List<TriggerValidationError> validation = config.validate();
  if (validation.isNotEmpty) {
    return <String, dynamic>{
      'success': false,
      'action': 'write',
      'settings': _configJson(config),
      'errors': validation.map((error) => error.message).toList(),
      if (warnings.isNotEmpty) 'warnings': warnings,
    };
  }

  final TriggerApplyResult apply = await write(config);
  final TriggerSnapshot? verified = apply.verified;
  final TriggerConfig effective = verified?.config ?? config;
  return <String, dynamic>{
    'success': apply.success,
    'action': 'write',
    'settings': _configJson(effective, snapshot: verified),
    if (verified != null) ...<String, dynamic>{
      'activeTypeToken': verified.activeTypeToken,
      'editable': verified.isEditable,
    },
    if (verified != null &&
        effective.type == TriggerType.pattern &&
        !verified.patternDigitalReported &&
        config.hasDigitalPattern)
      'patternDigitalNotVerified': <String, String>{
        for (final channel in PatternChannel.digital)
          if (config.stateFor(channel) != PatternState.dontCare)
            channel.label: config.stateFor(channel).name,
      },
    if (apply.errors.isNotEmpty) 'errors': apply.errors,
    if (warnings.isNotEmpty || apply.warnings.isNotEmpty)
      'warnings': <String>[...warnings, ...apply.warnings],
  };
}

Map<String, dynamic> _unavailable(String action) => <String, dynamic>{
  'success': false,
  'action': action,
  'error': action == 'write'
      ? 'Trigger settings cannot be written in this context; nothing was '
            'changed.'
      : 'Trigger settings are not available in this context.',
};

Map<String, dynamic> _configJson(
  TriggerConfig config, {
  TriggerSnapshot? snapshot,
}) {
  final bool sourceHasLevel = _sourceHasLevel(config.source);
  final ({Map<String, String> states, bool digitalReadable, String? note})
  pattern = _patternReport(config, snapshot);
  return <String, dynamic>{
    'type': config.type.name,
    'summary': config.summaryLabel,
    'mode': config.mode.name,
    'source': config.source.label,
    'sourceHasLevel': sourceHasLevel,
    if (sourceHasLevel) ...<String, dynamic>{
      'slope': config.slope.name,
      'coupling': config.coupling.name,
      'levelVolts': _roundVolts(config.levelVolts),
    },
    'holdoffSeconds': config.holdoffSeconds,
    'patternLogic': config.patternLogic.name,
    'pattern': pattern.states,
    if (pattern.note != null) 'patternNote': pattern.note,
    if (snapshot != null && config.type == TriggerType.pattern)
      'patternDigitalReadable': pattern.digitalReadable,
    'serial': _serialJson(config.serial),
  };
}

/// Pattern states the caller may treat as read from the instrument.
///
/// Without a [snapshot] the map is the configuration a write starts from, so
/// every stored channel is returned. With a snapshot only the channels the
/// instrument actually reported are returned; the firmware does not report
/// the digital pattern states, so D0-D15 stay out of the read instead of
/// showing cached application values.
({Map<String, String> states, bool digitalReadable, String? note})
_patternReport(TriggerConfig config, TriggerSnapshot? snapshot) {
  if (snapshot == null || config.type != TriggerType.pattern) {
    return (
      states: <String, String>{
        for (final entry in config.pattern)
          entry.channel.label: entry.state.name,
      },
      digitalReadable: true,
      note: null,
    );
  }
  final Set<PatternChannel> reported = snapshot.reportedPatternChannels;
  if (reported.isEmpty) {
    return (
      states: const <String, String>{},
      digitalReadable: false,
      note:
          'The instrument pattern could not be read; the current trigger '
          'conditions are unknown. Query the scope through '
          'scpi_instrument_agent.',
    );
  }
  return (
    states: <String, String>{
      for (final entry in config.pattern)
        if (reported.contains(entry.channel))
          entry.channel.label: entry.state.name,
    },
    digitalReadable: snapshot.patternDigitalReported,
    note: snapshot.patternDigitalReported
        ? null
        : 'The instrument does not report the digital pattern states, so '
              'D0-D15 are not included. Query the scope through '
              'scpi_instrument_agent for the live trigger settings.',
  );
}

Map<String, dynamic> _serialJson(SerialTriggerConfig serial) {
  switch (serial) {
    case final I2cTriggerConfig i2c:
      return <String, dynamic>{
        'bus': serial.bus.name,
        'scl': i2c.scl.label,
        'sda': i2c.sda.label,
        'condition': i2c.condition.name,
        'address': i2c.address,
        'addressLength': i2c.addressLength.name,
        'dataLength': i2c.dataLength,
        'data': i2c.data,
        'data2': i2c.data2,
        'qualifier': i2c.qualifier.name,
        'readWrite': i2c.readWrite.name,
      };
    case final SpiTriggerConfig spi:
      return <String, dynamic>{
        'bus': serial.bus.name,
        'clk': spi.clk.label,
        'mosi': spi.mosi.label,
        'miso': spi.miso.label,
        'chipSelect': spi.chipSelect.label,
        'chipSelectType': spi.chipSelectType.name,
        'clockTimeoutSeconds': spi.clockTimeoutSeconds,
        'triggerOn': spi.triggerOn.name,
        'dataLength': spi.dataLength,
        'bitOrder': spi.bitOrder.name,
        'clockEdge': spi.clockEdge.name,
        'dataPattern': spi.dataPattern,
      };
    case final UartTriggerConfig uart:
      return <String, dynamic>{
        'bus': serial.bus.name,
        'rx': uart.rx.label,
        'tx': uart.tx.label,
        'triggerOn': uart.triggerOn.name,
        'condition': uart.condition.name,
        'baudRate': uart.baudRate,
        'dataLength': uart.dataLength,
        'parity': uart.parity.name,
        'idle': uart.idle.name,
        'bitOrder': uart.bitOrder.name,
        'stopBits': uart.stopBits.name,
        'data': uart.data,
        'qualifier': uart.qualifier.name,
      };
    case final CanTriggerConfig can:
      return <String, dynamic>{
        'bus': serial.bus.name,
        'canH': can.canH.label,
        'baudRate': can.baudRate,
        'condition': can.condition.name,
        'idLength': can.idLength.name,
        'id': can.id,
        'data': can.data,
        'data2': can.data2,
      };
    case final LinTriggerConfig lin:
      return <String, dynamic>{
        'bus': serial.bus.name,
        'source': lin.source.label,
        'baudRate': lin.baudRate,
        'condition': lin.condition.name,
        'id': lin.id,
        'data': lin.data,
        'data2': lin.data2,
      };
  }
}

SerialTriggerConfig _applySerialChanges(
  SerialTriggerConfig base,
  Map<String, dynamic> changes,
  List<String> errors,
) {
  switch (base) {
    case final I2cTriggerConfig i2c:
      return i2c.copyWith(
        scl: _sourceChange(changes, 'scl', i2c.scl, errors),
        sda: _sourceChange(changes, 'sda', i2c.sda, errors),
        condition: _enumChange<I2cCondition>(
          changes,
          'condition',
          I2cCondition.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        address: _intChange(changes, 'address', errors),
        addressLength: _enumChange<I2cAddressLength>(
          changes,
          'address_length',
          I2cAddressLength.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        dataLength: _intChange(changes, 'data_length', errors),
        data: _intChange(changes, 'data', errors),
        data2: _intChange(changes, 'data2', errors),
        qualifier: _enumChange<SerialDataQualifier>(
          changes,
          'qualifier',
          SerialDataQualifier.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        readWrite: _enumChange<I2cReadWrite>(
          changes,
          'read_write',
          I2cReadWrite.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
      );
    case final SpiTriggerConfig spi:
      return spi.copyWith(
        clk: _sourceChange(changes, 'clk', spi.clk, errors),
        mosi: _sourceChange(changes, 'mosi', spi.mosi, errors),
        miso: _sourceChange(changes, 'miso', spi.miso, errors),
        chipSelect: _sourceChange(
          changes,
          'chip_select',
          spi.chipSelect,
          errors,
        ),
        chipSelectType: _enumChange<SpiChipSelectType>(
          changes,
          'chip_select_type',
          SpiChipSelectType.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        clockTimeoutSeconds: _doubleChange(
          changes,
          'clock_timeout_seconds',
          errors,
        ),
        triggerOn: _enumChange<SpiTriggerOn>(
          changes,
          'trigger_on',
          SpiTriggerOn.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        dataLength: _intChange(changes, 'data_length', errors),
        bitOrder: _enumChange<SerialBitOrder>(
          changes,
          'bit_order',
          SerialBitOrder.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        clockEdge: _enumChange<SpiClockEdge>(
          changes,
          'clock_edge',
          SpiClockEdge.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        dataPattern: _stringChange(changes, 'data_pattern'),
      );
    case final UartTriggerConfig uart:
      return uart.copyWith(
        rx: _sourceChange(changes, 'rx', uart.rx, errors),
        tx: _sourceChange(changes, 'tx', uart.tx, errors),
        triggerOn: _enumChange<UartTriggerOn>(
          changes,
          'trigger_on',
          UartTriggerOn.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        condition: _enumChange<UartCondition>(
          changes,
          'condition',
          UartCondition.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        baudRate: _intChange(changes, 'baud_rate', errors),
        dataLength: _intChange(changes, 'data_length', errors),
        parity: _enumChange<UartParity>(
          changes,
          'parity',
          UartParity.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        idle: _enumChange<UartIdle>(
          changes,
          'idle',
          UartIdle.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        bitOrder: _enumChange<SerialBitOrder>(
          changes,
          'bit_order',
          SerialBitOrder.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        stopBits: _enumChange<UartStopBits>(
          changes,
          'stop_bits',
          UartStopBits.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        data: _intChange(changes, 'data', errors),
        qualifier: _enumChange<SerialDataQualifier>(
          changes,
          'qualifier',
          SerialDataQualifier.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
      );
    case final CanTriggerConfig can:
      return can.copyWith(
        canH: _sourceChange(changes, 'can_h', can.canH, errors),
        baudRate: _intChange(changes, 'baud_rate', errors),
        condition: _enumChange<CanCondition>(
          changes,
          'condition',
          CanCondition.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        idLength: _enumChange<CanIdLength>(
          changes,
          'id_length',
          CanIdLength.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        id: _intChange(changes, 'id', errors),
        data: _intChange(changes, 'data', errors),
        data2: _intChange(changes, 'data2', errors),
      );
    case final LinTriggerConfig lin:
      return lin.copyWith(
        source: _sourceChange(changes, 'source', lin.source, errors),
        baudRate: _intChange(changes, 'baud_rate', errors),
        condition: _enumChange<LinCondition>(
          changes,
          'condition',
          LinCondition.values,
          (value) => value.scpiToken,
          (value) => value.label,
          errors,
        ),
        id: _intChange(changes, 'id', errors),
        data: _intChange(changes, 'data', errors),
        data2: _intChange(changes, 'data2', errors),
      );
  }
}

SerialTriggerConfig _defaultSerialFor(SerialBus bus) => switch (bus) {
  SerialBus.i2c => const I2cTriggerConfig(),
  SerialBus.spi => const SpiTriggerConfig(),
  SerialBus.uart => const UartTriggerConfig(),
  SerialBus.can => const CanTriggerConfig(),
  SerialBus.lin => const LinTriggerConfig(),
};

T? _enumValue<T extends Enum>(
  String? token,
  List<T> values,
  String Function(T) scpiToken,
  String Function(T) label,
) {
  final String input = _normalize(token);
  if (input.isEmpty) return null;
  for (final value in values) {
    if (_normalize(value.name) == input ||
        _normalize(scpiToken(value)) == input ||
        _normalize(label(value)) == input) {
      return value;
    }
  }
  return null;
}

T? _enumChange<T extends Enum>(
  Map<String, dynamic> changes,
  String key,
  List<T> values,
  String Function(T) scpiToken,
  String Function(T) label,
  List<String> errors,
) {
  if (!changes.containsKey(key)) return null;
  final T? parsed = _enumValue<T>(
    _string(changes[key]),
    values,
    scpiToken,
    label,
  );
  if (parsed == null) {
    errors.add(
      'Unknown value "${changes[key]}" for serial.$key. Allowed: '
      '${values.map((value) => value.name).join(', ')}.',
    );
  }
  return parsed;
}

SerialSource? _sourceChange(
  Map<String, dynamic> changes,
  String key,
  SerialSource previous,
  List<String> errors,
) {
  if (!changes.containsKey(key)) return null;
  final String? raw = _string(changes[key]);
  final SerialSource? parsed = raw == null
      ? null
      : _parseSerialSource(raw, previous);
  if (parsed == null) {
    errors.add('Invalid serial.$key "${changes[key]}". Use CH1-CH4 or D0-D15.');
  }
  return parsed;
}

int? _intChange(Map<String, dynamic> changes, String key, List<String> errors) {
  if (!changes.containsKey(key)) return null;
  final int? parsed = _number(changes[key])?.toInt();
  if (parsed == null) errors.add('serial.$key must be an integer.');
  return parsed;
}

double? _doubleChange(
  Map<String, dynamic> changes,
  String key,
  List<String> errors,
) {
  if (!changes.containsKey(key)) return null;
  final double? parsed = _number(changes[key]);
  if (parsed == null) errors.add('serial.$key must be a number.');
  return parsed;
}

String? _stringChange(Map<String, dynamic> changes, String key) {
  if (!changes.containsKey(key)) return null;
  return _string(changes[key]) ?? '';
}

TriggerSource? _parseTriggerSource(String raw) => _enumValue<TriggerSource>(
  raw,
  TriggerSource.values,
  (value) => value.scpiToken,
  (value) => value.label,
);

SerialSource? _parseSerialSource(String raw, SerialSource previous) {
  final TriggerSource? source = _parseTriggerSource(raw);
  if (source == null) return null;
  if (source.isDigital) return SerialSource.digital(source.digitalChannel!);
  if (!source.isAnalogChannel) return null;
  final double threshold = previous.isDigital
      ? 1.65
      : (previous.thresholdVolts ?? 1.65);
  return SerialSource.analog(source, threshold);
}

PatternChannel? _parsePatternChannel(String raw) {
  final String token = raw.trim().toUpperCase();
  for (final channel in PatternChannel.values) {
    if (channel.label.toUpperCase() == token ||
        channel.scpiToken.toUpperCase() == token) {
      return channel;
    }
  }
  return _enumValue<PatternChannel>(
    raw,
    PatternChannel.values,
    (value) => value.scpiToken,
    (value) => value.label,
  );
}

PatternState? _parsePatternState(Object? raw) {
  final String? text = raw is String
      ? raw
      : (raw is num ? raw.toString() : null);
  final String token = _normalize(text);
  switch (token) {
    case 'high' || 'h' || '1':
      return PatternState.high;
    case 'low' || 'l' || '0':
      return PatternState.low;
    case 'x' || 'dontcare':
      return PatternState.dontCare;
  }
  return _enumValue<PatternState>(
    text,
    PatternState.values,
    (value) => value.scpiToken,
    (value) => value.label,
  );
}

/// Whether [source] has a trigger level, slope and coupling.
bool _sourceHasLevel(TriggerSource source) =>
    source.isAnalogChannel ||
    source == TriggerSource.external ||
    source == TriggerSource.external5;

String _normalize(String? value) =>
    (value ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

double _roundVolts(double value) => double.parse(value.toStringAsFixed(6));

String? _string(Object? value) {
  if (value is num) return value.toString();
  if (value is! String) return null;
  final String trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

double? _number(Object? value) {
  if (value is num && value.isFinite) return value.toDouble();
  if (value is String) {
    final double? parsed = double.tryParse(value.trim());
    if (parsed != null && parsed.isFinite) return parsed;
  }
  return null;
}

Map<String, dynamic>? _map(Object? value) {
  if (value is! Map) return null;
  return <String, dynamic>{
    for (final entry in value.entries) '${entry.key}': entry.value,
  };
}
