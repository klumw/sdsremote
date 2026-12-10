import 'package:flutter_test/flutter_test.dart';
import 'package:sdsremote/src/digital/protocols/can_crc.dart';

/// Bits of [text] in most-significant-bit-first byte order.
List<int> _textBits(String text) => <int>[
  for (final int byte in text.codeUnits)
    for (var bit = 7; bit >= 0; bit--) (byte >> bit) & 1,
];

/// Bits of [value] in most-significant-bit-first order.
List<int> _bits(int value, int count) => <int>[
  for (var bit = count - 1; bit >= 0; bit--) (value >> bit) & 1,
];

/// Applies the dynamic CAN stuffing rule and returns the raw bits and the
/// number of inserted stuff bits.
(List<int>, int) _dynamicStuff(List<int> logical) {
  final raw = <int>[];
  var run = 0;
  var last = -1;
  var stuffBits = 0;
  for (final int bit in logical) {
    raw.add(bit);
    if (bit == last) {
      run++;
    } else {
      last = bit;
      run = 1;
    }
    if (run == 5) {
      final int stuff = 1 - bit;
      raw.add(stuff);
      stuffBits++;
      run = 0;
    }
  }
  return (raw, stuffBits);
}

void main() {
  group('CRC check values', () {
    test('CRC-15 matches the RevEng check value', () {
      expect(canCrc15(_textBits('123456789')), 0x059E);
    });

    test('CRC-17 matches the RevEng check value with initial value zero', () {
      expect(canCrc17(_textBits('123456789'), initialValue: 0), 0x04F03);
    });

    test('CRC-21 matches the RevEng check value with initial value zero', () {
      expect(canCrc21(_textBits('123456789'), initialValue: 0), 0x0ED841);
    });
  });

  group('ISO CAN FD CRC-17 demo frame', () {
    // Published Elmue/Oszi-Waveform-Analyzer demo frame: standard FD,
    // ID 0x5AA, BRS=1, DLC=8, eight 0xFF data bytes -> CRC-17 0x6BD.
    // It cross-checks the ISO input construction independently of this
    // repository, but it is not a substitute for a real bus capture.
    test('reproduces the published 0x6BD sequence', () {
      final logical = <int>[
        0, // SOF
        ..._bits(0x5AA, 11), // identifier
        0, // RRS
        0, // IDE
        1, // FDF
        0, // res
        1, // BRS
        0, // ESI
        ..._bits(8, 4), // DLC
        for (var byte = 0; byte < 8; byte++) ..._bits(0xFF, 8),
      ];
      final (raw, stuffBits) = _dynamicStuff(logical);
      expect(stuffBits, 12);
      final int gray = canGrayEncode3(stuffBits & 0x7);
      expect(gray, 6);
      final int parity = canEvenParity(gray);
      expect(parity, 0);
      final crcInput = <int>[...raw, ..._bits(gray, 3), parity];
      expect(canCrc17(crcInput), 0x6BD);
    });
  });

  group('Gray code and parity', () {
    test('encodes the CAN FD stuff-count table', () {
      const expected = <int>[0, 1, 3, 2, 6, 7, 5, 4];
      for (var value = 0; value < 8; value++) {
        expect(canGrayEncode3(value), expected[value], reason: 'value $value');
        expect(canGrayDecode3(expected[value]), value, reason: 'value $value');
      }
    });

    test('computes even parity over the Gray bits', () {
      expect(canEvenParity(0), 0);
      expect(canEvenParity(1), 1);
      expect(canEvenParity(3), 0);
      expect(canEvenParity(7), 1);
    });
  });

  group('CRC selection and bit helpers', () {
    test('selects CRC-17 up to 16 bytes and CRC-21 above', () {
      expect(CanCrcKind.forFdDataLength(0), CanCrcKind.fd17);
      expect(CanCrcKind.forFdDataLength(16), CanCrcKind.fd17);
      expect(CanCrcKind.forFdDataLength(20), CanCrcKind.fd21);
      expect(CanCrcKind.forFdDataLength(64), CanCrcKind.fd21);
    });

    test('reads MSB-first fields', () {
      final bits = _bits(0xA5, 8);
      expect(canBitsToInt(bits, 0, 4), 0xA);
      expect(canBitsToInt(bits, 4, 4), 0x5);
      expect(canBitsToInt(bits, 2, 4), 0x9);
      expect(canBitsToInt(bits, 0, 0), 0);
    });

    test('variant parameters can try a reversed bit order', () {
      final bits = _textBits('123456789');
      const normal = CanCrcParameters(
        width: 17,
        polynomial: canFdCrc17Polynomial,
        initialValue: 0,
      );
      final reversed = CanCrcParameters(
        width: 17,
        polynomial: canFdCrc17Polynomial,
        initialValue: 0,
        reverseBits: true,
      );
      expect(normal.calculate(bits), 0x04F03);
      expect(reversed.calculate(bits), isNot(0x04F03));
    });
  });
}
