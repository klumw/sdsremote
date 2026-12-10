import 'can_fd_frame.dart';
import 'can_fd_models.dart';
import 'can_fd_signal.dart';
import 'can_fd_timing.dart';
import 'protocol_detector.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// Standard nominal CAN FD bit rates offered by the decode controls, in bit/s.
const List<int> canFdNominalBitRates = <int>[
  10000,
  20000,
  50000,
  100000,
  125000,
  250000,
  500000,
  800000,
  1000000,
];

/// Standard CAN FD data-phase bit rates offered by the decode controls.
const List<int> canFdDataBitRates = <int>[
  1000000,
  2000000,
  4000000,
  5000000,
  8000000,
];

/// Lowest nominal bit rate accepted by the controls.
const int canFdMinNominalBitRate = 10000;

/// Highest nominal bit rate accepted by the controls.
const int canFdMaxNominalBitRate = 1000000;

/// Lowest data-phase bit rate accepted by the controls.
const int canFdMinDataBitRate = 10000;

/// Highest data-phase bit rate accepted by the controls.
const int canFdMaxDataBitRate = 10000000;

/// Decodes classical CAN and ISO CAN FD frames from one digitized edge list.
class CanFdProtocolDecoder implements DigitalProtocolDecoder {
  const CanFdProtocolDecoder();

