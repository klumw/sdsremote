import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import 'protocol_detector.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// Address mode of an I2C transfer.
enum I2cAddressMode {
  auto('Auto (7/10-bit)'),
  sevenBit('7 bit'),
  tenBit('10 bit');

  const I2cAddressMode(this.label);

  final String label;

  /// Reads the `addressBits` setting; unknown values fall back to auto.
  static I2cAddressMode fromSetting(Object? value) {
    if (value is num) {
      final int bits = value.round();
      if (bits == 7) return I2cAddressMode.sevenBit;
      if (bits == 10) return I2cAddressMode.tenBit;
      return I2cAddressMode.auto;
    }
    switch (value?.toString().toLowerCase()) {
      case '7':
      case '7bit':
      case '7-bit':
        return I2cAddressMode.sevenBit;
      case '10':
      case '10bit':
      case '10-bit':
        return I2cAddressMode.tenBit;
      default:
        return I2cAddressMode.auto;
    }
  }
}

/// Decoder settings of one I2C assignment.
@immutable
class I2cDecoderSettings {
  const I2cDecoderSettings({this.addressMode = I2cAddressMode.auto});

  factory I2cDecoderSettings.fromAssignment(ProtocolAssignment assignment) =>
      I2cDecoderSettings(
        addressMode: I2cAddressMode.fromSetting(
          assignment.settings['addressBits'],
        ),
      );

  /// Address width of the first transfer bytes.
  ///
  /// With [I2cAddressMode.auto], a byte whose top five bits are `11110` starts
  /// a 10-bit address; every other byte is a 7-bit address.
  final I2cAddressMode addressMode;

  I2cDecoderSettings copyWith({I2cAddressMode? addressMode}) =>
      I2cDecoderSettings(addressMode: addressMode ?? this.addressMode);

  Map<String, Object?> toMap() => <String, Object?>{
    'addressBits': switch (addressMode) {
      I2cAddressMode.auto => 'auto',
      I2cAddressMode.sevenBit => 7,
      I2cAddressMode.tenBit => 10,
    },
  };
}

/// Decodes I2C transfers from full-resolution SCL and SDA edge lists.
///
/// Each decoded element covers one byte plus its acknowledgement bit. A
/// 10-bit address is one element spanning both address bytes. The first
/// element of a START segment is the address; the following elements are data
/// bytes. Repeated START conditions begin a new segment.
class I2cProtocolDecoder implements DigitalProtocolDecoder {
  const I2cProtocolDecoder();

