/// Reads and applies trigger settings on the oscilloscope.
///
/// The driver owns command ordering, read-back and the error-queue check; the
/// caller supplies the transport as two callbacks so the home page can route
/// writes through its macro-recording `_sendCommand` and tests can answer
/// without hardware.
///
/// Noise reject and force trigger are intentionally omitted: the verified
/// SDS1000X-E SCPI surface has no noise-reject command, and `*TRG` answered
/// `-113 "Undefined header"` on firmware 8.1.6.1.37R17.
///
/// Measured on the same firmware: `TRPA` applies pattern changes, including
/// digital channels, but still queues `-108 "Parameter not allowed"` for the
/// write. The driver drains that spurious error and verifies the result with
/// `TRPA?`, which reports the analog states only.
library;

import '../instrument/scpi_parser.dart';
import 'trigger_models.dart';
import 'trigger_parser.dart';
import 'trigger_scpi.dart';

/// Writes one SCPI command. Returns false when the command failed.
typedef TriggerWrite = Future<bool> Function(String command);

/// Queries one SCPI command.
typedef TriggerQuery =
    Future<String> Function(String command, {int maxLen, Duration? timeout});

/// Waits for the instrument to finish an asynchronous operation.
typedef TriggerSettle = Future<void> Function(Duration duration);

/// Pause after a trigger-type switch before the dependent settings.
///
/// Measured on an SDS1104X-E, firmware 8.1.6.1.37R17: when `TRSE SERIAL` is
/// followed immediately by `TRIIC:SCL`/`TRIIC:SDA`, the source writes are
/// silently dropped and the trigger keeps the previous source (CH1). The same
/// burst can stall the VXI-11 link until the firmware catches up. A pause of
/// 250 ms was enough in the measurement; 500 ms leaves a safety margin.
const Duration triggerTypeSelectSettle = Duration(milliseconds: 500);

/// Longest reply we expect from `TRSE?` or `TRPA?`.
const int _longReplyLength = 4096;

/// Default reply length of a single-value query.
const int _shortReplyLength = 256;

Future<void> _defaultSettle(Duration duration) =>
    Future<void>.delayed(duration);

/// Raised when the trigger state cannot be read at all.
class TriggerReadException implements Exception {
  const TriggerReadException(this.message);

  final String message;

  @override
  String toString() => message;
}

/// Outcome of applying a configuration.
class TriggerApplyResult {
  const TriggerApplyResult({
    required this.success,
    this.errors = const <String>[],
    this.warnings = const <String>[],
    this.sentCommands = const <String>[],
    this.verified,
  });

  final bool success;
  final List<String> errors;
  final List<String> warnings;
  final List<String> sentCommands;

  /// Configuration read back after the write, when the read succeeded.
  final TriggerSnapshot? verified;
}

/// Reads and applies trigger configuration over SCPI.
class TriggerDriver {
  TriggerDriver({
    required TriggerWrite write,
    required TriggerQuery query,
    TriggerSettle? settle,
  }) : _write = write,
       _query = query,
       _settle = settle ?? _defaultSettle;

  final TriggerWrite _write;
  final TriggerQuery _query;
  final TriggerSettle _settle;

  /// Cached result of whether `TRSE PA` selects the pattern trigger.
  ///
  /// The programming reference lists Pattern among the `TRSE` types but omits
  /// it from the enumerated set, so the first pattern apply tries it and
  /// remembers the answer.
  bool? _patternSelectSupported;

  /// Whether `TRSE PA` has been confirmed on this connection.
  bool? get patternSelectSupported => _patternSelectSupported;

