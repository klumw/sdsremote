/// Renders [TriggerConfig] into SCPI commands for the SDS1000X-E.
///
/// This is the only place that turns trigger settings into strings. The
/// command order follows the documented recommendation: `TRSE` first, then
/// level/slope/coupling, then `TRMD`.
///
/// Rendering never validates: callers must run `TriggerConfig.validate()`
/// first. That keeps the strings predictable in tests and makes the panel the
/// single place that decides what a valid trigger is.
library;

import 'trigger_models.dart';

/// ASCII-safe number formatting for SCPI writes.
///
/// `ScpiParser.formatValue` is lossless but produces long mantissas; trigger
/// commands read better with a compact decimal. SCPI only accepts ASCII, so
/// the SI prefixes are written as `NS`, `US`, `MS`, `S` — never `µ`.
abstract final class TriggerScpiFormat {
  /// Compacts [value] to a decimal without trailing zeros.
  static String number(double value) {
    if (value == 0) return '0';
    final String text = value.toStringAsFixed(9);
    if (!text.contains('.')) return text;
    String trimmed = text.replaceFirst(RegExp(r'0+$'), '');
    if (trimmed.endsWith('.')) {
      trimmed = trimmed.substring(0, trimmed.length - 1);
    }
    return trimmed;
  }

  /// Volts with a `V` suffix, e.g. `1.5V`, `0.052V`.
  static String volts(double value) => '${number(value)}V';

  /// Seconds with an `S` suffix, always as a plain decimal number.
  ///
  /// Measured on the SDS1104X-E: the firmware ignores ASCII SI prefixes in
  /// `TRSE` hold-off values — `1.4US` is read back as 1.4 s and `80NS` is
  /// clamped to 1.5 s — so the value is written in seconds, e.g. `1.5S` or
  /// `0.00000143S`.
  static String seconds(double value) => '${number(value)}S';

  /// One serial source, e.g. `C1,1.5V` or `D3,1.6V`.
  ///
  /// The firmware requires a threshold token for every source, including
  /// digital ones. For a digital source the value is ignored (measured: 2.5 V
  /// reads back as the logic threshold) but omitting it queues
  /// `-200 "Execution error"` even though the source is applied.
  static String serialSource(SerialSource source) {
    if (source.isDigital) return '${source.scpiToken},1.6V';
    return '${source.scpiToken},${volts(source.thresholdVolts!)}';
  }
}

/// Builds the write commands of one trigger configuration.
abstract final class TriggerScpi {
  /// Commands that apply [config] in the documented order, ending with `TRMD`.
  ///
  /// [patternSelectSupported] must be false when the instrument rejected
  /// `TRSE PA` in the capability probe; the pattern is then configured by
  /// `TRPA` alone.
  static List<String> renderApply(
    TriggerConfig config, {
    bool patternSelectSupported = false,
  }) {
    final List<String> commands = <String>[];
    switch (config.type) {
      case TriggerType.edge:
        commands.add(renderTriggerSelect(config));
        commands.addAll(_renderEdge(config));
      case TriggerType.pattern:
        if (patternSelectSupported) {
          commands.add('TRSE ${TriggerType.pattern.scpiToken}');
        }
        commands.add(renderPattern(config));
      case TriggerType.serial:
        commands.add(renderTriggerSelect(config));
        commands.addAll(_renderSerial(config.serial));
    }
    commands.add(renderMode(config.mode));
    return commands;
  }

  /// The `TRSE` command that selects the type, source and hold-off.
  static String renderTriggerSelect(TriggerConfig config) {
    switch (config.type) {
      case TriggerType.edge:
        final String source = config.source.scpiToken;
        final double? holdoff = config.holdoffSeconds;
        if (holdoff == null) return 'TRSE EDGE,SR,$source,HT,OFF';
        return 'TRSE EDGE,SR,$source,HT,TI,'
            'HV,${TriggerScpiFormat.seconds(holdoff)}';
      case TriggerType.pattern:
        return 'TRSE ${TriggerType.pattern.scpiToken}';
      case TriggerType.serial:
        return 'TRSE ${TriggerType.serial.scpiToken}';
    }
  }

