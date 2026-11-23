/// Parses trigger SCPI responses back into model values.
///
/// Every parser is tolerant: a malformed response returns null instead of
/// throwing, so a single unexpected reply cannot break a whole read. The
/// caller keeps its fallback value and records a warning.
///
/// The instrument echoes the command header before the payload, e.g.
/// `TRSE EDGE,SR,C1,HT,OFF,HV,0` or `C2:TRLV 1.50E-01V`, so parsers strip
/// everything before the first space.
library;

import '../instrument/scpi_parser.dart';
import 'trigger_models.dart';

/// Parses the payload of one SCPI response.
abstract final class TriggerResponseParser {
  /// Everything after the echoed command header, trimmed.
  ///
  /// `TRSE EDGE,SR,C1` becomes `EDGE,SR,C1`; a bare `ON` stays `ON`.
  static String payload(String raw) {
    final String trimmed = raw.trim();
    final int space = trimmed.indexOf(' ');
    if (space < 0) return trimmed;
    return trimmed.substring(space + 1).trim();
  }

  /// The comma-separated tokens of [raw], trimmed.
  static List<String> tokens(String raw) => payload(raw)
      .split(',')
      .map((token) => token.trim())
      .where((token) => token.isNotEmpty)
      .toList();

  /// Trigger type token of a `TRSE?` reply, e.g. `EDGE` or `SERIAL`.
  static String? parseTypeToken(String raw) {
    final List<String> parts = tokens(raw);
    if (parts.isEmpty) return null;
    final String token = parts.first.toUpperCase();
    if (token.isEmpty || RegExp(r'^-?\d').hasMatch(token)) return null;
    return token;
  }

  /// Type/source/hold-off of one `TRSE?` reply.
  static TriggerSelectResponse parseSelect(String raw) {
    final List<String> parts = tokens(raw);
    if (parts.isEmpty) {
      return const TriggerSelectResponse();
    }
    final String typeToken = parts.first.toUpperCase();

    TriggerSource? source;
    final int sourceIndex = _indexOf(parts, 'SR');
    if (sourceIndex >= 0 && sourceIndex + 1 < parts.length) {
      source = TriggerSource.fromScpiToken(parts[sourceIndex + 1]);
    }

    bool holdoffEnabled = false;
    double? holdoffSeconds;
    final int holdIndex = _indexOf(parts, 'HT');
    if (holdIndex >= 0 && holdIndex + 1 < parts.length) {
      holdoffEnabled = parts[holdIndex + 1].toUpperCase() != 'OFF';
    }
    final int valueIndex = _indexOf(parts, 'HV');
    if (valueIndex >= 0 && valueIndex + 1 < parts.length) {
      holdoffSeconds = parseTimeSeconds(parts[valueIndex + 1]);
    }
    // `HT,OFF` may still be followed by a stale `HV,0`.
    if (!holdoffEnabled) holdoffSeconds = null;

    return TriggerSelectResponse(
      typeToken: typeToken,
      source: source,
      holdoffSeconds: holdoffSeconds,
      holdoffEnabled: holdoffEnabled,
    );
  }

  /// Trigger mode of a `TRMD?` reply.
  static TriggerMode? parseMode(String raw) =>
      TriggerMode.fromScpiToken(_firstToken(raw) ?? '');

  /// Trigger level of a `TRLV?` or `TRLV2?` reply.
  static double? parseLevel(String raw) {
    if (payload(raw).isEmpty) return null;
    try {
      return ScpiParser.parseValue(raw);
    } on FormatException {
      return null;
    }
  }

  /// Slope of a `TRSL?` reply.
  static TriggerSlope? parseSlope(String raw) =>
      TriggerSlope.fromScpiToken(_firstToken(raw) ?? '');

  /// Coupling of a `TRCP?` reply.
  static TriggerCoupling? parseCoupling(String raw) =>
      TriggerCoupling.fromScpiToken(_firstToken(raw) ?? '');

  /// Pattern states and logic of a `TRPA?` reply.
  ///
  /// Every channel starts as don't-care, so a reply that lists only the four
  /// analog pairs still yields a complete configuration. [PatternResponse.reportedChannels]
  /// records which channels the reply actually contained, because the firmware
  /// may omit digital states even when it accepted them.
  static PatternResponse parsePattern(String raw) {
    final List<String> parts = tokens(raw);
    final List<PatternEntry> entries = <PatternEntry>[
      for (final channel in PatternChannel.values)
        PatternEntry(channel, PatternState.dontCare),
    ];
    final Set<PatternChannel> reported = <PatternChannel>{};
    PatternLogic? logic;

    for (var index = 0; index + 1 < parts.length; index++) {
      final String key = parts[index].toUpperCase();
      if (key == 'STATE') {
        logic = PatternLogic.fromScpiToken(parts[index + 1]);
        break;
      }
      final PatternChannel? channel = PatternChannel.fromScpiToken(key);
      if (channel == null) continue;
      final PatternState? state = PatternState.fromScpiToken(parts[index + 1]);
      if (state == null) continue;
      entries[channel.index] = PatternEntry(channel, state);
      reported.add(channel);
      index++;
    }

    return PatternResponse(
      pattern: entries,
      logic: logic,
      reportedChannels: reported,
      raw: raw.trim(),
    );
  }

