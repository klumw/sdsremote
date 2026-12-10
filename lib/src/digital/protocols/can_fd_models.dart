import 'package:flutter/foundation.dart';

import 'protocol_models.dart';

/// Input mode of the CAN FD decoder.
enum CanFdInputMode {
  auto('Auto'),
  singleEnded('Single ended'),
  differential('Differential');

  const CanFdInputMode(this.label);

  /// Short display name used by the control panel and the report.
  final String label;

  /// Reads the `inputMode` setting; unknown values fall back to auto.
  static CanFdInputMode fromSetting(Object? value) {
    final String name = value?.toString().toLowerCase() ?? '';
    for (final mode in values) {
      if (mode.name.toLowerCase() == name) return mode;
    }
    return CanFdInputMode.auto;
  }
}

/// How the bit thresholds are chosen.
enum CanFdThresholdMode {
  automatic('Automatic'),
  manual('Manual');

  const CanFdThresholdMode(this.label);

  /// Short display name used by the control panel.
  final String label;

  /// Reads the `thresholdMode` setting; unknown values fall back to automatic.
  static CanFdThresholdMode fromSetting(Object? value) {
    return value?.toString().toLowerCase() == CanFdThresholdMode.manual.name
        ? CanFdThresholdMode.manual
        : CanFdThresholdMode.automatic;
  }
}

/// Polarity of the dominant level on the measured wire.
enum CanFdPolarity {
  auto('Auto'),
  dominantHigh('Dominant high'),
  dominantLow('Dominant low');

  const CanFdPolarity(this.label);

  /// Short display name used by the control panel.
  final String label;

  /// Reads the `polarity` setting; unknown values fall back to auto.
  static CanFdPolarity fromSetting(Object? value) {
    switch (value?.toString().toLowerCase()) {
      case 'dominanthigh':
      case 'high':
        return CanFdPolarity.dominantHigh;
      case 'dominantlow':
      case 'low':
        return CanFdPolarity.dominantLow;
      default:
        return CanFdPolarity.auto;
    }
  }
}

/// Unit of the configured CAN_L deskew.
enum CanFdDeskewUnit {
  samples('Samples'),
  nanoseconds('ns');

  const CanFdDeskewUnit(this.label);

  /// Short display name used by the control panel.
  final String label;

  /// Reads the `deskewUnit` setting; unknown values fall back to samples.
  static CanFdDeskewUnit fromSetting(Object? value) {
    return value?.toString().toLowerCase() == CanFdDeskewUnit.nanoseconds.name
        ? CanFdDeskewUnit.nanoseconds
        : CanFdDeskewUnit.samples;
  }
}

/// CRC convention of the decoded FD frames.
enum CanFdCrcStandard {
  iso('ISO 11898-1:2015'),
  bosch2012('Bosch 2012 (experimental)');

  const CanFdCrcStandard(this.label);

  /// Display name used by the control panel and the report.
  final String label;

  /// Reads the `crcStandard` setting; unknown values fall back to ISO.
  static CanFdCrcStandard fromSetting(Object? value) {
    return value?.toString().toLowerCase() == CanFdCrcStandard.bosch2012.name
        ? CanFdCrcStandard.bosch2012
        : CanFdCrcStandard.iso;
  }
}

/// Frame format of one decoded item.
enum CanFdFormat {
  classic('Classic'),
  fd('FD');

  const CanFdFormat(this.label);

  /// Short display name used by the report.
  final String label;
}

/// Timing domain a field belongs to.
enum CanFdTimingDomain {
  nominal('nominal'),
  data('data'),
  mixed('mixed');

  const CanFdTimingDomain(this.label);

  /// Short display name used by the report and the export.
  final String label;
}

/// Fields the decoder can annotate with a time range.
enum CanFdField {
  sof('SOF'),
  identifier('ID'),
  rrsRtr('RRS'),
  ide('IDE'),
  fdf('FDF'),
  reserved('res'),
  brs('BRS'),
  esi('ESI'),
  dlc('DLC'),
  data('Data'),
  stuffCount('Stuff count'),
  fixedStuff('Fixed stuff'),
  crcSequence('CRC'),
  crcDelimiter('CRC delimiter'),
  ackSlot('ACK'),
  ackDelimiter('ACK delimiter'),
  eof('EOF'),
  ifs('IFS');

  const CanFdField(this.label);

  /// Short display name used by the painter and the report.
  final String label;
}