  /// Reads the current trigger configuration.
  ///
  /// [serialBus] selects which serial bus to read, because the instrument
  /// cannot report which bus is active. Throws [TriggerReadException] when
  /// `TRSE?` itself fails; every other query degrades to a warning.
  Future<TriggerSnapshot> read({SerialBus serialBus = SerialBus.i2c}) async {
    final List<String> warnings = <String>[];

    String rawSelect;
    try {
      rawSelect = await _query('TRSE?', maxLen: _longReplyLength);
    } on Object catch (error) {
      throw TriggerReadException('Could not read the trigger: $error');
    }

    final TriggerSelectResponse select = TriggerResponseParser.parseSelect(
      rawSelect,
    );
    final String typeToken = select.typeToken ?? '';
    final TriggerType? type = switch (typeToken) {
      'EDGE' => TriggerType.edge,
      // The firmware reports the pattern trigger as `PA`; `PATTERN` is the
      // token the set command accepts.
      'PA' || 'PATTERN' => TriggerType.pattern,
      'SERIAL' => TriggerType.serial,
      _ => null,
    };

    TriggerConfig config = TriggerConfig.defaults;
    if (select.source != null) {
      config = config.copyWith(source: select.source);
    }
    if (select.holdoffEnabled && select.holdoffSeconds != null) {
      config = config.copyWith(holdoffSeconds: select.holdoffSeconds);
    }

    final TriggerMode? mode = await _readMode(warnings);
    if (mode != null) config = config.copyWith(mode: mode);

    if (type != null) {
      config = config.copyWith(type: type);
    } else {
      // The panel cannot represent this type; report defaults so the dialog
      // opens read-only instead of showing misleading values.
      return TriggerSnapshot(
        config: config,
        activeTypeToken: typeToken,
        warnings: warnings,
      );
    }

    Set<PatternChannel> reportedPatternChannels = const <PatternChannel>{};
    String rawPatternResponse = '';
    switch (type) {
      case TriggerType.edge:
        config = await _readEdge(config, warnings);
      case TriggerType.pattern:
        final patternRead = await _readPattern(config, warnings);
        config = patternRead.config;
        reportedPatternChannels = patternRead.reportedChannels;
        rawPatternResponse = patternRead.rawResponse;
      case TriggerType.serial:
        config = await _readSerial(config, serialBus, warnings);
    }

    return TriggerSnapshot(
      config: config,
      activeTypeToken: typeToken,
      warnings: warnings,
      reportedPatternChannels: reportedPatternChannels,
      rawPatternResponse: rawPatternResponse,
    );
  }

