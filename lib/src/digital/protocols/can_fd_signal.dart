import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../../waveform/waveform_converter.dart';
import '../digital_models.dart';
import 'can_fd_models.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// Dominant/recessive edges extracted from one or two input channels.
///
/// Both input modes of the CAN FD decoder produce this same intermediate
/// value, so bit timing and frame parsing are mode-independent. Times are in
/// seconds relative to the acquisition trigger.
@immutable
class CanFdEdgeList {
  const CanFdEdgeList({
    required this.channel,
    required this.edgeTimes,
    required this.edgeLevels,
    required this.initialDominant,
    required this.startSeconds,
    required this.endSeconds,
    required this.sampleIntervalSeconds,
    required this.pointCount,
    required this.fullResolution,
    required this.inputMode,
    required this.thresholdHighVolts,
    required this.thresholdLowVolts,
    required this.hubVolts,
    required this.polarityInverted,
    required this.commonModeVolts,
    required this.warnings,
    required this.metrics,
  });

  /// Primary channel (CAN_H, or the only line).
  final int channel;

  /// Ascending transition times in seconds.
  final Float64List edgeTimes;

  /// Level after each transition: 1 = dominant, 0 = recessive.
  final Uint8List edgeLevels;

  /// Dominant state at [startSeconds].
  final bool initialDominant;

  /// Time of the first usable sample.
  final double startSeconds;

  /// Time of the last usable sample.
  final double endSeconds;

  /// Effective sample interval of the digitized waveform.
  final double sampleIntervalSeconds;

  /// Number of original samples covered by this edge list.
  final int pointCount;

  /// Whether the source was at full resolution.
  final bool fullResolution;

  /// Resolved input mode.
  final CanFdInputMode inputMode;

  /// Upper Schmitt threshold in physical signal units (volts or diff volts).
  final double thresholdHighVolts;

  /// Lower Schmitt threshold in physical signal units (volts or diff volts).
  final double thresholdLowVolts;

  /// Measured signal hub in volts.
  final double hubVolts;

  /// Whether the dominant level was inverted relative to the default.
  final bool polarityInverted;

  /// Mean common-mode voltage of a differential pair, when measured.
  final double? commonModeVolts;

  /// Signal-level warnings (threshold, hub, polarity, common mode).
  final List<String> warnings;

  /// Effective signal metrics used by the result/report.
  final Map<String, Object?> metrics;

  /// Whether any transition exists.
  bool get hasEdges => edgeTimes.isNotEmpty;

  /// Level at [time] (dominant = true).
  bool levelAt(double time) {
    var low = 0;
    var high = edgeTimes.length;
    while (low < high) {
      final int middle = (low + high) >> 1;
      if (edgeTimes[middle] <= time) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    if (low == 0) return initialDominant;
    return edgeLevels[low - 1] != 0;
  }

  /// Acquisition sample index at [time], when the sample interval is known.
  int? sampleForTime(double time) {
    if (sampleIntervalSeconds <= 0) return null;
    final double exact = (time - startSeconds) / sampleIntervalSeconds;
    if (!exact.isFinite) return null;
    return exact.round().clamp(0, math.max(0, pointCount - 1));
  }

  /// Whether an edge lies within [seconds] of [time].
  bool hasEdgeNear(double time, double seconds) {
    if (seconds <= 0 || edgeTimes.isEmpty) return false;
    var low = 0;
    var high = edgeTimes.length;
    while (low < high) {
      final int middle = (low + high) >> 1;
      if (edgeTimes[middle] < time - seconds) {
        low = middle + 1;
      } else {
        high = middle;
      }
    }
    return low < edgeTimes.length && (edgeTimes[low] - time).abs() <= seconds;
  }
}

/// Result of the signal front-end: an edge list plus warnings.
@immutable
class CanFdSignalResult {
  const CanFdSignalResult({this.edges, required this.warnings});

  /// Edge list, or `null` when no usable channel exists.
  final CanFdEdgeList? edges;

  /// Warnings produced before or during digitization.
  final List<String> warnings;
}

/// Builds the mode-independent edge list of a CAN FD assignment.
class CanFdSignalReader {
  CanFdSignalReader._();

  /// Minimum absolute hub of a single-ended signal in volts.
  static const double minSingleEndedHubVolts = 0.4;

  /// Minimum absolute hub of a differential signal in volts.
  static const double minDifferentialHubVolts = 0.8;