/// Errors the decoder can report for one frame.
enum CanFdErrorKind {
  stuff('Stuff error'),
  form('Form error'),
  crc('CRC error'),
  stuffCount('Stuff count error'),
  stuffCountParity('Stuff count parity error'),
  incompleteStart('Record starts mid-frame'),
  incompleteEnd('Record ends mid-frame'),
  insufficientSampling('Insufficient samples per bit');

  const CanFdErrorKind(this.label);

  /// Short display name used by the report and the export.
  final String label;
}

/// One annotated field of a decoded frame.
@immutable
class CanFdFieldRange {
  const CanFdFieldRange({
    required this.field,
    required this.startSeconds,
    required this.endSeconds,
    required this.startBit,
    required this.bitCount,
    required this.timingDomain,
  });

  /// Field this range belongs to.
  final CanFdField field;

  /// Start of the field in seconds, relative to the acquisition trigger.
  final double startSeconds;

  /// End of the field in seconds, relative to the acquisition trigger.
  final double endSeconds;

  /// First physical bit of the field within the frame (SOF is bit 0).
  final int startBit;

  /// Number of physical bits in the field.
  final int bitCount;

  /// Timing domain of the field.
  final CanFdTimingDomain timingDomain;

  /// JSON-safe metadata representation used by the UI.
  Map<String, Object?> toMap() => <String, Object?>{
    'name': field.name,
    'startSeconds': startSeconds,
    'endSeconds': endSeconds,
    'startBit': startBit,
    'bitCount': bitCount,
    'timingDomain': timingDomain.name,
  };
}

/// Decoder settings of one CAN FD assignment.
///
/// All values are centrally configurable through [ProtocolAssignment.settings];
/// the constructor defaults are the values used when a key is absent. Invalid
/// persisted values are clamped instead of throwing, so an old or corrupted
/// preference file can never break the decode.
@immutable
class CanFdDecoderSettings {
  const CanFdDecoderSettings({
    this.inputMode = CanFdInputMode.auto,
    this.nominalBitRate = 500000,
    this.dataBitRate = 2000000,
    this.nominalSamplePointPercent = 80,
    this.dataSamplePointPercent = 75,
    this.thresholdMode = CanFdThresholdMode.automatic,
    this.singleEndedThresholdVolts,
    this.differentialThresholdVolts,
    this.singleEndedHysteresisPercent = 12.5,
    this.differentialHysteresisPercent = 20,
    this.polarity = CanFdPolarity.auto,
    this.deskew = 0,
    this.deskewUnit = CanFdDeskewUnit.samples,
    this.interpolateDeskew = true,
    this.swapDifferentialLines = false,
    this.minIdleBits = 11,
    this.isoFd = true,
    this.crcIncludeStuffBits = true,
    this.crcIncludeStuffCount = true,
    this.markIncompleteFrames = true,
    this.maxFrames = 100000,
    this.ackTolerancePercent = 5,
    this.commonModeNominalVolts = 2.5,
    this.commonModeToleranceVolts = 1,
    this.glitchFilterFraction = 0.2,
  });

  /// Reads the settings from [assignment], clamping invalid values.
  factory CanFdDecoderSettings.fromAssignment(ProtocolAssignment assignment) {
    final Map<String, Object?> s = assignment.settings;
    return CanFdDecoderSettings(
      inputMode: CanFdInputMode.fromSetting(s['inputMode']),
      nominalBitRate: _readInt(
        s['nominalBitRate'],
        500000,
        min: 10000,
        max: 1000000,
      ),
      dataBitRate: _readInt(
        s['dataBitRate'],
        2000000,
        min: 10000,
        max: 10000000,
      ),
      nominalSamplePointPercent: _readDouble(
        s['nominalSamplePointPercent'],
        80,
        min: 50,
        max: 95,
      ),
      dataSamplePointPercent: _readDouble(
        s['dataSamplePointPercent'],
        75,
        min: 50,
        max: 95,
      ),
      thresholdMode: CanFdThresholdMode.fromSetting(s['thresholdMode']),
      singleEndedThresholdVolts: _readNullableDouble(
        s['singleEndedThresholdVolts'],
        min: -20,
        max: 20,
      ),
      differentialThresholdVolts: _readNullableDouble(
        s['differentialThresholdVolts'],
        min: -20,
        max: 20,
      ),
      singleEndedHysteresisPercent: _readDouble(
        s['singleEndedHysteresisPercent'],
        12.5,
        min: 5,
        max: 50,
      ),
      differentialHysteresisPercent: _readDouble(
        s['differentialHysteresisPercent'],
        20,
        min: 5,
        max: 50,
      ),
      polarity: CanFdPolarity.fromSetting(s['polarity']),
      deskew: _readDouble(s['deskew'], 0, min: -1000, max: 1000),
      deskewUnit: CanFdDeskewUnit.fromSetting(s['deskewUnit']),
      interpolateDeskew: _readBool(s['interpolateDeskew'], true),
      swapDifferentialLines: _readBool(s['swapDifferentialLines'], false),
      minIdleBits: _readInt(s['minIdleBits'], 11, min: 7, max: 64),
      isoFd: _readCrcStandard(s['crcStandard']) == CanFdCrcStandard.iso,
      crcIncludeStuffBits: _readBool(s['crcIncludeStuffBits'], true),
      crcIncludeStuffCount: _readBool(s['crcIncludeStuffCount'], true),
      markIncompleteFrames: _readBool(s['markIncompleteFrames'], true),
      maxFrames: _readInt(s['maxFrames'], 100000, min: 1, max: 1000000),
      ackTolerancePercent: _readDouble(
        s['ackTolerancePercent'],
        5,
        min: 0,
        max: 25,
      ),
      commonModeNominalVolts: _readDouble(
        s['commonModeNominalVolts'],
        2.5,
        min: -20,
        max: 20,
      ),
      commonModeToleranceVolts: _readDouble(
        s['commonModeToleranceVolts'],
        1,
        min: 0,
        max: 20,
      ),
      glitchFilterFraction: _readDouble(
        s['glitchFilterFraction'],
        0.2,
        min: 0,
        max: 0.5,
      ),
    );
  }