  @override
  DigitalProtocol get protocol => DigitalProtocol.i2c;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    final int? sclChannel = assignment.channels[ProtocolRole.scl];
    final int? sdaChannel = assignment.channels[ProtocolRole.sda];
    if (sclChannel == null || sdaChannel == null || sclChannel == sdaChannel) {
      return null;
    }
    final scl = SignalFeatureExtractor.buildEdges(
      capture,
      sclChannel,
      fullResolution: true,
    );
    final sda = SignalFeatureExtractor.buildEdges(
      capture,
      sdaChannel,
      fullResolution: true,
    );
    if (scl == null || sda == null) return null;
    return decodeFromEdges(
      assignment: assignment,
      settings: I2cDecoderSettings.fromAssignment(assignment),
      scl: scl,
      sda: sda,
    );
  }

  /// Decodes transfers from already-built edge lists.
  static ProtocolDecodeResult? decodeFromEdges({
    required ProtocolAssignment assignment,
    required I2cDecoderSettings settings,
    required DigitalEdgeList scl,
    required DigitalEdgeList sda,
    int maxBytes = 100000,
  }) {
    if (scl.pointCount <= 0 || sda.pointCount <= 0) return null;
    final ChannelSignalFeatures? sclFeatures =
        SignalFeatureExtractor.featuresFromEdges(scl);
    if (sclFeatures == null || sclFeatures.medianFrequencyHz <= 0) return null;
    final double periodSamples = sclFeatures.medianPeriodSamples;
    if (periodSamples <= 0) return null;

    // The digital receiver reports occasional narrow pulses on slow lines.
    // The data line is cleaned before START/STOP detection and sampling. On
    // the clock line a narrow pulse must not move the real edge, so only the
    // sampling edges are filtered: a rise that follows the previous accepted
    // rise too closely is a glitch and is ignored.
    final int glitchSamples = math.max(2, (periodSamples * 0.25).round());
    final _I2cLine clock = _I2cLine(
      transitions: scl.mergedSamples(),
      initialLevel: scl.initialLevel,
    );
    final _I2cLine data = _I2cLine.filtered(sda, glitchSamples);
    final int minPeriodSamples = math.max(2, (periodSamples * 0.6).round());
    final List<int> samplingEdges = _filterSamplingEdges(
      clock,
      minPeriodSamples,
    );
    if (samplingEdges.length < 9 || data.transitions.isEmpty) return null;

    final List<_I2cSegment> segments = _segments(
      conditions: _conditions(clock, data),
      samplingEdges: samplingEdges,
    );
    if (segments.isEmpty) return null;

    final int? sdaChannel = assignment.channels[ProtocolRole.sda];
    if (sdaChannel == null) return null;

    final items = <DecodedItem>[];
    var incompleteBytes = 0;
    var incompleteAddresses = 0;
    var nackedAddresses = 0;
    var addressModeMismatches = 0;
    var unterminatedTransfers = 0;
    var transferCount = 0;
    var truncated = false;

    for (final _I2cSegment segment in segments) {
      if (items.length >= maxBytes) break;
      final List<int> edges = segment.samplingEdges;
      if (edges.length % 9 != 0) incompleteBytes++;
      final int groups = edges.length ~/ 9;
      if (groups == 0) continue;

      var byteOffset = 0;
      var addressExpected = true;
      var directionRead = false;
      int? headerByte;
      int? headerStart;
      var headerAck = true;
      var segmentHasItems = false;

      for (var group = 0; group < groups; group++) {
        if (items.length >= maxBytes) break;
        final int base = group * 9;
        final int startSample = edges[base];
        final int ackSample = edges[base + 8];
        var value = 0;
        var ackBit = false;
        var valid = true;
        for (var bit = 0; bit < 9; bit++) {
          final int sample = edges[base + bit];
          if (!sda.coversSample(sample)) {
            valid = false;
            break;
          }
          final bool level = data.levelAt(sample);
          if (bit < 8) {
            value = (value << 1) | (level ? 1 : 0);
          } else {
            ackBit = level;
          }
        }
        if (!valid) {
          incompleteBytes++;
          truncated = true;
          break;
        }
        final bool ack = !ackBit;

        if (addressExpected && headerByte != null) {
          // Second half of a 10-bit address: the first byte carried A9, A8
          // and the R/W bit, this byte carries A7...A0.
          final int header = headerByte;
          final int address = ((header & 0x06) << 7) | value;
          final bool read = (header & 0x01) != 0;
          final bool addressAck = headerAck && ack;
          directionRead = read;
          if (!addressAck) nackedAddresses++;
          items.add(
            _addressItem(
              channel: sdaChannel,
              scl: scl,
              segment: segment,
              address: address,
              addressBits: 10,
              read: read,
              ack: addressAck,
              byteIndex: byteOffset,
              byteCount: 2,
              startSample: headerStart!,
              ackSample: ackSample,
            ),
          );
          byteOffset += 2;
          headerByte = null;
          headerStart = null;
          headerAck = true;
          addressExpected = false;
          segmentHasItems = true;
          continue;
        }

        if (addressExpected) {
          final bool tenBitHeader = (value & 0xF8) == 0xF0;
          final bool tenBit = switch (settings.addressMode) {
            I2cAddressMode.tenBit => tenBitHeader,
            I2cAddressMode.sevenBit => false,
            I2cAddressMode.auto => tenBitHeader,
          };
          if (settings.addressMode == I2cAddressMode.tenBit && !tenBitHeader) {
            addressModeMismatches++;
          }
          if (tenBit) {
            headerByte = value;
            headerStart = startSample;
            headerAck = ack;
            continue;
          }
          final int address = value >> 1;
          final bool read = (value & 1) != 0;
          directionRead = read;
          if (!ack) nackedAddresses++;
          items.add(
            _addressItem(
              channel: sdaChannel,
              scl: scl,
              segment: segment,
              address: address,
              addressBits: 7,
              read: read,
              ack: ack,
              byteIndex: byteOffset,
              byteCount: 1,
              startSample: startSample,
              ackSample: ackSample,
            ),
          );
          byteOffset += 1;
          addressExpected = false;
          segmentHasItems = true;
          continue;
        }

        items.add(
          _dataItem(
            channel: sdaChannel,
            scl: scl,
            segment: segment,
            value: value,
            ack: ack,
            read: directionRead,
            byteIndex: byteOffset,
            startSample: startSample,
            ackSample: ackSample,
          ),
        );
        byteOffset += 1;
        segmentHasItems = true;
      }

      if (headerByte != null) incompleteAddresses++;
      if (segmentHasItems) {
        transferCount++;
        if (!segment.closedByRestart && segment.stopSample == null) {
          unterminatedTransfers++;
        }
      }
      if (truncated) break;
    }

    if (items.isEmpty) return null;

    final warnings = <String>[];
    if (incompleteBytes > 0) {
      warnings.add('$incompleteBytes byte(s) were incomplete and ignored.');
    }
    if (incompleteAddresses > 0) {
      warnings.add(
        '$incompleteAddresses 10-bit address(es) were incomplete and ignored.',
      );
    }
    if (nackedAddresses > 0) {
      warnings.add(
        '$nackedAddresses address byte(s) were not acknowledged (NACK).',
      );
    }
    if (addressModeMismatches > 0) {
      warnings.add(
        '$addressModeMismatches address byte(s) did not carry the 10-bit '
        'header and were decoded as 7-bit addresses.',
      );
    }
    if (unterminatedTransfers > 0) {
      warnings.add(
        '$unterminatedTransfers transfer(s) ended without a STOP condition.',
      );
    }
    if (truncated) {
      warnings.add('Part of the data line is missing; decoding stopped early.');
    }
    if (!scl.fullResolution || !sda.fullResolution) {
      warnings.add(
        'Part of the capture was decimated; bit timing may be inaccurate.',
      );
    }

    return ProtocolDecodeResult(
      assignment: assignment.copyWith(settings: settings.toMap()),
      items: List<DecodedItem>.unmodifiable(items),
      frameCount: transferCount,
      framesPerSecond: sclFeatures.medianFrequencyHz,
      wordLength: 8,
      warnings: List<String>.unmodifiable(warnings),
    );
  }
}