  /// Digitizes [assignment] from [capture].
  static CanFdSignalResult read(
    DigitalCapture capture,
    ProtocolAssignment assignment,
    CanFdDecoderSettings settings,
  ) {
    final int? primary = assignment.channels[ProtocolRole.canBus];
    final int? secondary = assignment.channels[ProtocolRole.canLow];
    if (primary == null) {
      return const CanFdSignalResult(
        warnings: <String>['Assign CAN_H to the CAN bus role.'],
      );
    }

    final bool wantsDifferential = switch (settings.inputMode) {
      CanFdInputMode.singleEnded => false,
      CanFdInputMode.differential => true,
      CanFdInputMode.auto => secondary != null && secondary != primary,
    };
    final warnings = <String>[];
    bool differential =
        wantsDifferential && secondary != null && secondary != primary;
    if (wantsDifferential && !differential) {
      warnings.add(
        'Differential mode needs a separate CAN L line; using the single '
        'line instead.',
      );
    }
    if (differential && _isAnalog(primary) != _isAnalog(secondary)) {
      warnings.add(
        'CAN H and CAN L use different source types; using the single '
        'CAN H line instead.',
      );
      differential = false;
    }

    if (differential) {
      if (_isAnalog(primary)) {
        return _readAnalogDifferential(
          capture,
          primary,
          secondary!,
          settings,
          warnings,
        );
      }
      return _readDigitalDifferential(
        capture,
        primary,
        secondary!,
        settings,
        warnings,
      );
    }

    if (_isAnalog(primary)) {
      return _readAnalogSingle(capture, primary, settings, warnings);
    }
    return _readDigitalSingle(capture, primary, settings, warnings);
  }

  static bool _isAnalog(int channel) => channel >= analogChannelBaseIndex;

  static Uint8List? _analogPayload(DigitalCapture capture, int channel) {
    final int index = channel - analogChannelBaseIndex;
    final DigitalRawData? raw = capture.raw;
    if (raw == null || index < 0 || index >= raw.analogPackedChannels.length) {
      return null;
    }
    return raw.analogPackedChannels[index];
  }

  static double? _analogVdiv(DigitalCapture capture, int channel) {
    final int index = channel - analogChannelBaseIndex;
    final DigitalRawData? raw = capture.raw;
    if (raw == null || index < 0 || index >= raw.analogVdiv.length) {
      return null;
    }
    return raw.analogVdiv[index];
  }

  static double? _analogVoffset(DigitalCapture capture, int channel) {
    final int index = channel - analogChannelBaseIndex;
    final DigitalRawData? raw = capture.raw;
    if (raw == null || index < 0 || index >= raw.analogVoffset.length) {
      return null;
    }
    return raw.analogVoffset[index];
  }

  static (double, double)? _analogTimeAxis(DigitalCapture capture, int length) {
    final DigitalRawData? raw = capture.raw;
    if (raw == null || raw.analogSampleRate <= 0 || length <= 1) return null;
    final (double start, double dt) = WaveformConverter.computeTimeAxisOrigin(
      length,
      raw.trdl,
      raw.timebase,
      raw.analogSampleRate,
      sparsing: raw.analogSparsing,
    );
    if (dt <= 0) return null;
    return (start, dt);
  }

  static CanFdSignalResult _fallbackToDigital(
    DigitalCapture capture,
    int channel,
    CanFdDecoderSettings settings,
    List<String> warnings,
    String reason,
  ) {
    warnings.add('$reason Using the digital logic level instead.');
    return _readDigitalSingle(capture, channel, settings, warnings);
  }

