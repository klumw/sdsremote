/// User-facing labels of decoded protocol data.
library;

import 'i2c_protocol.dart';
import 'i2s_protocol.dart';
import 'protocol_models.dart';
import 'spi_protocol.dart';
import 'uart_protocol.dart';

/// Conventional short name of the detected data format.
///
/// I2S variants use the names common in audio datasheets, I2C reports the
/// address width of the decoded transfers, SPI reports the clock mode; other
/// protocols fall back to the protocol label.
String detectedProtocolFormatLabel(ProtocolDecodeResult decode) {
  switch (decode.assignment.protocol) {
    case DigitalProtocol.i2s:
      return I2sFormat.fromName(decode.assignment.settings['format']).label;
    case DigitalProtocol.i2c:
      return _i2cFormatLabel(decode);
    case DigitalProtocol.spi:
      return 'SPI ${SpiMode.fromName(decode.assignment.settings['mode']).label}';
    case DigitalProtocol.uart:
      return 'UART ${uartFrameFormatLabel(UartDecoderSettings.fromAssignment(decode.assignment))}';
    case DigitalProtocol.can:
      return _canFormatLabel(decode);
    case DigitalProtocol.canFd:
      return _canFdFormatLabel(decode);
    case DigitalProtocol.tdm:
    case DigitalProtocol.lin:
      return decode.assignment.protocol.label;
  }
}

/// CAN frame formats present in [decode]: 2.0A (11-bit ID), 2.0B (29-bit
/// ID) or both.
String _canFormatLabel(ProtocolDecodeResult decode) {
  var hasStandard = false;
  var hasExtended = false;
  for (final item in decode.items) {
    if (item.metadata['extended'] == true) {
      hasExtended = true;
    } else if (item.metadata['extended'] == false) {
      hasStandard = true;
    }
  }
  if (hasStandard && hasExtended) return 'CAN 2.0A/B';
  if (hasExtended) return 'CAN 2.0B';
  if (hasStandard) return 'CAN 2.0A';
  return 'CAN 2.0A/B';
}

/// CAN FD frame formats present in [decode]: classic only, FD only or both.
String _canFdFormatLabel(ProtocolDecodeResult decode) {
  var hasClassic = false;
  var hasFd = false;
  for (final item in decode.items) {
    switch (item.metadata['format']) {
      case 'fd':
        hasFd = true;
      case 'classic':
        hasClassic = true;
    }
  }
  if (hasClassic && hasFd) return 'CAN 2.0/FD';
  if (hasFd) return 'CAN FD';
  if (hasClassic) return 'CAN 2.0';
  return 'CAN FD';
}

String _i2cFormatLabel(ProtocolDecodeResult decode) {
  final modes = <int>{};
  for (final item in decode.items) {
    final Object? bits = item.metadata['addressBits'];
    if (bits is int) modes.add(bits);
  }
  if (modes.contains(7) && modes.contains(10)) return 'I2C 7/10-bit';
  if (modes.contains(10)) return 'I2C 10-bit';
  if (modes.contains(7)) return 'I2C 7-bit';
  return switch (I2cDecoderSettings.fromAssignment(
    decode.assignment,
  ).addressMode) {
    I2cAddressMode.sevenBit => 'I2C 7-bit',
    I2cAddressMode.tenBit => 'I2C 10-bit',
    I2cAddressMode.auto => 'I2C 7/10-bit',
  };
}

/// Channel layout of an I2S decode: `Stereo`, `Mono L` or `Mono R`.
///
/// Returns `null` for protocols without an I2S-style slot selection.
String? decodedChannelLayout(ProtocolDecodeResult decode) {
  if (decode.assignment.protocol != DigitalProtocol.i2s) return null;
  return switch (I2sSlotMode.fromName(decode.assignment.settings['slotMode'])) {
    I2sSlotMode.both => 'Stereo',
    I2sSlotMode.left => 'Mono L',
    I2sSlotMode.right => 'Mono R',
  };
}

