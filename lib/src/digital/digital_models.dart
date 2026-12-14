import 'dart:typed_data';

import 'package:flutter/material.dart';

/// Display colours for the 16 digital channels D0–D15.
///
/// The first eight are warm, the upper eight cool, so the two threshold
/// groups (L8 = D0–D7, H8 = D8–D15) are visually distinct.
const List<Color> digitalChannelColors = [
  Color(0xFFFFD54F),
  Color(0xFFFFB74D),
  Color(0xFFFF8A65),
  Color(0xFFFF7A7A),
  Color(0xFFF06292),
  Color(0xFFBA68C8),
  Color(0xFF9575CD),
  Color(0xFF7986CB),
  Color(0xFF4FC3F7),
  Color(0xFF4DD0E1),
  Color(0xFF4DB6AC),
  Color(0xFF66BB6A),
  Color(0xFF9CCC65),
  Color(0xFFD4E157),
  Color(0xFFA1887F),
  Color(0xFFB0BEC5),
];

/// Number of digital input lines D0–D15.
const int digitalChannelCount = 16;

/// Maximum number of analog channels that can additionally be analyzed.
const int maxAnalogChannelCount = 4;

/// Whether an instrument with [analogChannelCount] analog channels exposes
/// the digital lines D0–D15.
///
/// Four-channel SDS1000X-E models have the logic-analyzer inputs; two-channel
/// models use the Digital Panel in analog-only mode.
bool instrumentHasDigitalChannels(int analogChannelCount) =>
    analogChannelCount >= 4;

/// Index of the first analog channel in the combined channel space.
const int analogChannelBaseIndex = digitalChannelCount;

/// Whether [channel] refers to an analog channel (CH1–CH4).
bool isAnalogChannelIndex(int channel) =>
    channel >= analogChannelBaseIndex &&
    channel < analogChannelBaseIndex + maxAnalogChannelCount;

/// Combined channel index of the analog channel at [analogIndex]
/// (0 = CH1). The combined space is D0–D15 first, then CH1–CH4.
int channelIndexForAnalog(int analogIndex) =>
    analogChannelBaseIndex + analogIndex;

/// Display name of a combined digital/analog channel index.
///
/// `0`–`15` map to `D0`–`D15`; `16`–`19` map to `CH1`–`CH4`.
String digitalChannelName(int channel) => channel < digitalChannelCount
    ? 'D$channel'
    : 'CH${channel - analogChannelBaseIndex + 1}';

/// Channel group shown in the digital bus strip.
///
/// The low group is drawn as the upper row, the high group as the lower row.
enum DigitalBusGroup {
  low(0, 7),
  high(8, 15);

  const DigitalBusGroup(this.firstChannel, this.lastChannel);

  final int firstChannel;
  final int lastChannel;

  int get bitCount => lastChannel - firstChannel + 1;
}

/// Format of the bus value display.
enum DigitalBusFormat {
  binary('Binary'),
  decimal('Decimal'),
  hex('Hex');

  const DigitalBusFormat(this.label);

  final String label;

  String format(int value, int bitCount) {
    switch (this) {
      case DigitalBusFormat.binary:
        return value.toRadixString(2).padLeft(bitCount, '0');
      case DigitalBusFormat.decimal:
        return value.toString();
      case DigitalBusFormat.hex:
        final digits = (bitCount / 4).ceil();
        return value.toRadixString(16).toUpperCase().padLeft(digits, '0');
    }
  }
}

/// Whether at least one channel of [group] has decoded data.
bool digitalBusHasData(List<DigitalTrace?> traces, DigitalBusGroup group) {
  for (
    var channel = group.firstChannel;
    channel <= group.lastChannel;
    channel++
  ) {
    if (traces[channel] != null) return true;
  }
  return false;
}

/// Groups that have at least one decoded data line, in display order (low
/// bus first).
List<DigitalBusGroup> digitalBusGroupsWithData(List<DigitalTrace?> traces) => [
  for (final group in DigitalBusGroup.values)
    if (digitalBusHasData(traces, group)) group,
];