  /// One serial source from a reply such as `C1,1.50E+00V` or `D3`.
  static SerialSource? parseSerialSource(String raw) {
    final List<String> parts = tokens(raw);
    if (parts.isEmpty) return null;
    final String token = parts.first.toUpperCase();

    final RegExpMatch? digital = RegExp(r'^D(\d{1,2})$').firstMatch(token);
    if (digital != null) {
      final int channel = int.parse(digital.group(1)!);
      if (channel < 0 || channel > 15) return null;
      return SerialSource.digital(channel);
    }

    final TriggerSource? source = TriggerSource.fromScpiToken(token);
    if (source == null || !source.isAnalogChannel) return null;
    final double? threshold = parts.length > 1 ? parseVolts(parts[1]) : null;
    return SerialSource.analog(source, threshold);
  }

  /// Integer payload, e.g. `TRIIC:DLEN 8` or `TRCAN:ID 0x12`.
  static int? parseInteger(String raw) {
    final String? token = _firstToken(raw);
    if (token == null) return null;
    final String text = token.trim();
    if (text.toLowerCase().startsWith('0x')) {
      return int.tryParse(text.substring(2), radix: 16);
    }
    return int.tryParse(text);
  }

  /// Baud rate payload; accepts a plain number, `500K`, `1M` or
  /// `CUSTOM,<rate>`.
  static int? parseBaudRate(String raw) {
    final List<String> parts = tokens(raw);
    if (parts.isEmpty) return null;
    String token = parts.first.trim().toUpperCase();
    if (token == 'CUSTOM' && parts.length > 1) {
      token = parts[1].trim().toUpperCase();
    }
    final RegExpMatch? match = RegExp(
      r'^([+-]?\d+(?:\.\d+)?)\s*([KMGT]?)$',
    ).firstMatch(token);
    if (match == null) return null;
    final double? value = double.tryParse(match.group(1)!);
    if (value == null) return null;
    final double scale = switch (match.group(2)) {
      'K' => 1e3,
      'M' => 1e6,
      'G' => 1e9,
      'T' => 1e12,
      _ => 1,
    };
    return (value * scale).round();
  }

  /// Volts payload, e.g. `1.50E-01V` or `52mV`.
  static double? parseVolts(String raw) {
    if (raw.trim().isEmpty) return null;
    try {
      return ScpiParser.parseValue(raw);
    } on FormatException {
      return null;
    }
  }

  /// Time payload with an ASCII SI prefix, e.g. `1.43E-06S`, `80NS`, `2.5MS`.
  static double? parseTimeSeconds(String raw) {
    final String trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    String text = trimmed.toUpperCase();
    if (text.endsWith('S')) {
      text = text.substring(0, text.length - 1);
    }
    double scale = 1;
    if (text.endsWith('N')) {
      scale = 1e-9;
      text = text.substring(0, text.length - 1);
    } else if (text.endsWith('U')) {
      scale = 1e-6;
      text = text.substring(0, text.length - 1);
    } else if (text.endsWith('M')) {
      scale = 1e-3;
      text = text.substring(0, text.length - 1);
    } else if (text.endsWith('K')) {
      scale = 1e3;
      text = text.substring(0, text.length - 1);
    }
    final double? value = double.tryParse(text);
    return value == null ? null : value * scale;
  }

  /// Generic enum lookup on the first payload token.
  static T? parseEnum<T>(String raw, List<T> values, String Function(T) token) {
    final String? first = _firstToken(raw);
    if (first == null) return null;
    final String normalized = first.toUpperCase();
    for (final value in values) {
      if (token(value).toUpperCase() == normalized) return value;
    }
    return null;
  }

  static String? _firstToken(String raw) {
    final List<String> parts = payload(raw).split(',');
    if (parts.isEmpty) return null;
    final String token = parts.first.trim();
    return token.isEmpty ? null : token;
  }

  static int _indexOf(List<String> parts, String key) {
    for (var index = 0; index < parts.length; index++) {
      if (parts[index].toUpperCase() == key) return index;
    }
    return -1;
  }
}

/// Parsed `TRSE?` reply.
class TriggerSelectResponse {
  const TriggerSelectResponse({
    this.typeToken,
    this.source,
    this.holdoffSeconds,
    this.holdoffEnabled = false,
  });

  final String? typeToken;
  final TriggerSource? source;
  final double? holdoffSeconds;
  final bool holdoffEnabled;
}

/// Parsed `TRPA?` reply.
class PatternResponse {
  const PatternResponse({
    required this.pattern,
    this.logic,
    this.reportedChannels = const <PatternChannel>{},
    this.raw = '',
  });

  final List<PatternEntry> pattern;
  final PatternLogic? logic;

  /// Channels the reply actually listed.
  ///
  /// Digital channels are missing here when the firmware accepted them but
  /// does not report them back.
  final Set<PatternChannel> reportedChannels;

  /// The raw reply, for diagnostics.
  final String raw;
}
