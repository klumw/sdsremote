/// Persisted state of the digital panel's trigger setup dialog.
///
/// The instrument keeps the applied trigger configuration itself, but some
/// values cannot be read back from it: the active serial bus (the firmware
/// does not report which bus is active), the digital pattern states of `TRPA`
/// and the SPI data pattern. The application stores the last configuration it
/// read or applied and restores it on the next start.
library;

import 'trigger_models.dart';

/// Trigger setup state stored in the preferences store.
class TriggerPanelSettings {
  const TriggerPanelSettings({
    required this.config,
    this.activeTypeToken = '',
    this.digitalPattern = const <PatternChannel, PatternState>{},
  });

  /// Trigger configuration last read from or applied to the instrument.
  final TriggerConfig config;

  /// Type token the instrument reported in `TRSE?`, for example `SERIAL`.
  final String activeTypeToken;

  /// Digital pattern states the panel last wrote.
  ///
  /// `TRPA?` never reports them, so they are kept separately from [config]:
  /// they survive a switch to another trigger type and are restored into the
  /// pattern editor on the next open.
  final Map<PatternChannel, PatternState> digitalPattern;

  /// JSON representation used by the preferences store.
  Map<String, Object?> toJson() => <String, Object?>{
    'config': _configToJson(config),
    'activeTypeToken': activeTypeToken,
    'digitalPattern': <String, String>{
      for (final entry in digitalPattern.entries)
        entry.key.name: entry.value.name,
    },
  };

  /// Restores settings from [toJson]. Malformed input returns `null`.
  ///
  /// Unknown enum names and missing fields fall back to the factory defaults
  /// of the instrument instead of discarding the whole record.
  static TriggerPanelSettings? tryFromJson(Object? value) {
    if (value is! Map) return null;
    final Object? rawConfig = value['config'];
    if (rawConfig is! Map) return null;
    final Object? rawToken = value['activeTypeToken'];
    return TriggerPanelSettings(
      config: _configFromJson(rawConfig),
      activeTypeToken: rawToken is String ? rawToken : '',
      digitalPattern: _digitalPatternFromJson(value['digitalPattern']),
    );
  }
}

// ---------------------------------------------------------------------------
// Trigger configuration
// ---------------------------------------------------------------------------

Map<String, Object?> _configToJson(TriggerConfig config) => <String, Object?>{
  'type': config.type.name,
  'source': config.source.name,
  'mode': config.mode.name,
  'coupling': config.coupling.name,
  'slope': config.slope.name,
  'levelVolts': config.levelVolts,
  'holdoffSeconds': config.holdoffSeconds,
  'patternLogic': config.patternLogic.name,
  'pattern': <String, String>{
    for (final entry in config.pattern) entry.channel.name: entry.state.name,
  },
  'serial': _serialToJson(config.serial),
};

TriggerConfig _configFromJson(Map<dynamic, dynamic> value) {
  final Object? rawPattern = value['pattern'];
  final List<PatternEntry> pattern = <PatternEntry>[
    for (final channel in PatternChannel.values)
      PatternEntry(
        channel,
        _enumByName(
              PatternState.values,
              rawPattern is Map ? rawPattern[channel.name] : null,
            ) ??
            PatternState.dontCare,
      ),
  ];
  final Object? rawSerial = value['serial'];
  return TriggerConfig(
    type: _enumByName(TriggerType.values, value['type']) ?? TriggerType.edge,
    source:
        _enumByName(TriggerSource.values, value['source']) ?? TriggerSource.ch1,
    mode: _enumByName(TriggerMode.values, value['mode']) ?? TriggerMode.auto,
    coupling:
        _enumByName(TriggerCoupling.values, value['coupling']) ??
        TriggerCoupling.dc,
    slope:
        _enumByName(TriggerSlope.values, value['slope']) ?? TriggerSlope.rising,
    levelVolts: _doubleOr(value['levelVolts'], 0),
    holdoffSeconds: _doubleOrNull(value['holdoffSeconds']),
    pattern: pattern,
    patternLogic:
        _enumByName(PatternLogic.values, value['patternLogic']) ??
        PatternLogic.and,
    serial: rawSerial is Map
        ? _serialFromJson(rawSerial)
        : const I2cTriggerConfig(),
  );
}