/// Detects I2C buses and decodes them for validation.
class I2cProtocolDetector
    implements DigitalProtocolDetector, DigitalProtocolDecoder {
  const I2cProtocolDetector();

  @override
  DigitalProtocol get protocol => DigitalProtocol.i2c;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) => const I2cProtocolDecoder().decode(capture, assignment);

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
    DigitalEdgeList? edgesFor(int channel) {
      if (edgeCache.containsKey(channel)) return edgeCache[channel];
      final edges =
          SignalFeatureExtractor.buildEdges(
            capture,
            channel,
            fullResolution: true,
          ) ??
          SignalFeatureExtractor.buildEdges(capture, channel);
      if (edges != null) edgeCache[channel] = edges;
      return edges;
    }

    final detections = <ProtocolDetection>[];
    for (final sclCandidate in channels) {
      final DigitalEdgeList? sclEdges = edgesFor(sclCandidate.channel);
      if (sclEdges == null || sclEdges.risingSamples.length < 9) continue;
      final ChannelSignalFeatures? sclFeatures =
          SignalFeatureExtractor.featuresFromEdges(sclEdges);
      if (sclFeatures == null || sclFeatures.medianFrequencyHz <= 0) continue;
      // Clock stretching and receiver glitches widen the period distribution;
      // the structural decode below is the real validation.
      if (sclFeatures.periodJitterPercent > 35) continue;
      for (final sdaCandidate in channels) {
        if (sdaCandidate.channel == sclCandidate.channel) continue;
        final DigitalEdgeList? sdaEdges = edgesFor(sdaCandidate.channel);
        if (sdaEdges == null || sdaEdges.edgeCount < 8) continue;
        final ProtocolDetection? detection = _evaluate(
          sclEdges: sclEdges,
          sdaEdges: sdaEdges,
          sclFeatures: sclFeatures,
          sclChannel: sclCandidate.channel,
          sdaChannel: sdaCandidate.channel,
        );
        if (detection != null) detections.add(detection);
      }
    }

    final byPair = <String, ProtocolDetection>{};
    for (final detection in detections) {
      final String key =
          '${detection.assignment.channels[ProtocolRole.scl]}:'
          '${detection.assignment.channels[ProtocolRole.sda]}';
      final ProtocolDetection? existing = byPair[key];
      if (existing == null || detection.confidence > existing.confidence) {
        byPair[key] = detection;
      }
    }
    final result = byPair.values.toList()
      ..sort((a, b) => b.confidence.compareTo(a.confidence));
    return List<ProtocolDetection>.unmodifiable(result);
  }

  ProtocolDetection? _evaluate({
    required DigitalEdgeList sclEdges,
    required DigitalEdgeList sdaEdges,
    required ChannelSignalFeatures sclFeatures,
    required int sclChannel,
    required int sdaChannel,
  }) {
    // On a valid bus SDA changes while SCL is low, except for the START and
    // STOP conditions. A data line that changes during the high phase is
    // unrelated to the clock.
    final Uint32List sdaTransitions = sdaEdges.mergedSamples();
    if (sdaTransitions.isEmpty) return null;
    final double highLimit = sdaTransitions.length * 0.4;
    var highTransitions = 0;
    var starts = 0;
    var stops = 0;
    var level = sdaEdges.initialLevel;
    for (final int sample in sdaTransitions) {
      level = !level;
      if (!sclEdges.levelAtSample(sample)) continue;
      highTransitions++;
      if (level) {
        stops++;
      } else {
        starts++;
      }
      if (highTransitions > highLimit) return null;
    }
    if (starts == 0) return null;
    final double highFraction = highTransitions / sdaTransitions.length;

    const I2cDecoderSettings settings = I2cDecoderSettings();
    ProtocolAssignment assignment = ProtocolAssignment(
      protocol: DigitalProtocol.i2c,
      channels: <ProtocolRole, int>{
        ProtocolRole.scl: sclChannel,
        ProtocolRole.sda: sdaChannel,
      },
      settings: settings.toMap(),
    );
    final ProtocolDecodeResult? preview = I2cProtocolDecoder.decodeFromEdges(
      assignment: assignment,
      settings: settings,
      scl: sclEdges,
      sda: sdaEdges,
      maxBytes: 64,
    );
    if (preview == null || preview.items.isEmpty) return null;
    if (!preview.items.any((item) => item.metadata['kind'] == 'address')) {
      return null;
    }
    final ProtocolDecodeResult? full = I2cProtocolDecoder.decodeFromEdges(
      assignment: assignment,
      settings: settings,
      scl: sclEdges,
      sda: sdaEdges,
    );
    if (full == null || full.items.isEmpty) return null;
    assignment = full.assignment;

    final int bytes = full.items.fold<int>(
      0,
      (sum, item) => sum + _metadataInt(item, 'byteCount', 1),
    );
    final int ackedItems = full.items
        .where((item) => item.metadata['ack'] == true)
        .length;
    final double ackRate = ackedItems / full.items.length;
    final double jitterScore =
        (1 - (sclFeatures.periodJitterPercent / 5).clamp(0.0, 1.0)).toDouble();
    final double dutyScore =
        (1 - ((sclFeatures.dutyPercent - 50).abs() / 40).clamp(0.0, 1.0))
            .toDouble();
    final double clockScore = jitterScore * 0.6 + dutyScore * 0.4;
    final double sdaScore = (1 - highFraction / 0.4).clamp(0.0, 1.0).toDouble();
    final double decodeScore = (bytes / 16).clamp(0.0, 1.0).toDouble();
    // The remaining 0.20 is awarded for the structurally valid address
    // element that the preview already required.
    var confidence =
        0.15 * clockScore +
        0.20 * sdaScore +
        0.20 * ackRate +
        0.25 * decodeScore +
        0.20;

    final bool fullResolution =
        sclEdges.fullResolution && sdaEdges.fullResolution;
    final double effectiveInterval = sclEdges.fullResolution
        ? sclFeatures.sampleIntervalSeconds
        : sclFeatures.effectiveSampleIntervalSeconds;
    final double samplesPerPeriod =
        effectiveInterval > 0 && sclFeatures.medianFrequencyHz > 0
        ? 1 / (effectiveInterval * sclFeatures.medianFrequencyHz)
        : 0;
    if (!fullResolution) confidence *= 0.85;
    if (samplesPerPeriod > 0 && samplesPerPeriod < 5) confidence *= 0.6;

    final warnings = <String>[...full.warnings];
    if (samplesPerPeriod > 0) {
      if (samplesPerPeriod < 5) {
        warnings.add(
          'Only ${samplesPerPeriod.toStringAsFixed(1)} samples per SCL period; '
          'the scope undersampled the bus.',
        );
      } else if (samplesPerPeriod < 10) {
        warnings.add(
          '${samplesPerPeriod.toStringAsFixed(1)} samples per SCL period; '
          'edge timing is marginal.',
        );
      }
    }
    if (sclEdges.capped || sdaEdges.capped) {
      warnings.add('The capture was truncated; decoding may be incomplete.');
    }

    final evidence = <String>[
      'SCL D$sclChannel: '
          '${_formatFrequency(sclFeatures.medianFrequencyHz)}, '
          'jitter ${sclFeatures.periodJitterPercent.toStringAsFixed(1)} %, '
          'duty ${sclFeatures.dutyPercent.toStringAsFixed(1)} %',
      'SDA D$sdaChannel: '
          '${(highFraction * 100).toStringAsFixed(1)} % of transitions while '
          'SCL is high',
      'START conditions: $starts, STOP conditions: $stops',
      'Decoded $bytes bytes in ${full.frameCount} transfers, '
          'ACK rate ${(ackRate * 100).toStringAsFixed(1)} %',
      'Address mode: ${_addressModeSummary(full)}',
      'Sample edge: SCL rising',
    ];

    return ProtocolDetection(
      assignment: assignment,
      confidence: confidence.clamp(0.0, 0.99).toDouble(),
      evidence: List<String>.unmodifiable(evidence),
      decode: full,
      warnings: List<String>.unmodifiable(warnings),
    );
  }
}