  /// Applies [config] and verifies it with a read-back.
  ///
  /// Validation failures produce no SCPI traffic. A read-back mismatch is
  /// retried once with the full command set; a second mismatch reports the
  /// fields the instrument did not accept.
  /// [levelToleranceVolts] absorbs the level quantisation of the instrument.
  ///
  /// The trigger level is snapped to steps of about 1/50 of a division
  /// (measured: 2 V/div reads 1.5 V back as 1.52 V), so a comparison at full
  /// precision would reject every level that is not on the grid.
  Future<TriggerApplyResult> apply(
    TriggerConfig config, {
    int analogChannelCount = 4,
    double levelToleranceVolts = 1e-6,
  }) async {
    final List<TriggerValidationError> validation = config.validate();
    if (validation.isNotEmpty) {
      return TriggerApplyResult(
        success: false,
        errors: validation.map((error) => error.message).toList(),
      );
    }

    final List<String> warnings = <String>[];
    final List<String> sent = <String>[];

    // Clear the error queue first: pattern writes leave a spurious -108 behind
    // and a stale entry would otherwise be blamed on the commands below.
    await _write('*CLS');

    // The firmware silently ignores serial source writes for channels that
    // are switched off. Analog channels only need `:TRA ON`; digital sources
    // additionally require the digital mode (measured: with `DI:SW OFF` the
    // source falls back to CH1) and their line switched on (measured: a write
    // to a hidden line is ignored). The pause after `TRSE` below gives the
    // digital subsystem time to start before the sources are written.
    if (config.type == TriggerType.serial) {
      final List<String> enableCommands = <String>[
        for (final TriggerSource channel in config.serial.analogChannels)
          '${channel.scpiToken}:TRA ON',
        if (config.serial.digitalChannels.isNotEmpty) 'DI:SW ON',
        for (final int channel in config.serial.digitalChannels)
          'D$channel:TRA ON',
      ];
      for (final String command in enableCommands) {
        sent.add(command);
        final bool ok = await _write(command);
        if (!ok) {
          return TriggerApplyResult(
            success: false,
            errors: <String>['Failed to send "$command".'],
            warnings: warnings,
            sentCommands: sent,
          );
        }
      }
    }

    // The pattern is selected by `TRPA` in the documented command set; a
    // leading `TRSE PA` is only attempted while it is unconfirmed. The
    // probe is checked before `TRPA` is sent, so a rejected pattern payload
    // (for example a digital channel) cannot be mistaken for a rejected
    // trigger-type selection.
    if (config.type == TriggerType.pattern &&
        (_patternSelectSupported ?? true)) {
      final String selectCommand = 'TRSE ${TriggerType.pattern.scpiToken}';
      sent.add(selectCommand);
      final bool ok = await _write(selectCommand);
      if (!ok) {
        return TriggerApplyResult(
          success: false,
          errors: <String>['Failed to send "$selectCommand".'],
          sentCommands: sent,
        );
      }
      if (await _checkErrorQueue() == null) {
        _patternSelectSupported = true;
        // The pattern states are written by the next commands; give the
        // firmware the same settling time as after the serial type switch.
        await _settle(triggerTypeSelectSettle);
      } else {
        _patternSelectSupported = false;
        warnings.add(
          'The instrument rejected TRSE PA; the pattern is applied '
          'through TRPA only.',
        );
      }
    }

    final List<String> commands = config.type == TriggerType.pattern
        ? <String>[
            TriggerScpi.renderPattern(
              config,
              analogChannelCount: analogChannelCount,
            ),
            TriggerScpi.renderMode(config.mode),
          ]
        : TriggerScpi.renderApply(config);

    String? writeError = await _writeAll(commands, sent);
    if (writeError != null) {
      return TriggerApplyResult(
        success: false,
        errors: <String>[writeError],
        warnings: warnings,
        sentCommands: sent,
      );
    }

    if (config.type == TriggerType.pattern) {
      // Measured on the SDS1104X-E: the pattern write is applied, but the
      // firmware still queues `-108 "Parameter not allowed"` for it. Drain the
      // queue so the spurious error cannot leak into later checks; the
      // read-back below decides whether the write took effect.
      await _checkErrorQueue();
    }

    if (config.serial case final SpiTriggerConfig spi
        when spi.dataPattern != null && spi.dataPattern!.isNotEmpty) {
      warnings.add(
        'TRSPI:DATA has no query form; the SPI data pattern cannot be '
        'read back or verified.',
      );
    }

    TriggerSnapshot? verified = await _readVerified(config, warnings);

    // A pattern that contains digital channels cannot be verified: the
    // firmware ignores the analog statuses of disabled channels and never
    // reports the digital states. Treating that as a failure would report a
    // red error for every digital pattern even though the write was applied.
    final bool unverifiablePattern =
        config.type == TriggerType.pattern && config.hasDigitalPattern;

    if (verified != null &&
        !unverifiablePattern &&
        !_matches(config, verified, levelToleranceVolts: levelToleranceVolts)) {
      // Re-send the whole set once; the commands are idempotent.
      sent.clear();
      final String? retryError = await _writeAll(commands, sent);
      if (retryError != null) {
        return TriggerApplyResult(
          success: false,
          errors: <String>[retryError],
          warnings: warnings,
          sentCommands: sent,
        );
      }
      verified = await _readVerified(config, warnings);
    }

    if (verified != null &&
        !unverifiablePattern &&
        !_matches(config, verified, levelToleranceVolts: levelToleranceVolts)) {
      return TriggerApplyResult(
        success: false,
        errors: <String>[
          'The instrument did not accept the new trigger settings. '
              'Read back: ${verified.config.summaryLabel}.'
              '${verified.rawPatternResponse.isEmpty ? '' : ' TRPA? replied: "${verified.rawPatternResponse}".'}',
        ],
        warnings: warnings,
        sentCommands: sent,
        verified: verified,
      );
    }

    if (verified != null) {
      verified = _mergeUnreportedPattern(config, verified, warnings);
    }

    return TriggerApplyResult(
      success: true,
      warnings: warnings,
      sentCommands: sent,
      verified: verified,
    );
  }