/// Data width label such as `16 bit`, or `null` when the protocol has none.
String? decodedDataWidthLabel(ProtocolDecodeResult decode) =>
    decode.wordLength == null ? null : '${decode.wordLength} bit';

/// Label of the rate reported in [ProtocolDecodeResult.framesPerSecond].
String decodedRateLabel(ProtocolDecodeResult decode) =>
    switch (decode.assignment.protocol) {
      DigitalProtocol.i2c => 'Bus rate',
      DigitalProtocol.spi => 'Clock rate',
      DigitalProtocol.uart => 'Baud rate',
      DigitalProtocol.can => 'Bit rate',
      DigitalProtocol.canFd => 'Bit rates',
      _ => 'Sample rate',
    };

/// Protocol roles shown by the decode controls, in display order.
List<ProtocolRole> protocolRoles(DigitalProtocol protocol) =>
    switch (protocol) {
      DigitalProtocol.i2s => const <ProtocolRole>[
        ProtocolRole.bitClock,
        ProtocolRole.frameSync,
        ProtocolRole.data,
      ],
      DigitalProtocol.i2c => const <ProtocolRole>[
        ProtocolRole.scl,
        ProtocolRole.sda,
      ],
      DigitalProtocol.spi => const <ProtocolRole>[
        ProtocolRole.clock,
        ProtocolRole.chipSelect,
        ProtocolRole.mosi,
        ProtocolRole.miso,
      ],
      DigitalProtocol.uart => const <ProtocolRole>[
        ProtocolRole.rx,
        ProtocolRole.tx,
      ],
      DigitalProtocol.can => const <ProtocolRole>[
        ProtocolRole.canBus,
        ProtocolRole.canLow,
      ],
      DigitalProtocol.canFd => const <ProtocolRole>[
        ProtocolRole.canBus,
        ProtocolRole.canLow,
      ],
      _ => const <ProtocolRole>[ProtocolRole.data],
    };

/// Short role label used by compact decode controls.
String protocolRoleShortLabel(ProtocolRole role) => switch (role) {
  ProtocolRole.bitClock => 'BCLK',
  ProtocolRole.frameSync => 'WS',
  ProtocolRole.data => 'SD',
  ProtocolRole.clock => 'SCLK',
  ProtocolRole.chipSelect => 'CS',
  ProtocolRole.mosi => 'MOSI',
  ProtocolRole.miso => 'MISO',
  ProtocolRole.rx => 'RX',
  ProtocolRole.tx => 'TX',
  ProtocolRole.canBus => 'CAN',
  ProtocolRole.canLow => 'CAN L',
  _ => role.label,
};

/// Display label of a protocol role for a concrete assignment.
///
/// A differential CAN assignment uses the primary line as the CAN_H wire, so
/// the generic CAN bus role is shown as "CAN H". A single-line CAN assignment
/// keeps "CAN bus", because that line may be CAN_H, CAN_L or a transceiver RX
/// pin.
String protocolRoleDisplayLabel(
  ProtocolRole role,
  ProtocolAssignment assignment,
) {
  if (role == ProtocolRole.canBus &&
      (assignment.protocol == DigitalProtocol.can ||
          assignment.protocol == DigitalProtocol.canFd) &&
      assignment.hasRole(ProtocolRole.canLow)) {
    return 'CAN H';
  }
  return role.label;
}

/// Short role label for the decode controls, with the differential CAN rule.
String protocolRoleShortLabelFor(
  ProtocolRole role,
  ProtocolAssignment? assignment,
) {
  if (role == ProtocolRole.canBus &&
      (assignment?.protocol == DigitalProtocol.can ||
          assignment?.protocol == DigitalProtocol.canFd) &&
      assignment?.hasRole(ProtocolRole.canLow) == true) {
    return 'CAN H';
  }
  return protocolRoleShortLabel(role);
}