  /// The `TRPA` command with the channel states and the logic condition.
  ///
  /// The four analog pairs are always emitted, matching the documented response
  /// format. Digital states cannot be read back, so as soon as any digital
  /// channel takes part in the pattern all sixteen are written — otherwise
  /// values set on the front panel would survive next to the app's settings
  /// and the two sources would mix. [analogChannelCount] limits the analog
  /// pairs on two-channel instruments; digital states are then omitted.
  static String renderPattern(
    TriggerConfig config, {
    int analogChannelCount = 4,
  }) {
    final int analogCount = analogChannelCount < 1
        ? 1
        : (analogChannelCount > PatternChannel.analog.length
              ? PatternChannel.analog.length
              : analogChannelCount);
    final List<String> pairs = <String>[
      for (final channel in PatternChannel.analog.take(analogCount))
        '${channel.scpiToken},${config.stateFor(channel).scpiToken}',
      if (analogCount >= PatternChannel.analog.length &&
          config.hasDigitalPattern)
        for (final channel in PatternChannel.digital)
          '${channel.scpiToken},${config.stateFor(channel).scpiToken}',
    ];
    return 'TRPA ${pairs.join(',')},STATE,${config.patternLogic.scpiToken}';
  }

  /// The `TRMD` command for [mode].
  static String renderMode(TriggerMode mode) => 'TRMD ${mode.scpiToken}';

  static List<String> _renderEdge(TriggerConfig config) {
    // LINE has no trigger level, slope or coupling.
    if (!config.source.isAnalogChannel &&
        config.source != TriggerSource.external &&
        config.source != TriggerSource.external5) {
      return const <String>[];
    }
    final String source = config.source.scpiToken;
    final List<String> commands = <String>[
      '$source:TRLV ${TriggerScpiFormat.volts(config.levelVolts)}',
      '$source:TRSL ${config.slope.scpiToken}',
      '$source:TRCP ${config.coupling.scpiToken}',
    ];
    return commands;
  }

  static List<String> _renderSerial(SerialTriggerConfig serial) {
    switch (serial) {
      case final I2cTriggerConfig i2c:
        return _renderI2c(i2c);
      case final SpiTriggerConfig spi:
        return _renderSpi(spi);
      case final UartTriggerConfig uart:
        return _renderUart(uart);
      case final CanTriggerConfig can:
        return _renderCan(can);
      case final LinTriggerConfig lin:
        return _renderLin(lin);
    }
  }

  static List<String> _renderI2c(I2cTriggerConfig i2c) {
    final List<String> commands = <String>[
      'TRIIC:SCL ${TriggerScpiFormat.serialSource(i2c.scl)}',
      'TRIIC:SDA ${TriggerScpiFormat.serialSource(i2c.sda)}',
      'TRIIC:CON ${i2c.condition.scpiToken}',
      'TRIIC:ALEN ${i2c.addressLength.scpiToken}',
    ];
    switch (i2c.condition) {
      case I2cCondition.eeprom:
        commands
          ..add('TRIIC:QUAL ${i2c.qualifier.scpiToken}')
          ..add('TRIIC:DATA ${i2c.data}')
          ..add('TRIIC:DAT2 ${i2c.data2}');
      case I2cCondition.address7:
      case I2cCondition.address10:
        commands
          ..add('TRIIC:ADDR ${i2c.address}')
          ..add('TRIIC:DATA ${i2c.data}')
          ..add('TRIIC:DAT2 ${i2c.data2}')
          ..add('TRIIC:RW ${i2c.readWrite.scpiToken}');
      case I2cCondition.dataLength:
        commands.add('TRIIC:DLEN ${i2c.dataLength}');
      case I2cCondition.start:
      case I2cCondition.stop:
      case I2cCondition.restart:
      case I2cCondition.noAck:
        break;
    }
    return commands;
  }

