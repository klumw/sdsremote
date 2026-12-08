import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../digital_models.dart';
import 'protocol_detector.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// SPI clock polarity and phase combinations.
enum SpiMode {
  mode0('Mode 0', idleHigh: false, sampleOnRising: true),
  mode1('Mode 1', idleHigh: false, sampleOnRising: false),
  mode2('Mode 2', idleHigh: true, sampleOnRising: false),
  mode3('Mode 3', idleHigh: true, sampleOnRising: true);

  const SpiMode(
    this.label, {
    required this.idleHigh,
    required this.sampleOnRising,
  });

  /// Short display name used by the control panel and the report.
  final String label;

  /// Clock polarity: whether the clock idles high.
  final bool idleHigh;

  /// Whether the clock is sampled on its rising edge.
  final bool sampleOnRising;

  /// Reads the `mode` setting; unknown values fall back to mode 0.
  static SpiMode fromName(Object? value) {
    switch (value?.toString().toLowerCase()) {
      case 'mode1':
      case '1':
        return SpiMode.mode1;
      case 'mode2':
      case '2':
        return SpiMode.mode2;
      case 'mode3':
      case '3':
        return SpiMode.mode3;
      default:
        return SpiMode.mode0;
    }
  }

  /// Mode described by a sampling edge and a clock idle level.
  static SpiMode forEdges({
    required bool sampleOnRising,
    required bool clockIdleHigh,
  }) => switch ((sampleOnRising, clockIdleHigh)) {
    (true, false) => SpiMode.mode0,
    (false, false) => SpiMode.mode1,
    (false, true) => SpiMode.mode2,
    (true, true) => SpiMode.mode3,
  };
}

/// Decoder settings of one SPI assignment.
@immutable
class SpiDecoderSettings {
  const SpiDecoderSettings({
    this.mode = SpiMode.mode0,
    this.wordLength = 8,
    this.msbFirst = true,
    this.chipSelectActiveLow = true,
  });

  factory SpiDecoderSettings.fromAssignment(ProtocolAssignment assignment) {
    final int wordLength = _readInt(
      assignment.settings['wordLength'],
      8,
    ).clamp(1, 32).toInt();
    return SpiDecoderSettings(
      mode: SpiMode.fromName(assignment.settings['mode']),
      wordLength: wordLength,
      msbFirst: assignment.settings['bitOrder'] != 'lsbFirst',
      chipSelectActiveLow: assignment.settings['csActiveLow'] != false,
    );
  }

  /// SPI mode, combining the clock polarity and the sampling phase.
  final SpiMode mode;

  /// Number of data bits per decoded word.
  final int wordLength;

  /// Whether the MSB is transmitted first.
  final bool msbFirst;

  /// Whether the chip-select line is active low.
  final bool chipSelectActiveLow;

  bool get sampleOnRising => mode.sampleOnRising;

  SpiDecoderSettings copyWith({
    SpiMode? mode,
    int? wordLength,
    bool? msbFirst,
    bool? chipSelectActiveLow,
  }) => SpiDecoderSettings(
    mode: mode ?? this.mode,
    wordLength: wordLength ?? this.wordLength,
    msbFirst: msbFirst ?? this.msbFirst,
    chipSelectActiveLow: chipSelectActiveLow ?? this.chipSelectActiveLow,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    'mode': mode.name,
    'wordLength': wordLength,
    'bitOrder': msbFirst ? 'msbFirst' : 'lsbFirst',
    'csActiveLow': chipSelectActiveLow,
  };
}

/// Decodes SPI words from full-resolution SCLK, CS and data edge lists.
///
/// Chip-select frames delimit the transfers. Every [wordLength] sampling
/// edges inside a frame form one word per assigned data line. MOSI and MISO
/// are decoded independently; their direction cannot be derived from the
/// signal timing.
class SpiProtocolDecoder implements DigitalProtocolDecoder {
  const SpiProtocolDecoder();

  @override
  DigitalProtocol get protocol => DigitalProtocol.spi;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    final int? clockChannel = assignment.channels[ProtocolRole.clock];
    final int? chipSelectChannel = assignment.channels[ProtocolRole.chipSelect];
    final int? mosiChannel = assignment.channels[ProtocolRole.mosi];
    final int? misoChannel = assignment.channels[ProtocolRole.miso];
    if (clockChannel == null || (mosiChannel == null && misoChannel == null)) {
      return null;
    }
    final usedChannels = <int>{
      clockChannel,
      ?chipSelectChannel,
      ?mosiChannel,
      ?misoChannel,
    };
    final expectedChannels =
        1 +
        (chipSelectChannel != null ? 1 : 0) +
        (mosiChannel != null ? 1 : 0) +
        (misoChannel != null ? 1 : 0);
    if (usedChannels.length != expectedChannels) return null;

    final clock = SignalFeatureExtractor.buildEdges(
      capture,
      clockChannel,
      fullResolution: true,
    );
    final chipSelect = chipSelectChannel == null
        ? null
        : SignalFeatureExtractor.buildEdges(
            capture,
            chipSelectChannel,
            fullResolution: true,
          );
    final mosi = mosiChannel == null
        ? null
        : SignalFeatureExtractor.buildEdges(
            capture,
            mosiChannel,
            fullResolution: true,
          );
    final miso = misoChannel == null
        ? null
        : SignalFeatureExtractor.buildEdges(
            capture,
            misoChannel,
            fullResolution: true,
          );
    if (clock == null ||
        (chipSelectChannel != null && chipSelect == null) ||
        (mosiChannel != null && mosi == null) ||
        (misoChannel != null && miso == null)) {
      return null;
    }

    final ChannelSignalFeatures? clockFeatures =
        SignalFeatureExtractor.featuresFromEdges(clock);
    if (clockFeatures == null || clockFeatures.medianFrequencyHz <= 0) {
      return null;
    }
    final double periodSamples = clockFeatures.medianPeriodSamples;
    if (periodSamples <= 0) return null;

