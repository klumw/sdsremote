/// Trigger configuration for the SDS1000X-E trigger setup panel.
///
/// The model is transport-agnostic: `TriggerScpiRenderer` turns it into SCPI
/// strings and `TriggerResponseParser` reads it back from the instrument.
///
/// Noise reject and force trigger are deliberately absent. The SDS1104X-E has
/// no SCPI command for noise reject (it is a front-panel function only) and
/// `*TRG` answers `-113 "Undefined header"` on firmware 8.1.6.1.37R17.
library;

/// Trigger families the panel can edit.
enum TriggerType {
  edge('EDGE', 'Edge'),
  // The firmware only switches into the pattern trigger with the
  // abbreviated token; `TRSE PATTERN` is accepted but changes nothing.
  pattern('PA', 'Pattern'),
  serial('SERIAL', 'Serial');

  const TriggerType(this.scpiToken, this.label);

  /// Token used in `TRSE` when the instrument accepts it.
  final String scpiToken;

  /// Short English label for the UI.
  final String label;
}

/// Trigger source as accepted by `TRSE`, `TRSL`, `TRLV` and `TRCP`.
///
/// The programming guide lists only the analog and external sources for
/// `TRSE EDGE`, but firmware 8.1.6.1.37R17 also accepts the digital lines
/// D0-D15 (measured: `TRSE EDGE,SR,D0,HT,OFF` is reported back unchanged).
enum TriggerSource {
  ch1('C1', 'CH1'),
  ch2('C2', 'CH2'),
  ch3('C3', 'CH3'),
  ch4('C4', 'CH4'),
  external('EX', 'EX'),
  external5('EX5', 'EX5'),
  line('LINE', 'LINE'),
  d0('D0', 'D0'),
  d1('D1', 'D1'),
  d2('D2', 'D2'),
  d3('D3', 'D3'),
  d4('D4', 'D4'),
  d5('D5', 'D5'),
  d6('D6', 'D6'),
  d7('D7', 'D7'),
  d8('D8', 'D8'),
  d9('D9', 'D9'),
  d10('D10', 'D10'),
  d11('D11', 'D11'),
  d12('D12', 'D12'),
  d13('D13', 'D13'),
  d14('D14', 'D14'),
  d15('D15', 'D15');

  const TriggerSource(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  /// The four analog channels, the only sources with a trigger level.
  static const List<TriggerSource> channels = <TriggerSource>[
    ch1,
    ch2,
    ch3,
    ch4,
  ];

  /// The sixteen digital lines, in order.
  static const List<TriggerSource> digital = <TriggerSource>[
    d0,
    d1,
    d2,
    d3,
    d4,
    d5,
    d6,
    d7,
    d8,
    d9,
    d10,
    d11,
    d12,
    d13,
    d14,
    d15,
  ];

  bool get isAnalogChannel => channels.contains(this);

  /// Digital line number 0–15, or null for the analog, external and line
  /// sources.
  int? get digitalChannel =>
      scpiToken.startsWith('D') ? int.tryParse(scpiToken.substring(1)) : null;

  bool get isDigital => digitalChannel != null;

  /// `'ch1'`…`'ch4'` for `DeviceParams.vdivFor`; null for other sources.
  String? get channelKey => isAnalogChannel ? 'ch${index + 1}' : null;

  static TriggerSource? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final source in values) {
      if (source.scpiToken == normalized) return source;
    }
    return null;
  }
}

/// Slope of the edge trigger.
enum TriggerSlope {
  rising('POS', 'Rising'),
  falling('NEG', 'Falling'),
  either('WINDOW', 'Either');

  const TriggerSlope(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static TriggerSlope? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final slope in values) {
      if (slope.scpiToken == normalized) return slope;
    }
    return null;
  }
}

/// Input coupling of the trigger comparator.
enum TriggerCoupling {
  dc('DC', 'DC'),
  ac('AC', 'AC'),
  lfReject('LFREJ', 'LF Reject'),
  hfReject('HFREJ', 'HF Reject');

  const TriggerCoupling(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static TriggerCoupling? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final coupling in values) {
      if (coupling.scpiToken == normalized) return coupling;
    }
    return null;
  }
}

/// Acquisition mode set by `TRMD`.
enum TriggerMode {
  auto('AUTO', 'Auto'),
  normal('NORM', 'Normal'),
  single('SINGLE', 'Single');

  const TriggerMode(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static TriggerMode? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final mode in values) {
      if (mode.scpiToken == normalized) return mode;
    }
    return null;
  }
}

/// One channel of the pattern trigger.
///
/// The programming reference for the SDS1000X-E documents `C1`–`C4` only, but
/// the firmware of newer Siglent models also accepts digital channels, and the
/// serial triggers on this instrument already use `D0`–`D15`. Digital entries
/// are therefore modelled here and offered behind an explicit switch; a
/// rejected command is reported by the driver instead of failing silently.
enum PatternChannel {
  ch1('C1', 'CH1'),
  ch2('C2', 'CH2'),
  ch3('C3', 'CH3'),
  ch4('C4', 'CH4'),
  d0('D0', 'D0'),
  d1('D1', 'D1'),
  d2('D2', 'D2'),
  d3('D3', 'D3'),
  d4('D4', 'D4'),
  d5('D5', 'D5'),
  d6('D6', 'D6'),
  d7('D7', 'D7'),
  d8('D8', 'D8'),
  d9('D9', 'D9'),
  d10('D10', 'D10'),
  d11('D11', 'D11'),
  d12('D12', 'D12'),
  d13('D13', 'D13'),
  d14('D14', 'D14'),
  d15('D15', 'D15');