  static CanFdSignalResult _readAnalogSingle(
    DigitalCapture capture,
    int channel,
    CanFdDecoderSettings settings,
    List<String> warnings,
  ) {
    final Uint8List? payload = _analogPayload(capture, channel);
    final double? vdiv = _analogVdiv(capture, channel);
    final double? voffset = _analogVoffset(capture, channel);
    if (payload == null || payload.isEmpty || vdiv == null || voffset == null) {
      return _fallbackToDigital(
        capture,
        channel,
        settings,
        warnings,
        'The raw analog payload is unavailable.',
      );
    }
    final (double start, double dt)? axis = _analogTimeAxis(
      capture,
      payload.length,
    );
    if (axis == null) {
      return _fallbackToDigital(
        capture,
        channel,
        settings,
        warnings,
        'The analog time axis is unavailable.',
      );
    }
    final (double tStart, double sampleInterval) = axis;
    final int startSample = payload.length > 32 ? 8 : 0;
    final int count = payload.length - startSample;
    if (count < 2) {
      return CanFdSignalResult(
        warnings: <String>[...warnings, 'The analog record is too short.'],
      );
    }

    final int stride = math.max(1, count ~/ 200000);
    var minVolts = double.infinity;
    var maxVolts = double.negativeInfinity;
    for (var index = startSample; index < payload.length; index += stride) {
      final double volts = WaveformConverter.toVoltage(
        payload[index],
        vdiv,
        voffset,
      );
      if (volts < minVolts) minVolts = volts;
      if (volts > maxVolts) maxVolts = volts;
    }
    if (!minVolts.isFinite || !maxVolts.isFinite || maxVolts - minVolts <= 0) {
      return CanFdSignalResult(
        warnings: <String>[
          ...warnings,
          'The CAN_H signal is constant; no threshold can be derived.',
        ],
      );
    }
    final counts = Uint32List(256);
    var total = 0;
    for (var index = startSample; index < payload.length; index += stride) {
      final double volts = WaveformConverter.toVoltage(
        payload[index],
        vdiv,
        voffset,
      );
      final int bin = _binFor(volts, minVolts, maxVolts);
      counts[bin]++;
      total++;
    }
    final _ClusterStats? clusters = _otsuClusters(
      counts,
      minVolts,
      maxVolts,
      total,
    );
    if (clusters == null) {
      return CanFdSignalResult(
        warnings: <String>[
          ...warnings,
          'The CAN_H signal has only one level; check the probe and ground.',
        ],
      );
    }
    final double hub = clusters.highMean - clusters.lowMean;
    if (hub.abs() < minSingleEndedHubVolts) {
      warnings.add(
        'CAN_H hub is only ${hub.abs().toStringAsFixed(2)} V; at least '
        '${minSingleEndedHubVolts.toStringAsFixed(1)} V is recommended.',
      );
    }
    final double center =
        settings.thresholdMode == CanFdThresholdMode.manual &&
            settings.singleEndedThresholdVolts != null
        ? settings.singleEndedThresholdVolts!
        : (clusters.lowMean + clusters.highMean) / 2;
    final double band = hub.abs() * settings.singleEndedHysteresisPercent / 100;
    final double high = center + band / 2;
    final double low = center - band / 2;

    final bool dominantHigh = switch (settings.polarity) {
      CanFdPolarity.dominantHigh => true,
      CanFdPolarity.dominantLow => false,
      CanFdPolarity.auto => clusters.highWeight <= clusters.lowWeight,
    };
    // The scan works on a signed value whose dominant direction is positive.
    // For a dominant-low line the physical thresholds are mirrored.
    final double signedCenter = dominantHigh ? center : -center;
    final double signedHigh = dominantHigh ? high : -low;
    final double signedLow = dominantHigh ? low : -high;
    final bool polarityInverted =
        settings.polarity == CanFdPolarity.auto && !dominantHigh;
    if (polarityInverted) {
      warnings.add(
        'The dominant level is low; this looks like CAN_L or a transceiver '
        'RX pin. Set the polarity explicitly if the bus is heavily loaded.',
      );
    }

    final edgeTimes = <double>[];
    final edgeLevels = <bool>[];
    var initialDominant = false;
    var currentDominant = false;
    var initialized = false;
    var previousSigned = 0.0;
    var previousIndex = startSample;
    for (var index = startSample; index < payload.length; index++) {
      final double volts = WaveformConverter.toVoltage(
        payload[index],
        vdiv,
        voffset,
      );
      final double signed = dominantHigh ? volts : -volts;
      if (!initialized) {
        currentDominant = signed >= signedCenter;
        initialDominant = currentDominant;
        initialized = true;
        previousSigned = signed;
        previousIndex = index;
        continue;
      }
      final bool wasDominant = currentDominant;
      if (currentDominant) {
        if (signed < signedLow) currentDominant = false;
      } else if (signed > signedHigh) {
        currentDominant = true;
      }
      if (currentDominant != wasDominant) {
        final double threshold = currentDominant ? signedHigh : signedLow;
        final double fraction = _crossingFraction(
          previousSigned,
          signed,
          threshold,
        );
        edgeTimes.add(tStart + (previousIndex + fraction) * sampleInterval);
        edgeLevels.add(currentDominant);
      }
      previousSigned = signed;
      previousIndex = index;
    }
    final double minPulse = math.max(
      2 * sampleInterval,
      settings.glitchFilterFraction *
          math.min(1 / settings.nominalBitRate, 1 / settings.dataBitRate),
    );
    _filterShortPulses(edgeTimes, edgeLevels, minPulse);

    final double endSeconds = tStart + (payload.length - 1) * sampleInterval;
    final Map<String, Object?> metrics = <String, Object?>{
      'inputMode': CanFdInputMode.singleEnded.name,
      'thresholds': <String, Object?>{
        'centerVolts': center,
        'highVolts': high,
        'lowVolts': low,
        'hysteresisVolts': band,
      },
      'hubVolts': hub.abs(),
      'dominantHigh': dominantHigh,
      'samplesPerNominalBit': 1 / (settings.nominalBitRate * sampleInterval),
      'samplesPerDataBit': 1 / (settings.dataBitRate * sampleInterval),
    };
    return CanFdSignalResult(
      edges: CanFdEdgeList(
        channel: channel,
        edgeTimes: Float64List.fromList(edgeTimes),
        edgeLevels: Uint8List.fromList(<int>[
          for (final bool level in edgeLevels) level ? 1 : 0,
        ]),
        initialDominant: initialDominant,
        startSeconds: tStart + startSample * sampleInterval,
        endSeconds: endSeconds,
        sampleIntervalSeconds: sampleInterval,
        pointCount: count,
        fullResolution: true,
        inputMode: CanFdInputMode.singleEnded,
        thresholdHighVolts: high,
        thresholdLowVolts: low,
        hubVolts: hub.abs(),
        polarityInverted: polarityInverted,
        commonModeVolts: null,
        warnings: List<String>.unmodifiable(warnings),
        metrics: metrics,
      ),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  static CanFdSignalResult _readAnalogDifferential(
    DigitalCapture capture,
    int highChannel,
    int lowChannel,
    CanFdDecoderSettings settings,
    List<String> warnings,
  ) {
    final Uint8List? highPayload = _analogPayload(capture, highChannel);
    final Uint8List? lowPayload = _analogPayload(capture, lowChannel);
    final double? highVdiv = _analogVdiv(capture, highChannel);
    final double? lowVdiv = _analogVdiv(capture, lowChannel);
    final double? highOffset = _analogVoffset(capture, highChannel);
    final double? lowOffset = _analogVoffset(capture, lowChannel);
    if (highPayload == null ||
        lowPayload == null ||
        highPayload.isEmpty ||
        lowPayload.isEmpty ||
        highVdiv == null ||
        lowVdiv == null ||
        highOffset == null ||
        lowOffset == null) {
      return _fallbackToDigital(
        capture,
        highChannel,
        settings,
        warnings,
        'The raw analog payloads of CAN H and CAN L are unavailable.',
      );
    }
    final int length = math.min(highPayload.length, lowPayload.length);
    final (double start, double dt)? axis = _analogTimeAxis(capture, length);
    if (axis == null) {
      return _fallbackToDigital(
        capture,
        highChannel,
        settings,
        warnings,
        'The analog time axis is unavailable.',
      );
    }
    final (double tStart, double sampleInterval) = axis;
    final int startSample = length > 32 ? 8 : 0;
    final int count = length - startSample;
    if (count < 2) {
      return CanFdSignalResult(
        warnings: <String>[...warnings, 'The analog record is too short.'],
      );
    }
    final double skewSamples = settings.deskewUnit == CanFdDeskewUnit.samples
        ? settings.deskew
        : settings.deskew * 1e-9 / sampleInterval;
    if (skewSamples != 0 && !settings.interpolateDeskew) {
      warnings.add('Fractional deskew is rounded to whole samples.');
    }
    final int stride = math.max(1, count ~/ 200000);

    double diffAt(int index) {
      final double high = WaveformConverter.toVoltage(
        highPayload[index],
        highVdiv,
        highOffset,
      );
      final double low = _voltageAt(
        lowPayload,
        lowVdiv,
        lowOffset,
        index - skewSamples,
        settings.interpolateDeskew,
      );
      return high - low;
    }

    var minDiff = double.infinity;
    var maxDiff = double.negativeInfinity;
    var commonModeSum = 0.0;
    var commonModeCount = 0;
    for (var index = startSample; index < length; index += stride) {
      final double diff = diffAt(index);
      if (diff < minDiff) minDiff = diff;
      if (diff > maxDiff) maxDiff = diff;
      commonModeSum +=
          (WaveformConverter.toVoltage(
                highPayload[index],
                highVdiv,
                highOffset,
              ) +
              WaveformConverter.toVoltage(
                lowPayload[index],
                lowVdiv,
                lowOffset,
              )) /
          2;
      commonModeCount++;
    }
    if (!minDiff.isFinite || !maxDiff.isFinite || maxDiff - minDiff <= 0) {
      return CanFdSignalResult(
        warnings: <String>[
          ...warnings,
          'The differential CAN signal is constant; check both probes.',
        ],
      );
    }
    final double commonMode = commonModeCount == 0
        ? 0
        : commonModeSum / commonModeCount;
    if ((commonMode - settings.commonModeNominalVolts).abs() >
        settings.commonModeToleranceVolts) {
      warnings.add(
        'Common-mode level ${commonMode.toStringAsFixed(2)} V deviates from '
        '${settings.commonModeNominalVolts.toStringAsFixed(1)} V.',
      );
    }
    final counts = Uint32List(256);
    var total = 0;
    for (var index = startSample; index < length; index += stride) {
      final int bin = _binFor(diffAt(index), minDiff, maxDiff);
      counts[bin]++;
      total++;
    }
    final _ClusterStats? clusters = _otsuClusters(
      counts,
      minDiff,
      maxDiff,
      total,
    );
    if (clusters == null) {
      return CanFdSignalResult(
        warnings: <String>[
          ...warnings,
          'The differential signal has only one level.',
        ],
      );
    }
    final bool swappedClusters =
        clusters.lowMean.abs() > clusters.highMean.abs();
    final double recessiveMean = swappedClusters
        ? clusters.highMean
        : clusters.lowMean;
    final double dominantMean = swappedClusters
        ? clusters.lowMean
        : clusters.highMean;
    final double hub = (dominantMean - recessiveMean).abs();
    if (hub < minDifferentialHubVolts) {
      warnings.add(
        'Differential hub is only ${hub.toStringAsFixed(2)} V; at least '
        '${minDifferentialHubVolts.toStringAsFixed(1)} V is recommended.',
      );
    }
    if (dominantMean.abs() < 0.9) {
      warnings.add(
        'Dominant differential level is only '
        '${dominantMean.abs().toStringAsFixed(2)} V (ISO expects about '
        '1.5-3 V).',
      );
    }
    if (recessiveMean.abs() > 0.5) {
      warnings.add(
        'Recessive differential level is '
        '${recessiveMean.abs().toStringAsFixed(2)} V (ISO expects about '
        '0 V).',
      );
    }
    final bool swapped =
        settings.swapDifferentialLines ||
        (settings.polarity == CanFdPolarity.dominantLow) ||
        (settings.polarity == CanFdPolarity.auto &&
            dominantMean < recessiveMean);
    if (swapped &&
        settings.polarity == CanFdPolarity.auto &&
        !settings.swapDifferentialLines) {
      warnings.add(
        'CAN_H and CAN_L appear swapped; decoding the inverted differential '
        'signal.',
      );
    }
    final double sign = swapped ? -1 : 1;
    final double centeredRecessive = sign * recessiveMean;
    final double center =
        settings.thresholdMode == CanFdThresholdMode.manual &&
            settings.differentialThresholdVolts != null
        ? sign * settings.differentialThresholdVolts!.abs()
        : centeredRecessive + 0.35 * hub;
    final double band = hub * settings.differentialHysteresisPercent / 100;
    final double high = center + band / 2;
    final double low = center - band / 2;

    final edgeTimes = <double>[];
    final edgeLevels = <bool>[];
    var initialDominant = false;
    var currentDominant = false;
    var initialized = false;
    var previousSigned = 0.0;
    var previousIndex = startSample;
    for (var index = startSample; index < length; index++) {
      final double signed = sign * diffAt(index);
      if (!initialized) {
        currentDominant = signed >= center;
        initialDominant = currentDominant;
        initialized = true;
        previousSigned = signed;
        previousIndex = index;
        continue;
      }
      final bool wasDominant = currentDominant;
      if (currentDominant) {
        if (signed < low) currentDominant = false;
      } else if (signed > high) {
        currentDominant = true;
      }
      if (currentDominant != wasDominant) {
        final double threshold = currentDominant ? high : low;
        final double fraction = _crossingFraction(
          previousSigned,
          signed,
          threshold,
        );
        edgeTimes.add(tStart + (previousIndex + fraction) * sampleInterval);
        edgeLevels.add(currentDominant);
      }
      previousSigned = signed;
      previousIndex = index;
    }
    final double minPulse = math.max(
      2 * sampleInterval,
      settings.glitchFilterFraction *
          math.min(1 / settings.nominalBitRate, 1 / settings.dataBitRate),
    );
    _filterShortPulses(edgeTimes, edgeLevels, minPulse);

    final double endSeconds = tStart + (length - 1) * sampleInterval;
    final Map<String, Object?> metrics = <String, Object?>{
      'inputMode': CanFdInputMode.differential.name,
      'thresholds': <String, Object?>{
        'centerVolts': center.abs(),
        'highVolts': high.abs(),
        'lowVolts': low.abs(),
        'hysteresisVolts': band,
      },
      'hubVolts': hub,
      'dominantHigh': !swapped,
      'swappedLines': swapped,
      'commonModeVolts': commonMode,
      'samplesPerNominalBit': 1 / (settings.nominalBitRate * sampleInterval),
      'samplesPerDataBit': 1 / (settings.dataBitRate * sampleInterval),
    };
    return CanFdSignalResult(
      edges: CanFdEdgeList(
        channel: highChannel,
        edgeTimes: Float64List.fromList(edgeTimes),
        edgeLevels: Uint8List.fromList(<int>[
          for (final bool level in edgeLevels) level ? 1 : 0,
        ]),
        initialDominant: initialDominant,
        startSeconds: tStart + startSample * sampleInterval,
        endSeconds: endSeconds,
        sampleIntervalSeconds: sampleInterval,
        pointCount: count,
        fullResolution: true,
        inputMode: CanFdInputMode.differential,
        thresholdHighVolts: high.abs(),
        thresholdLowVolts: low.abs(),
        hubVolts: hub,
        polarityInverted: swapped,
        commonModeVolts: commonMode,
        warnings: List<String>.unmodifiable(warnings),
        metrics: metrics,
      ),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  static CanFdSignalResult _readDigitalSingle(
    DigitalCapture capture,
    int channel,
    CanFdDecoderSettings settings,
    List<String> warnings,
  ) {
    final DigitalEdgeList? digital = SignalFeatureExtractor.buildEdges(
      capture,
      channel,
      fullResolution: true,
    );
    if (digital == null || digital.edgeCount == 0) {
      return CanFdSignalResult(
        warnings: <String>[
          ...warnings,
          'The selected CAN line carries no edges.',
        ],
      );
    }
    final double highFraction = _digitalHighFraction(digital);
    final bool dominantHigh = switch (settings.polarity) {
      CanFdPolarity.dominantHigh => true,
      CanFdPolarity.dominantLow => false,
      CanFdPolarity.auto => highFraction < 0.5,
    };
    final bool polarityInverted =
        settings.polarity == CanFdPolarity.auto && !dominantHigh;
    if (polarityInverted) {
      warnings.add(
        'The dominant logic level is low; this looks like CAN_L or a '
        'transceiver RX pin.',
      );
    }
    final bool initialDominant = digital.initialLevel == dominantHigh;
    final edgeTimes = <double>[];
    final edgeLevels = <bool>[];
    final merged = digital.mergedSamples();
    var current = initialDominant;
    for (final int sample in merged) {
      final bool level = digital.levelAtSample(sample) == dominantHigh;
      if (level == current) continue;
      current = level;
      edgeTimes.add(digital.timeForSample(sample));
      edgeLevels.add(level);
    }
    final double dt = digital.sampleIntervalSeconds;
    final double endSeconds =
        digital.startTimeSeconds + math.max(0, digital.pointCount - 1) * dt;
    final Map<String, Object?> metrics = <String, Object?>{
      'inputMode': CanFdInputMode.singleEnded.name,
      'digitalInput': true,
      'dominantHigh': dominantHigh,
      if (dt > 0) 'samplesPerNominalBit': 1 / (settings.nominalBitRate * dt),
      if (dt > 0) 'samplesPerDataBit': 1 / (settings.dataBitRate * dt),
    };
    return CanFdSignalResult(
      edges: CanFdEdgeList(
        channel: channel,
        edgeTimes: Float64List.fromList(edgeTimes),
        edgeLevels: Uint8List.fromList(<int>[
          for (final bool level in edgeLevels) level ? 1 : 0,
        ]),
        initialDominant: initialDominant,
        startSeconds: digital.startTimeSeconds,
        endSeconds: endSeconds,
        sampleIntervalSeconds: dt,
        pointCount: digital.pointCount,
        fullResolution: digital.fullResolution,
        inputMode: CanFdInputMode.singleEnded,
        thresholdHighVolts: 0.5,
        thresholdLowVolts: 0.5,
        hubVolts: 1,
        polarityInverted: polarityInverted,
        commonModeVolts: null,
        warnings: List<String>.unmodifiable(warnings),
        metrics: metrics,
      ),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  static CanFdSignalResult _readDigitalDifferential(
    DigitalCapture capture,
    int highChannel,
    int lowChannel,
    CanFdDecoderSettings settings,
    List<String> warnings,
  ) {
    final DigitalEdgeList? highEdges = SignalFeatureExtractor.buildEdges(
      capture,
      highChannel,
      fullResolution: true,
    );
    final DigitalEdgeList? lowEdges = SignalFeatureExtractor.buildEdges(
      capture,
      lowChannel,
      fullResolution: true,
    );
    if (highEdges == null || lowEdges == null) {
      return _fallbackToDigital(
        capture,
        highChannel,
        settings,
        warnings,
        'One of the digital differential lines carries no data.',
      );
    }
    final bool dominantHigh = switch (settings.polarity) {
      CanFdPolarity.dominantHigh => true,
      CanFdPolarity.dominantLow => false,
      CanFdPolarity.auto => true,
    };
    final bool switched = settings.swapDifferentialLines || !dominantHigh;
    final int pointCount = math.min(highEdges.pointCount, lowEdges.pointCount);
    if (pointCount <= 1) {
      return CanFdSignalResult(
        warnings: <String>[...warnings, 'The digital record is too short.'],
      );
    }
    final int step = math.max(highEdges.sampleStride, lowEdges.sampleStride);
    final edgeTimes = <double>[];
    final edgeLevels = <bool>[];
    bool? initial;
    var current = false;
    for (var sample = 0; sample < pointCount; sample += step) {
      final bool high = highEdges.levelAtSample(sample);
      final bool low = lowEdges.levelAtSample(sample);
      if (high == low) continue;
      final bool dominant = high && !low;
      final bool level = switched ? !dominant : dominant;
      if (initial == null) {
        initial = level;
        current = level;
        continue;
      }
      if (level == current) continue;
      current = level;
      edgeTimes.add(highEdges.timeForSample(sample));
      edgeLevels.add(level);
    }
    if (initial == null) {
      return CanFdSignalResult(
        warnings: <String>[
          ...warnings,
          'The differential digital lines are not complementary.',
        ],
      );
    }
    final double dt = highEdges.sampleIntervalSeconds;
    final double endSeconds =
        highEdges.startTimeSeconds + math.max(0, pointCount - 1) * dt;
    final Map<String, Object?> metrics = <String, Object?>{
      'inputMode': CanFdInputMode.differential.name,
      'digitalInput': true,
      'dominantHigh': !switched,
      'swappedLines': switched,
      if (dt > 0) 'samplesPerNominalBit': 1 / (settings.nominalBitRate * dt),
      if (dt > 0) 'samplesPerDataBit': 1 / (settings.dataBitRate * dt),
    };
    return CanFdSignalResult(
      edges: CanFdEdgeList(
        channel: highChannel,
        edgeTimes: Float64List.fromList(edgeTimes),
        edgeLevels: Uint8List.fromList(<int>[
          for (final bool level in edgeLevels) level ? 1 : 0,
        ]),
        initialDominant: initial,
        startSeconds: highEdges.startTimeSeconds,
        endSeconds: endSeconds,
        sampleIntervalSeconds: dt,
        pointCount: pointCount,
        fullResolution: highEdges.fullResolution && lowEdges.fullResolution,
        inputMode: CanFdInputMode.differential,
        thresholdHighVolts: 0.5,
        thresholdLowVolts: 0.5,
        hubVolts: 1,
        polarityInverted: switched,
        commonModeVolts: null,
        warnings: List<String>.unmodifiable(warnings),
        metrics: metrics,
      ),
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  static double _digitalHighFraction(DigitalEdgeList edges) {
    final double start = edges.startTimeSeconds;
    final double end =
        start + math.max(0, edges.pointCount - 1) * edges.sampleIntervalSeconds;
    if (end <= start) return 0;
    var highTime = 0.0;
    var level = edges.initialLevel;
    var time = start;
    for (final int sample in edges.mergedSamples()) {
      final double next = edges.timeForSample(sample);
      if (level) highTime += (next - time).clamp(0, double.infinity);
      level = edges.levelAtSample(sample);
      time = next;
    }
    if (level) highTime += (end - time).clamp(0, double.infinity);
    return highTime / (end - start);
  }

  static double _voltageAt(
    Uint8List payload,
    double vdiv,
    double voffset,
    double position,
    bool interpolate,
  ) {
    if (position <= 0) {
      return WaveformConverter.toVoltage(payload[0], vdiv, voffset);
    }
    if (position >= payload.length - 1) {
      return WaveformConverter.toVoltage(
        payload[payload.length - 1],
        vdiv,
        voffset,
      );
    }
    if (!interpolate) {
      final int index = position.round().clamp(0, payload.length - 1);
      return WaveformConverter.toVoltage(payload[index], vdiv, voffset);
    }
    final int lower = position.floor();
    final double fraction = position - lower;
    final double v0 = WaveformConverter.toVoltage(
      payload[lower],
      vdiv,
      voffset,
    );
    final double v1 = WaveformConverter.toVoltage(
      payload[lower + 1],
      vdiv,
      voffset,
    );
    return v0 + (v1 - v0) * fraction;
  }

  static int _binFor(double value, double minValue, double maxValue) {
    if (maxValue <= minValue) return 0;
    final double scaled = (value - minValue) / (maxValue - minValue) * 255;
    return scaled.round().clamp(0, 255);
  }

  static _ClusterStats? _otsuClusters(
    Uint32List counts,
    double minValue,
    double maxValue,
    int total,
  ) {
    if (total <= 0 || maxValue <= minValue) return null;
    var totalCount = 0;
    var totalSum = 0.0;
    for (var bin = 0; bin < counts.length; bin++) {
      totalCount += counts[bin];
      totalSum += counts[bin] * _binCenter(bin, minValue, maxValue);
    }
    if (totalCount == 0) return null;
    var weightLow = 0;
    var sumLow = 0.0;
    var best = -1.0;
    var bestBin = -1;
    for (var bin = 0; bin < counts.length - 1; bin++) {
      weightLow += counts[bin];
      sumLow += counts[bin] * _binCenter(bin, minValue, maxValue);
      final int weightHigh = totalCount - weightLow;
      if (weightLow == 0 || weightHigh == 0) continue;
      final double meanLow = sumLow / weightLow;
      final double meanHigh = (totalSum - sumLow) / weightHigh;
      final double between =
          weightLow.toDouble() *
          weightHigh.toDouble() *
          (meanLow - meanHigh) *
          (meanLow - meanHigh);
      if (between > best) {
        best = between;
        bestBin = bin;
      }
    }
    if (bestBin < 0) return null;
    var lowCount = 0;
    var lowSum = 0.0;
    var highCount = 0;
    var highSum = 0.0;
    for (var bin = 0; bin < counts.length; bin++) {
      final int count = counts[bin];
      final double center = _binCenter(bin, minValue, maxValue);
      if (bin <= bestBin) {
        lowCount += count;
        lowSum += count * center;
      } else {
        highCount += count;
        highSum += count * center;
      }
    }
    if (lowCount == 0 || highCount == 0) return null;
    return _ClusterStats(
      lowMean: lowSum / lowCount,
      highMean: highSum / highCount,
      lowWeight: lowCount,
      highWeight: highCount,
    );
  }

  static double _binCenter(int bin, double minValue, double maxValue) =>
      minValue + (bin + 0.5) / 256 * (maxValue - minValue);

  static double _crossingFraction(
    double previous,
    double current,
    double threshold,
  ) {
    final double delta = current - previous;
    if (delta == 0 || !delta.isFinite) return 1;
    final double fraction = (threshold - previous) / delta;
    return fraction.clamp(0.0, 1.0);
  }

  static void _filterShortPulses(
    List<double> times,
    List<bool> levels,
    double minPulse,
  ) {
    if (times.isEmpty || minPulse <= 0) return;
    final keptTimes = <double>[];
    final keptLevels = <bool>[];
    var index = 0;
    while (index < times.length) {
      if (index + 1 < times.length &&
          times[index + 1] - times[index] < minPulse) {
        index += 2;
        continue;
      }
      keptTimes.add(times[index]);
      keptLevels.add(levels[index]);
      index++;
    }
    times
      ..clear()
      ..addAll(keptTimes);
    levels
      ..clear()
      ..addAll(keptLevels);
  }
}

@immutable
class _ClusterStats {
  const _ClusterStats({
    required this.lowMean,
    required this.highMean,
    required this.lowWeight,
    required this.highWeight,
  });

  final double lowMean;
  final double highMean;
  final int lowWeight;
  final int highWeight;
}