  /// Automatic, single-ended or differential input.
  final CanFdInputMode inputMode;

  /// Nominal (arbitration) bit rate in bit/s.
  final int nominalBitRate;

  /// Data-phase bit rate in bit/s.
  final int dataBitRate;

  /// Sample point of the nominal bit rate in percent (50-95).
  final double nominalSamplePointPercent;

  /// Sample point of the data bit rate in percent (50-95).
  final double dataSamplePointPercent;

  /// Automatic or manual thresholds.
  final CanFdThresholdMode thresholdMode;

  /// Manual single-ended threshold in volts; `null` means automatic.
  final double? singleEndedThresholdVolts;

  /// Manual differential threshold in volts; `null` means automatic.
  final double? differentialThresholdVolts;

  /// Hysteresis band of a single-ended signal in percent of the hub.
  final double singleEndedHysteresisPercent;

  /// Hysteresis band of a differential signal in percent of the hub.
  final double differentialHysteresisPercent;

  /// Polarity of the dominant level.
  final CanFdPolarity polarity;

  /// CAN_L deskew; interpreted according to [deskewUnit].
  final double deskew;

  /// Unit of [deskew].
  final CanFdDeskewUnit deskewUnit;

  /// Whether the deskew is applied with linear interpolation.
  final bool interpolateDeskew;

  /// Forces an H/L swap in differential mode.
  final bool swapDifferentialLines;

  /// Recessive bits required before a frame may start.
  final int minIdleBits;

  /// ISO 11898-1:2015 CRC convention (false = Bosch 2012, experimental).
  final bool isoFd;

  /// Include dynamic stuff bits in the FD CRC input (ISO default).
  final bool crcIncludeStuffBits;

  /// Include the stuff-count field in the FD CRC input (ISO default).
  final bool crcIncludeStuffCount;

  /// Emit a marked item for frames cut by the record boundary.
  final bool markIncompleteFrames;

  /// Upper bound of decoded frames per record.
  final int maxFrames;

  /// ACK-slot search window in percent of one nominal bit.
  final double ackTolerancePercent;

  /// Expected common-mode level of a differential pair in volts.
  final double commonModeNominalVolts;

  /// Allowed common-mode deviation in volts.
  final double commonModeToleranceVolts;

  /// Pulses shorter than this fraction of the shortest bit time are removed.
  final double glitchFilterFraction;

  /// Sample point of the nominal phase as a fraction (0.5-0.95).
  double get nominalSamplePoint => nominalSamplePointPercent / 100;

  /// Sample point of the data phase as a fraction (0.5-0.95).
  double get dataSamplePoint => dataSamplePointPercent / 100;

