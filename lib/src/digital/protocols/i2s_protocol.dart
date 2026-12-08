import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../digital_models.dart';
import 'protocol_detector.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// I2S data alignment variants.
enum I2sFormat {
  i2s('Philips'),
  pcmShort('PCM short'),
  leftJustified('MSB/left justified'),
  rightJustified('Right justified');

  const I2sFormat(this.label);

  final String label;

  static I2sFormat fromName(Object? value) {
    switch (value?.toString().toLowerCase()) {
      case 'pcmshort':
      case 'pcm_short':
      case 'pcm-short':
        return I2sFormat.pcmShort;
      case 'leftjustified':
      case 'left_justified':
      case 'left-justified':
        return I2sFormat.leftJustified;
      case 'rightjustified':
      case 'right_justified':
      case 'right-justified':
        return I2sFormat.rightJustified;
      default:
        return I2sFormat.i2s;
    }
  }
}

/// Which half-frames of one stereo frame are decoded and displayed.
enum I2sSlotMode {
  both('Both slots'),
  left('Left only'),
  right('Right only');

  const I2sSlotMode(this.label);

  final String label;

  static I2sSlotMode fromName(Object? value) {
    switch (value?.toString().toLowerCase()) {
      case 'left':
      case 'leftonly':
      case 'left_only':
        return I2sSlotMode.left;
      case 'right':
      case 'rightonly':
      case 'right_only':
        return I2sSlotMode.right;
      default:
        return I2sSlotMode.both;
    }
  }
}

/// Decoder settings of one I2S assignment.
@immutable
class I2sDecoderSettings {
  const I2sDecoderSettings({
    required this.wordLength,
    required this.slotBits,
    required this.frameBits,
    this.format = I2sFormat.i2s,
    this.sampleOnRisingEdge = true,
    this.wordSelectHighIsLeft = false,
    this.msbFirst = true,
    this.slotMode = I2sSlotMode.both,
    this.pcmShortMsbOnFirstEdge = false,
  });

  factory I2sDecoderSettings.fromAssignment(ProtocolAssignment assignment) {
    final int slotBits = _readInt(
      assignment.settings['slotBits'],
      32,
    ).clamp(1, 32).toInt();
    final int frameBits = _readInt(
      assignment.settings['frameBits'],
      slotBits * 2,
    ).clamp(2, 64).toInt();
    final int wordLength = _readInt(
      assignment.settings['wordLength'],
      slotBits,
    ).clamp(1, slotBits).toInt();
    return I2sDecoderSettings(
      wordLength: wordLength,
      slotBits: slotBits,
      frameBits: frameBits,
      format: I2sFormat.fromName(assignment.settings['format']),
      sampleOnRisingEdge: assignment.settings['sampleEdge'] != 'falling',
      wordSelectHighIsLeft: assignment.settings['wsHighIsLeft'] == true,
      msbFirst: assignment.settings['bitOrder'] != 'lsbFirst',
      slotMode: I2sSlotMode.fromName(assignment.settings['slotMode']),
      pcmShortMsbOnFirstEdge: assignment.settings['pcmShortMsbEdge'] == 'first',
    );
  }

  final int wordLength;
  final int slotBits;
  final int frameBits;
  final I2sFormat format;
  final bool sampleOnRisingEdge;
  final bool wordSelectHighIsLeft;
  final bool msbFirst;
  final I2sSlotMode slotMode;

  /// PCM short data alignment: `true` when the MSB is sampled on the first
  /// BCLK edge after the frame-sync pulse (DSP mode B), `false` for the
  /// second edge (DSP mode A).
  final bool pcmShortMsbOnFirstEdge;

  I2sDecoderSettings copyWith({
    int? wordLength,
    int? slotBits,
    int? frameBits,
    I2sFormat? format,
    bool? sampleOnRisingEdge,
    bool? wordSelectHighIsLeft,
    bool? msbFirst,
    I2sSlotMode? slotMode,
    bool? pcmShortMsbOnFirstEdge,
  }) => I2sDecoderSettings(
    wordLength: wordLength ?? this.wordLength,
    slotBits: slotBits ?? this.slotBits,
    frameBits: frameBits ?? this.frameBits,
    format: format ?? this.format,
    sampleOnRisingEdge: sampleOnRisingEdge ?? this.sampleOnRisingEdge,
    wordSelectHighIsLeft: wordSelectHighIsLeft ?? this.wordSelectHighIsLeft,
    msbFirst: msbFirst ?? this.msbFirst,
    slotMode: slotMode ?? this.slotMode,
    pcmShortMsbOnFirstEdge:
        pcmShortMsbOnFirstEdge ?? this.pcmShortMsbOnFirstEdge,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'wordLength': wordLength,
    'slotBits': slotBits,
    'frameBits': frameBits,
    'format': format.name,
    'sampleEdge': sampleOnRisingEdge ? 'rising' : 'falling',
    'wsHighIsLeft': wordSelectHighIsLeft,
    'bitOrder': msbFirst ? 'msbFirst' : 'lsbFirst',
    'slotMode': slotMode.name,
    'pcmShortMsbEdge': pcmShortMsbOnFirstEdge ? 'first' : 'second',
  };
}

/// Decodes I2S words from full-resolution edge lists.
class I2sProtocolDecoder implements DigitalProtocolDecoder {
  const I2sProtocolDecoder();