  @override
  DigitalProtocol get protocol => DigitalProtocol.canFd;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    final CanFdDecoderSettings settings = CanFdDecoderSettings.fromAssignment(
      assignment,
    );
    final CanFdSignalResult signal = CanFdSignalReader.read(
      capture,
      assignment,
      settings,
    );
    final CanFdEdgeList? edges = signal.edges;
    if (edges == null) {
      return ProtocolDecodeResult(
        assignment: assignment.copyWith(settings: settings.toMap()),
        items: const <DecodedItem>[],
        frameCount: 0,
        warnings: List<String>.unmodifiable(signal.warnings),
      );
    }
    var result = decodeFromEdgeList(
      edges: edges,
      assignment: assignment,
      settings: settings,
      signalWarnings: signal.warnings,
    );
    if (settings.polarity == CanFdPolarity.auto && !_hasFrame(result.items)) {
      // A heavily loaded bus can spend more time dominant than recessive, so
      // the idle-based polarity guess may be wrong. Retry with the opposite
      // explicit polarity and keep the result with more frames.
      final bool resolvedHigh = edges.metrics['dominantHigh'] == true;
      final CanFdPolarity opposite = resolvedHigh
          ? CanFdPolarity.dominantLow
          : CanFdPolarity.dominantHigh;
      final CanFdSignalResult retrySignal = CanFdSignalReader.read(
        capture,
        assignment,
        settings.copyWith(polarity: opposite),
      );
      final CanFdEdgeList? retryEdges = retrySignal.edges;
      if (retryEdges != null) {
        final ProtocolDecodeResult retry = decodeFromEdgeList(
          edges: retryEdges,
          assignment: assignment,
          settings: settings.copyWith(polarity: opposite),
          signalWarnings: retrySignal.warnings,
        );
        if (retry.items.length > result.items.length) result = retry;
      }
    }
    return result;
  }

  /// Decodes a pre-built edge list. Public for tests and diagnostics.
  static ProtocolDecodeResult decodeFromEdgeList({
    required CanFdEdgeList edges,
    required ProtocolAssignment assignment,
    required CanFdDecoderSettings settings,
    List<String> signalWarnings = const <String>[],
  }) {
    final CanFdBitClock clock = CanFdBitClock(edges: edges, settings: settings);
    final frames = <CanFdFrameResult>[];
    final items = <DecodedItem>[];
    final warnings = <String>[...signalWarnings];
    var searchTime = edges.startSeconds;
    var incompleteFrames = 0;
    var truncated = false;

    while (frames.length < settings.maxFrames) {
      final CanFdFrameStart? start = clock.findFrameStart(searchTime);
      if (start == null) break;
      final CanFdFrameBitReader reader = clock.readerFor(start);
      final CanFdParseOutcome outcome = CanFdFrameParser.parse(
        reader: reader,
        settings: settings,
        frameIndex: frames.length,
      );
      final CanFdFrameResult frame = outcome.frame;
      frames.add(frame);
      if (frame.incomplete) {
        incompleteFrames++;
        if (!settings.markIncompleteFrames) {
          truncated = true;
          break;
        }
      }
      items.add(_toItem(frame, edges, settings));
      if (outcome.incomplete) {
        truncated = true;
        break;
      }
      final double next = frame.endSeconds;
      if (!next.isFinite || next <= start.time) {
        searchTime = start.time + 1 / settings.nominalBitRate;
      } else {
        searchTime = next;
      }
    }

    // Best-effort error/overload frame markers (six or more dominant bit
    // times outside decoded frames).
    // SPEC-CHECK: error/overload frames are recognized only by their dominant
    // run; no detailed decoding is attempted.
    final List<DecodedItem> errorFrames = _errorFrameItems(
      edges,
      settings,
      frames,
    );
    items.addAll(errorFrames);
    items.sort(
      (DecodedItem a, DecodedItem b) =>
          a.startSeconds.compareTo(b.startSeconds),
    );

    final int crcErrors = frames
        .where((CanFdFrameResult frame) => frame.crcOk == false)
        .length;
    final int stuffErrors = frames
        .where(
          (CanFdFrameResult frame) =>
              frame.errors.contains(CanFdErrorKind.stuff),
        )
        .length;
    final int stuffCountErrors = frames
        .where(
          (CanFdFrameResult frame) =>
              frame.errors.contains(CanFdErrorKind.stuffCount) ||
              frame.errors.contains(CanFdErrorKind.stuffCountParity),
        )
        .length;
    final int formErrors = frames
        .where(
          (CanFdFrameResult frame) =>
              frame.errors.contains(CanFdErrorKind.form),
        )
        .length;

    final double? samplesPerNominalBit =
        edges.metrics['samplesPerNominalBit'] as double?;
    final double? samplesPerDataBit =
        edges.metrics['samplesPerDataBit'] as double?;
    if (samplesPerNominalBit != null && samplesPerNominalBit < 5) {
      warnings.add(
        'Only ${samplesPerNominalBit.toStringAsFixed(1)} samples per nominal '
        'bit; increase the sample rate.',
      );
    }
    if (samplesPerDataBit != null && samplesPerDataBit < 10) {
      warnings.add(
        'Only ${samplesPerDataBit.toStringAsFixed(1)} samples per data bit; '
        'at least 10 are required and 20 are recommended.',
      );
    } else if (samplesPerDataBit != null && samplesPerDataBit < 20) {
      warnings.add(
        '${samplesPerDataBit.toStringAsFixed(1)} samples per data bit; '
        '20 or more are recommended.',
      );
    }
    if (crcErrors > 0) {
      warnings.add('$crcErrors frame(s) failed the CRC check.');
    }
    if (stuffErrors > 0) {
      warnings.add('$stuffErrors frame(s) had a stuff error.');
    }
    if (stuffCountErrors > 0) {
      warnings.add('$stuffCountErrors frame(s) had a stuff count error.');
    }
    if (formErrors > 0) {
      warnings.add('$formErrors frame(s) had a form error.');
    }
    if (incompleteFrames > 0) {
      warnings.add(
        settings.markIncompleteFrames
            ? 'The record ends inside a frame; the frame is marked as '
                  'incomplete.'
            : 'The record ends inside a frame; the incomplete frame was '
                  'discarded.',
      );
    }
    if (truncated && settings.markIncompleteFrames) {
      warnings.add('Decoding stopped at the end of the record.');
    }
    if (frames.isEmpty) {
      warnings.add(
        'No CAN or CAN FD frame was found. Check the bit rates, sample '
        'points, thresholds, polarity and the record length.',
      );
    }
    if (!settings.isoFd) {
      warnings.add(
        'Non-ISO (Bosch 2012) CRC mode is experimental and unverified.',
      );
    }
    if (settings.dataBitRate < settings.nominalBitRate) {
      warnings.add(
        'The data bit rate is below the nominal bit rate; check the '
        'configuration.',
      );
    }
    if (errorFrames.isNotEmpty) {
      warnings.add('${errorFrames.length} error/overload frame(s) detected.');
    }

    final Map<String, Object?> effective = settings.toMap();
    effective['inputMode'] = edges.inputMode.name;
    final bool dominantHigh = edges.metrics['dominantHigh'] == true;
    effective['polarity'] =
        (dominantHigh ? CanFdPolarity.dominantHigh : CanFdPolarity.dominantLow)
            .name;
    effective['thresholds'] = edges.metrics['thresholds'];
    effective['hubVolts'] = edges.hubVolts;
    if (edges.commonModeVolts != null) {
      effective['commonModeVolts'] = edges.commonModeVolts;
    }
    effective['swappedLines'] =
        edges.inputMode == CanFdInputMode.differential &&
        edges.polarityInverted;
    effective['samplesPerNominalBit'] = samplesPerNominalBit;
    effective['samplesPerDataBit'] = samplesPerDataBit;

    return ProtocolDecodeResult(
      assignment: assignment.copyWith(settings: effective),
      items: List<DecodedItem>.unmodifiable(items),
      frameCount: frames.length,
      framesPerSecond: settings.nominalBitRate.toDouble(),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  static bool _hasFrame(List<DecodedItem> items) =>
      items.any((DecodedItem item) => item.metadata['kind'] == 'frame');

  static DecodedItem _toItem(
    CanFdFrameResult frame,
    CanFdEdgeList edges,
    CanFdDecoderSettings settings,
  ) {
    final bool isFd = frame.format == CanFdFormat.fd;
    final bool error = frame.hasErrors || frame.incomplete;
    final String label = _label(frame, isFd: isFd, error: error);
    return DecodedItem(
      protocol: DigitalProtocol.canFd,
      channel: edges.channel,
      startSeconds: frame.startSeconds,
      endSeconds: frame.endSeconds,
      label: label,
      value: frame.identifier,
      bitCount: frame.identifier == null ? null : (frame.extended ? 29 : 11),
      role: ProtocolRole.canBus,
      metadata: <String, Object?>{
        'kind': 'frame',
        'format': isFd ? 'fd' : 'classic',
        'identifier': frame.identifier,
        'extended': frame.extended,
        'remote': frame.remote,
        'fdf': frame.fdfRecessive,
        'res': frame.resDominant,
        'brs': frame.brs,
        'esi': frame.esi,
        'dlc': frame.dlc,
        'data': List<int>.unmodifiable(frame.data),
        'dataLength': frame.dataLength,
        'crcType': frame.crcKind?.width,
        'crcReceived': frame.crcReceived,
        'crcCalculated': frame.crcCalculated,
        'crcOk': frame.crcOk,
        'stuffCount': frame.stuffCount,
        'stuffCountCalculated': frame.stuffCountCalculated,
        'stuffCountOk': frame.stuffCountOk,
        'dynamicStuffBits': frame.dynamicStuffBits,
        'acked': frame.acked,
        'errors': <String>[
          for (final CanFdErrorKind error in frame.errors) error.name,
        ],
        'hints': frame.hints,
        'status': frame.status,
        'frameIndex': frame.frameIndex,
        'nominalBitRate': settings.nominalBitRate,
        'dataBitRate': settings.dataBitRate,
        'nominalSamplePoint': settings.nominalSamplePointPercent,
        'dataSamplePoint': settings.dataSamplePointPercent,
        'inputMode': edges.inputMode.name,
        'swappedLines':
            edges.polarityInverted &&
            edges.inputMode == CanFdInputMode.differential,
        'thresholds': edges.metrics['thresholds'],
        'hubVolts': edges.hubVolts,
        if (edges.commonModeVolts != null)
          'commonModeVolts': edges.commonModeVolts,
        'fieldRanges': <Map<String, Object?>>[
          for (final CanFdFieldRange range in frame.fieldRanges) range.toMap(),
        ],
        'firstBitSample': frame.firstBitSample,
        'lastBitSample': frame.lastBitSample,
        'ackSample': frame.ackSample,
      },
    );
  }

  static String _label(
    CanFdFrameResult frame, {
    required bool isFd,
    required bool error,
  }) {
    final int? identifier = frame.identifier;
    if (identifier == null) {
      return frame.incomplete ? 'Incomplete frame' : 'Malformed frame';
    }
    final buffer = StringBuffer();
    if (isFd) buffer.write('FD ');
    buffer.write(
      '0x${identifier.toRadixString(16).toUpperCase().padLeft(frame.extended ? 8 : 3, '0')}',
    );
    if (frame.remote) buffer.write(' R');
    if (frame.brs == true) buffer.write(' BRS');
    buffer.write(' [${frame.dataLength ?? frame.dlc ?? 0}]');
    for (final int byte in frame.data) {
      buffer.write(' ');
      buffer.write(byte.toRadixString(16).toUpperCase().padLeft(2, '0'));
    }
    if (error) buffer.write(' !');
    return buffer.toString();
  }

  static List<DecodedItem> _errorFrameItems(
    CanFdEdgeList edges,
    CanFdDecoderSettings settings,
    List<CanFdFrameResult> frames,
  ) {
    final double minimum = 6 / settings.nominalBitRate;
    final List<(double, double)> spans = <(double, double)>[
      for (final CanFdFrameResult frame in frames)
        (frame.startSeconds, frame.endSeconds),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    var spanIndex = 0;
    final items = <DecodedItem>[];
    var dominantStart = edges.initialDominant ? edges.startSeconds : null;

    bool covered(double start, double end) {
      while (spanIndex < spans.length && spans[spanIndex].$2 < start) {
        spanIndex++;
      }
      return spanIndex < spans.length &&
          spans[spanIndex].$1 <= start &&
          spans[spanIndex].$2 >= end;
    }

    void closeSegment(double end) {
      final double? start = dominantStart;
      if (start == null) return;
      if (end - start >= minimum && !covered(start, end)) {
        items.add(
          DecodedItem(
            protocol: DigitalProtocol.canFd,
            channel: edges.channel,
            startSeconds: start,
            endSeconds: end,
            label: 'Error/overload frame',
            role: ProtocolRole.canBus,
            metadata: <String, Object?>{
              'kind': 'errorFrame',
              'status': 'error',
              'errors': const <String>['form'],
              'format': 'unknown',
              'nominalBitRate': settings.nominalBitRate,
              'dataBitRate': settings.dataBitRate,
              'inputMode': edges.inputMode.name,
              'thresholds': edges.metrics['thresholds'],
            },
          ),
        );
      }
      dominantStart = null;
    }

    for (var index = 0; index < edges.edgeTimes.length; index++) {
      final double time = edges.edgeTimes[index];
      final bool dominant = edges.edgeLevels[index] != 0;
      if (dominant) {
        dominantStart ??= time;
      } else {
        closeSegment(time);
      }
    }
    closeSegment(edges.endSeconds);
    return items;
  }
}

/// Detector/decoder adapter registered in the Digital Panel engine.
///
/// CAN FD is configured manually in the first version; the detector returns no
/// automatic candidates.
class CanFdProtocolDetector
    implements DigitalProtocolDetector, DigitalProtocolDecoder {
  const CanFdProtocolDetector();

  @override
  DigitalProtocol get protocol => DigitalProtocol.canFd;

  @override
  List<ProtocolDetection> detect(
    DigitalCapture capture,
    List<ChannelSignalFeatures?> features,
  ) => const <ProtocolDetection>[];

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) => const CanFdProtocolDecoder().decode(capture, assignment);
}
