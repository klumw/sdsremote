import 'dart:math' as math;

import 'can_crc.dart';
import 'can_fd_models.dart';
import 'can_fd_timing.dart';

/// Result of parsing one frame, including partial frames after an error or a
/// record cut.
class CanFdParseOutcome {
  const CanFdParseOutcome({required this.frame, required this.incomplete});

  /// Decoded frame or partial frame.
  final CanFdFrameResult frame;

  /// Whether the record ended before the frame was complete.
  final bool incomplete;
}

/// Parses one classic or CAN FD frame from the bit clock.
class CanFdFrameParser {
  CanFdFrameParser._();

  /// Parses the frame starting at the current SOF bit of [reader].
  ///
  /// The parser never throws to the caller: stuff/form errors and a record
  /// cut are converted into a partial [CanFdFrameResult] with the matching
  /// error entries.
  static CanFdParseOutcome parse({
    required CanFdFrameBitReader reader,
    required CanFdDecoderSettings settings,
    required int frameIndex,
  }) {
    final dest = _Destuffer(reader);
    final ranges = <CanFdFieldRange>[];
    final errors = <CanFdErrorKind>[];
    final hints = <String>[];

    var startSeconds = reader.edges.startSeconds;
    var endSeconds = reader.edges.startSeconds;

    var format = CanFdFormat.classic;
    var identifier = 0;
    var identifierKnown = false;
    var extended = false;
    var remote = false;
    var dlc = 0;
    var dataLength = 0;
    var dlcKnown = false;
    var dataLengthKnown = false;
    var data = <int>[];
    bool? fdfRecessive;
    bool? resDominant;
    bool? brs;
    bool? esi;
    int? stuffCountReceived;
    int? stuffCountCalculated;
    bool? stuffCountOk;
    CanCrcKind? crcKind;
    int? crcReceived;
    int? crcCalculated;
    bool? crcOk;
    bool? acked;
    int? ackSample;

    void addError(CanFdErrorKind kind) {
      if (!errors.contains(kind)) errors.add(kind);
    }

    CanFdFrameResult build({required bool incomplete}) {
      return CanFdFrameResult(
        frameIndex: frameIndex,
        format: format,
        identifier: identifierKnown ? identifier : null,
        extended: extended,
        remote: remote,
        dlc: dlcKnown ? dlc : null,
        dataLength: dataLengthKnown ? dataLength : null,
        data: List<int>.unmodifiable(data),
        brs: format == CanFdFormat.fd ? brs : null,
        esi: format == CanFdFormat.fd ? esi : null,
        fdfRecessive: fdfRecessive,
        resDominant: resDominant,
        stuffCount: stuffCountReceived,
        stuffCountCalculated: stuffCountCalculated,
        stuffCountOk: stuffCountOk,
        dynamicStuffBits: dest.dynamicStuffBits,
        crcKind: crcKind == null ? null : _crcType(crcKind),
        crcReceived: crcReceived,
        crcCalculated: crcCalculated,
        crcOk: crcOk,
        acked: acked,
        errors: List<CanFdErrorKind>.unmodifiable(errors),
        hints: List<String>.unmodifiable(hints),
        startSeconds: startSeconds,
        endSeconds: endSeconds,
        firstBitSample: reader.edges.sampleForTime(startSeconds),
        lastBitSample: reader.edges.sampleForTime(endSeconds),
        ackSample: ackSample,
        fieldRanges: List<CanFdFieldRange>.unmodifiable(ranges),
        incomplete: incomplete,
      );
    }

    int firstPhysical() => dest.physicalCount;

    void record(
      CanFdField field,
      int firstIndex,
      CanFdSampledBit first,
      CanFdSampledBit last, {
      CanFdTimingDomain? domain,
      double? endOverride,
    }) {
      final int lastIndex = dest.lastPhysicalIndex;
      ranges.add(
        CanFdFieldRange(
          field: field,
          startSeconds: first.startSeconds,
          endSeconds: endOverride ?? last.endSeconds,
          startBit: firstIndex,
          bitCount: math.max(1, lastIndex - firstIndex + 1),
          timingDomain:
              domain ??
              (reader.isDataPhase
                  ? CanFdTimingDomain.data
                  : CanFdTimingDomain.nominal),
        ),
      );
    }

    (List<int>, CanFdSampledBit, CanFdSampledBit) readLogicalField(
      CanFdField field,
      int count,
    ) {
      final int firstIndex = firstPhysical();
      late CanFdSampledBit first;
      late CanFdSampledBit last;
      final values = <int>[];
      for (var index = 0; index < count; index++) {
        final CanFdSampledBit bit = dest.readLogical();
        if (index == 0) first = bit;
        last = bit;
        values.add(bit.value);
      }
      record(field, firstIndex, first, last);
      return (values, first, last);
    }

    CanFdSampledBit readLogicalBit(CanFdField field) {
      final int firstIndex = firstPhysical();
      final CanFdSampledBit bit = dest.readLogical();
      record(field, firstIndex, bit, bit);
      return bit;
    }

    CanFdSampledBit readPhysicalBit(CanFdField field) {
      final int firstIndex = firstPhysical();
      final CanFdSampledBit bit = dest.readPhysical();
      record(field, firstIndex, bit, bit);
      return bit;
    }

    try {
      // Start of frame.
      final CanFdSampledBit sof = readLogicalBit(CanFdField.sof);
      if (sof.value != 0) throw const _FrameFailure(CanFdErrorKind.form);
      startSeconds = sof.startSeconds;

      final (baseIdValues, _, _) = readLogicalField(CanFdField.identifier, 11);
      final int baseId = canBitsToInt(baseIdValues, 0, 11);
      identifier = baseId;

      final CanFdSampledBit rrs = readLogicalBit(CanFdField.rrsRtr);
      final CanFdSampledBit ide = readLogicalBit(CanFdField.ide);
      extended = ide.value == 1;
      if (!extended) {
        final CanFdSampledBit fdf = readLogicalBit(CanFdField.fdf);
        fdfRecessive = fdf.value == 1;
        if (!fdfRecessive) {
          // Classic base frame: bit 14 is r0, DLC follows at bit 15.
          format = CanFdFormat.classic;
          identifierKnown = true;
          remote = rrs.value == 1;
          final (dlcValues, _, _) = readLogicalField(CanFdField.dlc, 4);
          dlc = canBitsToInt(dlcValues, 0, 4);
          dlcKnown = true;
          dataLength = remote ? 0 : math.min(dlc, 8);
          dataLengthKnown = true;
        } else {
          format = CanFdFormat.fd;
          identifierKnown = true;
          if (rrs.value != 0) {
            throw const _FrameFailure(CanFdErrorKind.form);
          }
          final CanFdSampledBit res = readLogicalBit(CanFdField.reserved);
          resDominant = res.value == 0;
          if (!resDominant) {
            throw const _FrameFailure(CanFdErrorKind.form);
          }
          final CanFdSampledBit brsBit = readLogicalBit(CanFdField.brs);
          brs = brsBit.value == 1;
          if (brs) reader.switchToDataPhase();
          esi = readLogicalBit(CanFdField.esi).value == 1;
          final (dlcValues, _, _) = readLogicalField(CanFdField.dlc, 4);
          dlc = canBitsToInt(dlcValues, 0, 4);
          dlcKnown = true;
          dataLength = _fdDataLength(dlc);
          dataLengthKnown = true;
        }
      } else {
        // Extended frame: SRR, IDE, 18-bit extended identifier.
        if (rrs.value != 1) {
          throw const _FrameFailure(CanFdErrorKind.form);
        }
        final (extValues, _, _) = readLogicalField(CanFdField.identifier, 18);
        final int extId = canBitsToInt(extValues, 0, 18);
        identifier = (baseId << 18) | extId;
        identifierKnown = true;
        final CanFdSampledBit extRrs = readLogicalBit(CanFdField.rrsRtr);
        final CanFdSampledBit fdf = readLogicalBit(CanFdField.fdf);
        fdfRecessive = fdf.value == 1;
        if (!fdfRecessive) {
          format = CanFdFormat.classic;
          remote = extRrs.value == 1;
          // r0 after r1.
          readLogicalBit(CanFdField.reserved);
          final (dlcValues, _, _) = readLogicalField(CanFdField.dlc, 4);
          dlc = canBitsToInt(dlcValues, 0, 4);
          dlcKnown = true;
          dataLength = remote ? 0 : math.min(dlc, 8);
          dataLengthKnown = true;
        } else {
          format = CanFdFormat.fd;
          if (extRrs.value != 0) {
            throw const _FrameFailure(CanFdErrorKind.form);
          }
          final CanFdSampledBit res = readLogicalBit(CanFdField.reserved);
          resDominant = res.value == 0;
          if (!resDominant) {
            throw const _FrameFailure(CanFdErrorKind.form);
          }
          final CanFdSampledBit brsBit = readLogicalBit(CanFdField.brs);
          brs = brsBit.value == 1;
          if (brs) reader.switchToDataPhase();
          esi = readLogicalBit(CanFdField.esi).value == 1;
          final (dlcValues, _, _) = readLogicalField(CanFdField.dlc, 4);
          dlc = canBitsToInt(dlcValues, 0, 4);
          dlcKnown = true;
          dataLength = _fdDataLength(dlc);
          dataLengthKnown = true;
        }
      }

      // Data field.
      if (dataLength > 0) {
        final int firstIndex = firstPhysical();
        late CanFdSampledBit firstData;
        late CanFdSampledBit lastData;
        final bytes = List<int>.filled(dataLength, 0);
        for (var byte = 0; byte < dataLength; byte++) {
          var value = 0;
          for (var bit = 0; bit < 8; bit++) {
            final CanFdSampledBit sampled = dest.readLogical();
            if (byte == 0 && bit == 0) firstData = sampled;
            lastData = sampled;
            value = (value << 1) | (sampled.value & 1);
          }
          bytes[byte] = value;
        }
        data = bytes;
        record(CanFdField.data, firstIndex, firstData, lastData);
      }

      if (format == CanFdFormat.fd) {
        // SPEC-CHECK: dynamic stuffing ends with the last data bit; a run of
        // five at the end gets no dynamic stuff bit, only the fixed one.
        dest.disableDynamicStuffing();
        final List<int> stuffCountValues;
        if (settings.isoFd) {
          // SPEC-CHECK: ISO 11898-1 places this first fixed stuff bit before
          // the stuff count; some secondary sources place it before CRC bit 1.
          final CanFdSampledBit fs0 = dest.readFixedStuff();
          record(CanFdField.fixedStuff, dest.lastPhysicalIndex, fs0, fs0);
          stuffCountValues = <int>[];
          final int firstIndex = firstPhysical();
          CanFdSampledBit? firstSc;
          CanFdSampledBit? lastSc;
          for (var index = 0; index < 4; index++) {
            final CanFdSampledBit bit = dest.readPhysical();
            firstSc ??= bit;
            lastSc = bit;
            stuffCountValues.add(bit.value);
          }
          record(CanFdField.stuffCount, firstIndex, firstSc!, lastSc!);
          final int gray = canBitsToInt(stuffCountValues, 0, 3);
          final int parity = stuffCountValues[3];
          stuffCountReceived = canGrayDecode3(gray);
          stuffCountCalculated = dest.dynamicStuffBits & 0x7;
          // SPEC-CHECK: even parity over the three Gray bits (the 4-bit field
          // then has even parity); verify against a frame with parity 1.
          final bool parityOk = canEvenParity(gray) == parity;
          stuffCountOk = stuffCountReceived == stuffCountCalculated && parityOk;
          if (stuffCountReceived != stuffCountCalculated) {
            addError(CanFdErrorKind.stuffCount);
          }
          if (!parityOk) {
            addError(CanFdErrorKind.stuffCountParity);
          }
        } else {
          // Non-ISO Bosch 2012: no stuff-count field. The fixed stuff bit is
          // inserted before the first CRC bit.
          stuffCountValues = const <int>[];
        }

        // SPEC-CHECK: CRC-17 up to 16 bytes (DLC <= 10), CRC-21 above.
        crcKind = CanCrcKind.forFdDataLength(dataLength);
        final List<int> crcInput;
        if (!settings.isoFd) {
          // SPEC-CHECK: Bosch 2012 layout, CRC input and init 0 are
          // experimental and must be confirmed with a non-ISO capture.
          crcInput = List<int>.of(dest.logicalValues);
        } else {
          // SPEC-CHECK: ISO FD CRC input is the dynamic-stuffed SOF..data
          // stream plus the four stuff-count bits; fixed stuff bits are
          // excluded. CRC-21 init 1<<20 vs 0x200000 needs a real frame.
          final List<int> base = settings.crcIncludeStuffBits
              ? dest.rawValues
              : dest.logicalValues;
          crcInput = <int>[
            ...base,
            if (settings.crcIncludeStuffCount) ...stuffCountValues,
          ];
        }
        crcCalculated = crcKind.calculate(
          crcInput,
          initialValue: settings.isoFd ? null : 0,
        );
        final List<int> crcValues = _readFixedCrc(
          dest: dest,
          ranges: ranges,
          width: crcKind.width,
          firstPhysical: firstPhysical,
          record: record,
        );
        crcReceived = canBitsToInt(crcValues, 0, crcKind.width);
        crcOk = crcReceived == crcCalculated;
        if (!crcOk) addError(CanFdErrorKind.crc);
      } else {
        // Classic CRC-15: dynamic stuffing continues through the sequence.
        final (crcValues, _, _) = readLogicalField(CanFdField.crcSequence, 15);
        final int crcStart = dest.logicalValues.length - 15;
        crcCalculated = canCrc15(dest.logicalValues.sublist(0, crcStart));
        crcReceived = canBitsToInt(crcValues, 0, 15);
        crcKind = CanCrcKind.classic15;
        crcOk = crcReceived == crcCalculated;
        if (!crcOk) addError(CanFdErrorKind.crc);
        // The CRC sequence can itself end with a dynamic stuff bit.
        final int trailingIndex = firstPhysical();
        final CanFdSampledBit? trailing = dest.consumeClassicTrailingStuff();
        if (trailing != null) {
          record(CanFdField.fixedStuff, trailingIndex, trailing, trailing);
        }
        dest.disableDynamicStuffing();
      }

      // CRC delimiter. In an FD frame with BRS=1 it is still sampled in the
      // data domain; the switch to nominal happens at its sample point.
      final int crcDelimiterIndex = firstPhysical();
      final CanFdSampledBit crcDelimiter = dest.readPhysical();
      if (crcDelimiter.value != 1) {
        throw const _FrameFailure(CanFdErrorKind.form);
      }
      if (format == CanFdFormat.fd && brs == true) {
        reader.switchToNominalPhase();
        record(
          CanFdField.crcDelimiter,
          crcDelimiterIndex,
          crcDelimiter,
          crcDelimiter,
          domain: CanFdTimingDomain.mixed,
          endOverride: reader.lastBitEnd,
        );
      } else {
        record(
          CanFdField.crcDelimiter,
          crcDelimiterIndex,
          crcDelimiter,
          crcDelimiter,
        );
      }
      endSeconds = reader.lastBitEnd;

      // ACK slot. A dominant bit is an acknowledgement.
      final int ackIndex = firstPhysical();
      final CanFdSampledBit ackBit = dest.readPhysical();
      acked = ackBit.value == 0;
      if (!acked) {
        final double window = reader.ackToleranceSeconds;
        if (window > 0) {
          for (final double offset in <double>[-window, window]) {
            if (reader.levelAt(ackBit.sampleSeconds + offset)) {
              acked = true;
              hints.add('ackSampleShifted');
              break;
            }
          }
        }
      }
      record(CanFdField.ackSlot, ackIndex, ackBit, ackBit);
      ackSample = reader.edges.sampleForTime(ackBit.sampleSeconds);

      final CanFdSampledBit ackDelimiter = readPhysicalBit(
        CanFdField.ackDelimiter,
      );
      if (ackDelimiter.value != 1) {
        throw const _FrameFailure(CanFdErrorKind.form);
      }

      final int eofIndex = firstPhysical();
      CanFdSampledBit? firstEof;
      CanFdSampledBit? lastEof;
      for (var index = 0; index < 7; index++) {
        final CanFdSampledBit bit = dest.readPhysical();
        firstEof ??= bit;
        lastEof = bit;
        if (bit.value != 1) {
          throw const _FrameFailure(CanFdErrorKind.form);
        }
      }
      record(CanFdField.eof, eofIndex, firstEof!, lastEof!);
      endSeconds = lastEof.endSeconds;

      // Intermission is optional at the end of the record.
      // SPEC-CHECK: IFS is three recessive bits; errors are reported but the
      // intermission is not decoded further.
      try {
        final int ifsIndex = firstPhysical();
        CanFdSampledBit? firstIfs;
        CanFdSampledBit? lastIfs;
        for (var index = 0; index < 3; index++) {
          final CanFdSampledBit bit = dest.readPhysical();
          firstIfs ??= bit;
          lastIfs = bit;
          if (bit.value != 1) {
            addError(CanFdErrorKind.form);
            break;
          }
        }
        if (firstIfs != null && lastIfs != null) {
          record(CanFdField.ifs, ifsIndex, firstIfs, lastIfs);
        }
      } on _FrameIncomplete {
        // The record may end after the EOF; the frame itself is complete.
      }
      return CanFdParseOutcome(
        frame: build(incomplete: false),
        incomplete: false,
      );
    } on _FrameFailure catch (failure) {
      addError(failure.error);
      endSeconds = dest.lastPhysical?.endSeconds ?? endSeconds;
      return CanFdParseOutcome(
        frame: build(incomplete: false),
        incomplete: false,
      );
    } on _FrameIncomplete {
      addError(CanFdErrorKind.incompleteEnd);
      endSeconds = reader.endSeconds;
      return CanFdParseOutcome(
        frame: build(incomplete: true),
        incomplete: true,
      );
    } on Object {
      addError(CanFdErrorKind.form);
      endSeconds = dest.lastPhysical?.endSeconds ?? endSeconds;
      return CanFdParseOutcome(
        frame: build(incomplete: false),
        incomplete: false,
      );
    }
  }