  /// Centres the trigger level on the source waveform.
  ///
  /// `SET50` has no query and no effect while dual levels are active.
  Future<bool> autoSet50() async {
    final bool sent = await _write('SET50');
    if (!sent) return false;
    return await _checkErrorQueue() == null;
  }

  /// Reads and clears the instrument error queue.
  ///
  /// Returns null when the queue reports `0,"No error"` or cannot be read.
  Future<String?> lastScpiError() => _checkErrorQueue();

  Future<String?> _writeAll(List<String> commands, List<String> sent) async {
    for (final command in commands) {
      sent.add(command);
      final bool ok = await _write(command);
      if (!ok) return 'Failed to send "$command".';
      if (_selectsTriggerType(command)) {
        // The firmware switches the trigger engine asynchronously. Settings
        // that depend on the new type are silently dropped when they arrive
        // before the switch has completed (measured with `TRIIC:SDA D1` right
        // after `TRSE SERIAL`).
        await _settle(triggerTypeSelectSettle);
      }
    }
    return null;
  }

  /// Whether [command] changes the trigger type and needs a settling pause.
  static bool _selectsTriggerType(String command) =>
      command.trimLeft().toUpperCase().startsWith('TRSE');

  Future<TriggerMode?> _readMode(List<String> warnings) async {
    try {
      final String raw = await _query('TRMD?', maxLen: _shortReplyLength);
      final TriggerMode? mode = TriggerResponseParser.parseMode(raw);
      if (mode == null && raw.toUpperCase().contains('STOP')) {
        warnings.add('The acquisition is stopped; the mode was not read.');
      }
      return mode;
    } on Object catch (error) {
      warnings.add('Could not read the trigger mode: $error');
      return null;
    }
  }

  Future<TriggerConfig> _readEdge(
    TriggerConfig config,
    List<String> warnings,
  ) async {
    if (!_sourceHasLevel(config.source)) return config;
    final String source = config.source.scpiToken;

    final double? level = await _readDouble(
      '$source:TRLV?',
      warnings,
      'trigger level',
    );
    final TriggerSlope? slope = await _readEnum(
      '$source:TRSL?',
      TriggerSlope.values,
      (value) => value.scpiToken,
      warnings,
      'slope',
    );
    final TriggerCoupling? coupling = await _readEnum(
      '$source:TRCP?',
      TriggerCoupling.values,
      (value) => value.scpiToken,
      warnings,
      'coupling',
    );

    return config.copyWith(
      levelVolts: level ?? config.levelVolts,
      slope: slope ?? config.slope,
      coupling: coupling ?? config.coupling,
    );
  }

  Future<
    ({
      TriggerConfig config,
      Set<PatternChannel> reportedChannels,
      String rawResponse,
    })
  >
  _readPattern(TriggerConfig config, List<String> warnings) async {
    try {
      final String raw = await _query('TRPA?', maxLen: _longReplyLength);
      final PatternResponse pattern = TriggerResponseParser.parsePattern(raw);
      return (
        config: config.copyWith(
          pattern: pattern.pattern,
          patternLogic: pattern.logic ?? config.patternLogic,
        ),
        reportedChannels: pattern.reportedChannels,
        rawResponse: pattern.raw,
      );
    } on Object catch (error) {
      warnings.add('Could not read the pattern trigger: $error');
      return (
        config: config,
        reportedChannels: const <PatternChannel>{},
        rawResponse: '',
      );
    }
  }

  Future<TriggerConfig> _readSerial(
    TriggerConfig config,
    SerialBus bus,
    List<String> warnings,
  ) async {
    final SerialTriggerConfig serial = switch (bus) {
      SerialBus.i2c => await _readI2c(warnings),
      SerialBus.spi => await _readSpi(warnings),
      SerialBus.uart => await _readUart(warnings),
      SerialBus.can => await _readCan(warnings),
      SerialBus.lin => await _readLin(warnings),
    };
    return config.copyWith(serial: serial);
  }