  @override
  DigitalProtocol get protocol => DigitalProtocol.i2s;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    final int? bitClockChannel = assignment.channels[ProtocolRole.bitClock];
    final int? wordSelectChannel = assignment.channels[ProtocolRole.frameSync];
    final int? dataChannel = assignment.channels[ProtocolRole.data];
    if (bitClockChannel == null ||
        wordSelectChannel == null ||
        dataChannel == null) {
      return null;
    }
    final bitClock = SignalFeatureExtractor.buildEdges(
      capture,
      bitClockChannel,
      fullResolution: true,
    );
    final wordSelect = SignalFeatureExtractor.buildEdges(
      capture,
      wordSelectChannel,
      fullResolution: true,
    );
    final data = SignalFeatureExtractor.buildEdges(
      capture,
      dataChannel,
      fullResolution: true,
    );
    if (bitClock == null || wordSelect == null || data == null) return null;

    var settings = I2sDecoderSettings.fromAssignment(assignment);
    // Manual assignments only provide the role mapping. Derive the slot
    // geometry from the measured BCLK and WS frequencies when it is missing.
    if (assignment.settings['slotBits'] == null ||
        assignment.settings['frameBits'] == null) {
      final bclkFeatures = SignalFeatureExtractor.featuresFromEdges(bitClock);
      final wsFeatures = SignalFeatureExtractor.featuresFromEdges(wordSelect);
      if (bclkFeatures != null &&
          wsFeatures != null &&
          wsFeatures.medianFrequencyHz > 0) {
        final ratio =
            bclkFeatures.medianFrequencyHz / wsFeatures.medianFrequencyHz;
        final frameBits = ratio.round();
        if (frameBits >= 2 && frameBits <= 64 && frameBits.isEven) {
          settings = settings.copyWith(
            frameBits: assignment.settings['frameBits'] == null
                ? frameBits
                : null,
            slotBits: assignment.settings['slotBits'] == null
                ? (frameBits ~/ 2).clamp(1, 32).toInt()
                : null,
          );
        }
      }
    }

    // With "Auto" word length, decode the full slot and infer the data width
    // from constant padding bits. Right-justified data cannot be inferred this
    // way, so it keeps the full slot width.
    final bool autoWordLength =
        assignment.settings['wordLength'] == null &&
        settings.format != I2sFormat.rightJustified;
    if (autoWordLength) {
      final previewBits = math.max(1, settings.slotBits);
      final previewSettings = settings.copyWith(wordLength: previewBits);
      final previewAssignment = assignment.copyWith(
        settings: previewSettings.toMap(),
      );
      final preview = decodeFromEdges(
        assignment: previewAssignment,
        settings: previewSettings,
        bitClock: bitClock,
        wordSelect: wordSelect,
        data: data,
        maxWords: 64,
      );
      final inferred = preview != null && preview.items.isNotEmpty
          ? inferWordLength(preview.items, previewBits)
          : previewBits;
      settings = settings.copyWith(wordLength: inferred);
    }