/// Level transitions of one line after narrow-pulse filtering.
@immutable
class _I2cLine {
  const _I2cLine({required this.transitions, required this.initialLevel});

  /// Builds the transition list of [edges], dropping pulses shorter than
  /// [minPulseSamples]. Dropping a pulse removes both of its transitions, so
  /// the parity of the remaining list is unchanged.
  factory _I2cLine.filtered(DigitalEdgeList edges, int minPulseSamples) {
    final Uint32List merged = edges.mergedSamples();
    if (merged.length < 2 || minPulseSamples <= 0) {
      return _I2cLine(transitions: merged, initialLevel: edges.initialLevel);
    }
    final kept = <int>[];
    var index = 0;
    while (index < merged.length) {
      if (index + 1 < merged.length &&
          merged[index + 1] - merged[index] < minPulseSamples) {
        index += 2;
        continue;
      }
      kept.add(merged[index]);
      index++;
    }
    return _I2cLine(
      transitions: Uint32List.fromList(kept),
      initialLevel: edges.initialLevel,
    );
  }

  /// Ascending samples where the level changed.
  final Uint32List transitions;

  /// Level at sample 0.
  final bool initialLevel;

  /// Level after the transition at [index].
  bool levelAfter(int index) =>
      (index + 1).isEven ? initialLevel : !initialLevel;