/// Number of bus bits that can carry a value in [group].
///
/// Only channels with a decoded trace are counted, and only those at or
/// below the highest active channel. Channels above it can contribute
/// leading zeros only, so the binary bus display suppresses them: with
/// D0–D2 active, three digits are shown.
int digitalBusActiveBitCount(
  List<DigitalTrace?> traces,
  DigitalBusGroup group,
) {
  for (
    var channel = group.lastChannel;
    channel >= group.firstChannel;
    channel--
  ) {
    if (traces[channel] != null) return channel - group.firstChannel + 1;
  }
  return 0;
}

/// Bus value at [sample]; D0 (or D8 in the high group) is the least
/// significant bit. Missing traces contribute a zero bit.
int digitalBusValue(
  List<DigitalTrace?> traces,
  DigitalBusGroup group,
  int sample,
) {
  var value = 0;
  var bit = 0;
  for (
    var channel = group.firstChannel;
    channel <= group.lastChannel;
    channel++
  ) {
    final trace = traces[channel];
    if (trace != null && trace.levelAtSample(sample)) {
      value |= 1 << bit;
    }
    bit++;
  }
  return value;
}

/// Logic-family presets accepted by the digital threshold command.
enum DigitalLogicFamily {
  ttl('TTL', 'TTL'),
  cmos('CMOS', 'CMOS'),
  lvcmos33('LVCMOS33', 'LVCMOS 3.3 V'),
  lvcmos25('LVCMOS25', 'LVCMOS 2.5 V'),
  custom('CUSTOM', 'Custom');

  const DigitalLogicFamily(this.scpiValue, this.label);

  /// Value used on the wire, e.g. `LVCMOS33`.
  final String scpiValue;

  /// Human-readable label for the control panel.
  final String label;

  /// Parses a `TSM?` response such as `L8:TSM CUSTOM`.
  ///
  /// Comparison ignores dots so both the documented `LVCMOS33` keyword and a
  /// `LVCMOS3.3` readback map to the same family.
  static DigitalLogicFamily? fromScpi(String raw) {
    var token = raw.trim().toUpperCase();
    final lastSpace = token.lastIndexOf(' ');
    if (lastSpace >= 0) token = token.substring(lastSpace + 1).trim();
    token = token.replaceAll('.', '');
    for (final family in values) {
      if (family.scpiValue.replaceAll('.', '') == token) return family;
    }
    return null;
  }
}

/// Threshold configuration of one digital channel group (L8 or H8).
@immutable
class DigitalGroupThreshold {
  const DigitalGroupThreshold({required this.family, this.customVolts = 0.0});

  final DigitalLogicFamily family;
  final double customVolts;

  DigitalGroupThreshold copyWith({
    DigitalLogicFamily? family,
    double? customVolts,
  }) => DigitalGroupThreshold(
    family: family ?? this.family,
    customVolts: customVolts ?? this.customVolts,
  );

  @override
  bool operator ==(Object other) =>
      other is DigitalGroupThreshold &&
      other.family == family &&
      other.customVolts == customVolts;

  @override
  int get hashCode => Object.hash(family, customVolts);
}

/// Maps sample indices to time for one transferred digital record.
@immutable
class DigitalTimebase {
  const DigitalTimebase({
    required this.timebase,
    required this.trdl,
    required this.startTime,
    required this.sampleInterval,
    required this.pointCount,
  });

  /// Seconds per horizontal division (TDIV).
  final double timebase;

  /// Trigger delay (TRDL).
  final double trdl;

  /// Time of transferred sample 0.
  final double startTime;

  /// Time between two transferred samples.
  final double sampleInterval;

  /// Number of transferred sample points.
  final int pointCount;

  double timeForSample(int sample) => startTime + sample * sampleInterval;

  /// Returns the sample index at [time], or `null` when the interval is zero.
  int? sampleForTime(double time) {
    if (sampleInterval <= 0) return null;
    return ((time - startTime) / sampleInterval).floor();
  }
}