  /// Settings map persisted in [ProtocolAssignment.settings].
  Map<String, Object?> toMap() => <String, Object?>{
    'inputMode': inputMode.name,
    'nominalBitRate': nominalBitRate,
    'dataBitRate': dataBitRate,
    'nominalSamplePointPercent': nominalSamplePointPercent,
    'dataSamplePointPercent': dataSamplePointPercent,
    'thresholdMode': thresholdMode.name,
    if (singleEndedThresholdVolts != null)
      'singleEndedThresholdVolts': singleEndedThresholdVolts,
    if (differentialThresholdVolts != null)
      'differentialThresholdVolts': differentialThresholdVolts,
    'singleEndedHysteresisPercent': singleEndedHysteresisPercent,
    'differentialHysteresisPercent': differentialHysteresisPercent,
    'polarity': polarity.name,
    'deskew': deskew,
    'deskewUnit': deskewUnit.name,
    'interpolateDeskew': interpolateDeskew,
    'swapDifferentialLines': swapDifferentialLines,
    'minIdleBits': minIdleBits,
    'crcStandard': isoFd
        ? CanFdCrcStandard.iso.name
        : CanFdCrcStandard.bosch2012.name,
    'crcIncludeStuffBits': crcIncludeStuffBits,
    'crcIncludeStuffCount': crcIncludeStuffCount,
    'markIncompleteFrames': markIncompleteFrames,
    'maxFrames': maxFrames,
    'ackTolerancePercent': ackTolerancePercent,
    'commonModeNominalVolts': commonModeNominalVolts,
    'commonModeToleranceVolts': commonModeToleranceVolts,
    'glitchFilterFraction': glitchFilterFraction,
  };

  /// Returns a copy with selected values replaced.
  CanFdDecoderSettings copyWith({
    CanFdInputMode? inputMode,
    int? nominalBitRate,
    int? dataBitRate,
    double? nominalSamplePointPercent,
    double? dataSamplePointPercent,
    CanFdThresholdMode? thresholdMode,
    double? singleEndedThresholdVolts,
    double? differentialThresholdVolts,
    double? singleEndedHysteresisPercent,
    double? differentialHysteresisPercent,
    CanFdPolarity? polarity,
    double? deskew,
    CanFdDeskewUnit? deskewUnit,
    bool? interpolateDeskew,
    bool? swapDifferentialLines,
    int? minIdleBits,
    bool? isoFd,
    bool? crcIncludeStuffBits,
    bool? crcIncludeStuffCount,
    bool? markIncompleteFrames,
    int? maxFrames,
    double? ackTolerancePercent,
    double? commonModeNominalVolts,
    double? commonModeToleranceVolts,
    double? glitchFilterFraction,
  }) => CanFdDecoderSettings(
    inputMode: inputMode ?? this.inputMode,
    nominalBitRate: nominalBitRate ?? this.nominalBitRate,
    dataBitRate: dataBitRate ?? this.dataBitRate,
    nominalSamplePointPercent:
        nominalSamplePointPercent ?? this.nominalSamplePointPercent,
    dataSamplePointPercent:
        dataSamplePointPercent ?? this.dataSamplePointPercent,
    thresholdMode: thresholdMode ?? this.thresholdMode,
    singleEndedThresholdVolts:
        singleEndedThresholdVolts ?? this.singleEndedThresholdVolts,
    differentialThresholdVolts:
        differentialThresholdVolts ?? this.differentialThresholdVolts,
    singleEndedHysteresisPercent:
        singleEndedHysteresisPercent ?? this.singleEndedHysteresisPercent,
    differentialHysteresisPercent:
        differentialHysteresisPercent ?? this.differentialHysteresisPercent,
    polarity: polarity ?? this.polarity,
    deskew: deskew ?? this.deskew,
    deskewUnit: deskewUnit ?? this.deskewUnit,
    interpolateDeskew: interpolateDeskew ?? this.interpolateDeskew,
    swapDifferentialLines: swapDifferentialLines ?? this.swapDifferentialLines,
    minIdleBits: minIdleBits ?? this.minIdleBits,
    isoFd: isoFd ?? this.isoFd,
    crcIncludeStuffBits: crcIncludeStuffBits ?? this.crcIncludeStuffBits,
    crcIncludeStuffCount: crcIncludeStuffCount ?? this.crcIncludeStuffCount,
    markIncompleteFrames: markIncompleteFrames ?? this.markIncompleteFrames,
    maxFrames: maxFrames ?? this.maxFrames,
    ackTolerancePercent: ackTolerancePercent ?? this.ackTolerancePercent,
    commonModeNominalVolts:
        commonModeNominalVolts ?? this.commonModeNominalVolts,
    commonModeToleranceVolts:
        commonModeToleranceVolts ?? this.commonModeToleranceVolts,
    glitchFilterFraction: glitchFilterFraction ?? this.glitchFilterFraction,
  );
}