  /// Level at [sample], derived from the initial level and edge parity.
  bool levelAt(int sample) {
    final int clamped = sample < 0 ? 0 : sample;
    return _upperBound(transitions, clamped).isEven
        ? initialLevel
        : !initialLevel;
  }

  /// All transitions that change the level to high, in ascending order.
  List<int> risingSamples() {
    final result = <int>[];
    var level = initialLevel;
    for (final int sample in transitions) {
      level = !level;
      if (level) result.add(sample);
    }
    return result;
  }
}

/// One START or STOP condition on the data line.
@immutable
class _I2cCondition {
  const _I2cCondition({required this.sample, required this.isStart});

  final int sample;
  final bool isStart;
}

/// One START segment with the SCL edges that sample its bytes.
@immutable
class _I2cSegment {
  const _I2cSegment({
    required this.index,
    required this.restart,
    required this.stopSample,
    required this.closedByRestart,
    required this.samplingEdges,
  });

  final int index;

  /// Whether the segment begins with a repeated START condition.
  final bool restart;

  /// Sample of the STOP condition, or `null` when the segment has none.
  final int? stopSample;

  /// Whether the segment was closed by the next START condition.
  final bool closedByRestart;

  final List<int> samplingEdges;
}

class _OpenSegment {
  _OpenSegment({required this.index, required this.restart});