/// One decoded digital channel.
///
/// Samples are stored as transitions instead of one value per sample. With a
/// record of 250 000 points the transition list is at most 250 000 entries
/// and is usually far smaller. [stride] greater than one means the trace was
/// decimated to keep memory bounded; transition indices are then in stride
/// units.
class DigitalTrace {
  const DigitalTrace({
    required this.channel,
    required this.pointCount,
    required this.transitionSamples,
    required this.initialLevel,
    this.stride = 1,
    this.truncated = false,
  });

  final int channel;

  /// Original number of sample points in the transfer.
  final int pointCount;

  /// Ascending indices where the level changes, in stride units.
  final Uint32List transitionSamples;

  /// Level at sample 0.
  final bool initialLevel;

  /// Decoding stride (1 = every sample).
  final int stride;

  /// Whether decoding was decimated because the record exceeded the cap.
  final bool truncated;

  /// Returns the level at [sample].
  bool levelAtSample(int sample) {
    if (sample < 0) sample = 0;
    final int unit = sample ~/ stride;
    // Count transitions with index <= unit.
    int low = 0;
    int high = transitionSamples.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (transitionSamples[mid] <= unit) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return (low.isEven) ? initialLevel : !initialLevel;
  }

  /// Whether the open-closed interval `(firstExclusive, lastInclusive]`
  /// contains a level change.
  bool hasTransitionInRange(int firstExclusive, int lastInclusive) {
    if (lastInclusive <= firstExclusive) return false;
    final int lowUnit = (firstExclusive + stride) ~/ stride;
    final int highUnit = lastInclusive ~/ stride;
    if (lowUnit > highUnit) return false;

    int low = 0;
    int high = transitionSamples.length;
    while (low < high) {
      final int mid = (low + high) >> 1;
      if (transitionSamples[mid] < lowUnit) {
        low = mid + 1;
      } else {
        high = mid;
      }
    }
    return low < transitionSamples.length && transitionSamples[low] <= highUnit;
  }
}

/// Two consecutive phase halves of a digital period.
@immutable
class DigitalPulseMeasurement {
  const DigitalPulseMeasurement({
    required this.firstEdgeSample,
    required this.middleEdgeSample,
    required this.lastEdgeSample,
    required this.firstLevel,
  });

  /// Sample index of the edge at the start of the hovered phase.
  final int firstEdgeSample;

  /// Sample index of the edge ending the hovered phase.
  final int middleEdgeSample;

  /// Sample index of the edge after [middleEdgeSample].
  final int lastEdgeSample;

  /// Level of the phase between [firstEdgeSample] and [middleEdgeSample].
  final bool firstLevel;

  /// Width of the hovered phase in samples.
  int get firstHalfSamples => middleEdgeSample - firstEdgeSample;

  /// Width of the following phase in samples.
  int get secondHalfSamples => lastEdgeSample - middleEdgeSample;
}

/// Returns the pair of phase halves around [sample] on [trace].
///
/// The hovered phase starts at its previous transition (or at sample 0 when
/// none precedes it) and ends at the next transition; the following phase
/// ends at the transition after that. Returns `null` when either following
/// edge is missing, so a truncated half is never shown.
DigitalPulseMeasurement? digitalPulseMeasurementAt(
  DigitalTrace trace,
  int sample,
) {
  final int stride = trace.stride <= 0 ? 1 : trace.stride;
  final int unit = (sample < 0 ? 0 : sample) ~/ stride;
  final int index = _upperBoundTransitions(trace.transitionSamples, unit);
  if (index + 1 >= trace.transitionSamples.length) return null;
  final int firstEdge = index == 0
      ? 0
      : trace.transitionSamples[index - 1] * stride;
  final int middleEdge = trace.transitionSamples[index] * stride;
  final int lastEdge = trace.transitionSamples[index + 1] * stride;
  return DigitalPulseMeasurement(
    firstEdgeSample: firstEdge,
    middleEdgeSample: middleEdge,
    lastEdgeSample: lastEdge,
    firstLevel: trace.levelAtSample(sample),
  );
}

int _upperBoundTransitions(Uint32List values, int limit) {
  var low = 0;
  var high = values.length;
  while (low < high) {
    final int mid = (low + high) >> 1;
    if (values[mid] <= limit) {
      low = mid + 1;
    } else {
      high = mid;
    }
  }
  return low;
}

