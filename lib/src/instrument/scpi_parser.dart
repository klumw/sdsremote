import 'dart:typed_data';

/// Stateless parser for SCPI responses from Siglent SDS oscilloscopes.
class ScpiParser {
  /// Parses an IEEE-488.2 binary block with header `#<n><len><data>`.
  ///
  /// Returns the pure payload bytes (without header, without trailing 0x0A).
  /// Throws [FormatException] if the header is missing or malformed.
  static Uint8List parseDataBlock(Uint8List raw) {
    // The instrument may prefix the block with a command echo such as
    // "C1:WF DAT2," before the '#' marker. Scan forward to find '#'.
    int offset = 0;
    while (offset < raw.length && raw[offset] != 0x23 /* '#' */ ) {
      offset++;
    }

    if (offset >= raw.length) {
      throw FormatException('Invalid IEEE-488.2 block: missing # marker', raw);
    }

    // Work on the sub-view starting at '#'
    final raw2 = Uint8List.sublistView(raw, offset);

    if (raw2.length < 2) {
      throw FormatException(
        'Invalid IEEE-488.2 block: too short to contain n digit',
        raw,
      );
    }

    // Siglent non-standard variant: #! followed by 4-byte big-endian length
    int dataStart;
    int dataLen;
    if (raw2[1] == 0x21 /* '!' */ ) {
      if (raw2.length < 6) {
        throw FormatException(
          'Invalid IEEE-488.2 block: too short for #! header',
          raw,
        );
      }
      dataLen = (raw2[2] << 24) | (raw2[3] << 16) | (raw2[4] << 8) | raw2[5];
      dataStart = 6;
    } else {
      final nDigit = raw2[1] - 0x30; // ASCII '0' = 0x30
      if (nDigit < 1 || nDigit > 9) {
        throw FormatException(
          'Invalid IEEE-488.2 block: n digit out of range (got $nDigit)',
          raw,
        );
      }

      // Header is: '#' + n_char + n_chars_of_length = 2 + nDigit bytes
      final headerLen = 2 + nDigit;
      if (raw2.length < headerLen) {
        throw FormatException(
          'Invalid IEEE-488.2 block: too short to contain length field',
          raw,
        );
      }

      // Parse the length digits as ASCII
      dataLen = 0;
      for (int i = 2; i < headerLen; i++) {
        final digit = raw2[i] - 0x30;
        if (digit < 0 || digit > 9) {
          throw FormatException(
            'Invalid IEEE-488.2 block: non-digit in length field',
            raw,
          );
        }
        dataLen = dataLen * 10 + digit;
      }
      dataStart = headerLen;
    }

    final dataEnd = dataStart + dataLen;

    if (dataEnd > raw2.length) {
      throw FormatException(
        'Invalid IEEE-488.2 block: declared length $dataLen exceeds available bytes',
        raw,
      );
    }

    // The payload is exactly the declared bytes.
    // A trailing 0x0A terminator may appear after the payload in the raw buffer
    // but is not part of the returned data.
    return Uint8List.sublistView(raw2, dataStart, dataEnd);
  }

  static const Map<String, double> _siPrefixes = {
    'G': 1e9,
    'M': 1e6,
    'k': 1e3,
    'm': 1e-3,
    'u': 1e-6,
    'n': 1e-9,
  };

  /// Parses a SCPI value string such as `"5.00E-01V"`, `"1.00GSa/s"`, `"2.50E-02"`.
  ///
  /// Handles SI prefixes (G, M, k, m, u, n) and ignores unit suffixes.
  /// Throws [FormatException] if the string does not contain a valid number.
  static double parseValue(String raw) {
    var s = raw.trim();
    if (s.isEmpty) {
      throw FormatException('Invalid SCPI value: empty string', raw);
    }

    // Siglent instruments echo the command name before the value, e.g.
    // "TDIV 5.00E-05S" or "C1:VDIV 2.00E-01V". Strip everything up to and
    // including the last space so we are left with just the value string.
    final lastSpace = s.lastIndexOf(' ');
    if (lastSpace >= 0) s = s.substring(lastSpace + 1).trim();

    // Try plain double / scientific notation first (no SI prefix)
    final plainValue = double.tryParse(s);
    if (plainValue != null) return plainValue;

    // Walk through the string to find the numeric part.
    // A valid number may start with an optional '-' or '+', then digits,
    // optional '.', more digits, optional exponent 'E'/'e' with sign and digits.
    final numRegex = RegExp(r'^([+-]?\d+(?:\.\d+)?(?:[Ee][+-]?\d+)?)');
    final match = numRegex.firstMatch(s);
    if (match == null) {
      throw FormatException('Invalid SCPI value: no numeric part found', raw);
    }

    final numStr = match.group(1)!;
    final numValue = double.tryParse(numStr);
    if (numValue == null) {
      throw FormatException('Invalid SCPI value: cannot parse number', raw);
    }

    // The character immediately after the numeric part may be an SI prefix
    final rest = s.substring(numStr.length);
    if (rest.isEmpty) return numValue;

    final firstChar = rest[0];
    final factor = _siPrefixes[firstChar];
    if (factor != null) {
      return numValue * factor;
    }

    // No SI prefix — the rest is a unit suffix, ignore it
    return numValue;
  }