    final effectiveAssignment = assignment.copyWith(settings: settings.toMap());
    return decodeFromEdges(
      assignment: effectiveAssignment,
      settings: settings,
      bitClock: bitClock,
      wordSelect: wordSelect,
      data: data,
    );
  }

  /// Decodes words from already-built edge lists.
  static ProtocolDecodeResult? decodeFromEdges({
    required ProtocolAssignment assignment,
    required I2sDecoderSettings settings,
    required DigitalEdgeList bitClock,
    required DigitalEdgeList wordSelect,
    required DigitalEdgeList data,
    int maxWords = 100000,
  }) {
    if (settings.frameBits < settings.slotBits * 2) return null;
    if (settings.wordLength <= 0 ||
        settings.wordLength > settings.slotBits ||
        settings.slotBits <= 0) {
      return null;
    }
    final wsFeatures = SignalFeatureExtractor.featuresFromEdges(wordSelect);
    if (wsFeatures == null) return null;
    final bclkFeatures = SignalFeatureExtractor.featuresFromEdges(bitClock);
    if (bclkFeatures == null || bclkFeatures.medianPeriodSamples <= 0) {
      return null;
    }

    final Uint32List sampleEdges = settings.sampleOnRisingEdge
        ? bitClock.risingSamples
        : bitClock.fallingSamples;
    if (sampleEdges.isEmpty) return null;

    // The frame-sync shape and the data alignment are independent. Philips
    // I2S and left-justified data use a 50 % word clock; PCM short uses a
    // one-BCLK pulse per frame. Both shapes are decoded with the alignment
    // selected by [settings.format].
    final _I2sSyncInfo? sync = _classifyI2sSync(
      wordSelect: wordSelect,
      bitPeriodSamples: bclkFeatures.medianPeriodSamples,
      frameBits: settings.frameBits,
      slotBits: settings.slotBits,
    );
    final List<_I2sSlot> slots = sync?.shape == _I2sSyncShape.short
        ? _shortFrameSlots(
            wordSelect: wordSelect,
            sampleEdges: sampleEdges,
            frameBits: settings.frameBits,
            slotBits: settings.slotBits,
            pulseHigh: sync!.pulseHigh,
            expectedPeriodSamples:
                settings.frameBits * bclkFeatures.medianPeriodSamples,
          )
        : _longFrameSlots(
            wordSelect: wordSelect,
            wordSelectHighIsLeft: settings.wordSelectHighIsLeft,
          );
    if (slots.isEmpty) return null;

    final items = <DecodedItem>[];
    var skipped = 0;
    for (final slot in slots) {
      if (items.length >= maxWords) break;
      final bool isLeft = slot.isLeft;
      if (settings.slotMode == I2sSlotMode.left && !isLeft) continue;
      if (settings.slotMode == I2sSlotMode.right && isLeft) continue;

      final int startEdgeIndex = _lowerBound(sampleEdges, slot.startSample);
      final int endEdgeIndex = _lowerBound(sampleEdges, slot.endSample);
      final int edgesInSlot = endEdgeIndex - startEdgeIndex;
      // A source or the digital receiver can stretch a frame-sync half-frame,
      // so one slot may contain more BCLK edges than the nominal slot width
      // (captured example: 30 edges in a 24-bit slot). Standard, PCM short and
      // left-justified words start at the slot boundary; the extra trailing
      // edges are padding and must not hide the word. Right-justified words
      // are anchored to the slot end and keep requiring the nominal width.
      if (edgesInSlot < settings.wordLength) {
        skipped++;
        continue;
      }
      if (settings.format == I2sFormat.rightJustified &&
          (edgesInSlot - settings.slotBits).abs() > 2) {
        skipped++;
        continue;
      }

      final bool delayedMsb =
          settings.format == I2sFormat.i2s ||
          (settings.format == I2sFormat.pcmShort &&
              !settings.pcmShortMsbOnFirstEdge);
      final int firstBitIndex = switch (settings.format) {
        I2sFormat.i2s => 1,
        I2sFormat.pcmShort => settings.pcmShortMsbOnFirstEdge ? 0 : 1,
        I2sFormat.leftJustified => 0,
        I2sFormat.rightJustified => edgesInSlot - settings.wordLength,
      };
      // A delayed MSB transmits it one BCLK after the slot boundary. When the
      // word fills the slot completely, the LSB is launched at the slot
      // boundary and sampled on the first BCLK edge of the following slot, so
      // one sample edge beyond the slot still belongs to the word.
      final int usableEdges =
          edgesInSlot +
          (delayedMsb && settings.wordLength == settings.slotBits ? 1 : 0);
      if (firstBitIndex < 0 ||
          firstBitIndex + settings.wordLength > usableEdges ||
          startEdgeIndex + firstBitIndex + settings.wordLength >
              sampleEdges.length) {
        skipped++;
        continue;
      }

      var value = 0;
      var valid = true;
      var firstSample = -1;
      var lastSample = -1;
      for (var bit = 0; bit < settings.wordLength; bit++) {
        final int edgeSample =
            sampleEdges[startEdgeIndex + firstBitIndex + bit];
        if (!data.coversSample(edgeSample)) {
          valid = false;
          break;
        }
        final bool level = data.levelAtSample(edgeSample);
        value = settings.msbFirst
            ? (value << 1) | (level ? 1 : 0)
            : value | ((level ? 1 : 0) << bit);
        if (firstSample < 0) firstSample = edgeSample;
        lastSample = edgeSample;
      }
      if (!valid) {
        skipped++;
        continue;
      }

      final String channelLabel = isLeft ? 'L' : 'R';
      final int hexDigits = (settings.wordLength + 3) ~/ 4;
      final String hex = value
          .toRadixString(16)
          .toUpperCase()
          .padLeft(hexDigits, '0');
      items.add(
        DecodedItem(
          protocol: DigitalProtocol.i2s,
          channel: assignment.channels[ProtocolRole.data]!,
          startSeconds: wordSelect.timeForSample(slot.startSample),
          endSeconds: wordSelect.timeForSample(slot.endSample),
          label: '$channelLabel 0x$hex',
          value: value,
          bitCount: settings.wordLength,
          metadata: <String, Object?>{
            'slot': isLeft ? 'left' : 'right',
            'frameIndex': items.length ~/ 2,
            'format': settings.format.name,
            'sampleEdge': settings.sampleOnRisingEdge ? 'rising' : 'falling',
            'firstBitSample': firstSample,
            'lastBitSample': lastSample,
          },
        ),
      );
    }
    if (items.isEmpty) return null;

    final warnings = <String>[];
    if (skipped > 0) {
      warnings.add('$skipped half-frames were incomplete and ignored.');
    }
    if (!bitClock.fullResolution ||
        !wordSelect.fullResolution ||
        !data.fullResolution) {
      warnings.add(
        'Part of the capture was decimated; bit timing may be inaccurate.',
      );
    }
    if (data.edgeCount == 0) {
      warnings.add(
        'The data line is constant; decoded words reflect the idle level.',
      );
    }

    return ProtocolDecodeResult(
      assignment: assignment,
      items: List<DecodedItem>.unmodifiable(items),
      frameCount: settings.slotMode == I2sSlotMode.both
          ? items.length ~/ 2
          : items.length,
      framesPerSecond: wsFeatures.medianFrequencyHz > 0
          ? wsFeatures.medianFrequencyHz
          : null,
      wordLength: settings.wordLength,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  /// Infers the data word length from constant padding bits in a wider slot.
  ///
  /// [slotItems] must be decoded with MSB-first data, standard or left-
  /// justified format, where the padding bits follow the data bits (the
  /// low-order bits of the decoded value).
  static int inferWordLength(List<DecodedItem> slotItems, int slotBits) {
    if (slotItems.isEmpty || slotBits <= 0) return slotBits;
    final int allOnes = (1 << slotBits) - 1;
    var allZero = true;
    var allBitsSet = true;
    for (final item in slotItems) {
      final int value = item.value ?? 0;
      if (value != 0) allZero = false;
      if (value != allOnes) allBitsSet = false;
    }
    if (allZero || allBitsSet) return slotBits;

    const candidates = <int>[8, 12, 16, 20, 24, 32];
    for (final candidate in candidates) {
      if (candidate >= slotBits) continue;
      final int shift = slotBits - candidate;
      if (shift > 32) continue;
      final int mask = (1 << shift) - 1;
      var fits = true;
      for (final item in slotItems) {
        final int tail = (item.value ?? 0) & mask;
        if (tail != 0 && tail != mask) {
          fits = false;
          break;
        }
      }
      if (fits) return candidate;
    }
    return slotBits;
  }
}

/// Detects I2S buses and decodes them for validation.
class I2sProtocolDetector
    implements DigitalProtocolDetector, DigitalProtocolDecoder {
  const I2sProtocolDetector();

  @override
  DigitalProtocol get protocol => DigitalProtocol.i2s;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) => const I2sProtocolDecoder().decode(capture, assignment);

  @override
  List<ProtocolDetection> detect(
    DigitalCapture capture,
    List<ChannelSignalFeatures?> features,
  ) {
    final timebase = capture.timebase;
    if (timebase == null || timebase.sampleInterval <= 0) return const [];

    final channels = <ChannelSignalFeatures>[
      for (var channel = 0; channel < features.length; channel++)
        if (features[channel] != null) features[channel]!,
    ];
    if (channels.length < 3) return const [];

    final clocks = channels.where((feature) => feature.isClockLike).toList()
      ..sort((a, b) => b.medianFrequencyHz.compareTo(a.medianFrequencyHz));
    if (clocks.isEmpty) return const [];

    // The frame-sync line need not be a 50 % clock: PCM short uses a one-BCLK
    // pulse. Consider every channel with edges as a frame-sync candidate; the
    // frequency ratio, sync shape and data alignment checks reject the rest.
    final frameSyncCandidates = channels
        .where((feature) => feature.hasEdges && feature.medianFrequencyHz > 0)
        .toList();
    if (frameSyncCandidates.length < 2) return const [];

    final edgeCache = <int, DigitalEdgeList>{};
    DigitalEdgeList edgesFor(ChannelSignalFeatures feature) =>
        edgeCache.putIfAbsent(
          feature.channel,
          () =>
              SignalFeatureExtractor.buildEdges(
                capture,
                feature.channel,
                fullResolution: true,
              ) ??
              feature.edges,
        );

    final detections = <ProtocolDetection>[];
    for (final bclkFeature in clocks) {
      for (final wsFeature in frameSyncCandidates) {
        if (bclkFeature.channel == wsFeature.channel) continue;
        if (bclkFeature.medianFrequencyHz <= wsFeature.medianFrequencyHz) {
          continue;
        }
        final double rawRatio =
            bclkFeature.medianFrequencyHz / wsFeature.medianFrequencyHz;
        final int rawFrameBits = rawRatio.round();
        if (rawFrameBits < 16 || rawFrameBits > 4096) continue;
        if ((rawRatio - rawFrameBits).abs() / rawFrameBits > 0.02) continue;

        final DigitalEdgeList bclkEdges = edgesFor(bclkFeature);
        final DigitalEdgeList wsEdges = edgesFor(wsFeature);
        final ChannelSignalFeatures? refinedBclk =
            SignalFeatureExtractor.featuresFromEdges(bclkEdges);
        final ChannelSignalFeatures? refinedWs =
            SignalFeatureExtractor.featuresFromEdges(wsEdges);
        if (refinedBclk == null || refinedWs == null) continue;
        if (refinedBclk.medianFrequencyHz <= refinedWs.medianFrequencyHz) {
          continue;
        }
        final double ratio =
            refinedBclk.medianFrequencyHz / refinedWs.medianFrequencyHz;
        final int frameBits = ratio.round();
        if (frameBits < 16 || frameBits > 4096 || frameBits.isOdd) continue;
        final double ratioError = (ratio - frameBits).abs() / frameBits;
        if (ratioError > 0.01) continue;
        final double periodSamples = refinedBclk.medianPeriodSamples;
        if (periodSamples <= 1) continue;

        final Uint32List bclkMerged = bclkEdges.mergedSamples();
        final double wsAlignment = _alignedFraction(
          wsEdges.mergedSamples(),
          bclkMerged,
          periodSamples * 0.2,
        );
        if (wsAlignment < 0.8) continue;

        final int slotBits = frameBits ~/ 2;
        if (slotBits < 16 || slotBits > 32) continue;
        final _I2sSyncInfo? sync = _classifyI2sSync(
          wordSelect: wsEdges,
          bitPeriodSamples: periodSamples,
          frameBits: frameBits,
          slotBits: slotBits,
        );
        if (sync == null) continue;

        final candidates = <_I2sDataCandidate>[];
        for (final feature in channels) {
          if (feature.channel == bclkFeature.channel ||
              feature.channel == wsFeature.channel) {
            continue;
          }
          final DigitalEdgeList dataEdges = edgesFor(feature);
          candidates.add(
            _I2sDataCandidate(
              channel: feature.channel,
              edges: dataEdges,
              alignment: _DataAlignment.fromEdges(
                data: dataEdges,
                bitClock: bclkEdges,
                periodSamples: periodSamples,
              ),
            ),
          );
        }
        candidates.sort((a, b) {
          final byAlignment = b.alignment.score.compareTo(a.alignment.score);
          if (byAlignment != 0) return byAlignment;
          return b.edges.edgeCount.compareTo(a.edges.edgeCount);
        });

        ProtocolDetection? best;
        for (final candidate in candidates.take(6)) {
          final ProtocolDetection? detection = _evaluate(
            bclkFeature: refinedBclk,
            wsFeature: refinedWs,
            bclkEdges: bclkEdges,
            wsEdges: wsEdges,
            dataCandidate: candidate,
            frameBits: frameBits,
            slotBits: slotBits,
            ratioError: ratioError,
            wsAlignment: wsAlignment,
            syncShape: sync.shape,
            narrowPulseBits: sync.narrowBits,
          );
          if (detection == null) continue;
          if (best == null || detection.confidence > best.confidence) {
            best = detection;
          }
        }
        if (best != null) detections.add(best);
      }
    }

    final byAssignment = <String, ProtocolDetection>{};
    for (final detection in detections) {
      final String key = _assignmentKey(detection.assignment);
      final ProtocolDetection? existing = byAssignment[key];
      if (existing == null || detection.confidence > existing.confidence) {
        byAssignment[key] = detection;
      }
    }
    final result = byAssignment.values.toList()
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    return List<ProtocolDetection>.unmodifiable(result);
  }

  ProtocolDetection? _evaluate({
    required ChannelSignalFeatures bclkFeature,
    required ChannelSignalFeatures wsFeature,
    required DigitalEdgeList bclkEdges,
    required DigitalEdgeList wsEdges,
    required _I2sDataCandidate dataCandidate,
    required int frameBits,
    required int slotBits,
    required double ratioError,
    required double wsAlignment,
    required _I2sSyncShape syncShape,
    required double narrowPulseBits,
  }) {
    // The frame sync determines whether this is a 50 % word clock (Philips
    // I2S, left-justified) or a PCM short pulse. The data alignment is a
    // separate property: Philips I2S delays the MSB by one BCLK, while
    // left-justified and PCM mode B start on the first sampling edge. Try the
    // alignments that fit the measured shape and keep the one with the
    // clearest word structure (constant padding bits in wider slots).
    final int previewBits = slotBits;
    if (previewBits < 8) return null;
    final bool sampleOnRisingEdge =
        !dataCandidate.alignment.launchesOnRisingEdge;
    final baseSettings = I2sDecoderSettings(
      wordLength: previewBits,
      slotBits: slotBits,
      frameBits: frameBits,
      sampleOnRisingEdge: sampleOnRisingEdge,
    );
    final baseAssignment = ProtocolAssignment(
      protocol: DigitalProtocol.i2s,
      channels: <ProtocolRole, int>{
        ProtocolRole.bitClock: bclkFeature.channel,
        ProtocolRole.frameSync: wsFeature.channel,
        ProtocolRole.data: dataCandidate.channel,
      },
      settings: baseSettings.toMap(),
    );

    final candidates = syncShape == _I2sSyncShape.short
        ? const <({I2sFormat format, bool firstEdge})>[
            (format: I2sFormat.pcmShort, firstEdge: false),
            (format: I2sFormat.pcmShort, firstEdge: true),
          ]
        : const <({I2sFormat format, bool firstEdge})>[
            (format: I2sFormat.i2s, firstEdge: false),
            (format: I2sFormat.leftJustified, firstEdge: true),
          ];

    ({I2sDecoderSettings settings, int wordLength, double score})? best;
    for (final candidate in candidates) {
      final settings = baseSettings.copyWith(
        format: candidate.format,
        pcmShortMsbOnFirstEdge: candidate.firstEdge,
      );
      final preview = I2sProtocolDecoder.decodeFromEdges(
        assignment: baseAssignment.copyWith(settings: settings.toMap()),
        settings: settings,
        bitClock: bclkEdges,
        wordSelect: wsEdges,
        data: dataCandidate.edges,
        maxWords: 64,
      );
      if (preview == null || preview.items.length < 4) continue;
      final int inferred = I2sProtocolDecoder.inferWordLength(
        preview.items,
        previewBits,
      );
      final int constantBits = _constantLowBitRun(preview.items, previewBits);
      // A narrower inferred word means constant padding confirms the
      // alignment; the constant-bit run breaks ties between candidates whose
      // data fills the slot completely.
      final double score =
          (previewBits - inferred).toDouble() + constantBits / previewBits;
      if (best == null || score > best.score) {
        best = (settings: settings, wordLength: inferred, score: score);
      }
    }
    if (best == null) return null;

    final int wordLength = best.wordLength;
    final settings = best.settings.copyWith(wordLength: wordLength);
    final assignment = baseAssignment.copyWith(settings: settings.toMap());
    final decode = I2sProtocolDecoder.decodeFromEdges(
      assignment: assignment,
      settings: settings,
      bitClock: bclkEdges,
      wordSelect: wsEdges,
      data: dataCandidate.edges,
    );
    if (decode == null || decode.items.isEmpty) return null;

    final bool fullResolution =
        bclkEdges.fullResolution &&
        wsEdges.fullResolution &&
        dataCandidate.edges.fullResolution;
    final double effectiveInterval = bclkEdges.fullResolution
        ? bclkFeature.sampleIntervalSeconds
        : bclkFeature.effectiveSampleIntervalSeconds;
    final double samplesPerBit =
        effectiveInterval > 0 && bclkFeature.medianFrequencyHz > 0
        ? 1 / (effectiveInterval * bclkFeature.medianFrequencyHz)
        : 0;
    final double confidence = _confidence(
      bclkFeature: bclkFeature,
      ratioError: ratioError,
      wsAlignment: wsAlignment,
      dataAlignment: dataCandidate.alignment.score,
      dataHasEdges: dataCandidate.edges.edgeCount > 0,
      decodedWords: decode.items.length,
      fullResolution: fullResolution,
      samplesPerBit: samplesPerBit,
    );

    final warnings = <String>[...decode.warnings];
    if (effectiveInterval > 0 && bclkFeature.medianFrequencyHz > 0) {
      if (samplesPerBit < 5) {
        warnings.add(
          'Only ${samplesPerBit.toStringAsFixed(1)} samples per BCLK period; '
          'the scope undersampled the bus.',
        );
      } else if (samplesPerBit < 10) {
        warnings.add(
          '${samplesPerBit.toStringAsFixed(1)} samples per BCLK period; '
          'edge timing is marginal.',
        );
      }
    }
    if (dataCandidate.edges.edgeCount == 0) {
      warnings.add(
        'The data line is constant; no data activity was validated.',
      );
    }
    final evidence = <String>[
      'BCLK ${digitalChannelName(bclkFeature.channel)}: '
          '${_formatFrequency(bclkFeature.medianFrequencyHz)}, '
          'jitter ${bclkFeature.periodJitterPercent.toStringAsFixed(1)} %, '
          'duty ${bclkFeature.dutyPercent.toStringAsFixed(1)} %',
      'WS ${digitalChannelName(wsFeature.channel)}: '
          '${_formatFrequency(wsFeature.medianFrequencyHz)}, '
          'BCLK/WS = $frameBits',
      'WS edges aligned to BCLK: ${(wsAlignment * 100).toStringAsFixed(1)} %',
      'Data ${digitalChannelName(dataCandidate.channel)}: '
          '${(dataCandidate.alignment.launchAlignment * 100).toStringAsFixed(1)} % '
          'of edges on the launching BCLK edge',
      'Decoded ${decode.items.length} words '
          '(${decode.frameCount} stereo frames), word length $wordLength bit',
      'Sample edge: ${sampleOnRisingEdge ? 'rising' : 'falling'}',
      syncShape == _I2sSyncShape.short
          ? 'Frame sync: ${narrowPulseBits.toStringAsFixed(1)} BCLK pulse'
          : 'Frame sync: 50 % duty',
      'Format: ${settings.format.label}, MSB on the '
          '${settings.pcmShortMsbOnFirstEdge ? 'first' : 'second'} BCLK edge',
    ];
    if (wordLength < previewBits) {
      evidence.add(
        'Word length $wordLength bit inferred from constant padding bits in '
        '$slotBits-bit slots.',
      );
    }

    return ProtocolDetection(
      assignment: assignment,
      confidence: confidence,
      evidence: List<String>.unmodifiable(evidence),
      decode: decode,
      warnings: List<String>.unmodifiable(warnings),
    );
  }
}