  static List<int> _readFixedCrc({
    required _Destuffer dest,
    required List<CanFdFieldRange> ranges,
    required int width,
    required int Function() firstPhysical,
    required void Function(
      CanFdField field,
      int firstIndex,
      CanFdSampledBit first,
      CanFdSampledBit last, {
      CanFdTimingDomain? domain,
      double? endOverride,
    })
    record,
  }) {
    final crcValues = <int>[];
    CanFdSampledBit? firstCrc;
    CanFdSampledBit? lastCrc;
    int? firstCrcIndex;
    while (crcValues.length < width) {
      final int fsIndex = firstPhysical();
      final CanFdSampledBit fs = dest.readFixedStuff();
      record(CanFdField.fixedStuff, fsIndex, fs, fs);
      final int group = math.min(4, width - crcValues.length);
      for (var index = 0; index < group; index++) {
        firstCrcIndex ??= firstPhysical();
        final CanFdSampledBit bit = dest.readPhysical();
        firstCrc ??= bit;
        lastCrc = bit;
        crcValues.add(bit.value);
      }
    }
    if (firstCrc != null && lastCrc != null && firstCrcIndex != null) {
      record(CanFdField.crcSequence, firstCrcIndex, firstCrc, lastCrc);
    }
    return crcValues;
  }