// ---------------------------------------------------------------------------
// Serial trigger configurations
// ---------------------------------------------------------------------------

SerialTriggerConfig _serialFromJson(Map<dynamic, dynamic> value) {
  switch (_enumByName(SerialBus.values, value['bus'])) {
    case SerialBus.i2c:
    case null:
      final fallback = const I2cTriggerConfig();
      return fallback.copyWith(
        scl: _sourceFromJson(value['scl']) ?? fallback.scl,
        sda: _sourceFromJson(value['sda']) ?? fallback.sda,
        condition:
            _enumByName(I2cCondition.values, value['condition']) ??
            fallback.condition,
        address: _intOr(value['address'], fallback.address),
        addressLength:
            _enumByName(I2cAddressLength.values, value['addressLength']) ??
            fallback.addressLength,
        dataLength: _intOr(value['dataLength'], fallback.dataLength),
        data: _intOr(value['data'], fallback.data),
        data2: _intOr(value['data2'], fallback.data2),
        qualifier:
            _enumByName(SerialDataQualifier.values, value['qualifier']) ??
            fallback.qualifier,
        readWrite:
            _enumByName(I2cReadWrite.values, value['readWrite']) ??
            fallback.readWrite,
      );
    case SerialBus.spi:
      final fallback = const SpiTriggerConfig();
      return fallback.copyWith(
        clk: _sourceFromJson(value['clk']) ?? fallback.clk,
        mosi: _sourceFromJson(value['mosi']) ?? fallback.mosi,
        miso: _sourceFromJson(value['miso']) ?? fallback.miso,
        chipSelect: _sourceFromJson(value['chipSelect']) ?? fallback.chipSelect,
        chipSelectType:
            _enumByName(SpiChipSelectType.values, value['chipSelectType']) ??
            fallback.chipSelectType,
        clockTimeoutSeconds: _doubleOrNull(value['clockTimeoutSeconds']),
        triggerOn:
            _enumByName(SpiTriggerOn.values, value['triggerOn']) ??
            fallback.triggerOn,
        dataLength: _intOr(value['dataLength'], fallback.dataLength),
        bitOrder:
            _enumByName(SerialBitOrder.values, value['bitOrder']) ??
            fallback.bitOrder,
        clockEdge:
            _enumByName(SpiClockEdge.values, value['clockEdge']) ??
            fallback.clockEdge,
        dataPattern: _stringOrNull(value['dataPattern']),
      );
    case SerialBus.uart:
      final fallback = const UartTriggerConfig();
      return fallback.copyWith(
        rx: _sourceFromJson(value['rx']) ?? fallback.rx,
        tx: _sourceFromJson(value['tx']) ?? fallback.tx,
        triggerOn:
            _enumByName(UartTriggerOn.values, value['triggerOn']) ??
            fallback.triggerOn,
        condition:
            _enumByName(UartCondition.values, value['condition']) ??
            fallback.condition,
        baudRate: _intOr(value['baudRate'], fallback.baudRate),
        dataLength: _intOr(value['dataLength'], fallback.dataLength),
        parity:
            _enumByName(UartParity.values, value['parity']) ?? fallback.parity,
        idle: _enumByName(UartIdle.values, value['idle']) ?? fallback.idle,
        bitOrder:
            _enumByName(SerialBitOrder.values, value['bitOrder']) ??
            fallback.bitOrder,
        stopBits:
            _enumByName(UartStopBits.values, value['stopBits']) ??
            fallback.stopBits,
        data: _intOr(value['data'], fallback.data),
        qualifier:
            _enumByName(SerialDataQualifier.values, value['qualifier']) ??
            fallback.qualifier,
      );
    case SerialBus.can:
      final fallback = const CanTriggerConfig();
      return fallback.copyWith(
        canH: _sourceFromJson(value['canH']) ?? fallback.canH,
        baudRate: _intOr(value['baudRate'], fallback.baudRate),
        condition:
            _enumByName(CanCondition.values, value['condition']) ??
            fallback.condition,
        idLength:
            _enumByName(CanIdLength.values, value['idLength']) ??
            fallback.idLength,
        id: _intOr(value['id'], fallback.id),
        data: _intOr(value['data'], fallback.data),
        data2: _intOr(value['data2'], fallback.data2),
      );
    case SerialBus.lin:
      final fallback = const LinTriggerConfig();
      return fallback.copyWith(
        source: _sourceFromJson(value['source']) ?? fallback.source,
        baudRate: _intOr(value['baudRate'], fallback.baudRate),
        condition:
            _enumByName(LinCondition.values, value['condition']) ??
            fallback.condition,
        id: _intOr(value['id'], fallback.id),
        data: _intOr(value['data'], fallback.data),
        data2: _intOr(value['data2'], fallback.data2),
      );
  }
}