@immutable
class _WordSelectEdge {
  const _WordSelectEdge(this.sample, this.levelAfter);

  final int sample;
  final bool levelAfter;
}

/// Shape of the I2S frame-sync line.
enum _I2sSyncShape { long, short }

/// Classified frame-sync geometry of one capture.
@immutable
class _I2sSyncInfo {
  const _I2sSyncInfo({
    required this.shape,
    required this.pulseHigh,
    required this.narrowBits,
    required this.wideBits,
  });

  final _I2sSyncShape shape;

  /// Level of the narrow pulse; only meaningful for [_I2sSyncShape.short].
  final bool pulseHigh;

  /// Width of the narrower level in BCLK periods.
  final double narrowBits;

  /// Width of the wider level in BCLK periods.
  final double wideBits;
}

/// One half-frame slot with its sample span and channel side.
@immutable
class _I2sSlot {
  const _I2sSlot({
    required this.startSample,
    required this.endSample,
    required this.isLeft,
  });

  final int startSample;
  final int endSample;
  final bool isLeft;
}

/// Classifies the frame sync as a 50 % word clock or a short PCM pulse.
_I2sSyncInfo? _classifyI2sSync({
  required DigitalEdgeList wordSelect,
  required double bitPeriodSamples,
  required int frameBits,
  required int slotBits,
}) {
  if (bitPeriodSamples <= 0 || frameBits < slotBits * 2) return null;
  final ({double? high, double? low}) widths = _medianPulseWidths(wordSelect);
  final double? highSamples = widths.high;
  final double? lowSamples = widths.low;
  if (highSamples == null || lowSamples == null) return null;
  final double highBits = highSamples / bitPeriodSamples;
  final double lowBits = lowSamples / bitPeriodSamples;
  final double narrow = math.min(highBits, lowBits);
  final double wide = math.max(highBits, lowBits);
  final bool pulseHigh = highBits <= lowBits;

  // A 50 % word clock has both levels close to one slot width.
  final double longMin = slotBits * 0.55;
  final double longMax = frameBits * 0.75;
  if (narrow >= longMin && wide <= longMax) {
    return _I2sSyncInfo(
      shape: _I2sSyncShape.long,
      pulseHigh: pulseHigh,
      narrowBits: narrow,
      wideBits: wide,
    );
  }

  // PCM short uses a one-BCLK pulse; allow a little receiver stretching.
  final double shortLimit = math.max(2.5, slotBits * 0.25);
  if (narrow <= shortLimit && wide >= frameBits - shortLimit) {
    return _I2sSyncInfo(
      shape: _I2sSyncShape.short,
      pulseHigh: pulseHigh,
      narrowBits: narrow,
      wideBits: wide,
    );
  }
  return null;
}