  const PatternChannel(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  /// The four analog channels, documented for `TRPA` on this instrument.
  static const List<PatternChannel> analog = <PatternChannel>[
    ch1,
    ch2,
    ch3,
    ch4,
  ];

  /// The sixteen digital channels, accepted on newer Siglent firmware.
  static const List<PatternChannel> digital = <PatternChannel>[
    d0,
    d1,
    d2,
    d3,
    d4,
    d5,
    d6,
    d7,
    d8,
    d9,
    d10,
    d11,
    d12,
    d13,
    d14,
    d15,
  ];

  bool get isDigital => index >= analog.length;

  static PatternChannel? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final channel in values) {
      if (channel.scpiToken == normalized) return channel;
    }
    return null;
  }
}

/// Per-channel pattern state of the pattern trigger.
enum PatternState {
  dontCare('X', "Don't care"),
  low('L', 'Low'),
  high('H', 'High');

  const PatternState(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static PatternState? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final state in values) {
      if (state.scpiToken == normalized) return state;
    }
    return null;
  }
}

/// Logic combination of the pattern trigger.
enum PatternLogic {
  and('AND', 'AND'),
  or('OR', 'OR'),
  nand('NAND', 'NAND'),
  nor('NOR', 'NOR');

  const PatternLogic(this.scpiToken, this.label);

  final String scpiToken;
  final String label;

  static PatternLogic? fromScpiToken(String token) {
    final String normalized = token.trim().toUpperCase();
    for (final logic in values) {
      if (logic.scpiToken == normalized) return logic;
    }
    return null;
  }
}

/// Serial trigger buses supported by `TRSE SERIAL` on this instrument.
enum SerialBus {
  i2c('I2C'),
  spi('SPI'),
  uart('UART'),
  can('CAN2.0'),
  lin('LIN');

  const SerialBus(this.label);

  final String label;
}

/// One channel entry of the pattern trigger.
class PatternEntry {
  const PatternEntry(this.channel, this.state);

  final PatternChannel channel;
  final PatternState state;

  PatternEntry copyWith({PatternState? state}) =>
      PatternEntry(channel, state ?? this.state);

  @override
  bool operator ==(Object other) =>
      other is PatternEntry && other.channel == channel && other.state == state;

  @override
  int get hashCode => Object.hash(channel, state);
}

/// A serial-trigger signal source.
///
/// Serial sources accept analog channels `C1`–`C4` (which need a threshold)
/// or digital channels `D0`–`D15` (which must not carry one).
class SerialSource {
  const SerialSource.analog(this.analog, this.thresholdVolts)
    : digitalChannel = null;

  const SerialSource.digital(int this.digitalChannel)
    : analog = null,
      thresholdVolts = null;

  /// Analog channel, when the source is analog.
  final TriggerSource? analog;

  /// Digital channel number 0–15, when the source is digital.
  final int? digitalChannel;

  /// Comparator threshold in volts; analog sources only.
  final double? thresholdVolts;

  bool get isDigital => digitalChannel != null;

  String get scpiToken => isDigital ? 'D$digitalChannel' : analog!.scpiToken;

  String get label => isDigital ? 'D$digitalChannel' : analog!.label;

  /// Replaces the channel while keeping the source kind.
  SerialSource withAnalog(TriggerSource source, double? threshold) =>
      SerialSource.analog(source, threshold);

  SerialSource withThreshold(double? threshold) =>
      SerialSource.analog(analog!, threshold);

  SerialSource withDigital(int channel) => SerialSource.digital(channel);

  @override
  bool operator ==(Object other) =>
      other is SerialSource &&
      other.analog == analog &&
      other.digitalChannel == digitalChannel &&
      other.thresholdVolts == thresholdVolts;

  @override
  int get hashCode => Object.hash(analog, digitalChannel, thresholdVolts);
}

/// I2C trigger condition (`TRIIC:CON`).
enum I2cCondition {
  start('START', 'Start'),
  stop('STOP', 'Stop'),
  restart('RESTART', 'Restart'),
  noAck('NOACK', 'No Ack'),
  eeprom('EEPROM', 'EEPROM'),
  address7('7ADDA', '7-bit address'),
  address10('10ADDA', '10-bit address'),
  dataLength('DALENTH', 'Data length');