/// Raw result of one digital acquisition.
@immutable
class DigitalRawData {
  const DigitalRawData({
    required this.digitalEnabled,
    required this.traceEnabled,
    required this.timebase,
    required this.trdl,
    required this.sampleRate,
    required this.recordPoints,
    required this.sparsing,
    required this.packedChannels,
    required this.pointCounts,
    required this.acquiredAt,
    this.lowThreshold,
    this.highThreshold,
    this.analogPackedChannels = const <Uint8List?>[],
    this.analogVdiv = const <double?>[],
    this.analogVoffset = const <double?>[],
    this.analogSampleRate = 0.0,
    this.analogSparsing = 1,
  });

  /// Whether `DI:SW?` reported ON.
  final bool digitalEnabled;

  /// Channels requested for this acquisition (16 entries). The app's local
  /// selection is authoritative; the scope's `TRA` state is not used for
  /// deciding what the digital view displays.
  final List<bool> traceEnabled;

  /// Threshold of the L8 group (D0–D7), when it could be read.
  final DigitalGroupThreshold? lowThreshold;

  /// Threshold of the H8 group (D8–D15), when it could be read.
  final DigitalGroupThreshold? highThreshold;

  /// TDIV in seconds per division.
  final double timebase;

  /// TRDL in seconds.
  final double trdl;

  /// Digital sample rate from `DI:SARA?`.
  final double sampleRate;

  /// Record length from `SANU?` in sample points.
  final int recordPoints;

  /// Effective `WFSU` sparsing factor.
  final int sparsing;

  /// Packed payload per channel (16 entries), `null` when not transferred.
  final List<Uint8List?> packedChannels;

  /// Declared point count per channel (16 entries).
  final List<int> pointCounts;

  /// Packed analog payloads read from the same frozen frame as the digital
  /// record (index 0 = CH1). Empty when no analog channel was requested.
  final List<Uint8List?> analogPackedChannels;

  /// Vertical scale (V/div) of the analog channels, index 0 = CH1.
  final List<double?> analogVdiv;

  /// Vertical offset (V) of the analog channels, index 0 = CH1.
  final List<double?> analogVoffset;

  /// Analog sample rate from `SARA?`.
  final double analogSampleRate;

  /// Effective `WFSU` sparsing factor of the analog transfer.
  final int analogSparsing;

  final DateTime acquiredAt;

  int get maxPointCount {
    var max = 0;
    for (final count in pointCounts) {
      if (count > max) max = count;
    }
    return max;
  }

  /// Largest transferred point count of the analog channels.
  int get maxAnalogPointCount {
    var max = 0;
    for (final payload in analogPackedChannels) {
      if (payload != null && payload.length > max) max = payload.length;
    }
    return max;
  }

  bool get hasAnyPayload =>
      packedChannels.any((payload) => payload != null && payload.isNotEmpty) ||
      analogPackedChannels.any(
        (payload) => payload != null && payload.isNotEmpty,
      );
}

/// Local display choices that do not have a SCPI representation on the
/// SDS1000X-E series.
@immutable
class DigitalDisplaySettings {
  const DigitalDisplaySettings({
    this.compactRows = false,
    this.busEnabled = false,
    this.busFormat = DigitalBusFormat.hex,
  });

  final bool compactRows;
  final bool busEnabled;
  final DigitalBusFormat busFormat;

  double get traceHeightFraction => compactRows ? 0.35 : 0.55;

  DigitalDisplaySettings copyWith({
    bool? compactRows,
    bool? busEnabled,
    DigitalBusFormat? busFormat,
  }) => DigitalDisplaySettings(
    compactRows: compactRows ?? this.compactRows,
    busEnabled: busEnabled ?? this.busEnabled,
    busFormat: busFormat ?? this.busFormat,
  );

  @override
  bool operator ==(Object other) =>
      other is DigitalDisplaySettings &&
      other.compactRows == compactRows &&
      other.busEnabled == busEnabled &&
      other.busFormat == busFormat;

  @override
  int get hashCode => Object.hash(compactRows, busEnabled, busFormat);
}