  Future<I2cTriggerConfig> _readI2c(List<String> warnings) async {
    final I2cTriggerConfig fallback = const I2cTriggerConfig();
    final SerialSource? scl = await _readSource('TRIIC:SCL?', warnings);
    final SerialSource? sda = await _readSource('TRIIC:SDA?', warnings);
    return fallback.copyWith(
      scl: scl ?? fallback.scl,
      sda: sda ?? fallback.sda,
      condition:
          await _readEnum(
            'TRIIC:CON?',
            I2cCondition.values,
            (value) => value.scpiToken,
            warnings,
            'I2C condition',
          ) ??
          fallback.condition,
      addressLength:
          await _readEnum(
            'TRIIC:ALEN?',
            I2cAddressLength.values,
            (value) => value.scpiToken,
            warnings,
            'I2C address length',
          ) ??
          fallback.addressLength,
      address:
          await _readInt('TRIIC:ADDR?', warnings, 'I2C address') ??
          fallback.address,
      dataLength:
          await _readInt('TRIIC:DLEN?', warnings, 'I2C data length') ??
          fallback.dataLength,
      data:
          await _readInt('TRIIC:DATA?', warnings, 'I2C data') ?? fallback.data,
      data2:
          await _readInt('TRIIC:DAT2?', warnings, 'I2C data2') ??
          fallback.data2,
      qualifier:
          await _readEnum(
            'TRIIC:QUAL?',
            SerialDataQualifier.values,
            (value) => value.scpiToken,
            warnings,
            'I2C qualifier',
          ) ??
          fallback.qualifier,
      readWrite:
          await _readEnum(
            'TRIIC:RW?',
            I2cReadWrite.values,
            (value) => value.scpiToken,
            warnings,
            'I2C read/write',
          ) ??
          fallback.readWrite,
    );
  }

  Future<SpiTriggerConfig> _readSpi(List<String> warnings) async {
    final SpiTriggerConfig fallback = const SpiTriggerConfig();
    final SerialSource? clk = await _readSource('TRSPI:CLK?', warnings);
    final SerialSource? mosi = await _readSource('TRSPI:MOSI?', warnings);
    final SerialSource? miso = await _readSource('TRSPI:MISO?', warnings);
    final SpiChipSelectType csType =
        await _readEnum(
          'TRSPI:CSTP?',
          SpiChipSelectType.values,
          (value) => value.scpiToken,
          warnings,
          'SPI chip-select type',
        ) ??
        fallback.chipSelectType;
    final SerialSource? chipSelect = csType == SpiChipSelectType.ncs
        ? await _readSource('TRSPI:NCS?', warnings)
        : await _readSource('TRSPI:CS?', warnings);
    final double? clockTimeout = await _readTime(
      'TRSPI:CLK:TIM?',
      warnings,
      'SPI clock timeout',
    );

    return fallback.copyWith(
      clk: clk ?? fallback.clk,
      mosi: mosi ?? fallback.mosi,
      miso: miso ?? fallback.miso,
      chipSelect: chipSelect ?? fallback.chipSelect,
      chipSelectType: csType,
      clockTimeoutSeconds: clockTimeout ?? fallback.clockTimeoutSeconds,
      triggerOn:
          await _readEnum(
            'TRSPI:TRTY?',
            SpiTriggerOn.values,
            (value) => value.scpiToken,
            warnings,
            'SPI trigger line',
          ) ??
          fallback.triggerOn,
      dataLength:
          await _readInt('TRSPI:DLEN?', warnings, 'SPI data length') ??
          fallback.dataLength,
      bitOrder:
          await _readEnum(
            'TRSPI:BIT?',
            SerialBitOrder.values,
            (value) => value.scpiToken,
            warnings,
            'SPI bit order',
          ) ??
          fallback.bitOrder,
      clockEdge:
          await _readEnum(
            'TRSPI:CLK:EDGE?',
            SpiClockEdge.values,
            (value) => value.scpiToken,
            warnings,
            'SPI clock edge',
          ) ??
          fallback.clockEdge,
    );
  }