  const I2cCondition(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// I2C read/write qualifier (`TRIIC:RW`).
enum I2cReadWrite {
  dontCare('DONT_CARE', "Don't care"),
  read('READ', 'Read'),
  write('WRITE', 'Write');

  const I2cReadWrite(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// I2C address width (`TRIIC:ALEN`).
enum I2cAddressLength {
  bits7('7BIT', '7 bit'),
  bits10('10BIT', '10 bit');

  const I2cAddressLength(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// Data qualifier shared by the I2C and UART triggers.
enum SerialDataQualifier {
  equal('EQUAL', 'Equal'),
  more('MORE', 'More than'),
  less('LESS', 'Less than');

  const SerialDataQualifier(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// SPI chip-select type (`TRSPI:CSTP`).
enum SpiChipSelectType {
  cs('CS', 'CS'),
  ncs('NCS', '~CS'),
  timeout('TIMEOUT', 'Timeout');

  const SpiChipSelectType(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// SPI trigger source line (`TRSPI:TRTY`).
enum SpiTriggerOn {
  mosi('MOSI', 'MOSI'),
  miso('MISO', 'MISO');

  const SpiTriggerOn(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// Bit order shared by the SPI and UART triggers.
enum SerialBitOrder {
  msb('MSB', 'MSB first'),
  lsb('LSB', 'LSB first');

  const SerialBitOrder(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// SPI clock edge (`TRSPI:CLK:EDGE`).
enum SpiClockEdge {
  rising('RISING', 'Rising'),
  falling('FALLING', 'Falling');

  const SpiClockEdge(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// UART trigger source line (`TRUART:TRTY`).
enum UartTriggerOn {
  rx('RX', 'RX'),
  tx('TX', 'TX');

  const UartTriggerOn(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// UART trigger condition (`TRUART:CON`).
enum UartCondition {
  start('START', 'Start bit'),
  stop('STOP', 'Stop bit'),
  data('DATA', 'Data'),
  error('ERROR', 'Error');

  const UartCondition(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// UART parity (`TRUART:PAR`).
enum UartParity {
  none('NONE', 'None'),
  odd('ODD', 'Odd'),
  even('EVEN', 'Even');

  const UartParity(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// UART idle polarity (`TRUART:POL`).
enum UartIdle {
  low('LOW', 'Low'),
  high('HIGH', 'High');

  const UartIdle(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// UART stop-bit length (`TRUART:STOP`).
enum UartStopBits {
  one('1', '1'),
  oneAndHalf('1.5', '1.5'),
  two('2', '2');

  const UartStopBits(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// CAN trigger condition (`TRCAN:CON`).
enum CanCondition {
  start('START', 'Start'),
  remote('REMOTE', 'Remote frame'),
  id('ID', 'ID'),
  idAndData('ID_AND_DATA', 'ID and data'),
  error('ERROR', 'Error');

  const CanCondition(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// CAN identifier width (`TRCAN:IDL`).
enum CanIdLength {
  bits11('11BITS', '11 bit'),
  bits29('29BITS', '29 bit');

  const CanIdLength(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// LIN trigger condition (`TRLIN:CON`).
enum LinCondition {
  breakFrame('BREAK', 'Break'),
  id('ID', 'ID'),
  idAndData('ID_AND_DATA', 'ID and data'),
  dataError('DATA_ERROR', 'Data error');

  const LinCondition(this.scpiToken, this.label);

  final String scpiToken;
  final String label;
}

/// Per-bus serial trigger settings.
sealed class SerialTriggerConfig {
  const SerialTriggerConfig();

  SerialBus get bus;

  /// All signal sources of this bus, in signal order.
  List<SerialSource> get sources;

  /// Analog channels used by this bus, in signal order.
  ///
  /// The instrument silently ignores serial source writes for analog channels
  /// that are switched off, so callers enable these channels before writing a
  /// serial trigger or decode configuration.
  Set<TriggerSource> get analogChannels => <TriggerSource>{
    for (final source in sources)
      if (!source.isDigital && source.analog != null) source.analog!,
  };

  /// Digital lines used by this bus, in signal order.
  ///
  /// The instrument accepts a serial source write only while the digital mode
  /// is active and the line is switched on. Otherwise the write is silently
  /// ignored, or the source falls back to CH1 when the digital mode is off.
  /// Callers therefore activate the digital mode and these lines before
  /// writing a serial trigger configuration.
  Set<int> get digitalChannels => <int>{
    for (final source in sources)
      if (source.isDigital && source.digitalChannel != null)
        source.digitalChannel!,
  };

  /// Human-readable one-line summary for the sidebar and dialog header.
  String get summaryLabel;
}

/// I2C trigger settings.
class I2cTriggerConfig extends SerialTriggerConfig {
  const I2cTriggerConfig({
    this.scl = const SerialSource.analog(TriggerSource.ch1, 1.65),
    this.sda = const SerialSource.analog(TriggerSource.ch2, 1.65),
    this.condition = I2cCondition.start,
    this.address = 0,
    this.addressLength = I2cAddressLength.bits7,
    this.dataLength = 1,
    this.data = 0,
    this.data2 = 0,
    this.qualifier = SerialDataQualifier.equal,
    this.readWrite = I2cReadWrite.dontCare,
  });

  final SerialSource scl;
  final SerialSource sda;
  final I2cCondition condition;
  final int address;
  final I2cAddressLength addressLength;
  final int dataLength;
  final int data;
  final int data2;
  final SerialDataQualifier qualifier;
  final I2cReadWrite readWrite;

  @override
  SerialBus get bus => SerialBus.i2c;

  @override
  List<SerialSource> get sources => <SerialSource>[scl, sda];

  @override
  String get summaryLabel => 'I2C · ${condition.label}';

  I2cTriggerConfig copyWith({
    SerialSource? scl,
    SerialSource? sda,
    I2cCondition? condition,
    int? address,
    I2cAddressLength? addressLength,
    int? dataLength,
    int? data,
    int? data2,
    SerialDataQualifier? qualifier,
    I2cReadWrite? readWrite,
  }) => I2cTriggerConfig(
    scl: scl ?? this.scl,
    sda: sda ?? this.sda,
    condition: condition ?? this.condition,
    address: address ?? this.address,
    addressLength: addressLength ?? this.addressLength,
    dataLength: dataLength ?? this.dataLength,
    data: data ?? this.data,
    data2: data2 ?? this.data2,
    qualifier: qualifier ?? this.qualifier,
    readWrite: readWrite ?? this.readWrite,
  );

  @override
  bool operator ==(Object other) =>
      other is I2cTriggerConfig &&
      other.scl == scl &&
      other.sda == sda &&
      other.condition == condition &&
      other.address == address &&
      other.addressLength == addressLength &&
      other.dataLength == dataLength &&
      other.data == data &&
      other.data2 == data2 &&
      other.qualifier == qualifier &&
      other.readWrite == readWrite;

  @override
  int get hashCode => Object.hash(
    scl,
    sda,
    condition,
    address,
    addressLength,
    dataLength,
    data,
    data2,
    qualifier,
    readWrite,
  );
}

/// SPI trigger settings.
class SpiTriggerConfig extends SerialTriggerConfig {
  const SpiTriggerConfig({
    this.clk = const SerialSource.analog(TriggerSource.ch1, 1.65),
    this.mosi = const SerialSource.analog(TriggerSource.ch2, 1.65),
    this.miso = const SerialSource.analog(TriggerSource.ch3, 1.65),
    this.chipSelect = const SerialSource.analog(TriggerSource.ch4, 1.65),
    this.chipSelectType = SpiChipSelectType.cs,
    this.clockTimeoutSeconds,
    this.triggerOn = SpiTriggerOn.mosi,
    this.dataLength = 8,
    this.bitOrder = SerialBitOrder.msb,
    this.clockEdge = SpiClockEdge.rising,
    this.dataPattern,
  });

  final SerialSource clk;
  final SerialSource mosi;
  final SerialSource miso;
  final SerialSource chipSelect;
  final SpiChipSelectType chipSelectType;

  /// Clock timeout in seconds, used when [chipSelectType] is timeout.
  final double? clockTimeoutSeconds;

  final SpiTriggerOn triggerOn;
  final int dataLength;
  final SerialBitOrder bitOrder;
  final SpiClockEdge clockEdge;

  /// Per-bit pattern such as `101X`; `TRSPI:DATA` has no query form.
  final String? dataPattern;

  @override
  SerialBus get bus => SerialBus.spi;

  @override
  List<SerialSource> get sources => <SerialSource>[clk, mosi, miso, chipSelect];

  @override
  String get summaryLabel => 'SPI · ${triggerOn.label} · $dataLength bit';

  SpiTriggerConfig copyWith({
    SerialSource? clk,
    SerialSource? mosi,
    SerialSource? miso,
    SerialSource? chipSelect,
    SpiChipSelectType? chipSelectType,
    double? clockTimeoutSeconds,
    SpiTriggerOn? triggerOn,
    int? dataLength,
    SerialBitOrder? bitOrder,
    SpiClockEdge? clockEdge,
    String? dataPattern,
  }) => SpiTriggerConfig(
    clk: clk ?? this.clk,
    mosi: mosi ?? this.mosi,
    miso: miso ?? this.miso,
    chipSelect: chipSelect ?? this.chipSelect,
    chipSelectType: chipSelectType ?? this.chipSelectType,
    clockTimeoutSeconds: clockTimeoutSeconds ?? this.clockTimeoutSeconds,
    triggerOn: triggerOn ?? this.triggerOn,
    dataLength: dataLength ?? this.dataLength,
    bitOrder: bitOrder ?? this.bitOrder,
    clockEdge: clockEdge ?? this.clockEdge,
    dataPattern: dataPattern ?? this.dataPattern,
  );

  @override
  bool operator ==(Object other) =>
      other is SpiTriggerConfig &&
      other.clk == clk &&
      other.mosi == mosi &&
      other.miso == miso &&
      other.chipSelect == chipSelect &&
      other.chipSelectType == chipSelectType &&
      other.clockTimeoutSeconds == clockTimeoutSeconds &&
      other.triggerOn == triggerOn &&
      other.dataLength == dataLength &&
      other.bitOrder == bitOrder &&
      other.clockEdge == clockEdge &&
      other.dataPattern == dataPattern;

  @override
  int get hashCode => Object.hash(
    clk,
    mosi,
    miso,
    chipSelect,
    chipSelectType,
    clockTimeoutSeconds,
    triggerOn,
    dataLength,
    bitOrder,
    clockEdge,
    dataPattern,
  );
}

/// UART trigger settings.
class UartTriggerConfig extends SerialTriggerConfig {
  const UartTriggerConfig({
    this.rx = const SerialSource.analog(TriggerSource.ch1, 1.65),
    this.tx = const SerialSource.analog(TriggerSource.ch2, 1.65),
    this.triggerOn = UartTriggerOn.rx,
    this.condition = UartCondition.start,
    this.baudRate = 9600,
    this.dataLength = 8,
    this.parity = UartParity.none,
    this.idle = UartIdle.high,
    this.bitOrder = SerialBitOrder.lsb,
    this.stopBits = UartStopBits.one,
    this.data = 0,
    this.qualifier = SerialDataQualifier.equal,
  });

  final SerialSource rx;
  final SerialSource tx;
  final UartTriggerOn triggerOn;
  final UartCondition condition;

  /// Baud rate in bit/s; the instrument accepts 300 to 5,000,000.
  final int baudRate;

  final int dataLength;
  final UartParity parity;
  final UartIdle idle;
  final SerialBitOrder bitOrder;
  final UartStopBits stopBits;
  final int data;
  final SerialDataQualifier qualifier;

  @override
  SerialBus get bus => SerialBus.uart;

  @override
  List<SerialSource> get sources => <SerialSource>[rx, tx];

  @override
  String get summaryLabel =>
      'UART · ${triggerOn.label} · ${condition.label} · $baudRate';

  UartTriggerConfig copyWith({
    SerialSource? rx,
    SerialSource? tx,
    UartTriggerOn? triggerOn,
    UartCondition? condition,
    int? baudRate,
    int? dataLength,
    UartParity? parity,
    UartIdle? idle,
    SerialBitOrder? bitOrder,
    UartStopBits? stopBits,
    int? data,
    SerialDataQualifier? qualifier,
  }) => UartTriggerConfig(
    rx: rx ?? this.rx,
    tx: tx ?? this.tx,
    triggerOn: triggerOn ?? this.triggerOn,
    condition: condition ?? this.condition,
    baudRate: baudRate ?? this.baudRate,
    dataLength: dataLength ?? this.dataLength,
    parity: parity ?? this.parity,
    idle: idle ?? this.idle,
    bitOrder: bitOrder ?? this.bitOrder,
    stopBits: stopBits ?? this.stopBits,
    data: data ?? this.data,
    qualifier: qualifier ?? this.qualifier,
  );

  @override
  bool operator ==(Object other) =>
      other is UartTriggerConfig &&
      other.rx == rx &&
      other.tx == tx &&
      other.triggerOn == triggerOn &&
      other.condition == condition &&
      other.baudRate == baudRate &&
      other.dataLength == dataLength &&
      other.parity == parity &&
      other.idle == idle &&
      other.bitOrder == bitOrder &&
      other.stopBits == stopBits &&
      other.data == data &&
      other.qualifier == qualifier;

  @override
  int get hashCode => Object.hash(
    rx,
    tx,
    triggerOn,
    condition,
    baudRate,
    dataLength,
    parity,
    idle,
    bitOrder,
    stopBits,
    data,
    qualifier,
  );
}

/// CAN trigger settings.
class CanTriggerConfig extends SerialTriggerConfig {
  const CanTriggerConfig({
    this.canH = const SerialSource.analog(TriggerSource.ch1, 1.65),
    this.baudRate = 500000,
    this.condition = CanCondition.start,
    this.idLength = CanIdLength.bits11,
    this.id = 0,
    this.data = 0,
    this.data2 = 0,
  });

  final SerialSource canH;
  final int baudRate;
  final CanCondition condition;
  final CanIdLength idLength;
  final int id;
  final int data;
  final int data2;

  @override
  SerialBus get bus => SerialBus.can;

  @override
  List<SerialSource> get sources => <SerialSource>[canH];

  @override
  String get summaryLabel => 'CAN2.0 · ${condition.label} · $baudRate';

  CanTriggerConfig copyWith({
    SerialSource? canH,
    int? baudRate,
    CanCondition? condition,
    CanIdLength? idLength,
    int? id,
    int? data,
    int? data2,
  }) => CanTriggerConfig(
    canH: canH ?? this.canH,
    baudRate: baudRate ?? this.baudRate,
    condition: condition ?? this.condition,
    idLength: idLength ?? this.idLength,
    id: id ?? this.id,
    data: data ?? this.data,
    data2: data2 ?? this.data2,
  );

  @override
  bool operator ==(Object other) =>
      other is CanTriggerConfig &&
      other.canH == canH &&
      other.baudRate == baudRate &&
      other.condition == condition &&
      other.idLength == idLength &&
      other.id == id &&
      other.data == data &&
      other.data2 == data2;

  @override
  int get hashCode =>
      Object.hash(canH, baudRate, condition, idLength, id, data, data2);
}

/// LIN trigger settings.
class LinTriggerConfig extends SerialTriggerConfig {
  const LinTriggerConfig({
    this.source = const SerialSource.analog(TriggerSource.ch1, 1.65),
    this.baudRate = 19200,
    this.condition = LinCondition.breakFrame,
    this.id = 0,
    this.data = 0,
    this.data2 = 0,
  });

  final SerialSource source;
  final int baudRate;
  final LinCondition condition;
  final int id;
  final int data;
  final int data2;

  @override
  SerialBus get bus => SerialBus.lin;

  @override
  List<SerialSource> get sources => <SerialSource>[source];

  @override
  String get summaryLabel => 'LIN · ${condition.label} · $baudRate';

  LinTriggerConfig copyWith({
    SerialSource? source,
    int? baudRate,
    LinCondition? condition,
    int? id,
    int? data,
    int? data2,
  }) => LinTriggerConfig(
    source: source ?? this.source,
    baudRate: baudRate ?? this.baudRate,
    condition: condition ?? this.condition,
    id: id ?? this.id,
    data: data ?? this.data,
    data2: data2 ?? this.data2,
  );

  @override
  bool operator ==(Object other) =>
      other is LinTriggerConfig &&
      other.source == source &&
      other.baudRate == baudRate &&
      other.condition == condition &&
      other.id == id &&
      other.data == data &&
      other.data2 == data2;

  @override
  int get hashCode => Object.hash(source, baudRate, condition, id, data, data2);
}

/// Volts-per-division scale of one analog channel.
class TriggerLevelBounds {
  const TriggerLevelBounds({
    required this.minVolts,
    required this.maxVolts,
    this.initialVolts = 0,
  });

  /// Creates bounds from a channel offset and volts-per-division.
  ///
  /// The instrument allows ±4.5 divisions around the channel position.
  factory TriggerLevelBounds.forChannel({
    required double? offsetVolts,
    required double? voltsPerDiv,
    required double levelVolts,
  }) {
    if (offsetVolts == null || voltsPerDiv == null || voltsPerDiv <= 0) {
      return TriggerLevelBounds(
        minVolts: -10,
        maxVolts: 10,
        initialVolts: levelVolts.clamp(-10, 10).toDouble(),
      );
    }
    final double span = voltsPerDiv * 4.5;
    return TriggerLevelBounds(
      minVolts: offsetVolts - span,
      maxVolts: offsetVolts + span,
      initialVolts: levelVolts.clamp(offsetVolts - span, offsetVolts + span),
    );
  }

  final double minVolts;
  final double maxVolts;

  /// Level to start the dialog with when the current level is out of range.
  final double initialVolts;

  bool contains(double volts) => volts >= minVolts && volts <= maxVolts;
}

/// One validation problem, with the field it belongs to.
class TriggerValidationError {
  const TriggerValidationError(this.field, this.message);

  final String field;
  final String message;

  @override
  String toString() => '$field: $message';
}

/// Full trigger configuration edited by the setup panel.
///
/// Advanced fields that do not apply to [type] are retained, so switching the
/// type back and forth does not lose the user's settings.
class TriggerConfig {
  const TriggerConfig({
    this.type = TriggerType.edge,
    this.source = TriggerSource.ch1,
    this.mode = TriggerMode.auto,
    this.coupling = TriggerCoupling.dc,
    this.slope = TriggerSlope.rising,
    this.levelVolts = 0,
    this.holdoffSeconds,
    this.pattern = _defaultPattern,
    this.patternLogic = PatternLogic.and,
    this.serial = const I2cTriggerConfig(),
  });

  /// All channels don't care; the instrument never triggers on this pattern.
  static const List<PatternEntry> _defaultPattern = <PatternEntry>[
    PatternEntry(PatternChannel.ch1, PatternState.dontCare),
    PatternEntry(PatternChannel.ch2, PatternState.dontCare),
    PatternEntry(PatternChannel.ch3, PatternState.dontCare),
    PatternEntry(PatternChannel.ch4, PatternState.dontCare),
    PatternEntry(PatternChannel.d0, PatternState.dontCare),
    PatternEntry(PatternChannel.d1, PatternState.dontCare),
    PatternEntry(PatternChannel.d2, PatternState.dontCare),
    PatternEntry(PatternChannel.d3, PatternState.dontCare),
    PatternEntry(PatternChannel.d4, PatternState.dontCare),
    PatternEntry(PatternChannel.d5, PatternState.dontCare),
    PatternEntry(PatternChannel.d6, PatternState.dontCare),
    PatternEntry(PatternChannel.d7, PatternState.dontCare),
    PatternEntry(PatternChannel.d8, PatternState.dontCare),
    PatternEntry(PatternChannel.d9, PatternState.dontCare),
    PatternEntry(PatternChannel.d10, PatternState.dontCare),
    PatternEntry(PatternChannel.d11, PatternState.dontCare),
    PatternEntry(PatternChannel.d12, PatternState.dontCare),
    PatternEntry(PatternChannel.d13, PatternState.dontCare),
    PatternEntry(PatternChannel.d14, PatternState.dontCare),
    PatternEntry(PatternChannel.d15, PatternState.dontCare),
  ];

  final TriggerType type;
  final TriggerSource source;
  final TriggerMode mode;
  final TriggerCoupling coupling;
  final TriggerSlope slope;
  final double levelVolts;

  /// Hold-off in seconds; null means hold-off is off.
  final double? holdoffSeconds;

  final List<PatternEntry> pattern;
  final PatternLogic patternLogic;
  final SerialTriggerConfig serial;

  /// Factory defaults of the instrument.
  static const TriggerConfig defaults = TriggerConfig();

  bool get holdoffEnabled => holdoffSeconds != null;

  /// Lowest and highest hold-off the instrument accepts for [type].
  (double, double) get holdoffRange =>
      type == TriggerType.edge ? (80e-9, 1.5) : (2e-9, 4.2);

  /// One-line state summary for the digital side panel.
  String get summaryLabel {
    switch (type) {
      case TriggerType.edge:
        final String level = formatVoltsLabel(levelVolts);
        final String hold = holdoffSeconds == null
            ? ''
            : ' · HOLD ${formatHoldoffLabel(holdoffSeconds!)}';
        return 'Edge · ${source.label} · ${slope.label} · $level$hold';
      case TriggerType.pattern:
        final String active = pattern
            .where((entry) => entry.state != PatternState.dontCare)
            .map((entry) => '${entry.channel.label} ${entry.state.scpiToken}')
            .join(', ');
        return active.isEmpty
            ? 'Pattern · ${patternLogic.label} · none'
            : 'Pattern · ${patternLogic.label} · $active';
      case TriggerType.serial:
        return 'Serial · ${serial.summaryLabel}';
    }
  }

  TriggerConfig copyWith({
    TriggerType? type,
    TriggerSource? source,
    TriggerMode? mode,
    TriggerCoupling? coupling,
    TriggerSlope? slope,
    double? levelVolts,
    double? holdoffSeconds,
    bool clearHoldoff = false,
    List<PatternEntry>? pattern,
    PatternLogic? patternLogic,
    SerialTriggerConfig? serial,
  }) => TriggerConfig(
    type: type ?? this.type,
    source: source ?? this.source,
    mode: mode ?? this.mode,
    coupling: coupling ?? this.coupling,
    slope: slope ?? this.slope,
    levelVolts: levelVolts ?? this.levelVolts,
    holdoffSeconds: clearHoldoff
        ? null
        : (holdoffSeconds ?? this.holdoffSeconds),
    pattern: pattern ?? this.pattern,
    patternLogic: patternLogic ?? this.patternLogic,
    serial: serial ?? this.serial,
  );

  /// Current state of [channel].
  PatternState stateFor(PatternChannel channel) {
    for (final entry in pattern) {
      if (entry.channel == channel) return entry.state;
    }
    return PatternState.dontCare;
  }

  /// Whether any digital channel takes part in the pattern.
  bool get hasDigitalPattern => PatternChannel.digital.any(
    (channel) => stateFor(channel) != PatternState.dontCare,
  );

  /// Replaces the state of one pattern channel.
  ///
  /// The list is normalised to every [PatternChannel] in declaration order, so
  /// a configuration read from a four-pair reply gains the digital channels as
  /// don't-care instead of losing them.
  TriggerConfig withPatternState(PatternChannel channel, PatternState state) {
    final List<PatternEntry> updated = <PatternEntry>[
      for (final candidate in PatternChannel.values)
        PatternEntry(
          candidate,
          candidate == channel ? state : stateFor(candidate),
        ),
    ];
    return copyWith(pattern: updated);
  }

  /// Restricts the configuration to the channels of the connected instrument.
  ///
  /// Two-channel instruments have CH1 and CH2 only and no digital lines, so
  /// trigger sources, pattern entries and serial sources outside that set are
  /// moved to an available analog channel. A four-channel instrument keeps
  /// every channel; [digitalChannelsAvailable] controls only the D0–D15 lines.
  TriggerConfig restrictToChannels({
    required int analogChannelCount,
    required bool digitalChannelsAvailable,
  }) {
    final int analogCount = analogChannelCount < 1
        ? 1
        : (analogChannelCount > PatternChannel.analog.length
              ? PatternChannel.analog.length
              : analogChannelCount);
    final List<TriggerSource> analogSources = TriggerSource.channels
        .take(analogCount)
        .toList(growable: false);
    TriggerSource fallback(int index) =>
        analogSources[index % analogSources.length];

    TriggerSource restrictSource(TriggerSource source, int index) {
      if (source.isDigital) {
        return digitalChannelsAvailable ? source : fallback(index);
      }
      if (source.isAnalogChannel && !analogSources.contains(source)) {
        return fallback(index);
      }
      return source;
    }

    SerialSource restrictSerialSource(SerialSource source, int index) {
      final bool valid = source.isDigital
          ? digitalChannelsAvailable
          : source.analog != null && analogSources.contains(source.analog);
      if (valid) return source;
      return SerialSource.analog(
        fallback(index),
        source.thresholdVolts ?? 1.65,
      );
    }

    final List<PatternEntry> pattern = <PatternEntry>[
      for (final channel in PatternChannel.analog.take(analogCount))
        PatternEntry(channel, stateFor(channel)),
      if (digitalChannelsAvailable)
        for (final channel in PatternChannel.digital)
          PatternEntry(channel, stateFor(channel)),
    ];

    final SerialTriggerConfig serial = switch (this.serial) {
      final I2cTriggerConfig config => config.copyWith(
        scl: restrictSerialSource(config.scl, 0),
        sda: restrictSerialSource(config.sda, 1),
      ),
      final SpiTriggerConfig config => config.copyWith(
        clk: restrictSerialSource(config.clk, 0),
        mosi: restrictSerialSource(config.mosi, 1),
        miso: restrictSerialSource(config.miso, 0),
        chipSelect: restrictSerialSource(config.chipSelect, 1),
      ),
      final UartTriggerConfig config => config.copyWith(
        rx: restrictSerialSource(config.rx, 0),
        tx: restrictSerialSource(config.tx, 1),
      ),
      final CanTriggerConfig config => config.copyWith(
        canH: restrictSerialSource(config.canH, 0),
      ),
      final LinTriggerConfig config => config.copyWith(
        source: restrictSerialSource(config.source, 0),
      ),
    };

    return copyWith(
      source: restrictSource(source, 0),
      pattern: pattern,
      serial: serial,
    );
  }

  /// Validates the configuration.
  ///
  /// [levelBounds] and [thresholdBounds] come from the channel scales; when
  /// they are missing only the documented absolute ranges are checked.
  List<TriggerValidationError> validate({
    TriggerLevelBounds? levelBounds,
    TriggerLevelBounds? thresholdBounds,
  }) {
    final List<TriggerValidationError> errors = <TriggerValidationError>[];

    // `source` is the edge trigger's source. Pattern and serial triggers use
    // their own channels (pattern states, serial sources), so its value is
    // irrelevant for them — including a digital line, which a pattern trigger
    // can use like an analog channel.

    if (levelBounds != null && !levelBounds.contains(levelVolts)) {
      errors.add(
        TriggerValidationError(
          'level',
          'Trigger level must be between '
              '${formatVoltsLabel(levelBounds.minVolts)} and '
              '${formatVoltsLabel(levelBounds.maxVolts)}.',
        ),
      );
    }

    final double? holdoff = holdoffSeconds;
    if (holdoff != null) {
      final (double min, double max) = holdoffRange;
      if (holdoff < min || holdoff > max) {
        errors.add(
          TriggerValidationError(
            'holdoff',
            'Hold-off must be between '
                '${formatHoldoffLabel(min)} and ${formatHoldoffLabel(max)}.',
          ),
        );
      }
    }

    switch (type) {
      case TriggerType.edge:
        if (slope == TriggerSlope.either && !source.isAnalogChannel) {
          errors.add(
            const TriggerValidationError(
              'slope',
              'The window slope needs an analog channel source.',
            ),
          );
        }
      case TriggerType.pattern:
        if (pattern.every((entry) => entry.state == PatternState.dontCare)) {
          errors.add(
            const TriggerValidationError(
              'pattern',
              'At least one channel must be low or high; '
                  "an all-don't-care pattern never triggers.",
            ),
          );
        }
      case TriggerType.serial:
        errors.addAll(_validateSerial(thresholdBounds: thresholdBounds));
    }

    return errors;
  }

  List<TriggerValidationError> _validateSerial({
    TriggerLevelBounds? thresholdBounds,
  }) {
    final List<TriggerValidationError> errors = <TriggerValidationError>[];

    void checkSource(String field, SerialSource source) {
      final double? threshold = source.thresholdVolts;
      if (!source.isDigital && threshold == null) {
        errors.add(
          TriggerValidationError(
            field,
            'An analog serial source needs a threshold.',
          ),
        );
      }
      if (source.isDigital && threshold != null) {
        errors.add(
          TriggerValidationError(
            field,
            'A digital serial source has no threshold.',
          ),
        );
      }
      if (!source.isDigital &&
          thresholdBounds != null &&
          threshold != null &&
          !thresholdBounds.contains(threshold)) {
        errors.add(
          TriggerValidationError(
            field,
            'Threshold must be between '
            '${formatVoltsLabel(thresholdBounds.minVolts)} and '
            '${formatVoltsLabel(thresholdBounds.maxVolts)}.',
          ),
        );
      }
      final int? digital = source.digitalChannel;
      if (digital != null && (digital < 0 || digital > 15)) {
        errors.add(
          TriggerValidationError(field, 'Digital channel must be D0–D15.'),
        );
      }
    }

    switch (serial) {
      case final I2cTriggerConfig i2c:
        checkSource('serial.scl', i2c.scl);
        checkSource('serial.sda', i2c.sda);
        if (i2c.dataLength < 1 || i2c.dataLength > 12) {
          errors.add(
            const TriggerValidationError(
              'serial.dataLength',
              'I2C data length must be 1 to 12 bytes.',
            ),
          );
        }
        final int maxAddress = i2c.addressLength == I2cAddressLength.bits7
            ? 127
            : 1023;
        if ((i2c.condition == I2cCondition.address7 ||
                i2c.condition == I2cCondition.address10) &&
            (i2c.address < 0 || i2c.address > maxAddress)) {
          errors.add(
            TriggerValidationError(
              'serial.address',
              'I2C address must be 0 to $maxAddress for '
                  '${i2c.addressLength.label}.',
            ),
          );
        }
      case final SpiTriggerConfig spi:
        checkSource('serial.clk', spi.clk);
        checkSource('serial.mosi', spi.mosi);
        checkSource('serial.miso', spi.miso);
        checkSource('serial.cs', spi.chipSelect);
        if (spi.dataLength < 4 || spi.dataLength > 96) {
          errors.add(
            const TriggerValidationError(
              'serial.dataLength',
              'SPI data length must be 4 to 96 bits.',
            ),
          );
        }
        final double? timeout = spi.clockTimeoutSeconds;
        if (spi.chipSelectType == SpiChipSelectType.timeout &&
            (timeout == null || timeout < 100e-9 || timeout > 5e-3)) {
          errors.add(
            const TriggerValidationError(
              'serial.clockTimeout',
              'SPI clock timeout must be 100 ns to 5 ms.',
            ),
          );
        }
      case final UartTriggerConfig uart:
        checkSource('serial.rx', uart.rx);
        checkSource('serial.tx', uart.tx);
        if (uart.baudRate < 300 || uart.baudRate > 5000000) {
          errors.add(
            const TriggerValidationError(
              'serial.baudRate',
              'UART baud rate must be 300 to 5,000,000.',
            ),
          );
        }
        if (uart.dataLength < 5 || uart.dataLength > 8) {
          errors.add(
            const TriggerValidationError(
              'serial.dataLength',
              'UART data length must be 5 to 8 bits.',
            ),
          );
        }
      case final CanTriggerConfig can:
        checkSource('serial.canH', can.canH);
        if (can.baudRate < 5000 || can.baudRate > 1000000) {
          errors.add(
            const TriggerValidationError(
              'serial.baudRate',
              'CAN2.0 baud rate must be 5,000 to 1,000,000.',
            ),
          );
        }
        final int maxId = can.idLength == CanIdLength.bits11
            ? 0x7FF
            : 0x1FFFFFFF;
        if ((can.condition == CanCondition.id ||
                can.condition == CanCondition.idAndData) &&
            (can.id < 0 || can.id > maxId)) {
          errors.add(
            TriggerValidationError(
              'serial.id',
              'CAN2.0 ID must be 0 to $maxId for ${can.idLength.label}.',
            ),
          );
        }
      case final LinTriggerConfig lin:
        checkSource('serial.source', lin.source);
        if (lin.baudRate < 300 || lin.baudRate > 20000) {
          errors.add(
            const TriggerValidationError(
              'serial.baudRate',
              'LIN baud rate must be 300 to 20,000.',
            ),
          );
        }
        if ((lin.condition == LinCondition.id ||
                lin.condition == LinCondition.idAndData) &&
            (lin.id < 0 || lin.id > 64)) {
          errors.add(
            const TriggerValidationError(
              'serial.id',
              'LIN ID must be 0 to 64.',
            ),
          );
        }
    }

    // Analog and digital sources cannot be mixed within one serial trigger.
    final List<SerialSource> busSources = serial.sources;
    if (busSources.any((source) => source.isDigital) &&
        busSources.any((source) => !source.isDigital)) {
      errors.add(
        const TriggerValidationError(
          'serial.sources',
          'Analog and digital sources cannot be mixed within one serial '
              'trigger.',
        ),
      );
    }

    return errors;
  }

  @override
  bool operator ==(Object other) =>
      other is TriggerConfig &&
      other.type == type &&
      other.source == source &&
      other.mode == mode &&
      other.coupling == coupling &&
      other.slope == slope &&
      other.levelVolts == levelVolts &&
      other.holdoffSeconds == holdoffSeconds &&
      _samePattern(other.pattern, pattern) &&
      other.patternLogic == patternLogic &&
      other.serial == serial;

  @override
  int get hashCode => Object.hash(
    type,
    source,
    mode,
    coupling,
    slope,
    levelVolts,
    holdoffSeconds,
    Object.hashAll(pattern),
    patternLogic,
    serial,
  );

  static bool _samePattern(List<PatternEntry> a, List<PatternEntry> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}

/// One trigger read from the instrument.
class TriggerSnapshot {
  const TriggerSnapshot({
    required this.config,
    required this.activeTypeToken,
    this.warnings = const <String>[],
    this.reportedPatternChannels = const <PatternChannel>{},
    this.rawPatternResponse = '',
  });

  final TriggerConfig config;

  /// Type token exactly as the instrument reported it in `TRSE?`.
  final String activeTypeToken;

  /// Non-fatal problems collected while reading.
  final List<String> warnings;

  /// Pattern channels the `TRPA?` reply actually contained.
  ///
  /// The firmware may accept digital pattern states and still report only the
  /// four analog pairs, so an empty digital part here does not mean the
  /// pattern is all don't-care.
  final Set<PatternChannel> reportedPatternChannels;

  /// Raw `TRPA?` reply, kept for diagnostics.
  final String rawPatternResponse;

  /// Whether the reply reported any digital pattern state.
  bool get patternDigitalReported =>
      reportedPatternChannels.any((channel) => channel.isDigital);

  /// Trigger types the panel can edit.
  ///
  /// The firmware reports the pattern trigger as `PA` in `TRSE?`, while the
  /// set command accepts the long `PATTERN` token.
  static const Set<String> editableTypeTokens = <String>{
    'EDGE',
    'PA',
    'PATTERN',
    'SERIAL',
  };

  /// Whether [activeTypeToken] is one the panel can represent.
  bool get isEditable => editableTypeTokens.contains(activeTypeToken);

  /// Type name for the read-only banner, e.g. `SLEW`.
  String get activeTypeLabel =>
      activeTypeToken.isEmpty ? 'unknown' : activeTypeToken;
}

/// Formats volts for labels, e.g. `1.50 V` or `250.0 mV`.
String formatVoltsLabel(double volts) {
  final double magnitude = volts.abs();
  if (magnitude >= 1) return '${volts.toStringAsFixed(2)} V';
  if (magnitude >= 1e-3) return '${(volts * 1e3).toStringAsFixed(1)} mV';
  return '${(volts * 1e6).toStringAsFixed(0)} µV';
}

/// Formats a time for labels, e.g. `1.4 µs` or `250.0 ms`.
String formatHoldoffLabel(double seconds) {
  final double magnitude = seconds.abs();
  if (magnitude >= 1) return '${seconds.toStringAsFixed(2)} s';
  if (magnitude >= 1e-3) return '${(seconds * 1e3).toStringAsFixed(1)} ms';
  if (magnitude >= 1e-6) return '${(seconds * 1e6).toStringAsFixed(1)} µs';
  return '${(seconds * 1e9).toStringAsFixed(0)} ns';
}