  static List<String> _renderSpi(SpiTriggerConfig spi) {
    final List<String> commands = <String>[
      'TRSPI:CLK ${TriggerScpiFormat.serialSource(spi.clk)}',
      'TRSPI:MOSI ${TriggerScpiFormat.serialSource(spi.mosi)}',
      'TRSPI:MISO ${TriggerScpiFormat.serialSource(spi.miso)}',
      'TRSPI:CSTP ${spi.chipSelectType.scpiToken}',
    ];
    switch (spi.chipSelectType) {
      case SpiChipSelectType.cs:
        commands.add(
          'TRSPI:CS ${TriggerScpiFormat.serialSource(spi.chipSelect)}',
        );
      case SpiChipSelectType.ncs:
        commands.add(
          'TRSPI:NCS ${TriggerScpiFormat.serialSource(spi.chipSelect)}',
        );
      case SpiChipSelectType.timeout:
        final double? timeout = spi.clockTimeoutSeconds;
        if (timeout != null) {
          commands.add('TRSPI:CLK:TIM ${TriggerScpiFormat.seconds(timeout)}');
        }
    }
    commands
      ..add('TRSPI:TRTY ${spi.triggerOn.scpiToken}')
      ..add('TRSPI:DLEN ${spi.dataLength}')
      ..add('TRSPI:BIT ${spi.bitOrder.scpiToken}')
      ..add('TRSPI:CLK:EDGE ${spi.clockEdge.scpiToken}');
    final String? pattern = spi.dataPattern;
    if (pattern != null && pattern.isNotEmpty) {
      commands.add('TRSPI:DATA ${pattern.split('').join(',')}');
    }
    return commands;
  }

  static List<String> _renderUart(UartTriggerConfig uart) {
    final List<String> commands = <String>[
      'TRUART:RX ${TriggerScpiFormat.serialSource(uart.rx)}',
      'TRUART:TX ${TriggerScpiFormat.serialSource(uart.tx)}',
      'TRUART:TRTY ${uart.triggerOn.scpiToken}',
      'TRUART:CON ${uart.condition.scpiToken}',
      'TRUART:BAUD ${uart.baudRate}',
      'TRUART:DLEN ${uart.dataLength}',
      'TRUART:PAR ${uart.parity.scpiToken}',
      'TRUART:POL ${uart.idle.scpiToken}',
      'TRUART:BIT ${uart.bitOrder.scpiToken}',
      'TRUART:STOP ${uart.stopBits.scpiToken}',
    ];
    if (uart.condition == UartCondition.data) {
      commands
        ..add('TRUART:DATA ${uart.data}')
        ..add('TRUART:QUAL ${uart.qualifier.scpiToken}');
    }
    return commands;
  }

  static List<String> _renderCan(CanTriggerConfig can) {
    final List<String> commands = <String>[
      'TRCAN:CANH ${TriggerScpiFormat.serialSource(can.canH)}',
      'TRCAN:CON ${can.condition.scpiToken}',
      // The firmware rejects a bare number ("-224 Illegal parameter value")
      // and accepts the explicit custom form.
      'TRCAN:BAUD CUSTOM,${can.baudRate}',
      'TRCAN:IDL ${can.idLength.scpiToken}',
    ];
    if (can.condition == CanCondition.id ||
        can.condition == CanCondition.idAndData) {
      commands.add('TRCAN:ID ${can.id}');
    }
    if (can.condition == CanCondition.idAndData) {
      commands
        ..add('TRCAN:DATA ${can.data}')
        ..add('TRCAN:DAT2 ${can.data2}');
    }
    return commands;
  }

  static List<String> _renderLin(LinTriggerConfig lin) {
    final List<String> commands = <String>[
      'TRLIN:SRC ${TriggerScpiFormat.serialSource(lin.source)}',
      'TRLIN:CON ${lin.condition.scpiToken}',
      'TRLIN:BAUD ${lin.baudRate}',
    ];
    if (lin.condition == LinCondition.id ||
        lin.condition == LinCondition.idAndData) {
      commands.add('TRLIN:ID ${lin.id}');
    }
    if (lin.condition == LinCondition.idAndData) {
      commands
        ..add('TRLIN:DATA ${lin.data}')
        ..add('TRLIN:DAT2 ${lin.data2}');
    }
    return commands;
  }
}