  /// Parses the trigger source channel from a `TRSE?` response.
  ///
  /// Returns `'ch1'` … `'ch4'` for `SR,C1` … `SR,C4`, or `null` when the
  /// trigger source is not an analog channel (`LINE`, `EX`, `EX5`) or the
  /// response is malformed.
  static String? parseTriggerSourceChannel(String raw) {
    final match = RegExp(
      r'\bSR\s*,\s*C([1-4])\b',
      caseSensitive: false,
    ).firstMatch(raw);
    if (match == null) return null;
    return 'ch${match.group(1)}';
  }

  /// Returns the `SANU?` query form for an instrument with [channelCount]
  /// analog channels.
  ///
  /// Two-channel firmware (SDS1202X-E) does not answer the parameter-free
  /// query — the transport read times out and the command queues an error —
  /// but answers `SANU? C1`. Four-channel firmware answers the parameter-free
  /// form and queues -108 "Parameter not allowed" for a channel argument.
  static String sanuQuery(int channelCount) =>
      channelCount >= 4 ? 'SANU?' : 'SANU? C1';

  /// Parses a SCPI SANU response such as `"SANU 50000,25000"`,
  /// `"SANU C1 50000,25000"` or `"C1:WF SANU 50000,25000"` returning a
  /// [(pointCount, triggerPosition)] pair.
  ///
  /// Returns (0, 0) on parse failure.
  static (int pointCount, int triggerPosition) parseSanu(String raw) {
    var s = raw.trim();
    if (s.isEmpty) return (0, 0);

    // Strip the command echo, e.g. "SANU ", "SANU C1 " or "C1:WF SANU ".
    final echo = s.toUpperCase().indexOf('SANU');
    if (echo >= 0) {
      s = s.substring(echo + 4).trim();
      // Some firmware echoes the channel argument as well.
      s = s.replaceFirst(
        RegExp(r'^(?:CH|C|D)\s*\d+\s+', caseSensitive: false),
        '',
      );
    }

    final parts = s.split(',');
    return (
      _parsePointCount(parts.first),
      parts.length > 1 ? _parsePointCount(parts[1]) : 0,
    );
  }

  /// Parses a sample count such as `1.40E+04pts`, `28Mpts` or `700000`.
  static int _parsePointCount(String value) {
    final match = RegExp(
      r'([-+]?\d+(?:\.\d+)?(?:[eE][-+]?\d+)?)\s*([kKmMgG]?)',
    ).firstMatch(value.trim());
    if (match == null) return 0;
    final number = double.tryParse(match.group(1)!);
    if (number == null || !number.isFinite || number < 0) return 0;
    final multiplier = switch (match.group(2)?.toUpperCase()) {
      'K' => 1e3,
      'M' => 1e6,
      'G' => 1e9,
      _ => 1.0,
    };
    return (number * multiplier).round();
  }

  /// Parses the analog channel count from a `CHS?` response.
  ///
  /// The response is a channel list such as `CH1,CH2,CH3,CH4`; some firmware
  /// variants answer with a bare count or echo the query (`CHS 2`). Returns
  /// null when the response cannot be interpreted.
  static int? parseChannelCount(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // Strip a command echo such as "CHS 2".
    final echo = RegExp(r'^CHS\b\s*', caseSensitive: false);
    if (echo.hasMatch(trimmed)) {
      trimmed = trimmed.replaceFirst(echo, '').trim();
      if (trimmed.isEmpty) return null;
    }

    final plain = int.tryParse(trimmed);
    if (plain != null && plain > 0) return plain;

    final channels = RegExp(
      r'CH\s*([1-8])',
      caseSensitive: false,
    ).allMatches(trimmed).map((match) => int.parse(match.group(1)!)).toSet();
    if (channels.isEmpty) return null;
    return channels.reduce((a, b) => a > b ? a : b);
  }

