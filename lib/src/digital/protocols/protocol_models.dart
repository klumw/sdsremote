import 'package:flutter/foundation.dart';

import '../digital_data_block.dart';
import '../digital_models.dart';

/// Protocols the digital protocol engine can recognize.
enum DigitalProtocol {
  i2s('I2S'),
  tdm('TDM'),
  spi('SPI'),
  i2c('I2C'),
  uart('UART'),
  can('CAN'),
  canFd('CAN FD'),
  lin('LIN');

  const DigitalProtocol(this.label);

  /// Short display name used by the control panel and the AI tools.
  final String label;
}

/// Protocols with a decoder in the Digital Panel, in display order.
const List<DigitalProtocol> decodableDigitalProtocols = <DigitalProtocol>[
  DigitalProtocol.i2s,
  DigitalProtocol.i2c,
  DigitalProtocol.spi,
  DigitalProtocol.uart,
  DigitalProtocol.can,
  DigitalProtocol.canFd,
];

/// Protocols that decode with at most two signal lines.
///
/// A two-channel oscilloscope has no digital inputs, so the Digital Panel
/// restricts decoding to these protocols on CH1 and CH2. SPI is supported as
/// a two-wire bus: clock plus MOSI or clock plus MISO, without chip select.
const List<DigitalProtocol> twoChannelDigitalProtocols = <DigitalProtocol>[
  DigitalProtocol.i2c,
  DigitalProtocol.spi,
  DigitalProtocol.uart,
  DigitalProtocol.can,
  DigitalProtocol.canFd,
];

/// Logical role of a digital line inside a protocol.
enum ProtocolRole {
  bitClock('Bit clock'),
  frameSync('Frame sync'),
  masterClock('Master clock'),
  data('Data'),
  chipSelect('Chip select'),
  clock('Clock'),
  mosi('MOSI'),
  miso('MISO'),
  scl('SCL'),
  sda('SDA'),
  rx('RX'),
  tx('TX'),
  canBus('CAN bus'),
  canLow('CAN L');

  const ProtocolRole(this.label);

  /// Human-readable role name.
  final String label;
}

/// Assignment of protocol roles to digital channels plus protocol settings.
///
/// Settings are protocol-specific key/value pairs. Their keys are documented
/// by the protocol decoder that consumes them. This keeps the shared models
/// independent of a single protocol while still allowing persistence as JSON.
@immutable
class ProtocolAssignment {
  const ProtocolAssignment({
    required this.protocol,
    required this.channels,
    this.settings = const <String, Object?>{},
  });

  final DigitalProtocol protocol;

  /// Combined channel index per logical role.
  ///
  /// `0`–`15` are the digital lines D0–D15; `16`–`19` are the analog
  /// channels CH1–CH4 after they were converted to logic levels.
  final Map<ProtocolRole, int> channels;

  /// Protocol-specific decode settings, for example word length or bit order.
  final Map<String, Object?> settings;

  /// Channel assigned to [role], or `null` when the role is unused.
  int? channelFor(ProtocolRole role) => channels[role];

  bool hasRole(ProtocolRole role) => channels[role] != null;

  ProtocolAssignment copyWith({
    DigitalProtocol? protocol,
    Map<ProtocolRole, int>? channels,
    Map<String, Object?>? settings,
  }) => ProtocolAssignment(
    protocol: protocol ?? this.protocol,
    channels: channels ?? this.channels,
    settings: settings ?? this.settings,
  );

  /// JSON representation used by the preferences store.
  Map<String, Object?> toJson() => <String, Object?>{
    'protocol': protocol.name,
    'channels': <String, int>{
      for (final entry in channels.entries) entry.key.name: entry.value,
    },
    'settings': settings,
  };