  Future<UartTriggerConfig> _readUart(List<String> warnings) async {
    final UartTriggerConfig fallback = const UartTriggerConfig();
    final SerialSource? rx = await _readSource('TRUART:RX?', warnings);
    final SerialSource? tx = await _readSource('TRUART:TX?', warnings);
    return fallback.copyWith(
      rx: rx ?? fallback.rx,
      tx: tx ?? fallback.tx,
      triggerOn:
          await _readEnum(
            'TRUART:TRTY?',
            UartTriggerOn.values,
            (value) => value.scpiToken,
            warnings,
            'UART trigger line',
          ) ??
          fallback.triggerOn,
      condition:
          await _readEnum(
            'TRUART:CON?',
            UartCondition.values,
            (value) => value.scpiToken,
            warnings,
            'UART condition',
          ) ??
          fallback.condition,
      baudRate:
          await _readBaudRate('TRUART:BAUD?', warnings, 'UART baud rate') ??
          fallback.baudRate,
      dataLength:
          await _readInt('TRUART:DLEN?', warnings, 'UART data length') ??
          fallback.dataLength,
      parity:
          await _readEnum(
            'TRUART:PAR?',
            UartParity.values,
            (value) => value.scpiToken,
            warnings,
            'UART parity',
          ) ??
          fallback.parity,
      idle:
          await _readEnum(
            'TRUART:POL?',
            UartIdle.values,
            (value) => value.scpiToken,
            warnings,
            'UART idle polarity',
          ) ??
          fallback.idle,
      bitOrder:
          await _readEnum(
            'TRUART:BIT?',
            SerialBitOrder.values,
            (value) => value.scpiToken,
            warnings,
            'UART bit order',
          ) ??
          fallback.bitOrder,
      stopBits:
          await _readEnum(
            'TRUART:STOP?',
            UartStopBits.values,
            (value) => value.scpiToken,
            warnings,
            'UART stop bits',
          ) ??
          fallback.stopBits,
      data:
          await _readInt('TRUART:DATA?', warnings, 'UART data') ??
          fallback.data,
      qualifier:
          await _readEnum(
            'TRUART:QUAL?',
            SerialDataQualifier.values,
            (value) => value.scpiToken,
            warnings,
            'UART qualifier',
          ) ??
          fallback.qualifier,
    );
  }

  Future<CanTriggerConfig> _readCan(List<String> warnings) async {
    final CanTriggerConfig fallback = const CanTriggerConfig();
    final SerialSource? canH = await _readSource('TRCAN:CANH?', warnings);
    return fallback.copyWith(
      canH: canH ?? fallback.canH,
      baudRate:
          await _readBaudRate('TRCAN:BAUD?', warnings, 'CAN2.0 baud rate') ??
          fallback.baudRate,
      condition:
          await _readEnum(
            'TRCAN:CON?',
            CanCondition.values,
            (value) => value.scpiToken,
            warnings,
            'CAN2.0 condition',
          ) ??
          fallback.condition,
      idLength:
          await _readEnum(
            'TRCAN:IDL?',
            CanIdLength.values,
            (value) => value.scpiToken,
            warnings,
            'CAN2.0 ID length',
          ) ??
          fallback.idLength,
      id: await _readInt('TRCAN:ID?', warnings, 'CAN2.0 ID') ?? fallback.id,
      data:
          await _readInt('TRCAN:DATA?', warnings, 'CAN2.0 data') ??
          fallback.data,
      data2:
          await _readInt('TRCAN:DAT2?', warnings, 'CAN2.0 data2') ??
          fallback.data2,
    );
  }

  Future<LinTriggerConfig> _readLin(List<String> warnings) async {
    final LinTriggerConfig fallback = const LinTriggerConfig();
    final SerialSource? source = await _readSource('TRLIN:SRC?', warnings);
    return fallback.copyWith(
      source: source ?? fallback.source,
      baudRate:
          await _readBaudRate('TRLIN:BAUD?', warnings, 'LIN baud rate') ??
          fallback.baudRate,
      condition:
          await _readEnum(
            'TRLIN:CON?',
            LinCondition.values,
            (value) => value.scpiToken,
            warnings,
            'LIN condition',
          ) ??
          fallback.condition,
      id: await _readInt('TRLIN:ID?', warnings, 'LIN ID') ?? fallback.id,
      data:
          await _readInt('TRLIN:DATA?', warnings, 'LIN data') ?? fallback.data,
      data2:
          await _readInt('TRLIN:DAT2?', warnings, 'LIN data2') ??
          fallback.data2,
    );
  }