/// Median widths of the high and low frame-sync levels in samples.
({double? high, double? low}) _medianPulseWidths(DigitalEdgeList edges) {
  final Uint32List merged = edges.mergedSamples();
  if (merged.length < 3) return (high: null, low: null);
  final high = <double>[];
  final low = <double>[];
  var level = !edges.initialLevel;
  var previous = merged.first;
  for (var index = 1; index < merged.length; index++) {
    final double width = (merged[index] - previous).toDouble();
    if (level) {
      high.add(width);
    } else {
      low.add(width);
    }
    previous = merged[index];
    level = !level;
  }
  return (high: _medianDouble(high), low: _medianDouble(low));
}

/// Splits a 50 % frame-sync line at every transition, as before.
List<_I2sSlot> _longFrameSlots({
  required DigitalEdgeList wordSelect,
  required bool wordSelectHighIsLeft,
}) {
  final List<_WordSelectEdge> edges = _wordSelectEdges(wordSelect);
  final slots = <_I2sSlot>[];
  for (var index = 0; index + 1 < edges.length; index++) {
    final _WordSelectEdge start = edges[index];
    final _WordSelectEdge end = edges[index + 1];
    if (end.sample <= start.sample) continue;
    final bool isLeft = wordSelectHighIsLeft
        ? start.levelAfter
        : !start.levelAfter;
    slots.add(
      _I2sSlot(
        startSample: start.sample,
        endSample: end.sample,
        isLeft: isLeft,
      ),
    );
  }
  return slots;
}