  /// Parses a SCPI status string such as `"C1:TRA ON"`, `"C1:TRA OFF"`, `"1"`, `"0"`.
  ///
  /// Returns `true` for ON/1, `false` for OFF/0 and `null` when the response
  /// cannot be interpreted. A `null` result lets callers distinguish a valid
  /// `OFF` answer from an unsupported command or a timeout.
  static bool? tryParseStatus(String raw) {
    var s = raw.trim().toUpperCase();
    if (s.isEmpty) return null;

    // Strip command echo if present
    final lastSpace = s.lastIndexOf(' ');
    if (lastSpace >= 0) s = s.substring(lastSpace + 1).trim();

    return switch (s) {
      'ON' || '1' => true,
      'OFF' || '0' => false,
      _ => null,
    };
  }

  /// Parses a SCPI status string such as `"C1:TRA ON"`, `"C1:TRA OFF"`, `"1"`, `"0"`.
  ///
  /// Returns `true` for ON/1 and `false` for OFF/0 or an unparseable response.
  static bool parseStatus(String raw) => tryParseStatus(raw) ?? false;

  /// Parses a digital waveform block returned by `<digital>:WF? DAT2`.
  ///
  /// The Siglent SDS1000X-E family declares the **number of sample points** in
  /// the IEEE-488.2 header (not the number of payload bytes). Each sample is
  /// one bit, packed eight samples per byte, least-significant bit first, so
  /// the payload is `ceil(pointCount / 8)` bytes.
  ///
  /// The response may be prefixed with a command echo such as
  /// `D0:WF DAT2,` and followed by the terminator `0x0A 0x0A`; both are
  /// ignored. Returns the declared point count and the exact payload bytes.
  static (int pointCount, Uint8List payload) parseDigitalDataBlock(
    Uint8List raw,
  ) {
    int offset = 0;
    while (offset < raw.length && raw[offset] != 0x23 /* '#' */ ) {
      offset++;
    }

    if (offset >= raw.length) {
      throw FormatException(
        'Invalid digital waveform block: missing # marker',
        raw,
      );
    }

    final raw2 = Uint8List.sublistView(raw, offset);
    if (raw2.length < 2) {
      throw FormatException(
        'Invalid digital waveform block: too short to contain n digit',
        raw,
      );
    }

    int dataStart;
    int pointCount;
    if (raw2[1] == 0x21 /* '!' */ ) {
      if (raw2.length < 6) {
        throw FormatException(
          'Invalid digital waveform block: too short for #! header',
          raw,
        );
      }
      pointCount = (raw2[2] << 24) | (raw2[3] << 16) | (raw2[4] << 8) | raw2[5];
      dataStart = 6;
    } else {
      final nDigit = raw2[1] - 0x30;
      if (nDigit < 1 || nDigit > 9) {
        throw FormatException(
          'Invalid digital waveform block: n digit out of range (got $nDigit)',
          raw,
        );
      }

      final headerLen = 2 + nDigit;
      if (raw2.length < headerLen) {
        throw FormatException(
          'Invalid digital waveform block: too short to contain length field',
          raw,
        );
      }

      pointCount = 0;
      for (int i = 2; i < headerLen; i++) {
        final digit = raw2[i] - 0x30;
        if (digit < 0 || digit > 9) {
          throw FormatException(
            'Invalid digital waveform block: non-digit in length field',
            raw,
          );
        }
        pointCount = pointCount * 10 + digit;
      }
      dataStart = headerLen;
    }

    final payloadBytes = (pointCount + 7) ~/ 8;
    final available = raw2.length - dataStart;
    if (payloadBytes > available) {
      throw FormatException(
        'Invalid digital waveform block: declared $pointCount points need '
        '$payloadBytes bytes but only $available are available',
        raw,
      );
    }

    return (
      pointCount,
      Uint8List.sublistView(raw2, dataStart, dataStart + payloadBytes),
    );
  }

  /// Formats a [double] value as a SCPI-compatible string.
  ///
  /// Uses scientific notation with enough precision for a round-trip via
  /// [parseValue].
  static String formatValue(double value) {
    // toStringAsExponential(17) gives enough digits for a lossless round-trip
    // of any IEEE-754 double. The result is plain scientific notation that
    // parseValue can handle directly (no SI prefix, no unit suffix).
    return value.toStringAsExponential(17);
  }
}