  Future<TriggerSnapshot?> _readVerified(
    TriggerConfig config,
    List<String> warnings,
  ) async {
    final SerialBus bus = config.serial.bus;
    try {
      return await read(serialBus: bus);
    } on Object catch (error) {
      warnings.add('Could not read the trigger back: $error');
      return null;
    }
  }

  /// Whether [source] has a trigger level, slope and coupling.
  static bool _sourceHasLevel(TriggerSource source) =>
      source.isAnalogChannel ||
      source == TriggerSource.external ||
      source == TriggerSource.external5;

  /// Whether the values we care about survived the round trip.
  ///
  /// Pattern states are only compared for the channels the reply actually
  /// contained: the firmware accepts digital pattern states but may report
  /// only the four analog pairs, so comparing the rest would report a false
  /// mismatch.
  bool _matches(
    TriggerConfig requested,
    TriggerSnapshot verified, {
    required double levelToleranceVolts,
  }) {
    final TriggerConfig actual = verified.config;
    if (actual.type != requested.type) return false;
    if (actual.mode != requested.mode) return false;
    switch (requested.type) {
      case TriggerType.edge:
        if (actual.source != requested.source) return false;
        // LINE and the digital lines have no level, slope or coupling; the
        // instrument does not report them for those sources.
        if (_sourceHasLevel(requested.source)) {
          if (actual.slope != requested.slope) return false;
          if (actual.coupling != requested.coupling) return false;
          if ((actual.levelVolts - requested.levelVolts).abs() >
              levelToleranceVolts) {
            return false;
          }
        }
        final double? expectedHoldoff = requested.holdoffSeconds;
        final double? actualHoldoff = actual.holdoffSeconds;
        if (expectedHoldoff == null && actualHoldoff != null) return false;
        // The instrument snaps the hold-off to its own time grid (measured:
        // 129.5 ms is read back as 130 ms), so compare with one percent.
        final double holdoffTolerance = expectedHoldoff == null
            ? 0
            : (expectedHoldoff.abs() * 0.01).clamp(1e-9, 1e9);
        if (expectedHoldoff != null &&
            (actualHoldoff == null ||
                (actualHoldoff - expectedHoldoff).abs() > holdoffTolerance)) {
          return false;
        }
      case TriggerType.pattern:
        if (actual.patternLogic != requested.patternLogic) return false;
        for (final channel in verified.reportedPatternChannels) {
          // A two-channel instrument may still report the unused CH3/CH4
          // pairs. Only compare what the requested configuration contains.
          if (!requested.pattern.any((entry) => entry.channel == channel)) {
            continue;
          }
          if (actual.stateFor(channel) != requested.stateFor(channel)) {
            return false;
          }
        }
      case TriggerType.serial:
        if (actual.serial.bus != requested.serial.bus) return false;
        if (!_sameSerialSources(
          requested.serial,
          actual.serial,
          levelToleranceVolts,
        )) {
          return false;
        }
    }
    return true;
  }

  /// Whether the read-back serial sources match the requested ones.
  ///
  /// Digital sources are compared by channel only: the firmware reports a
  /// threshold for them, but the value belongs to the global logic threshold
  /// and is not part of the trigger configuration. Analog thresholds are
  /// compared with [thresholdToleranceVolts] because the instrument snaps them
  /// to its own grid (1.65 V reads back as 1.66 V).
  bool _sameSerialSources(
    SerialTriggerConfig requested,
    SerialTriggerConfig actual,
    double thresholdToleranceVolts,
  ) {
    final List<SerialSource> expected = requested.sources;
    final List<SerialSource> seen = actual.sources;
    if (expected.length != seen.length) return false;
    for (var index = 0; index < expected.length; index++) {
      final SerialSource want = expected[index];
      final SerialSource got = seen[index];
      if (want.isDigital != got.isDigital) return false;
      if (want.isDigital) {
        if (want.digitalChannel != got.digitalChannel) return false;
        continue;
      }
      if (want.analog != got.analog) return false;
      final double? wantLevel = want.thresholdVolts;
      final double? gotLevel = got.thresholdVolts;
      if (wantLevel == null) {
        if (gotLevel != null) return false;
      } else if (gotLevel == null ||
          (wantLevel - gotLevel).abs() > thresholdToleranceVolts) {
        return false;
      }
    }
    return true;
  }