/// Builds slots for a PCM short frame sync: one narrow pulse per frame.
///
/// The pulse marks the left slot; the right slot starts [slotBits] BCLK
/// periods later. The pulse level does not select the channel side; it only
/// determines which edge starts a frame.
List<_I2sSlot> _shortFrameSlots({
  required DigitalEdgeList wordSelect,
  required Uint32List sampleEdges,
  required int frameBits,
  required int slotBits,
  required bool pulseHigh,
  required double expectedPeriodSamples,
}) {
  final Uint32List merged = wordSelect.mergedSamples();
  if (merged.length < 4 || expectedPeriodSamples <= 0) return const [];
  final starts = <int>[];
  // The record may begin exactly at a frame start, so the leading edge of the
  // first pulse is missing from the transition list.
  if (wordSelect.pointCount > 0 && wordSelect.initialLevel == pulseHigh) {
    starts.add(0);
  }
  var level = wordSelect.initialLevel;
  for (final int sample in merged) {
    level = !level;
    if (level == pulseHigh) starts.add(sample);
  }
  if (starts.length < 2) return const [];

  // Drop glitch pulses that follow a real frame start much too closely.
  final double minimumGap = expectedPeriodSamples * 0.5;
  final filtered = <int>[];
  for (final int start in starts) {
    if (filtered.isEmpty || start - filtered.last >= minimumGap) {
      filtered.add(start);
    }
  }
  if (filtered.length < 2) return const [];

  final slots = <_I2sSlot>[];
  for (var index = 0; index + 1 < filtered.length; index++) {
    final int start = filtered[index];
    final int end = filtered[index + 1];
    final double gap = (end - start).toDouble();
    if (gap < expectedPeriodSamples * 0.75 ||
        gap > expectedPeriodSamples * 1.6) {
      continue;
    }
    final int startEdgeIndex = _lowerBound(sampleEdges, start);
    final int endEdgeIndex = _lowerBound(sampleEdges, end);
    if (endEdgeIndex - startEdgeIndex < slotBits * 2 - 2) continue;
    final int middleIndex = startEdgeIndex + slotBits;
    if (middleIndex >= endEdgeIndex) continue;
    final int middleSample = sampleEdges[middleIndex];
    slots
      ..add(_I2sSlot(startSample: start, endSample: middleSample, isLeft: true))
      ..add(_I2sSlot(startSample: middleSample, endSample: end, isLeft: false));
  }
  return slots;
}