    var settings = SpiDecoderSettings.fromAssignment(assignment);
    // The chip-select polarity is not visible in the role mapping. When it is
    // not configured, use the level that frames the clock activity.
    if (assignment.settings['csActiveLow'] == null && chipSelect != null) {
      settings = settings.copyWith(
        chipSelectActiveLow: _inferChipSelectActiveLow(
          clock: clock,
          chipSelect: chipSelect,
          periodSamples: periodSamples,
        ),
      );
    }
    final List<_SpiTransfer> transfers = _transfers(
      chipSelect: chipSelect,
      activeLow: settings.chipSelectActiveLow,
      minPulseSamples: math.max(2, (periodSamples * 0.25).round()),
      pointCount: clock.pointCount,
    );
    if (chipSelect != null && transfers.isEmpty) return null;

    // Manual assignments only provide the role mapping. Derive the mode and
    // the word length from the measured signals when they are not configured.
    if (assignment.settings['mode'] == null) {
      // The master defines the SPI mode. When MOSI is assigned, derive the
      // sampling edge from it first: MISO is driven by the slave, and a slave
      // that runs a different mode shows the opposite launch edge.
      final bool? fromMosi = mosi == null
          ? null
          : _inferSampleOnRising(
              clock: clock,
              dataLines: <DigitalEdgeList>[mosi],
              transfers: transfers,
              periodSamples: periodSamples,
            );
      final bool sampleOnRising =
          fromMosi ??
          _inferSampleOnRising(
            clock: clock,
            dataLines: <DigitalEdgeList>[?mosi, ?miso],
            transfers: transfers,
            periodSamples: periodSamples,
          ) ??
          true;
      final bool idleHigh = _clockIdleHigh(clock, transfers);
      settings = settings.copyWith(
        mode: SpiMode.forEdges(
          sampleOnRising: sampleOnRising,
          clockIdleHigh: idleHigh,
        ),
      );
    }

    if (assignment.settings['wordLength'] == null) {
      final List<int> sampleEdges = _filteredSamplingEdges(
        clock,
        settings.sampleOnRising,
        periodSamples,
      );
      final int typical = _typicalWordLength(sampleEdges, transfers);
      final previewSettings = settings.copyWith(wordLength: typical);
      final ProtocolDecodeResult? preview = decodeFromEdges(
        assignment: assignment.copyWith(settings: previewSettings.toMap()),
        settings: previewSettings,
        clock: clock,
        chipSelect: chipSelect,
        mosi: mosi,
        miso: miso,
        maxWords: 64,
      );
      final int inferred = preview != null && preview.items.isNotEmpty
          ? inferWordLength(preview.items, typical, msbFirst: settings.msbFirst)
          : typical;
      settings = settings.copyWith(wordLength: inferred);
    }