  /// Keeps the sent digital pattern states when the firmware does not report
  /// them back, and explains that they could not be verified.
  TriggerSnapshot _mergeUnreportedPattern(
    TriggerConfig requested,
    TriggerSnapshot verified,
    List<String> warnings,
  ) {
    if (!requested.hasDigitalPattern || verified.patternDigitalReported) {
      return verified;
    }
    TriggerConfig merged = verified.config;
    for (final channel in PatternChannel.digital) {
      merged = merged.withPatternState(channel, requested.stateFor(channel));
    }
    warnings.add(
      'TRPA? did not return the digital pattern states, so the sent values '
      'could not be verified. Scope reply: "${verified.rawPatternResponse}".',
    );
    return TriggerSnapshot(
      config: merged,
      activeTypeToken: verified.activeTypeToken,
      warnings: verified.warnings,
      reportedPatternChannels: verified.reportedPatternChannels,
      rawPatternResponse: verified.rawPatternResponse,
    );
  }

  Future<double?> _readDouble(
    String command,
    List<String> warnings,
    String label,
  ) async {
    try {
      final String raw = await _query(command, maxLen: _shortReplyLength);
      return TriggerResponseParser.parseLevel(raw);
    } on Object catch (error) {
      warnings.add('Could not read the $label: $error');
      return null;
    }
  }

  Future<double?> _readTime(
    String command,
    List<String> warnings,
    String label,
  ) async {
    try {
      final String raw = await _query(command, maxLen: _shortReplyLength);
      return TriggerResponseParser.parseTimeSeconds(
        TriggerResponseParser.payload(raw),
      );
    } on Object catch (error) {
      warnings.add('Could not read the $label: $error');
      return null;
    }
  }

  Future<int?> _readBaudRate(
    String command,
    List<String> warnings,
    String label,
  ) async {
    try {
      final String raw = await _query(command, maxLen: _shortReplyLength);
      return TriggerResponseParser.parseBaudRate(raw);
    } on Object catch (error) {
      warnings.add('Could not read the $label: $error');
      return null;
    }
  }

  Future<int?> _readInt(
    String command,
    List<String> warnings,
    String label,
  ) async {
    try {
      final String raw = await _query(command, maxLen: _shortReplyLength);
      return TriggerResponseParser.parseInteger(raw);
    } on Object catch (error) {
      warnings.add('Could not read the $label: $error');
      return null;
    }
  }

  Future<SerialSource?> _readSource(
    String command,
    List<String> warnings,
  ) async {
    try {
      final String raw = await _query(command, maxLen: _shortReplyLength);
      return TriggerResponseParser.parseSerialSource(raw);
    } on Object catch (error) {
      warnings.add('Could not read a serial source: $error');
      return null;
    }
  }

  Future<T?> _readEnum<T>(
    String command,
    List<T> values,
    String Function(T) token,
    List<String> warnings,
    String label,
  ) async {
    try {
      final String raw = await _query(command, maxLen: _shortReplyLength);
      return TriggerResponseParser.parseEnum<T>(raw, values, token);
    } on Object catch (error) {
      warnings.add('Could not read the $label: $error');
      return null;
    }
  }

  /// Returns the instrument error text, or null when the queue is clear.
  Future<String?> _checkErrorQueue() async {
    try {
      final String raw = await _query('SYST:ERR?', maxLen: _shortReplyLength);
      final String text = raw.trim();
      if (text.isEmpty) return null;
      final RegExpMatch? match = RegExp(r'^[+-]?\d+').firstMatch(text);
      if (match == null) return text;
      if (ScpiParser.parseValue(match.group(0)!) == 0) return null;
      return text;
    } on Object {
      // Some firmware has no error queue; assume the command was accepted.
      return null;
    }
  }
}