Map<String, Object?> _serialToJson(SerialTriggerConfig serial) {
  final Map<String, Object?> common = <String, Object?>{'bus': serial.bus.name};
  switch (serial) {
    case final I2cTriggerConfig i2c:
      return <String, Object?>{
        ...common,
        'scl': _sourceToJson(i2c.scl),
        'sda': _sourceToJson(i2c.sda),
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
      return <String, Object?>{
        ...common,
        'clk': _sourceToJson(spi.clk),
        'mosi': _sourceToJson(spi.mosi),
        'miso': _sourceToJson(spi.miso),
        'chipSelect': _sourceToJson(spi.chipSelect),
        'chipSelectType': spi.chipSelectType.name,
        'clockTimeoutSeconds': spi.clockTimeoutSeconds,
        'triggerOn': spi.triggerOn.name,
        'dataLength': spi.dataLength,
        'bitOrder': spi.bitOrder.name,
        'clockEdge': spi.clockEdge.name,
        'dataPattern': spi.dataPattern,
      };
    case final UartTriggerConfig uart:
      return <String, Object?>{
        ...common,
        'rx': _sourceToJson(uart.rx),
        'tx': _sourceToJson(uart.tx),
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
      return <String, Object?>{
        ...common,
        'canH': _sourceToJson(can.canH),
        'baudRate': can.baudRate,
        'condition': can.condition.name,
        'idLength': can.idLength.name,
        'id': can.id,
        'data': can.data,
        'data2': can.data2,
      };
    case final LinTriggerConfig lin:
      return <String, Object?>{
        ...common,
        'source': _sourceToJson(lin.source),
        'baudRate': lin.baudRate,
        'condition': lin.condition.name,
        'id': lin.id,
        'data': lin.data,
        'data2': lin.data2,
      };
  }
}

// ---------------------------------------------------------------------------
// Shared value converters
// ---------------------------------------------------------------------------

Map<String, Object?> _sourceToJson(SerialSource source) => source.isDigital
    ? <String, Object?>{'digital': source.digitalChannel}
    : <String, Object?>{
        'analog': source.analog!.name,
        'threshold': source.thresholdVolts,
      };

SerialSource? _sourceFromJson(Object? value) {
  if (value is! Map) return null;
  final Object? digital = value['digital'];
  if (digital is num) {
    final int channel = digital.toInt();
    if (channel < 0 || channel > 15) return null;
    return SerialSource.digital(channel);
  }
  final TriggerSource? analog = _enumByName(
    TriggerSource.values,
    value['analog'],
  );
  if (analog == null || !analog.isAnalogChannel) return null;
  return SerialSource.analog(analog, _doubleOrNull(value['threshold']));
}

Map<PatternChannel, PatternState> _digitalPatternFromJson(Object? value) {
  final Map<PatternChannel, PatternState> pattern =
      <PatternChannel, PatternState>{};
  if (value is! Map) return pattern;
  for (final channel in PatternChannel.digital) {
    final PatternState? state = _enumByName(
      PatternState.values,
      value[channel.name],
    );
    if (state != null) pattern[channel] = state;
  }
  return pattern;
}

T? _enumByName<T extends Enum>(List<T> values, Object? name) {
  if (name is! String) return null;
  for (final value in values) {
    if (value.name == name) return value;
  }
  return null;
}

double _doubleOr(Object? value, double fallback) =>
    value is num && value.isFinite ? value.toDouble() : fallback;

double? _doubleOrNull(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

int _intOr(Object? value, int fallback) =>
    value is num ? value.toInt() : fallback;

String? _stringOrNull(Object? value) =>
    value is String && value.isNotEmpty ? value : null;