  final int index;
  final bool restart;
  final List<int> samplingEdges = <int>[];

  /// Removes the edge that started the SCL high phase containing the
  /// START/STOP condition. That edge is the condition's setup clock, not a
  /// data bit.
  ///
  /// A condition can also be issued in the same high phase as the last
  /// acknowledged byte, without an extra clock. In that case the edge list
  /// already ends on a complete nine-edge group and its last edge is the ACK
  /// bit, which must be kept.
  void dropSetupClock() {
    if (samplingEdges.isNotEmpty && samplingEdges.length % 9 != 0) {
      samplingEdges.removeLast();
    }
  }

  _I2cSegment close({int? stopSample, bool closedByRestart = false}) =>
      _I2cSegment(
        index: index,
        restart: restart,
        stopSample: stopSample,
        closedByRestart: closedByRestart,
        samplingEdges: List<int>.unmodifiable(samplingEdges),
      );
}

/// START and STOP conditions of the data line.
List<_I2cCondition> _conditions(_I2cLine clock, _I2cLine data) {
  final conditions = <_I2cCondition>[];
  for (var index = 0; index < data.transitions.length; index++) {
    final int sample = data.transitions[index];
    // A condition only exists while the clock is high.
    if (!clock.levelAt(sample)) continue;
    conditions.add(
      _I2cCondition(sample: sample, isStart: !data.levelAfter(index)),
    );
  }
  return conditions;
}

/// Rising edges of [clock] without glitch pulses.
///
/// An edge that follows the previous accepted edge too closely belongs to a
/// narrow high pulse and is ignored. Comparing with the last accepted edge,
/// not the previous raw edge, keeps the real edge that follows the glitch.
List<int> _filterSamplingEdges(_I2cLine clock, int minPeriodSamples) {
  final accepted = <int>[];
  for (final int sample in clock.risingSamples()) {
    if (accepted.isNotEmpty && sample - accepted.last < minPeriodSamples) {
      continue;
    }
    accepted.add(sample);
  }
  return accepted;
}

/// Splits the capture into START segments.
///
/// The edge lists are already filtered, so a narrow SDA glitch cannot open a
/// segment. Every segment keeps only the SCL edges that sample data bits; the
/// setup clock of its closing START or STOP condition is dropped.
List<_I2cSegment> _segments({
  required List<_I2cCondition> conditions,
  required List<int> samplingEdges,
}) {
  final segments = <_I2cSegment>[];
  var conditionIndex = 0;
  var edgeIndex = 0;
  var nextIndex = 0;
  _OpenSegment? open;

  while (conditionIndex < conditions.length ||
      edgeIndex < samplingEdges.length) {
    final bool hasCondition = conditionIndex < conditions.length;
    final bool hasEdge = edgeIndex < samplingEdges.length;
    final bool conditionFirst =
        hasCondition &&
        (!hasEdge ||
            conditions[conditionIndex].sample <= samplingEdges[edgeIndex]);
    if (!conditionFirst) {
      final int edge = samplingEdges[edgeIndex++];
      open?.samplingEdges.add(edge);
      continue;
    }

    final _I2cCondition condition = conditions[conditionIndex++];
    final _OpenSegment? previous = open;
    if (previous != null) {
      previous.dropSetupClock();
      if (condition.isStart) {
        segments.add(previous.close(closedByRestart: true));
        open = _OpenSegment(index: nextIndex++, restart: true);
      } else {
        segments.add(previous.close(stopSample: condition.sample));
        open = null;
      }
    } else if (condition.isStart) {
      open = _OpenSegment(index: nextIndex++, restart: false);
    }
  }
  if (open != null) segments.add(open.close());
  return segments;
}