/// One decoded CAN or CAN FD frame.
@immutable
class CanFdFrameResult {
  const CanFdFrameResult({
    required this.frameIndex,
    required this.format,
    required this.identifier,
    required this.extended,
    required this.remote,
    required this.dlc,
    required this.dataLength,
    required this.data,
    required this.brs,
    required this.esi,
    required this.fdfRecessive,
    required this.resDominant,
    required this.stuffCount,
    required this.stuffCountCalculated,
    required this.stuffCountOk,
    required this.dynamicStuffBits,
    required this.crcKind,
    required this.crcReceived,
    required this.crcCalculated,
    required this.crcOk,
    required this.acked,
    required this.errors,
    required this.hints,
    required this.startSeconds,
    required this.endSeconds,
    required this.firstBitSample,
    required this.lastBitSample,
    required this.ackSample,
    required this.fieldRanges,
    required this.incomplete,
  });

  /// Zero-based index of the frame in the decode result.
  final int frameIndex;

  /// Classic or FD.
  final CanFdFormat format;

  /// Identifier, or `null` when the frame failed before the ID was complete.
  final int? identifier;

  /// Whether the identifier is 29 bit wide.
  final bool extended;

  /// Whether this is a classic remote frame.
  final bool remote;

  /// Raw data length code.
  final int? dlc;

  /// Decoded payload length in bytes.
  final int? dataLength;

  /// Decoded payload bytes.
  final List<int> data;

  /// BRS flag of an FD frame; `null` for classic.
  final bool? brs;

  /// ESI flag of an FD frame; `null` for classic.
  final bool? esi;

  /// Whether the FDF bit was recessive (FD).
  final bool? fdfRecessive;

  /// Whether the FD reserved bit was dominant.
  final bool? resDominant;

  /// Received stuff count (decoded from the Gray code), FD only.
  final int? stuffCount;

  /// Internally counted number of dynamic stuff bits, FD only.
  final int? stuffCountCalculated;

  /// Whether the received stuff count and parity are valid.
  final bool? stuffCountOk;

  /// Number of dynamic stuff bits inserted in the frame.
  final int dynamicStuffBits;

  /// CRC variant of the frame.
  final CanCrcType? crcKind;

  /// Received CRC sequence.
  final int? crcReceived;

  /// Calculated CRC sequence.
  final int? crcCalculated;

  /// Whether the CRC matches.
  final bool? crcOk;

  /// Whether another node acknowledged the frame.
  final bool? acked;

  /// Errors detected in this frame.
  final List<CanFdErrorKind> errors;

  /// Non-error hints, for example a shifted ACK slot.
  final List<String> hints;

  /// Start of the SOF bit in seconds.
  final double startSeconds;

  /// End of the EOF (or the record) in seconds.
  final double endSeconds;

  /// Acquisition sample index of the first physical bit, when available.
  final int? firstBitSample;

  /// Acquisition sample index of the last physical bit, when available.
  final int? lastBitSample;

  /// Acquisition sample index used for the ACK slot, when available.
  final int? ackSample;

  /// Field time ranges for UI annotations.
  final List<CanFdFieldRange> fieldRanges;

  /// Whether the record cut the frame before its end.
  final bool incomplete;

  /// Whether the frame carries at least one error.
  bool get hasErrors => errors.isNotEmpty;

  /// Machine-readable status used in metadata.
  String get status {
    if (incomplete) return 'incomplete';
    return hasErrors ? 'error' : 'ok';
  }
}

/// CRC variants reported in the frame metadata.
enum CanCrcType {
  crc15(15),
  crc17(17),
  crc21(21);

  const CanCrcType(this.width);

  /// CRC width in bits.
  final int width;
}

int _readInt(
  Object? value,
  int fallback, {
  required int min,
  required int max,
}) {
  final int parsed = value is num
      ? value.round()
      : int.tryParse(value?.toString() ?? '') ?? fallback;
  return parsed.clamp(min, max);
}

double _readDouble(
  Object? value,
  double fallback, {
  required double min,
  required double max,
}) {
  final double parsed = value is num
      ? value.toDouble()
      : double.tryParse(value?.toString() ?? '') ?? fallback;
  return parsed.clamp(min, max);
}

double? _readNullableDouble(
  Object? value, {
  required double min,
  required double max,
}) {
  if (value == null) return null;
  final double? parsed = value is num
      ? value.toDouble()
      : double.tryParse(value.toString());
  if (parsed == null) return null;
  return parsed.clamp(min, max);
}

bool _readBool(Object? value, bool fallback) {
  if (value is bool) return value;
  final String text = value?.toString().toLowerCase() ?? '';
  if (text == 'true' || text == '1') return true;
  if (text == 'false' || text == '0') return false;
  return fallback;
}

CanFdCrcStandard _readCrcStandard(Object? value) =>
    CanFdCrcStandard.fromSetting(value);