  static int _fdDataLength(int dlc) {
    const values = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 12, 16, 20, 24, 32, 48, 64];
    return values[dlc];
  }

  static CanCrcType _crcType(CanCrcKind kind) => switch (kind) {
    CanCrcKind.classic15 => CanCrcType.crc15,
    CanCrcKind.fd17 => CanCrcType.crc17,
    CanCrcKind.fd21 => CanCrcType.crc21,
  };
}

class _Destuffer {
  _Destuffer(this.reader);

  final CanFdFrameBitReader reader;
  final List<int> logicalValues = <int>[];
  final List<int> rawValues = <int>[];
  int dynamicStuffBits = 0;
  int physicalCount = 0;
  int lastPhysicalIndex = -1;
  CanFdSampledBit? lastPhysical;
  int lastRawValue = -1;
  int lastValue = -1;
  int runLength = 0;
  bool dynamicStuffing = true;

  CanFdSampledBit _readPhysical() {
    final CanFdSampledBit? bit = reader.readBit();
    if (bit == null) throw const _FrameIncomplete();
    lastPhysical = bit;
    lastPhysicalIndex = physicalCount;
    physicalCount++;
    lastRawValue = bit.value;
    return bit;
  }

  CanFdSampledBit readLogical() {
    if (dynamicStuffing && runLength == 5) {
      final CanFdSampledBit stuff = _readPhysical();
      rawValues.add(stuff.value);
      if (stuff.value == lastValue) {
        throw const _FrameFailure(CanFdErrorKind.stuff);
      }
      dynamicStuffBits++;
      runLength = 0;
    }
    final CanFdSampledBit bit = _readPhysical();
    rawValues.add(bit.value);
    logicalValues.add(bit.value);
    if (bit.value == lastValue) {
      runLength++;
    } else {
      lastValue = bit.value;
      runLength = 1;
    }
    return bit;
  }

  CanFdSampledBit readPhysical() => _readPhysical();

  CanFdSampledBit readFixedStuff() {
    final int predecessor = lastRawValue;
    final CanFdSampledBit bit = _readPhysical();
    if (bit.value == predecessor) {
      throw const _FrameFailure(CanFdErrorKind.stuff);
    }
    return bit;
  }

  CanFdSampledBit? consumeClassicTrailingStuff() {
    if (!dynamicStuffing || runLength != 5) return null;
    final CanFdSampledBit bit = _readPhysical();
    if (bit.value == lastValue) {
      throw const _FrameFailure(CanFdErrorKind.stuff);
    }
    dynamicStuffBits++;
    runLength = 0;
    return bit;
  }

  void disableDynamicStuffing() {
    dynamicStuffing = false;
  }
}

class _FrameFailure implements Exception {
  const _FrameFailure(this.error);

  final CanFdErrorKind error;
}

class _FrameIncomplete implements Exception {
  const _FrameIncomplete();
}

extension on CanFdSampledBit {
  /// Logical CAN value: 0 = dominant, 1 = recessive.
  int get value => dominant ? 0 : 1;
}