DecodedItem _addressItem({
  required int channel,
  required DigitalEdgeList scl,
  required _I2cSegment segment,
  required int address,
  required int addressBits,
  required bool read,
  required bool ack,
  required int byteIndex,
  required int byteCount,
  required int startSample,
  required int ackSample,
}) => DecodedItem(
  protocol: DigitalProtocol.i2c,
  channel: channel,
  startSeconds: scl.timeForSample(startSample),
  endSeconds: scl.timeForSample(ackSample),
  label: _addressLabel(address, addressBits, read, ack),
  value: address,
  bitCount: addressBits,
  metadata: <String, Object?>{
    'kind': 'address',
    'ack': ack,
    'read': read,
    'addressBits': addressBits,
    'transaction': segment.index,
    'restart': segment.restart,
    'byteIndex': byteIndex,
    'byteCount': byteCount,
    'firstBitSample': startSample,
    'ackSample': ackSample,
  },
);

DecodedItem _dataItem({
  required int channel,
  required DigitalEdgeList scl,
  required _I2cSegment segment,
  required int value,
  required bool ack,
  required bool read,
  required int byteIndex,
  required int startSample,
  required int ackSample,
}) => DecodedItem(
  protocol: DigitalProtocol.i2c,
  channel: channel,
  startSeconds: scl.timeForSample(startSample),
  endSeconds: scl.timeForSample(ackSample),
  label: _dataLabel(value, ack),
  value: value,
  bitCount: 8,
  metadata: <String, Object?>{
    'kind': 'data',
    'ack': ack,
    'read': read,
    'transaction': segment.index,
    'byteIndex': byteIndex,
    'byteCount': 1,
    'firstBitSample': startSample,
    'ackSample': ackSample,
  },
);

String _addressLabel(int address, int addressBits, bool read, bool ack) {
  final String hex = address
      .toRadixString(16)
      .toUpperCase()
      .padLeft(addressBits > 7 ? 3 : 2, '0');
  return '0x$hex ${read ? 'R' : 'W'}${ack ? '' : ' !'}';
}

String _dataLabel(int value, bool ack) {
  final String hex = value.toRadixString(16).toUpperCase().padLeft(2, '0');
  return '0x$hex${ack ? '' : ' !'}';
}

String _addressModeSummary(ProtocolDecodeResult decode) {
  final modes = <int>{};
  for (final item in decode.items) {
    final Object? bits = item.metadata['addressBits'];
    if (bits is int) modes.add(bits);
  }
  if (modes.contains(7) && modes.contains(10)) return '7-bit and 10-bit';
  if (modes.contains(10)) return '10-bit';
  if (modes.contains(7)) return '7-bit';
  return 'none';
}

int _metadataInt(DecodedItem item, String key, int fallback) {
  final Object? value = item.metadata[key];
  return value is num ? value.toInt() : fallback;
}

int _upperBound(Uint32List values, int limit) {
  var low = 0;
  var high = values.length;
  while (low < high) {
    final int middle = (low + high) >> 1;
    if (values[middle] <= limit) {
      low = middle + 1;
    } else {
      high = middle;
    }
  }
  return low;
}

String _formatFrequency(double hertz) {
  if (!hertz.isFinite || hertz <= 0) return '—';
  if (hertz >= 1e6) return '${(hertz / 1e6).toStringAsFixed(3)} MHz';
  if (hertz >= 1e3) return '${(hertz / 1e3).toStringAsFixed(3)} kHz';
  return '${hertz.toStringAsFixed(1)} Hz';
}