double? _medianDouble(List<double> values) {
  if (values.isEmpty) return null;
  final sorted = List<double>.of(values)..sort();
  final int middle = sorted.length >> 1;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}

@immutable
class _I2sDataCandidate {
  const _I2sDataCandidate({
    required this.channel,
    required this.edges,
    required this.alignment,
  });

  final int channel;
  final DigitalEdgeList edges;
  final _DataAlignment alignment;
}

/// Alignment of a data line to the two BCLK edge polarities.
///
/// I2S data changes on one clock edge (the launching edge) and must be stable
/// on the other (the sampling edge). A valid data line therefore has a high
/// [launchAlignment] and a low [sampleAlignment].
@immutable
class _DataAlignment {
  const _DataAlignment({
    required this.launchAlignment,
    required this.sampleAlignment,
    required this.launchesOnRisingEdge,
  });

  factory _DataAlignment.fromEdges({
    required DigitalEdgeList data,
    required DigitalEdgeList bitClock,
    required double periodSamples,
  }) {
    if (data.edgeCount == 0 || periodSamples <= 0) {
      return const _DataAlignment(
        launchAlignment: 0,
        sampleAlignment: 0,
        launchesOnRisingEdge: false,
      );
    }
    final double tolerance = periodSamples * 0.15;
    final Uint32List dataEdges = data.mergedSamples();
    final double rising = _alignedFraction(
      dataEdges,
      bitClock.risingSamples,
      tolerance,
    );
    final double falling = _alignedFraction(
      dataEdges,
      bitClock.fallingSamples,
      tolerance,
    );
    return _DataAlignment(
      launchAlignment: math.max(rising, falling),
      sampleAlignment: math.min(rising, falling),
      launchesOnRisingEdge: rising > falling,
    );
  }

  final double launchAlignment;
  final double sampleAlignment;
  final bool launchesOnRisingEdge;

  /// High when the data changes on one edge and is quiet on the other.
  double get score =>
      (launchAlignment * (1 - sampleAlignment)).clamp(0.0, 1.0).toDouble();
}

