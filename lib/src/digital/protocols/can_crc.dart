/// Cyclic redundancy checks and small bit helpers shared by the CAN 2.0 and
/// CAN FD decoders.
///
/// The module is intentionally free of Flutter imports so the diagnostics in
/// `tool/can_fd_crc_diagnostic.dart` can run with plain `dart run`.
///
/// The CRC register is processed most-significant bit first. A bit is shifted
/// in at the top of the register; when the outgoing bit differs from the input
/// bit, the polynomial is applied. The final register value is the transmitted
/// CRC sequence (no implicit final inversion).
library;

/// CRC-15 polynomial of classical CAN, without the leading x^15 term.
const int canCrc15Polynomial = 0x4599;

/// CRC-17 polynomial of CAN FD, without the leading x^17 term.
const int canFdCrc17Polynomial = 0x1685B;

/// CRC-21 polynomial of CAN FD, without the leading x^21 term.
const int canFdCrc21Polynomial = 0x102899;

/// Initial register value of the classical CAN CRC-15.
const int canCrc15InitialValue = 0;

/// Initial register value of the ISO CAN FD CRC-17.
///
// SPEC-CHECK: ISO 11898-1:2015 uses a single one in the MSB (0x10000) instead
// of all zeros. Confirmed by the published Elmue decoder and a demo frame; a
// real reference frame with CRC-21 is still required.
const int canFdCrc17InitialValue = 1 << 16;

/// Initial register value of the ISO CAN FD CRC-21.
///
// SPEC-CHECK: some sources state 0x200000 instead of 0x100000. The Elmue
// implementation uses 1 << 20; verify with a real DLC 11-15 frame.
const int canFdCrc21InitialValue = 1 << 20;

/// Width of the classical CAN CRC in bits.
const int canCrc15Width = 15;

/// Width of the CAN FD CRC for payloads up to 16 bytes (DLC <= 10).
const int canFdCrc17Width = 17;

/// Width of the CAN FD CRC for payloads above 16 bytes (DLC 11-15).
const int canFdCrc21Width = 21;

/// The three CRC variants used by the CAN decoders.
enum CanCrcKind {
  classic15(canCrc15Width, canCrc15Polynomial, canCrc15InitialValue),
  fd17(canFdCrc17Width, canFdCrc17Polynomial, canFdCrc17InitialValue),
  fd21(canFdCrc21Width, canFdCrc21Polynomial, canFdCrc21InitialValue);

  const CanCrcKind(this.width, this.polynomial, this.initialValue);

  /// Register width in bits.
  final int width;

  /// Polynomial without the leading term.
  final int polynomial;

  /// Initial register value.
  final int initialValue;

  /// Mask that keeps only the register bits.
  int get mask => (1 << width) - 1;

  /// Calculates this CRC over [bits].
  int calculate(Iterable<int> bits, {int? initialValue, int finalXor = 0}) {
    return canCrc(
      bits,
      width: width,
      polynomial: polynomial,
      initialValue: initialValue ?? this.initialValue,
      finalXor: finalXor,
    );
  }

  /// Chooses the FD CRC kind for a decoded data length in bytes.
  static CanCrcKind forFdDataLength(int dataLength) =>
      dataLength <= 16 ? CanCrcKind.fd17 : CanCrcKind.fd21;
}

/// Parameters of one CRC calculation, used by the diagnostic tool to try
/// variants without duplicating the bit loop.
class CanCrcParameters {
  const CanCrcParameters({
    required this.width,
    required this.polynomial,
    required this.initialValue,
    this.finalXor = 0,
    this.reverseBits = false,
  });

  /// Register width in bits.
  final int width;

  /// Polynomial without the leading term.
  final int polynomial;

  /// Initial register value.
  final int initialValue;

  /// Value XORed onto the final register.
  final int finalXor;

  /// Whether the input bits are reversed before they are shifted in.
  final bool reverseBits;

  /// Mask that keeps only the register bits.
  int get mask => (1 << width) - 1;

  /// Calculates the CRC over [bits] with these parameters.
  int calculate(Iterable<int> bits) => canCrc(
    bits,
    width: width,
    polynomial: polynomial,
    initialValue: initialValue,
    finalXor: finalXor,
    reverseBits: reverseBits,
  );
}

/// Calculates a most-significant-bit-first CRC over [bits].
///
/// [width] is the register width, [polynomial] the generator without the
/// leading term, and [initialValue] the starting register. The result is
/// masked to [width] bits and optionally XORed with [finalXor].
int canCrc(
  Iterable<int> bits, {
  required int width,
  required int polynomial,
  required int initialValue,
  int finalXor = 0,
  bool reverseBits = false,
}) {
  final int mask = (1 << width) - 1;
  final Iterable<int> input = reverseBits ? bits.toList().reversed : bits;
  var register = initialValue & mask;
  for (final int raw in input) {
    final int bit = raw & 1;
    final int feedback = ((register >> (width - 1)) & 1) ^ bit;
    register = (register << 1) & mask;
    if (feedback != 0) register ^= polynomial;
  }
  return (register ^ finalXor) & mask;
}

/// CRC-15 of a classical CAN frame (polynomial 0x4599, initial value 0).
int canCrc15(Iterable<int> bits) => CanCrcKind.classic15.calculate(bits);

/// CRC-17 of a CAN FD frame (polynomial 0x1685B, ISO initial value).
int canCrc17(Iterable<int> bits, {int? initialValue, int finalXor = 0}) =>
    CanCrcKind.fd17.calculate(
      bits,
      initialValue: initialValue,
      finalXor: finalXor,
    );

/// CRC-21 of a CAN FD frame (polynomial 0x102899, ISO initial value).
int canCrc21(Iterable<int> bits, {int? initialValue, int finalXor = 0}) =>
    CanCrcKind.fd21.calculate(
      bits,
      initialValue: initialValue,
      finalXor: finalXor,
    );

/// Encodes [value] (0-7) into the 3-bit Gray code.
int canGrayEncode3(int value) {
  final int masked = value & 0x7;
  return masked ^ (masked >> 1);
}

/// Decodes a 3-bit Gray code into its binary value (0-7).
int canGrayDecode3(int gray) {
  var value = 0;
  var remaining = gray & 0x7;
  while (remaining != 0) {
    value ^= remaining;
    remaining >>= 1;
  }
  return value & 0x7;
}

/// Returns 1 when [value] has an odd number of set bits, else 0.
int canEvenParity(int value) {
  var parity = 0;
  var remaining = value;
  while (remaining != 0) {
    parity ^= remaining & 1;
    remaining >>= 1;
  }
  return parity;
}

/// Reads [count] bits starting at [start] in most-significant-bit-first order.
///
/// Bits are interpreted as 0/1 values; values outside that range are masked.
int canBitsToInt(Iterable<int> bits, int start, int count) {
  if (count <= 0) return 0;
  var index = 0;
  var value = 0;
  for (final int bit in bits) {
    if (index >= start) {
      value = (value << 1) | (bit & 1);
      if (index - start + 1 >= count) break;
    }
    index++;
  }
  return value;
}