    final effectiveAssignment = assignment.copyWith(settings: settings.toMap());
    return decodeFromEdges(
      assignment: effectiveAssignment,
      settings: settings,
      clock: clock,
      chipSelect: chipSelect,
      mosi: mosi,
      miso: miso,
    );
  }

  /// Decodes words from already-built edge lists.
  static ProtocolDecodeResult? decodeFromEdges({
    required ProtocolAssignment assignment,
    required SpiDecoderSettings settings,
    required DigitalEdgeList clock,
    DigitalEdgeList? chipSelect,
    DigitalEdgeList? mosi,
    DigitalEdgeList? miso,
    int maxWords = 100000,
  }) {
    if (mosi == null && miso == null) return null;
    if (clock.pointCount <= 0) return null;
    final ChannelSignalFeatures? clockFeatures =
        SignalFeatureExtractor.featuresFromEdges(clock);
    if (clockFeatures == null || clockFeatures.medianFrequencyHz <= 0) {
      return null;
    }
    final double periodSamples = clockFeatures.medianPeriodSamples;
    if (periodSamples <= 0) return null;

    final List<int> sampleEdges = _filteredSamplingEdges(
      clock,
      settings.sampleOnRising,
      periodSamples,
    );
    if (sampleEdges.length < settings.wordLength) return null;

    final List<_SpiTransfer> transfers = _transfers(
      chipSelect: chipSelect,
      activeLow: settings.chipSelectActiveLow,
      minPulseSamples: math.max(2, (periodSamples * 0.25).round()),
      pointCount: clock.pointCount,
    );
    if (chipSelect != null && transfers.isEmpty) return null;

    final dataLines = <_SpiDataLine>[
      if (mosi != null) _SpiDataLine(role: ProtocolRole.mosi, edges: mosi),
      if (miso != null) _SpiDataLine(role: ProtocolRole.miso, edges: miso),
    ];

    final items = <DecodedItem>[];
    var frameCount = 0;
    var incompleteWords = 0;
    var shortFrames = 0;

    void decodeRange(int startSample, int endSample) {
      final int startIndex = _lowerBound(sampleEdges, startSample);
      final int endIndex = _lowerBound(sampleEdges, endSample);
      final int edgesInRange = endIndex - startIndex;
      if (edgesInRange < settings.wordLength) {
        shortFrames++;
        return;
      }
      final int words = edgesInRange ~/ settings.wordLength;
      if (edgesInRange % settings.wordLength != 0) incompleteWords++;
      final int transferIndex = frameCount++;
      for (var wordIndex = 0; wordIndex < words; wordIndex++) {
        if (items.length >= maxWords) return;
        final int baseIndex = startIndex + wordIndex * settings.wordLength;
        for (final line in dataLines) {
          if (items.length >= maxWords) return;
          final DecodedItem? item = _decodeWord(
            line: line,
            sampleEdges: sampleEdges,
            baseIndex: baseIndex,
            settings: settings,
            clock: clock,
            transferIndex: transferIndex,
            wordIndex: wordIndex,
          );
          if (item == null) {
            // The data line is missing part of the capture.
            incompleteWords++;
          } else {
            items.add(item);
          }
        }
      }
    }

    if (chipSelect == null) {
      // Without a chip select there is no transfer framing; the whole record
      // is decoded as one frame.
      decodeRange(0, clock.pointCount);
    } else {
      for (final transfer in transfers) {
        decodeRange(transfer.startSample, transfer.endSample);
      }
    }
    if (items.isEmpty) return null;

    final warnings = <String>[];
    if (chipSelect == null) {
      warnings.add(
        'No chip-select line is assigned; the whole capture is decoded as one '
        'transfer.',
      );
    }
    if (incompleteWords > 0) {
      warnings.add('$incompleteWords word(s) were incomplete and ignored.');
    }
    if (shortFrames > 0) {
      warnings.add(
        '$shortFrames chip-select frame(s) were too short to hold a word.',
      );
    }
    for (final line in dataLines) {
      if (line.edges.edgeCount == 0) {
        warnings.add(
          'The ${_lineLabel(line.role)} line is constant; decoded words '
          'reflect the idle level.',
        );
      }
    }
    final bool fullResolution =
        clock.fullResolution &&
        (chipSelect?.fullResolution ?? true) &&
        dataLines.every((line) => line.edges.fullResolution);
    if (!fullResolution) {
      warnings.add(
        'Part of the capture was decimated; bit timing may be inaccurate.',
      );
    }
    if (clock.capped ||
        (chipSelect?.capped ?? false) ||
        dataLines.any((line) => line.edges.capped)) {
      warnings.add('The capture was truncated; decoding may be incomplete.');
    }

    return ProtocolDecodeResult(
      assignment: assignment.copyWith(settings: settings.toMap()),
      items: List<DecodedItem>.unmodifiable(items),
      frameCount: frameCount,
      framesPerSecond: clockFeatures.medianFrequencyHz,
      wordLength: settings.wordLength,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  /// Infers the data word length from constant padding bits in a wider word.
  ///
  /// With [msbFirst] the padding bits follow the data bits (the low-order bits
  /// of the decoded value); with LSB-first data they occupy the high-order
  /// bits.
  static int inferWordLength(
    List<DecodedItem> items,
    int slotBits, {
    bool msbFirst = true,
  }) {
    if (items.isEmpty || slotBits <= 0) return slotBits;
    final int allOnes = slotBits >= 32 ? 0xFFFFFFFF : (1 << slotBits) - 1;
    var allZero = true;
    var allBitsSet = true;
    for (final item in items) {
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
      for (final item in items) {
        final int value = item.value ?? 0;
        final int padding = msbFirst
            ? value & mask
            : (value >> candidate) & mask;
        if (padding != 0 && padding != mask) {
          fits = false;
          break;
        }
      }
      if (fits) return candidate;
    }
    return slotBits;
  }
}

/// Detects chip-select framed SPI buses and decodes them for validation.
///
/// A chip-select line is required for detection: without it, an I2C bus looks
/// like a clock and a data line in the same way. Data lines are never
/// promoted to chip selects: their transitions sit on the clock edges, and
/// the frames they would create are too short and irregular. A manual
/// assignment still decodes a chip-select free bus.
class SpiProtocolDetector
    implements DigitalProtocolDetector, DigitalProtocolDecoder {
  const SpiProtocolDetector();

  @override
  DigitalProtocol get protocol => DigitalProtocol.spi;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) => const SpiProtocolDecoder().decode(capture, assignment);

  @override
  List<ProtocolDetection> detect(
    DigitalCapture capture,
    List<ChannelSignalFeatures?> features,
  ) {
    final timebase = capture.timebase;
    if (timebase == null || timebase.sampleInterval <= 0) return const [];

    final channels = <ChannelSignalFeatures>[
      for (var channel = 0; channel < features.length; channel++)
        if (features[channel] != null && features[channel]!.hasEdges)
          features[channel]!,
    ];
    if (channels.length < 2) return const [];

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
    final transitionCache = <int, Uint32List>{};
    Uint32List transitionsFor(DigitalEdgeList edges) =>
        transitionCache.putIfAbsent(edges.channel, edges.mergedSamples);

    // Every line with enough edges is a clock candidate. Gated or bit-banged
    // clocks are not perfectly periodic, so the structural decode and the
    // confidence ranking validate the candidate instead of a hard jitter gate.
    final clockCandidates =
        <ChannelSignalFeatures>[
          for (final feature in channels)
            if (feature.edges.risingSamples.length >= 4 &&
                feature.medianFrequencyHz > 0)
              feature,
        ]..sort((a, b) {
          final byPlausibility = _clockPlausibility(
            b,
          ).compareTo(_clockPlausibility(a));
          if (byPlausibility != 0) return byPlausibility;
          return b.medianFrequencyHz.compareTo(a.medianFrequencyHz);
        });
    if (clockCandidates.isEmpty) return const [];

    final detections = <ProtocolDetection>[];
    for (final clockFeature in clockCandidates) {
      final DigitalEdgeList clockEdges = edgesFor(clockFeature);
      final ChannelSignalFeatures? refinedClock =
          SignalFeatureExtractor.featuresFromEdges(clockEdges);
      if (refinedClock == null ||
          refinedClock.medianFrequencyHz <= 0 ||
          refinedClock.medianPeriodSamples <= 1) {
        continue;
      }
      final double periodSamples = refinedClock.medianPeriodSamples;
      final List<int> risingEdges = _filteredSamplingEdges(
        clockEdges,
        true,
        periodSamples,
      );
      final Uint32List clockTransitions = transitionsFor(clockEdges);

      for (final csFeature in channels) {
        if (csFeature.channel == clockFeature.channel) continue;
        final DigitalEdgeList csEdges = edgesFor(csFeature);
        if (!csEdges.hasEdges) continue;
        // A chip select is asynchronous to the clock: it changes while the
        // clock is idle, not on a clock edge. A data line toggles on the
        // launching clock edges, so this rejects data lines used as CS. Short
        // chip-select pulses are exempt: a single assert/deassert pair can
        // accidentally fall close to a clock edge.
        final Uint32List csTransitions = transitionsFor(csEdges);
        if (csTransitions.length > 4) {
          final double csClockAlignment = _alignedFraction(
            csTransitions,
            clockTransitions,
            periodSamples * 0.1,
          );
          if (csClockAlignment > 0.9) continue;
        }

        ProtocolDetection? best;
        for (final activeLow in <bool>[true, false]) {
          final List<_SpiTransfer> transfers = _transfers(
            chipSelect: csEdges,
            activeLow: activeLow,
            minPulseSamples: math.max(2, (periodSamples * 0.25).round()),
            pointCount: clockEdges.pointCount,
          );
          if (transfers.isEmpty) continue;
          // A real chip select frames all clock activity. A 50 % line such as
          // an I2S word select only frames half of it and is rejected here.
          final double coverage = _coverage(transfers, risingEdges);
          if (coverage < 0.8) continue;

          final dataCandidates = <_SpiDataCandidate>[
            for (final feature in channels)
              if (feature.channel != clockFeature.channel &&
                  feature.channel != csFeature.channel)
                _SpiDataCandidate(
                  channel: feature.channel,
                  edges: edgesFor(feature),
                  alignment: _SpiAlignment.fromEdges(
                    data: edgesFor(feature),
                    clock: clockEdges,
                    periodSamples: periodSamples,
                    transfers: transfers,
                  ),
                ),
          ];
          final ProtocolDetection? detection = _evaluate(
            clockFeature: refinedClock,
            clockEdges: clockEdges,
            csFeature: csFeature,
            csEdges: csEdges,
            activeLow: activeLow,
            transfers: transfers,
            coverage: coverage,
            dataCandidates: dataCandidates,
          );
          if (detection != null &&
              (best == null || detection.confidence > best.confidence)) {
            best = detection;
          }
        }
        if (best != null) detections.add(best);
      }
    }

    // Two-wire SPI (SCLK plus one data line) has no chip select. This mode is
    // offered for the analog-only two-channel panel; on a multi-line capture
    // an I2C or I2S bus would look the same, so the chip-select-framed paths
    // above remain authoritative. Only fall back when nothing was found.
    if (detections.isEmpty && capture.analogChannelCount == 2) {
      for (final clockFeature in clockCandidates) {
        final DigitalEdgeList clockEdges = edgesFor(clockFeature);
        final ChannelSignalFeatures? refinedClock =
            SignalFeatureExtractor.featuresFromEdges(clockEdges);
        if (refinedClock == null ||
            refinedClock.medianFrequencyHz <= 0 ||
            refinedClock.medianPeriodSamples <= 1) {
          continue;
        }
        final double periodSamples = refinedClock.medianPeriodSamples;
        for (final dataFeature in channels) {
          if (dataFeature.channel == clockFeature.channel) continue;
          final DigitalEdgeList dataEdges = edgesFor(dataFeature);
          if (!dataEdges.hasEdges) continue;
          final _SpiAlignment alignment = _SpiAlignment.fromEdges(
            data: dataEdges,
            clock: clockEdges,
            periodSamples: periodSamples,
          );
          if (alignment.launchAlignment < 0.5 || alignment.score < 0.3) {
            continue;
          }
          final ProtocolDetection? detection = _evaluateSingleData(
            clockFeature: refinedClock,
            clockEdges: clockEdges,
            dataFeature: dataFeature,
            dataEdges: dataEdges,
            alignment: alignment,
          );
          if (detection != null) detections.add(detection);
        }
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

  /// Evaluates a two-wire SPI bus: one clock and one data line, no CS.
  ///
  /// The data direction is not visible in the timing. The line is assigned to
  /// MOSI; the evidence and a warning tell the user to switch it to MISO when
  /// it carries the slave output.
  ProtocolDetection? _evaluateSingleData({
    required ChannelSignalFeatures clockFeature,
    required DigitalEdgeList clockEdges,
    required ChannelSignalFeatures dataFeature,
    required DigitalEdgeList dataEdges,
    required _SpiAlignment alignment,
  }) {
    final double periodSamples = clockFeature.medianPeriodSamples;
    if (periodSamples <= 0) return null;
    final bool sampleOnRising = !alignment.launchesOnRisingEdge;
    final List<int> sampleEdges = _filteredSamplingEdges(
      clockEdges,
      sampleOnRising,
      periodSamples,
    );
    if (sampleEdges.length < 8) return null;

    final bool idleHigh = _clockIdleHigh(clockEdges, const <_SpiTransfer>[]);
    final SpiMode mode = SpiMode.forEdges(
      sampleOnRising: sampleOnRising,
      clockIdleHigh: idleHigh,
    );
    final SpiDecoderSettings baseSettings = SpiDecoderSettings(mode: mode);
    final ProtocolAssignment baseAssignment = ProtocolAssignment(
      protocol: DigitalProtocol.spi,
      channels: <ProtocolRole, int>{
        ProtocolRole.clock: clockFeature.channel,
        ProtocolRole.mosi: dataFeature.channel,
      },
      settings: baseSettings.toMap(),
    );
    final ProtocolDecodeResult? preview = SpiProtocolDecoder.decodeFromEdges(
      assignment: baseAssignment,
      settings: baseSettings,
      clock: clockEdges,
      mosi: dataEdges,
      maxWords: 64,
    );
    if (preview == null || preview.items.isEmpty) return null;
    final int inferred = SpiProtocolDecoder.inferWordLength(
      preview.items,
      baseSettings.wordLength,
      msbFirst: baseSettings.msbFirst,
    );
    final SpiDecoderSettings settings = baseSettings.copyWith(
      wordLength: inferred,
    );
    final ProtocolAssignment assignment = baseAssignment.copyWith(
      settings: settings.toMap(),
    );
    final ProtocolDecodeResult? decode = SpiProtocolDecoder.decodeFromEdges(
      assignment: assignment,
      settings: settings,
      clock: clockEdges,
      mosi: dataEdges,
    );
    if (decode == null || decode.items.isEmpty) return null;

    final double jitterScore =
        (1 - (clockFeature.periodJitterPercent / 5).clamp(0.0, 1.0)).toDouble();
    final double dutyScore =
        (1 - ((clockFeature.dutyPercent - 50).abs() / 20).clamp(0.0, 1.0))
            .toDouble();
    final double clockScore = jitterScore * 0.6 + dutyScore * 0.4;
    final double decodeScore = (decode.items.length / 16)
        .clamp(0.0, 1.0)
        .toDouble();
    var confidence =
        0.25 * clockScore + 0.45 * alignment.score + 0.20 * decodeScore + 0.10;

    final bool fullResolution =
        clockEdges.fullResolution && dataEdges.fullResolution;
    final double effectiveInterval = clockEdges.fullResolution
        ? clockFeature.sampleIntervalSeconds
        : clockFeature.effectiveSampleIntervalSeconds;
    final double samplesPerBit =
        effectiveInterval > 0 && clockFeature.medianFrequencyHz > 0
        ? 1 / (effectiveInterval * clockFeature.medianFrequencyHz)
        : 0;
    if (!fullResolution) confidence *= 0.85;
    if (samplesPerBit > 0 && samplesPerBit < 5) confidence *= 0.6;

    final warnings = <String>[
      ...decode.warnings,
      'A single data line cannot be identified as MOSI or MISO from timing; '
          'it is assigned as MOSI. Reassign it to MISO if it is the slave '
          'output.',
    ];
    if (samplesPerBit > 0 && samplesPerBit < 5) {
      warnings.add(
        'Only ${samplesPerBit.toStringAsFixed(1)} samples per SCLK period; '
        'the scope undersampled the bus.',
      );
    } else if (samplesPerBit >= 5 && samplesPerBit < 10) {
      warnings.add(
        '${samplesPerBit.toStringAsFixed(1)} samples per SCLK period; '
        'edge timing is marginal.',
      );
    }

    final evidence = <String>[
      'SCLK ${digitalChannelName(clockFeature.channel)}: '
          '${_formatFrequency(clockFeature.medianFrequencyHz)}, '
          'jitter ${clockFeature.periodJitterPercent.toStringAsFixed(1)} %, '
          'duty ${clockFeature.dutyPercent.toStringAsFixed(1)} %',
      'Data ${digitalChannelName(dataFeature.channel)}: '
          '${(alignment.launchAlignment * 100).toStringAsFixed(1)} % launch '
          'alignment',
      'Mode: ${mode.label}, sample edge '
          '${sampleOnRising ? 'rising' : 'falling'}',
      'Decoded ${decode.items.length} words in ${decode.frameCount} '
          'transfer(s), word length ${settings.wordLength} bit',
      'No chip select: two-wire SPI, the whole capture is one transfer',
    ];

    return ProtocolDetection(
      assignment: assignment,
      confidence: confidence.clamp(0.0, 0.85).toDouble(),
      evidence: List<String>.unmodifiable(evidence),
      decode: decode,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  ProtocolDetection? _evaluate({
    required ChannelSignalFeatures clockFeature,
    required DigitalEdgeList clockEdges,
    required ChannelSignalFeatures csFeature,
    required DigitalEdgeList csEdges,
    required bool activeLow,
    required List<_SpiTransfer> transfers,
    required double coverage,
    required List<_SpiDataCandidate> dataCandidates,
  }) {
    final active =
        dataCandidates
            .where(
              (candidate) =>
                  candidate.edges.edgeCount > 0 &&
                  candidate.alignment.launchAlignment > 0,
            )
            .toList()
          ..sort((a, b) {
            final byScore = b.alignment.score.compareTo(a.alignment.score);
            if (byScore != 0) return byScore;
            return b.edges.edgeCount.compareTo(a.edges.edgeCount);
          });
    if (active.isEmpty) return null;

    // Data changes on the edge opposite the sampling edge, so the strongest
    // data line selects the sampling edge.
    final _SpiDataCandidate modeSource = active.first;
    final bool sampleOnRising = !modeSource.alignment.launchesOnRisingEdge;
    // Every data line with a clear launch edge is decoded, even when it
    // disagrees with the selected sampling edge: dropping it would hide the
    // master's data when a slave runs a different mode.
    final selected = <_SpiDataCandidate>[
      for (final candidate in active)
        if (candidate.alignment.launchAlignment >= 0.5) candidate,
    ].take(2).toList();
    if (selected.isEmpty) return null;
    // MOSI and MISO are indistinguishable by timing; use channel order so the
    // assignment is deterministic and easy to correct.
    selected.sort((a, b) => a.channel.compareTo(b.channel));

    final double periodSamples = clockFeature.medianPeriodSamples;
    final List<int> sampleEdges = _filteredSamplingEdges(
      clockEdges,
      sampleOnRising,
      periodSamples,
    );
    if (sampleEdges.isEmpty) return null;
    final double frameScore = _framePlausibility(transfers, sampleEdges);
    // Reject tiny or wildly varying frames. Those come from a data line used
    // as chip select, not from real transfer boundaries.
    if (frameScore < 0.5) return null;

    final bool idleHigh = _clockIdleHigh(clockEdges, transfers);
    final SpiMode mode = SpiMode.forEdges(
      sampleOnRising: sampleOnRising,
      clockIdleHigh: idleHigh,
    );
    // A data line that changes on the selected sampling edge contradicts the
    // mode. That happens when the master and a slave run different modes.
    final List<_SpiDataCandidate> conflicting = <_SpiDataCandidate>[
      for (final candidate in selected)
        if (candidate.alignment.launchesOnRisingEdge == sampleOnRising)
          candidate,
    ];
    final int typical = _typicalWordLength(sampleEdges, transfers);
    // SPI auto detection is byte-oriented. Frames of fewer than four bits are
    // almost always fragmented data lines, not real transfer boundaries.
    if (typical < 4) return null;
    final SpiDecoderSettings baseSettings = SpiDecoderSettings(
      mode: mode,
      wordLength: typical,
      chipSelectActiveLow: activeLow,
    );
    final ProtocolAssignment baseAssignment = ProtocolAssignment(
      protocol: DigitalProtocol.spi,
      channels: <ProtocolRole, int>{
        ProtocolRole.clock: clockFeature.channel,
        ProtocolRole.chipSelect: csFeature.channel,
        ProtocolRole.mosi: selected.first.channel,
        if (selected.length > 1) ProtocolRole.miso: selected[1].channel,
      },
      settings: baseSettings.toMap(),
    );

    final DigitalEdgeList mosiEdges = selected.first.edges;
    final DigitalEdgeList? misoEdges = selected.length > 1
        ? selected[1].edges
        : null;
    final ProtocolDecodeResult? preview = SpiProtocolDecoder.decodeFromEdges(
      assignment: baseAssignment,
      settings: baseSettings,
      clock: clockEdges,
      chipSelect: csEdges,
      mosi: mosiEdges,
      miso: misoEdges,
      maxWords: 64,
    );
    if (preview == null || preview.items.isEmpty) return null;
    final int inferred = SpiProtocolDecoder.inferWordLength(
      preview.items,
      typical,
      msbFirst: baseSettings.msbFirst,
    );
    final SpiDecoderSettings settings = baseSettings.copyWith(
      wordLength: inferred,
    );
    final ProtocolAssignment assignment = baseAssignment.copyWith(
      settings: settings.toMap(),
    );
    final ProtocolDecodeResult? decode = SpiProtocolDecoder.decodeFromEdges(
      assignment: assignment,
      settings: settings,
      clock: clockEdges,
      chipSelect: csEdges,
      mosi: mosiEdges,
      miso: misoEdges,
    );
    if (decode == null || decode.items.isEmpty) return null;

    final double jitterScore =
        (1 - (clockFeature.periodJitterPercent / 5).clamp(0.0, 1.0)).toDouble();
    final double dutyScore =
        (1 - ((clockFeature.dutyPercent - 50).abs() / 20).clamp(0.0, 1.0))
            .toDouble();
    final double clockScore = jitterScore * 0.6 + dutyScore * 0.4;
    final double alignmentScore = selected
        .map((candidate) => candidate.alignment.score)
        .reduce(math.max);
    final double decodeScore = (decode.items.length / 16)
        .clamp(0.0, 1.0)
        .toDouble();
    var confidence =
        0.12 * clockScore +
        0.20 * coverage +
        0.30 * alignmentScore +
        0.12 * decodeScore +
        0.16 * frameScore +
        0.10;

    final bool fullResolution =
        clockEdges.fullResolution &&
        csEdges.fullResolution &&
        selected.every((candidate) => candidate.edges.fullResolution);
    final double effectiveInterval = clockEdges.fullResolution
        ? clockFeature.sampleIntervalSeconds
        : clockFeature.effectiveSampleIntervalSeconds;
    final double samplesPerBit =
        effectiveInterval > 0 && clockFeature.medianFrequencyHz > 0
        ? 1 / (effectiveInterval * clockFeature.medianFrequencyHz)
        : 0;
    if (!fullResolution) confidence *= 0.85;
    if (samplesPerBit > 0 && samplesPerBit < 5) confidence *= 0.6;
    if (conflicting.isNotEmpty) confidence *= 0.9;

    final warnings = <String>[...decode.warnings];
    for (final candidate in conflicting) {
      final SpiMode implied = SpiMode.forEdges(
        sampleOnRising: !candidate.alignment.launchesOnRisingEdge,
        clockIdleHigh: idleHigh,
      );
      warnings.add(
        '${digitalChannelName(candidate.channel)} changes on the '
        '${candidate.alignment.launchesOnRisingEdge ? 'rising' : 'falling'} '
        'edge, which is the sampled edge of ${mode.label}; the line implies '
        '${implied.label}. Check that the master and every slave use the same '
        'SPI mode.',
      );
    }
    if (samplesPerBit > 0) {
      if (samplesPerBit < 5) {
        warnings.add(
          'Only ${samplesPerBit.toStringAsFixed(1)} samples per SCLK period; '
          'the scope undersampled the bus.',
        );
      } else if (samplesPerBit < 10) {
        warnings.add(
          '${samplesPerBit.toStringAsFixed(1)} samples per SCLK period; '
          'edge timing is marginal.',
        );
      }
    }

    final evidence = <String>[
      'SCLK ${digitalChannelName(clockFeature.channel)}: '
          '${_formatFrequency(clockFeature.medianFrequencyHz)}, '
          'jitter ${clockFeature.periodJitterPercent.toStringAsFixed(1)} %, '
          'duty ${clockFeature.dutyPercent.toStringAsFixed(1)} %',
      'CS ${digitalChannelName(csFeature.channel)}: '
          '${activeLow ? 'active low' : 'active high'}, '
          '${transfers.length} frame(s), '
          '${(coverage * 100).toStringAsFixed(1)} % of SCLK edges framed',
      'Data: ${selected.map((candidate) => '${digitalChannelName(candidate.channel)} '
          '(${(candidate.alignment.launchAlignment * 100).toStringAsFixed(1)} % '
          'launch alignment)').join(', ')}',
      'Mode: ${mode.label}, sample edge '
          '${sampleOnRising ? 'rising' : 'falling'}, '
          'derived from ${digitalChannelName(modeSource.channel)}',
      'Decoded ${decode.items.length} words in ${decode.frameCount} '
          'transfer(s), word length ${settings.wordLength} bit',
      if (selected.length > 1)
        'MOSI/MISO direction is not visible in the timing; lines are '
            'assigned in channel order',
    ];

    return ProtocolDetection(
      assignment: assignment,
      confidence: confidence.clamp(0.0, 0.99).toDouble(),
      evidence: List<String>.unmodifiable(evidence),
      decode: decode,
      warnings: List<String>.unmodifiable(warnings),
    );
  }
}

/// One data line of the bus.
@immutable
class _SpiDataLine {
  const _SpiDataLine({required this.role, required this.edges});

  final ProtocolRole role;
  final DigitalEdgeList edges;
}

/// One chip-select frame with its sample span.
@immutable
class _SpiTransfer {
  const _SpiTransfer({required this.startSample, required this.endSample});

  final int startSample;
  final int endSample;
}

/// One data line considered by the detector.
@immutable
class _SpiDataCandidate {
  const _SpiDataCandidate({
    required this.channel,
    required this.edges,
    required this.alignment,
  });

  final int channel;
  final DigitalEdgeList edges;
  final _SpiAlignment alignment;
}

/// Alignment of a data line to the two SCLK edge polarities.
///
/// SPI data changes on one edge (the launching edge) and must be stable on the
/// other (the sampling edge). A valid data line therefore has a high
/// [launchAlignment] and a low [sampleAlignment].
@immutable
class _SpiAlignment {
  const _SpiAlignment({
    required this.launchAlignment,
    required this.sampleAlignment,
    required this.launchesOnRisingEdge,
  });

  factory _SpiAlignment.fromEdges({
    required DigitalEdgeList data,
    required DigitalEdgeList clock,
    required double periodSamples,
    List<_SpiTransfer> transfers = const <_SpiTransfer>[],
  }) {
    if (data.edgeCount == 0 || periodSamples <= 0) {
      return const _SpiAlignment(
        launchAlignment: 0,
        sampleAlignment: 0,
        launchesOnRisingEdge: false,
      );
    }
    final Uint32List dataEdges = _transitionsInTransfers(data, transfers);
    if (dataEdges.isEmpty) {
      return const _SpiAlignment(
        launchAlignment: 0,
        sampleAlignment: 0,
        launchesOnRisingEdge: false,
      );
    }
    final double tolerance = periodSamples * 0.2;
    final double rising = _alignedFraction(
      dataEdges,
      clock.risingSamples,
      tolerance,
    );
    final double falling = _alignedFraction(
      dataEdges,
      clock.fallingSamples,
      tolerance,
    );
    return _SpiAlignment(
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

/// Chip-select frames for the given polarity.
List<_SpiTransfer> _transfers({
  required DigitalEdgeList? chipSelect,
  required bool activeLow,
  required int minPulseSamples,
  required int pointCount,
}) {
  if (chipSelect == null || !chipSelect.hasEdges) return const [];
  final Uint32List transitions = _filterPulses(
    chipSelect.mergedSamples(),
    minPulseSamples,
  );
  final bool activeLevel = !activeLow;
  final transfers = <_SpiTransfer>[];
  var level = chipSelect.initialLevel;
  int? start = level == activeLevel ? 0 : null;
  for (final int sample in transitions) {
    level = !level;
    if (level == activeLevel) {
      start ??= sample;
    } else if (start != null) {
      if (sample > start) {
        transfers.add(_SpiTransfer(startSample: start, endSample: sample));
      }
      start = null;
    }
  }
  if (start != null && pointCount > start) {
    transfers.add(_SpiTransfer(startSample: start, endSample: pointCount));
  }
  return transfers;
}

/// Drops pulses shorter than [minPulseSamples] from a transition list.
///
/// Dropping a pulse removes both of its transitions, so the parity of the
/// remaining list is unchanged.
Uint32List _filterPulses(Uint32List transitions, int minPulseSamples) {
  if (transitions.length < 2 || minPulseSamples <= 0) return transitions;
  final kept = <int>[];
  var index = 0;
  while (index < transitions.length) {
    if (index + 1 < transitions.length &&
        transitions[index + 1] - transitions[index] < minPulseSamples) {
      index += 2;
      continue;
    }
    kept.add(transitions[index]);
    index++;
  }
  return Uint32List.fromList(kept);
}

/// Sampling edges of [clock] without narrow glitch pulses.
///
/// An edge that follows the previous accepted edge too closely belongs to a
/// narrow pulse and is ignored. Comparing with the last accepted edge, not the
/// previous raw edge, keeps the real edge that follows the glitch.
List<int> _filteredSamplingEdges(
  DigitalEdgeList clock,
  bool sampleOnRising,
  double periodSamples,
) {
  final Uint32List source = sampleOnRising
      ? clock.risingSamples
      : clock.fallingSamples;
  final int minGap = math.max(2, (periodSamples * 0.5).round());
  final accepted = <int>[];
  for (final int sample in source) {
    if (accepted.isNotEmpty && sample - accepted.last < minGap) continue;
    accepted.add(sample);
  }
  return accepted;
}

/// Fraction of [edges] that fall inside one of the [transfers].
double _coverage(List<_SpiTransfer> transfers, List<int> edges) {
  if (edges.isEmpty || transfers.isEmpty) return 0;
  var inside = 0;
  for (final transfer in transfers) {
    inside +=
        _lowerBound(edges, transfer.endSample) -
        _lowerBound(edges, transfer.startSample);
  }
  return (inside / edges.length).clamp(0.0, 1.0).toDouble();
}

/// Word length suggested by the frame lengths, capped to the 1–32 bit range.
int _typicalWordLength(List<int> sampleEdges, List<_SpiTransfer> transfers) {
  if (transfers.isEmpty || sampleEdges.isEmpty) return 8;
  final counts = <int>[];
  for (final transfer in transfers) {
    final int count =
        _lowerBound(sampleEdges, transfer.endSample) -
        _lowerBound(sampleEdges, transfer.startSample);
    if (count > 0) counts.add(count);
  }
  if (counts.isEmpty) return 8;
  counts.sort();
  return counts[counts.length ~/ 2].clamp(1, 32).toInt();
}

/// Plausibility of the chip-select framing, 0–1.
///
/// A real transfer holds at least a few clock edges, and repeated transfers
/// have a similar length. A data line used as a chip select yields many short
/// frames of varying length.
double _framePlausibility(List<_SpiTransfer> transfers, List<int> sampleEdges) {
  final counts = <int>[];
  for (final transfer in transfers) {
    final int count =
        _lowerBound(sampleEdges, transfer.endSample) -
        _lowerBound(sampleEdges, transfer.startSample);
    if (count > 0) counts.add(count);
  }
  if (counts.isEmpty) return 0;
  counts.sort();
  final int median = counts[counts.length ~/ 2];
  final double sizeScore = (median / 8.0).clamp(0.0, 1.0).toDouble();
  var deviation = 0.0;
  for (final count in counts) {
    deviation += (count - median).abs();
  }
  deviation /= counts.length;
  final double uniformity = (1 - deviation / math.max(median, 1))
      .clamp(0.0, 1.0)
      .toDouble();
  return sizeScore * 0.6 + uniformity * 0.4;
}

/// Data transitions that fall inside one of the [transfers].
Uint32List _transitionsInTransfers(
  DigitalEdgeList data,
  List<_SpiTransfer> transfers,
) {
  final Uint32List merged = data.mergedSamples();
  if (transfers.isEmpty) return merged;
  final kept = <int>[];
  var index = 0;
  for (final int sample in merged) {
    while (index < transfers.length && transfers[index].endSample <= sample) {
      index++;
    }
    if (index >= transfers.length) break;
    if (sample >= transfers[index].startSample) kept.add(sample);
  }
  return Uint32List.fromList(kept);
}

/// Chip-select polarity suggested by the clock activity.
///
/// The correct active level contains the clock edges; the opposite level is
/// the idle time between transfers. Ties fall back to active low.
bool _inferChipSelectActiveLow({
  required DigitalEdgeList clock,
  required DigitalEdgeList chipSelect,
  required double periodSamples,
}) {
  final List<int> edges = _filteredSamplingEdges(clock, true, periodSamples);
  final int minPulseSamples = math.max(2, (periodSamples * 0.25).round());
  double coverageFor(bool activeLow) => _coverage(
    _transfers(
      chipSelect: chipSelect,
      activeLow: activeLow,
      minPulseSamples: minPulseSamples,
      pointCount: clock.pointCount,
    ),
    edges,
  );
  final double low = coverageFor(true);
  final double high = coverageFor(false);
  if (low == high) return true;
  return low > high;
}

/// Sampling edge suggested by the data alignment.
///
/// Data that launches on the rising edge is sampled on the falling edge and
/// vice versa. Returns `null` when no data line has a usable launch edge.
bool? _inferSampleOnRising({
  required DigitalEdgeList clock,
  required List<DigitalEdgeList> dataLines,
  required List<_SpiTransfer> transfers,
  required double periodSamples,
}) {
  var launchOnRising = 0.0;
  var launchOnFalling = 0.0;
  var hasActivity = false;
  for (final data in dataLines) {
    final _SpiAlignment alignment = _SpiAlignment.fromEdges(
      data: data,
      clock: clock,
      periodSamples: periodSamples,
      transfers: transfers,
    );
    if (alignment.launchAlignment <= 0) continue;
    hasActivity = true;
    if (alignment.launchesOnRisingEdge) {
      launchOnRising += alignment.score;
    } else {
      launchOnFalling += alignment.score;
    }
  }
  if (!hasActivity) return null;
  return launchOnRising <= launchOnFalling;
}

/// Clock idle level observed outside the chip-select frames.
///
/// Falls back to the level at the record start when the frames leave no room
/// to observe the idle clock.
bool _clockIdleHigh(DigitalEdgeList clock, List<_SpiTransfer> transfers) {
  if (transfers.isNotEmpty) {
    var high = 0;
    var total = 0;
    for (final transfer in transfers) {
      final int before = transfer.startSample - 1;
      if (before >= 0) {
        total++;
        if (clock.levelAtSample(before)) high++;
      }
      final int after = transfer.endSample;
      if (after < clock.pointCount) {
        total++;
        if (clock.levelAtSample(after)) high++;
      }
    }
    if (total > 0) return high * 2 >= total;
  }
  return clock.initialLevel;
}

DecodedItem? _decodeWord({
  required _SpiDataLine line,
  required List<int> sampleEdges,
  required int baseIndex,
  required SpiDecoderSettings settings,
  required DigitalEdgeList clock,
  required int transferIndex,
  required int wordIndex,
}) {
  var value = 0;
  for (var bit = 0; bit < settings.wordLength; bit++) {
    final int sample = sampleEdges[baseIndex + bit];
    if (!line.edges.coversSample(sample)) return null;
    final bool level = line.edges.levelAtSample(sample);
    value = settings.msbFirst
        ? (value << 1) | (level ? 1 : 0)
        : value | ((level ? 1 : 0) << bit);
  }
  final int firstEdge = sampleEdges[baseIndex];
  final int lastEdge = sampleEdges[baseIndex + settings.wordLength - 1];
  final int hexDigits = (settings.wordLength + 3) ~/ 4;
  final String hex = value
      .toRadixString(16)
      .toUpperCase()
      .padLeft(hexDigits, '0');
  return DecodedItem(
    protocol: DigitalProtocol.spi,
    channel: line.edges.channel,
    startSeconds: clock.timeForSample(firstEdge),
    endSeconds: clock.timeForSample(lastEdge),
    label: '0x$hex',
    value: value,
    bitCount: settings.wordLength,
    role: line.role,
    metadata: <String, Object?>{
      'kind': 'data',
      'line': line.role == ProtocolRole.mosi ? 'mosi' : 'miso',
      'transfer': transferIndex,
      'wordIndex': wordIndex,
      'firstBitSample': firstEdge,
      'lastBitSample': lastEdge,
    },
  );
}

String _lineLabel(ProtocolRole role) =>
    role == ProtocolRole.mosi ? 'MOSI' : 'MISO';

int _lowerBound(List<int> values, int limit) {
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

String _formatFrequency(double hertz) {
  if (!hertz.isFinite || hertz <= 0) return '—';
  if (hertz >= 1e6) return '${(hertz / 1e6).toStringAsFixed(3)} MHz';
  if (hertz >= 1e3) return '${(hertz / 1e3).toStringAsFixed(3)} kHz';
  return '${hertz.toStringAsFixed(1)} Hz';
}

String _assignmentKey(ProtocolAssignment assignment) => [
  assignment.protocol.name,
  assignment.channels[ProtocolRole.clock],
  assignment.channels[ProtocolRole.chipSelect],
  assignment.channels[ProtocolRole.mosi],
  assignment.channels[ProtocolRole.miso],
].join(':');

/// Ranking score of a clock candidate, 0–1.
///
/// Gated and bit-banged clocks are not perfectly periodic, so this only ranks
/// candidates; the structural decode decides whether a line is a real clock.
double _clockPlausibility(ChannelSignalFeatures feature) {
  final double jitterScore =
      (1 - (feature.periodJitterPercent / 20).clamp(0.0, 1.0)).toDouble();
  final double dutyScore =
      (1 - ((feature.dutyPercent - 50).abs() / 40).clamp(0.0, 1.0)).toDouble();
  final double edgeScore = (feature.edges.risingSamples.length / 8)
      .clamp(0.0, 1.0)
      .toDouble();
  return jitterScore * 0.5 + dutyScore * 0.2 + edgeScore * 0.3;
}