  /// Restores an assignment from [toJson]. Unknown roles or protocols and
  /// out-of-range channels are ignored; malformed input returns `null`.
  static ProtocolAssignment? tryFromJson(Object? value) {
    if (value is! Map) return null;
    DigitalProtocol? protocol;
    for (final candidate in DigitalProtocol.values) {
      if (candidate.name == value['protocol']) {
        protocol = candidate;
        break;
      }
    }
    if (protocol == null) return null;

    final channels = <ProtocolRole, int>{};
    final rawChannels = value['channels'];
    if (rawChannels is Map) {
      for (final entry in rawChannels.entries) {
        ProtocolRole? role;
        for (final candidate in ProtocolRole.values) {
          if (candidate.name == entry.key) {
            role = candidate;
            break;
          }
        }
        final channel = entry.value;
        if (role == null || channel is! num) continue;
        final index = channel.toInt();
        if (index >= 0 && index < digitalChannelCount + maxAnalogChannelCount) {
          channels[role] = index;
        }
      }
    }

    final settings = <String, Object?>{};
    final rawSettings = value['settings'];
    if (rawSettings is Map) {
      for (final entry in rawSettings.entries) {
        settings[entry.key.toString()] = entry.value;
      }
    }
    return ProtocolAssignment(
      protocol: protocol,
      channels: channels,
      settings: settings,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ProtocolAssignment &&
      other.protocol == protocol &&
      mapEquals(other.channels, channels) &&
      mapEquals(other.settings, settings);

  @override
  int get hashCode => Object.hash(
    protocol,
    Object.hashAllUnordered(
      channels.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
    Object.hashAllUnordered(
      settings.entries.map((entry) => Object.hash(entry.key, entry.value)),
    ),
  );
}

/// One decoded protocol element, for example an I2S word or a UART byte.
@immutable
class DecodedItem {
  const DecodedItem({
    required this.protocol,
    required this.channel,
    required this.startSeconds,
    required this.endSeconds,
    required this.label,
    this.value,
    this.bitCount,
    this.role = ProtocolRole.data,
    this.metadata = const <String, Object?>{},
  });

  final DigitalProtocol protocol;

  /// Digital channel the item was decoded from.
  final int channel;

  /// Start of the item's display span, relative to the acquisition start.
  final double startSeconds;

  /// End of the item's display span, relative to the acquisition start.
  final double endSeconds;

  /// Short label for the decode strip, for example `L 0x1A2B3C`.
  final String label;

  /// Numeric value when the protocol element carries one.
  final int? value;

  /// Number of decoded data bits for [value].
  final int? bitCount;

  /// Role of the source line inside the protocol.
  final ProtocolRole role;

  /// Protocol-specific details, for example the I2S slot name.
  final Map<String, Object?> metadata;

  double get durationSeconds => endSeconds - startSeconds;
}

/// Complete decode result of one protocol assignment.
@immutable
class ProtocolDecodeResult {
  const ProtocolDecodeResult({
    required this.assignment,
    required this.items,
    required this.frameCount,
    this.framesPerSecond,
    this.wordLength,
    this.warnings = const <String>[],
  });

  final ProtocolAssignment assignment;
  final List<DecodedItem> items;

  /// Number of complete protocol frames (I2S: stereo frames).
  final int frameCount;

  /// Frame rate in hertz when the protocol defines one.
  final double? framesPerSecond;

  /// Data word width in bits when the protocol defines one.
  final int? wordLength;

  /// Decode limitations the caller should surface next to the result.
  final List<String> warnings;

  bool get isEmpty => items.isEmpty;
}

/// Candidate produced by a protocol detector.
@immutable
class ProtocolDetection {
  const ProtocolDetection({
    required this.assignment,
    required this.confidence,
    required this.evidence,
    this.decode,
    this.warnings = const <String>[],
  });

  final ProtocolAssignment assignment;

  /// Confidence between 0 (no match) and 1 (validated decode).
  final double confidence;

  /// Human-readable reasons that contributed to [confidence].
  final List<String> evidence;

  /// Validated decode preview, when the detector could decode the candidate.
  final ProtocolDecodeResult? decode;

  /// Limitations such as decimated captures or an idle data line.
  final List<String> warnings;
}

/// User-facing decode configuration.
@immutable
class DigitalDecodeSettings {
  const DigitalDecodeSettings({
    this.autoDetect = true,
    this.enabled = true,
    this.protocol = DigitalProtocol.i2s,
    this.assignment,
  });

  /// Re-run detection after each acquisition.
  final bool autoDetect;

  /// Whether decoded items are shown in the digital view.
  final bool enabled;

  /// Protocol used by the auto detector and as the base for a manual
  /// assignment.
  final DigitalProtocol protocol;

  /// Manually selected assignment. When set, it takes precedence over the
  /// detector result.
  final ProtocolAssignment? assignment;

  DigitalDecodeSettings copyWith({
    bool? autoDetect,
    bool? enabled,
    DigitalProtocol? protocol,
    ProtocolAssignment? assignment,
    bool clearAssignment = false,
  }) => DigitalDecodeSettings(
    autoDetect: autoDetect ?? this.autoDetect,
    enabled: enabled ?? this.enabled,
    protocol: protocol ?? this.protocol,
    assignment: clearAssignment ? null : (assignment ?? this.assignment),
  );

  /// JSON representation used by the preferences store.
  Map<String, Object?> toJson() => <String, Object?>{
    'autoDetect': autoDetect,
    'enabled': enabled,
    'protocol': protocol.name,
    'assignment': assignment?.toJson(),
  };

  /// Restores settings from [toJson]. Malformed input returns `null`.
  static DigitalDecodeSettings? tryFromJson(Object? value) {
    if (value is! Map) return null;
    var protocol = DigitalProtocol.i2s;
    for (final candidate in DigitalProtocol.values) {
      if (candidate.name == value['protocol']) {
        protocol = candidate;
        break;
      }
    }
    return DigitalDecodeSettings(
      autoDetect: value['autoDetect'] != false,
      enabled: value['enabled'] != false,
      protocol: protocol,
      assignment: ProtocolAssignment.tryFromJson(value['assignment']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is DigitalDecodeSettings &&
      other.autoDetect == autoDetect &&
      other.enabled == enabled &&
      other.protocol == protocol &&
      other.assignment == assignment;

  @override
  int get hashCode => Object.hash(autoDetect, enabled, protocol, assignment);
}

/// Immutable view of one digital acquisition used by the protocol engine.
@immutable
class DigitalCapture {
  const DigitalCapture({
    required this.traces,
    required this.timebase,
    required this.sampleRate,
    this.analogChannelCount = 0,
    this.raw,
  });

  /// Render traces (possibly decimated).
  ///
  /// Indices `0`–`15` are the digital lines D0–D15; indices `16`–`19` hold
  /// the analog channels CH1–CH4 after conversion to logic levels. Only the
  /// first [analogChannelCount] analog entries are part of the capture.
  final List<DigitalTrace?> traces;

  /// Number of analog channels available in this capture (0, 2 or 4).
  final int analogChannelCount;

  /// Time base shared by all channels.
  final DigitalTimebase? timebase;

  /// Digital sample rate reported by the scope, for diagnostics.
  final double sampleRate;

  /// Raw acquisition with the packed payloads, when still available.
  ///
  /// Protocol decoders prefer these over [traces] because the payload keeps
  /// full sample resolution, while the render traces may be decimated.
  final DigitalRawData? raw;

  int get channelCount => digitalChannelCount + analogChannelCount;

  /// Whether [channel] carries data in this capture.
  bool isChannelPresent(int channel) {
    if (channel < 0 || channel >= channelCount) return false;
    if (channel < traces.length && traces[channel] != null) return true;
    final acquisition = raw;
    if (acquisition == null || channel >= acquisition.packedChannels.length) {
      return false;
    }
    final payload = acquisition.packedChannels[channel];
    return payload != null && payload.isNotEmpty;
  }

  /// Channels with data, in ascending order.
  List<int> get activeChannels => [
    for (var channel = 0; channel < channelCount; channel++)
      if (isChannelPresent(channel)) channel,
  ];

  /// Level of [channel] at full-resolution [sample].
  ///
  /// The packed digital payload is used when available; otherwise the level
  /// comes from the (possibly decimated) render trace.
  bool levelAtSample(int channel, int sample) {
    if (channel < 0 || channel >= channelCount) return false;
    final acquisition = raw;
    if (acquisition != null && channel < acquisition.packedChannels.length) {
      final payload = acquisition.packedChannels[channel];
      if (payload != null && payload.isNotEmpty) {
        return digitalBitAt(payload, sample);
      }
    }
    return channel < traces.length
        ? (traces[channel]?.levelAtSample(sample) ?? false)
        : false;
  }

  /// Number of original sample points of [channel].
  int pointCountFor(int channel) {
    if (channel < 0 || channel >= channelCount) return 0;
    final acquisition = raw;
    if (acquisition != null && channel < acquisition.pointCounts.length) {
      final rawCount = acquisition.pointCounts[channel];
      if (rawCount > 0) return rawCount;
    }
    return channel < traces.length ? (traces[channel]?.pointCount ?? 0) : 0;
  }
}