double _confidence({
  required ChannelSignalFeatures bclkFeature,
  required double ratioError,
  required double wsAlignment,
  required double dataAlignment,
  required bool dataHasEdges,
  required int decodedWords,
  required bool fullResolution,
  required double samplesPerBit,
}) {
  final double jitterScore =
      (1 - (bclkFeature.periodJitterPercent / 5).clamp(0.0, 1.0)).toDouble();
  final double dutyScore =
      (1 - ((bclkFeature.dutyPercent - 50).abs() / 20).clamp(0.0, 1.0))
          .toDouble();
  final double clockScore = jitterScore * 0.6 + dutyScore * 0.4;
  final double ratioScore = (1 - (ratioError / 0.01).clamp(0.0, 1.0))
      .toDouble();
  final double decodeScore = (decodedWords / 16).clamp(0.0, 1.0).toDouble();
  var confidence =
      0.10 * clockScore +
      0.15 * ratioScore +
      0.25 * wsAlignment +
      0.35 * dataAlignment +
      0.15 * decodeScore;
  // Data alignment is the only structural check that distinguishes I2S data
  // from an unrelated periodic line, so it gates the final confidence. A line
  // without a single edge (constant level) says nothing either way: keep the
  // candidate detectable so a silent bus is still recognized, at reduced
  // confidence and with a warning. An active line that is not aligned to a
  // launching BCLK edge stays strongly suppressed.
  confidence *= dataHasEdges ? 0.2 + 0.8 * dataAlignment : 0.75;
  if (!fullResolution) confidence *= 0.85;
  if (samplesPerBit > 0 && samplesPerBit < 5) confidence *= 0.6;
  return confidence.clamp(0.0, 0.99).toDouble();
}

List<_WordSelectEdge> _wordSelectEdges(DigitalEdgeList edges) {
  final result = <_WordSelectEdge>[];
  if (edges.pointCount <= 0) return result;
  if (edges.edgeCount == 0) {
    result
      ..add(_WordSelectEdge(0, edges.initialLevel))
      ..add(_WordSelectEdge(edges.pointCount, edges.initialLevel));
    return result;
  }

  final rising = edges.risingSamples;
  final falling = edges.fallingSamples;
  final int firstActual = math.min(
    rising.isEmpty ? 1 << 30 : rising.first,
    falling.isEmpty ? 1 << 30 : falling.first,
  );
  // Treat the record start as a slot boundary. If the record starts mid-slot
  // the partial half-frame is rejected by the slot-length check.
  if (firstActual > 0) {
    result.add(_WordSelectEdge(0, edges.initialLevel));
  }

  var risingIndex = 0;
  var fallingIndex = 0;
  while (risingIndex < rising.length && fallingIndex < falling.length) {
    if (rising[risingIndex] < falling[fallingIndex]) {
      result.add(_WordSelectEdge(rising[risingIndex++], true));
    } else if (falling[fallingIndex] < rising[risingIndex]) {
      result.add(_WordSelectEdge(falling[fallingIndex++], false));
    } else {
      // Ambiguous same-sample edges; count the low level once.
      result.add(_WordSelectEdge(rising[risingIndex], false));
      risingIndex++;
      fallingIndex++;
    }
  }
  while (risingIndex < rising.length) {
    result.add(_WordSelectEdge(rising[risingIndex++], true));
  }
  while (fallingIndex < falling.length) {
    result.add(_WordSelectEdge(falling[fallingIndex++], false));
  }

  // The record end closes the last slot. Partial trailing slots are rejected
  // by the slot-length check.
  final int endSample = edges.pointCount;
  if (endSample > result.last.sample) {
    result.add(_WordSelectEdge(endSample, edges.levelAtSample(endSample - 1)));
  }
  return result;
}

int _lowerBound(Uint32List values, int limit) {
  var low = 0;
  var high = values.length;
  while (low < high) {
    final int middle = (low + high) >> 1;
    if (values[middle] < limit) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

double _alignedFraction(
  Uint32List line,
  Uint32List clock,
  double toleranceSamples,
) {
  if (line.isEmpty || clock.isEmpty) return 0;
  var aligned = 0;
  for (final int sample in line) {
    if (_nearestDistance(clock, sample) <= toleranceSamples) aligned++;
  }
  return aligned / line.length;
}

int _nearestDistance(Uint32List sorted, int sample) {
  final int index = _lowerBound(sorted, sample);
  var best = 1 << 30;
  if (index < sorted.length) best = sorted[index] - sample;
  if (index > 0) {
    final int before = sample - sorted[index - 1];
    if (before < best) best = before;
  }
  return best;
}

int _readInt(Object? value, int fallback) =>
    value is num && value.isFinite ? value.round() : fallback;

/// Number of constant low-order bits shared by all decoded [items].
///
/// A correct data alignment keeps the padding bits of narrow words constant
/// while a one-bit-shifted alignment pulls varying data bits into that run.
int _constantLowBitRun(List<DecodedItem> items, int bitCount) {
  if (items.isEmpty) return 0;
  var run = 0;
  for (var bit = 0; bit < bitCount; bit++) {
    final int mask = 1 << bit;
    final bool first = ((items.first.value ?? 0) & mask) != 0;
    var constant = true;
    for (var index = 1; index < items.length; index++) {
      if ((((items[index].value ?? 0) & mask) != 0) != first) {
        constant = false;
        break;
      }
    }
    if (!constant) break;
    run++;
  }
  return run;
}

String _formatFrequency(double hertz) {
  if (!hertz.isFinite || hertz <= 0) return '—';
  if (hertz >= 1e6) return '${(hertz / 1e6).toStringAsFixed(3)} MHz';
  if (hertz >= 1e3) return '${(hertz / 1e3).toStringAsFixed(3)} kHz';
  return '${hertz.toStringAsFixed(1)} Hz';
}

String _assignmentKey(ProtocolAssignment assignment) => [
  assignment.protocol.name,
  assignment.channels[ProtocolRole.bitClock],
  assignment.channels[ProtocolRole.frameSync],
  assignment.channels[ProtocolRole.data],
].join(':');
