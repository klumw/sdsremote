import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart';

import '../digital_models.dart';
import 'protocol_detector.dart';
import 'protocol_models.dart';
import 'signal_features.dart';

/// Standard bit rates offered by the decode controls.
///
/// An automatically inferred rate is snapped to the closest entry of this
/// list when it lies within four percent.
const List<int> uartStandardBaudRates = <int>[
  110,
  150,
  300,
  600,
  1200,
  2400,
  4800,
  9600,
  14400,
  19200,
  28800,
  38400,
  57600,
  115200,
];

/// UART parity modes.
enum UartParity {
  none('None'),
  even('Even'),
  odd('Odd');

  const UartParity(this.label);

  /// Short display name used by the control panel and the report.
  final String label;

  /// Reads the `parity` setting; unknown values fall back to none.
  static UartParity fromSetting(Object? value) {
    switch (value?.toString().toLowerCase()) {
      case 'even':
      case 'e':
        return UartParity.even;
      case 'odd':
      case 'o':
        return UartParity.odd;
      default:
        return UartParity.none;
    }
  }
}

/// UART stop-bit lengths.
enum UartStopBits {
  one('1', 1),
  oneAndHalf('1.5', 1.5),
  two('2', 2);

  const UartStopBits(this.label, this.bits);

  /// Short display name used by the control panel and the report.
  final String label;

  /// Length of the stop field in bit periods.
  final double bits;

  /// Reads the `stopBits` setting; unknown values fall back to one bit.
  static UartStopBits fromSetting(Object? value) {
    if (value is num) {
      if (value == 1.5) return UartStopBits.oneAndHalf;
      if (value == 2) return UartStopBits.two;
      return UartStopBits.one;
    }
    switch (value?.toString().toLowerCase()) {
      case '1.5':
      case '1,5':
      case 'oneandhalf':
        return UartStopBits.oneAndHalf;
      case '2':
      case 'two':
        return UartStopBits.two;
      default:
        return UartStopBits.one;
    }
  }
}

/// Decoder settings of one UART assignment.
@immutable
class UartDecoderSettings {
  const UartDecoderSettings({
    this.baudRate,
    this.dataBits = 8,
    this.parity = UartParity.none,
    this.stopBits = UartStopBits.one,
    this.idleHigh = true,
    this.msbFirst = false,
  });

  factory UartDecoderSettings.fromAssignment(ProtocolAssignment assignment) {
    final Object? rawBaud = assignment.settings['baudRate'];
    final Object? rawBits = assignment.settings['dataBits'];
    final Object? rawIdle = assignment.settings['idleLevel'];
    return UartDecoderSettings(
      baudRate: rawBaud is num && rawBaud > 0 ? rawBaud.round() : null,
      dataBits: rawBits is num ? rawBits.round().clamp(5, 8).toInt() : 8,
      parity: UartParity.fromSetting(assignment.settings['parity']),
      stopBits: UartStopBits.fromSetting(assignment.settings['stopBits']),
      idleHigh: switch (rawIdle) {
        final num value => value != 0,
        final Object value => switch (value.toString().toLowerCase()) {
          'low' || '0' || 'false' => false,
          _ => true,
        },
        null => true,
      },
      msbFirst: assignment.settings['bitOrder'] == 'msbFirst',
    );
  }

  /// Bit rate in bit/s; `null` asks the decoder to infer it.
  final int? baudRate;

  /// Number of data bits per frame (5-8).
  final int dataBits;

  /// Parity mode.
  final UartParity parity;

  /// Stop-bit length.
  final UartStopBits stopBits;

  /// Whether the line idles at the high level (mark).
  final bool idleHigh;

  /// Whether the most significant data bit is transmitted first.
  final bool msbFirst;

  /// Number of parity bits per frame.
  int get parityBits => parity == UartParity.none ? 0 : 1;

  /// Total frame length in bit periods.
  double get frameBits => 1 + dataBits + parityBits + stopBits.bits;

  UartDecoderSettings copyWith({
    int? baudRate,
    int? dataBits,
    UartParity? parity,
    UartStopBits? stopBits,
    bool? idleHigh,
    bool? msbFirst,
  }) => UartDecoderSettings(
    baudRate: baudRate ?? this.baudRate,
    dataBits: dataBits ?? this.dataBits,
    parity: parity ?? this.parity,
    stopBits: stopBits ?? this.stopBits,
    idleHigh: idleHigh ?? this.idleHigh,
    msbFirst: msbFirst ?? this.msbFirst,
  );

  Map<String, Object?> toMap() => <String, Object?>{
    if (baudRate != null) 'baudRate': baudRate,
    'dataBits': dataBits,
    'parity': parity.name,
    'stopBits': stopBits.bits,
    'idleLevel': idleHigh ? 1 : 0,
    'bitOrder': msbFirst ? 'msbFirst' : 'lsbFirst',
  };
}

/// Conventional frame notation such as `8N1`, `7E1` or `8N2`.
String uartFrameFormatLabel(UartDecoderSettings settings) {
  final String parity = switch (settings.parity) {
    UartParity.none => 'N',
    UartParity.even => 'E',
    UartParity.odd => 'O',
  };
  return '${settings.dataBits}$parity${settings.stopBits.label}';
}

/// Result of an automatic bit-rate and frame-format search.
@immutable
class UartAutoAnalysis {
  const UartAutoAnalysis({
    required this.settings,
    required this.bitSamples,
    required this.validFrames,
    required this.framingErrors,
    required this.parityErrors,
    required this.startEdges,
    required this.standardBaud,
  });

  /// Effective settings with a concrete bit rate and frame format.
  final UartDecoderSettings settings;

  /// Measured bit period in acquisition samples.
  final double bitSamples;

  /// Number of frames with valid stop bits.
  final int validFrames;

  /// Number of frames rejected because a stop bit was not idle.
  final int framingErrors;

  /// Number of accepted frames with a parity mismatch.
  final int parityErrors;

  /// Number of start edges that were evaluated.
  final int startEdges;

  /// Whether the bit rate corresponds to a standard rate.
  final bool standardBaud;
}

/// Decodes UART frames from full-resolution RX and TX edge lists.
///
/// Each frame consists of a start bit at the active level, [dataBits] data
/// bits, an optional parity bit and a stop field at the idle level. The data
/// bits are sampled at their centres; a frame whose stop bit is not idle is a
/// framing error and is not reported.
class UartProtocolDecoder implements DigitalProtocolDecoder {
  const UartProtocolDecoder();

  /// Smallest supported number of acquisition samples per bit.
  static const double _minSamplesPerBit = 4;

  @override
  DigitalProtocol get protocol => DigitalProtocol.uart;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) {
    final int? rxChannel = assignment.channels[ProtocolRole.rx];
    final int? txChannel = assignment.channels[ProtocolRole.tx];
    if (rxChannel == null && txChannel == null) return null;
    if (rxChannel != null && txChannel != null && rxChannel == txChannel) {
      return null;
    }

    final configured = UartDecoderSettings.fromAssignment(assignment);
    final sources = <_UartSource>[
      if (rxChannel != null)
        _UartSource(role: ProtocolRole.rx, channel: rxChannel),
      if (txChannel != null)
        _UartSource(role: ProtocolRole.tx, channel: txChannel),
    ];

    final items = <DecodedItem>[];
    final warnings = <String>[];
    final lineWarnings = <List<String>>[];
    final effectiveLines = <ProtocolRole, UartDecoderSettings>{};
    final missingLines = <ProtocolRole>[];
    for (final source in sources) {
      final edges = SignalFeatureExtractor.buildEdges(
        capture,
        source.channel,
        fullResolution: true,
      );
      if (edges == null || edges.pointCount <= 0 || edges.edgeCount == 0) {
        missingLines.add(source.role);
        continue;
      }
      var settings = configured;
      var inferred = false;
      if (settings.baudRate == null) {
        final auto = inferSettings(
          edges,
          base: settings,
          inferFormat: false,
          inferIdleLevel: false,
          maxFrames: 256,
        );
        if (auto == null) continue;
        settings = auto.settings;
        inferred = true;
      }
      final int baudRate = settings.baudRate!;
      final double bitSamples = _bitSamplesFor(edges, baudRate);
      if (bitSamples < _minSamplesPerBit) continue;
      final int minPulse = math.max(2, (bitSamples * 0.25).round());
      final line = _UartLine.filtered(edges, minPulse);
      final result = _decodeLine(
        line: line,
        edges: edges,
        role: source.role,
        settings: settings,
        bitSamples: bitSamples,
      );
      if (result.items.isEmpty) continue;
      effectiveLines[source.role] = settings;
      items.addAll(result.items);
      lineWarnings.add(
        _warningsFor(
          settings: settings,
          bitSamples: bitSamples,
          result: result,
          fullResolution: edges.fullResolution,
          capped: edges.capped,
          inferred: inferred,
        ),
      );
    }

    if (items.isEmpty) return null;
    items.sort((a, b) {
      final int byTime = a.startSeconds.compareTo(b.startSeconds);
      if (byTime != 0) return byTime;
      return a.channel.compareTo(b.channel);
    });

    final bool multipleLines = lineWarnings.length > 1;
    for (var index = 0; index < lineWarnings.length; index++) {
      final ProtocolRole role = effectiveLines.keys.elementAt(index);
      for (final warning in lineWarnings[index]) {
        warnings.add(multipleLines ? '${role.label}: $warning' : warning);
      }
    }
    for (final role in missingLines) {
      warnings.add(
        'The ${role.label} line carries no signal data in this capture.',
      );
    }
    if (effectiveLines.length > 1) {
      final settings = effectiveLines.values.toList();
      final first = settings.first;
      if (settings.any(
        (other) =>
            other.baudRate != first.baudRate ||
            other.dataBits != first.dataBits ||
            other.parity != first.parity ||
            other.stopBits != first.stopBits,
      )) {
        warnings.add(
          'RX and TX were decoded with different frame settings; both lines '
          'must use the same bit rate and frame format.',
        );
      }
    }

    final effectiveSettings = effectiveLines.values.first;
    return ProtocolDecodeResult(
      assignment: assignment.copyWith(settings: effectiveSettings.toMap()),
      items: List<DecodedItem>.unmodifiable(items),
      frameCount: items.length,
      framesPerSecond: effectiveSettings.baudRate?.toDouble(),
      wordLength: effectiveSettings.dataBits,
      warnings: List<String>.unmodifiable(warnings),
    );
  }

  /// Decodes one line from already-built edges with a concrete bit rate.
  static ProtocolDecodeResult? decodeFromEdges({
    required ProtocolAssignment assignment,
    required UartDecoderSettings settings,
    required DigitalEdgeList line,
    ProtocolRole role = ProtocolRole.rx,
    int maxFrames = 100000,
  }) {
    final int? baudRate = settings.baudRate;
    if (baudRate == null || baudRate <= 0) return null;
    if (line.pointCount <= 0 || line.edgeCount == 0) return null;
    final double bitSamples = _bitSamplesFor(line, baudRate);
    if (bitSamples < _minSamplesPerBit) return null;
    final int minPulse = math.max(2, (bitSamples * 0.25).round());
    final filtered = _UartLine.filtered(line, minPulse);
    final result = _decodeLine(
      line: filtered,
      edges: line,
      role: role,
      settings: settings,
      bitSamples: bitSamples,
      maxFrames: maxFrames,
    );
    if (result.items.isEmpty) return null;
    return ProtocolDecodeResult(
      assignment: assignment.copyWith(settings: settings.toMap()),
      items: List<DecodedItem>.unmodifiable(result.items),
      frameCount: result.items.length,
      framesPerSecond: baudRate.toDouble(),
      wordLength: settings.dataBits,
      warnings: List<String>.unmodifiable(
        _warningsFor(
          settings: settings,
          bitSamples: bitSamples,
          result: result,
          fullResolution: line.fullResolution,
          capped: line.capped,
          inferred: false,
        ),
      ),
    );
  }

  /// Infers the bit rate and optionally the frame format of [edges].
  ///
  /// The search scores candidate bit periods against the frame structure and
  /// keeps the candidate with the most valid frames. [base] supplies the
  /// format that is used while the bit rate is searched; with [inferFormat]
  /// the data bits, parity and stop bits are derived from the signal as well.
  /// Returns `null` when no candidate produces a complete frame.
  static UartAutoAnalysis? inferSettings(
    DigitalEdgeList edges, {
    UartDecoderSettings base = const UartDecoderSettings(),
    bool inferFormat = true,
    bool inferIdleLevel = true,
    int maxFrames = 512,
  }) {
    if (edges.pointCount <= 0 || edges.edgeCount < 4) return null;
    final features = SignalFeatureExtractor.featuresFromEdges(edges);
    if (features == null) return null;
    final bool idleHigh = inferIdleLevel
        ? features.idleHighFraction >= 0.5
        : base.idleHigh;

    // Narrow receiver glitches are removed with a fixed one-sample filter;
    // the final decode uses a filter derived from the measured bit period.
    final inferenceLine = _UartLine.filtered(edges, 2);
    if (inferenceLine.transitions.length < 4) return null;

    UartDecoderSettings settings;
    double bitSamples;
    bool standardBaud;
    if (base.baudRate != null) {
      bitSamples = _bitSamplesFor(edges, base.baudRate!);
      if (bitSamples < _minSamplesPerBit) return null;
      settings = base.copyWith(idleHigh: idleHigh);
      standardBaud = uartStandardBaudRates.contains(base.baudRate);
    } else {
      final _UartBitRate? rate = _inferBitRate(
        edges: edges,
        line: inferenceLine,
        base: base.copyWith(idleHigh: idleHigh),
        maxFrames: maxFrames,
      );
      if (rate == null) return null;
      bitSamples = rate.bitSamples;
      standardBaud = rate.standard;
      settings = base.copyWith(baudRate: rate.baudRate, idleHigh: idleHigh);
    }

    final int minPulse = math.max(2, (bitSamples * 0.25).round());
    final line = minPulse > 2
        ? _UartLine.filtered(edges, minPulse)
        : inferenceLine;

    if (inferFormat) {
      _UartFormatCandidate? best;
      for (final dataBits in const <int>[8, 7, 6, 5]) {
        for (final parity in UartParity.values) {
          for (final stopBits in UartStopBits.values) {
            final candidateSettings = settings.copyWith(
              dataBits: dataBits,
              parity: parity,
              stopBits: stopBits,
            );
            final result = _decodeLine(
              line: line,
              edges: edges,
              role: ProtocolRole.rx,
              settings: candidateSettings,
              bitSamples: bitSamples,
              maxFrames: maxFrames,
            );
            if (result.items.isEmpty) continue;
            final int score =
                result.items.length -
                result.framingErrors * 2 -
                result.parityErrors;
            if (score <= 0) continue;
            if (best == null || score > best.score) {
              best = _UartFormatCandidate(
                settings: candidateSettings,
                score: score,
                result: result,
              );
            }
          }
        }
      }
      if (best == null) return null;
      return UartAutoAnalysis(
        settings: best.settings,
        bitSamples: bitSamples,
        validFrames: best.result.items.length,
        framingErrors: best.result.framingErrors,
        parityErrors: best.result.parityErrors,
        startEdges: best.result.startEdges,
        standardBaud: standardBaud,
      );
    }

    final result = _decodeLine(
      line: line,
      edges: edges,
      role: ProtocolRole.rx,
      settings: settings,
      bitSamples: bitSamples,
      maxFrames: maxFrames,
    );
    if (result.items.isEmpty) return null;
    return UartAutoAnalysis(
      settings: settings,
      bitSamples: bitSamples,
      validFrames: result.items.length,
      framingErrors: result.framingErrors,
      parityErrors: result.parityErrors,
      startEdges: result.startEdges,
      standardBaud: standardBaud,
    );
  }

  static double _bitSamplesFor(DigitalEdgeList edges, int baudRate) {
    final double dt = edges.sampleIntervalSeconds;
    if (dt <= 0 || baudRate <= 0) return 0;
    return 1 / (baudRate * dt);
  }

  /// Searches the bit period that yields the most valid frames with [base].
  static _UartBitRate? _inferBitRate({
    required DigitalEdgeList edges,
    required _UartLine line,
    required UartDecoderSettings base,
    required int maxFrames,
  }) {
    final Uint32List transitions = line.transitions;
    final widths = <double>[];
    for (var index = 1; index < transitions.length; index++) {
      final int width = transitions[index] - transitions[index - 1];
      if (width >= 2) widths.add(width.toDouble());
    }
    if (widths.length < 3) return null;
    widths.sort();

    // Seed candidates from the smallest distinct pulse widths plus the
    // quartiles. Dividing a pulse width by the number of bit periods it spans
    // recovers the bit period for typical frame patterns.
    final seeds = <double>[];
    for (final width in widths) {
      if (seeds.length >= 6) break;
      if (seeds.isNotEmpty && (seeds.last - width).abs() < 0.5) continue;
      seeds.add(width);
    }
    for (final fraction in const <double>[0.25, 0.5, 0.75]) {
      final int index = (widths.length * fraction).floor().clamp(
        0,
        widths.length - 1,
      );
      seeds.add(widths[index]);
    }
    final candidates = <double>[];
    for (final seed in seeds) {
      for (var divisor = 1; divisor <= 12; divisor++) {
        final double candidate = seed / divisor;
        if (candidate < _minSamplesPerBit) break;
        var duplicate = false;
        for (final existing in candidates) {
          if ((existing - candidate).abs() <= candidate * 0.01) {
            duplicate = true;
            break;
          }
        }
        if (!duplicate) candidates.add(candidate);
      }
    }
    if (candidates.isEmpty) return null;

    _UartBitRate? best;
    for (final candidate in candidates) {
      final _UartBitRate? rate = _evaluateRate(
        edges: edges,
        line: line,
        settings: base,
        bitSamples: candidate,
        maxFrames: maxFrames,
      );
      if (rate != null && (best == null || rate.isBetterThan(best))) {
        best = rate;
      }
    }
    if (best == null) return null;
    final _UartBitRate? refined = _refineRate(
      edges: edges,
      line: line,
      settings: base,
      start: best,
      widths: widths,
      maxFrames: maxFrames,
    );
    return refined != null && refined.isBetterThan(best) ? refined : best;
  }

  /// Refines [start] with the measured pulse widths and the snapped standard
  /// rate, and returns the better of the two measurements.
  static _UartBitRate? _refineRate({
    required DigitalEdgeList edges,
    required _UartLine line,
    required UartDecoderSettings settings,
    required _UartBitRate start,
    required List<double> widths,
    required int maxFrames,
  }) {
    final double period = start.bitSamples;
    var sum = 0.0;
    var count = 0;
    for (final width in widths) {
      final int multiple = (width / period).round();
      if (multiple < 1 || multiple > 40) continue;
      if ((width - multiple * period).abs() > period * 0.2) continue;
      sum += width / multiple;
      count++;
    }
    if (count < 3) return null;
    final double refined = sum / count;
    final double? snapped = _snappedBitSamples(edges, refined);
    _UartBitRate? best;
    for (final bitSamples in <double>[refined, snapped ?? refined]) {
      final _UartBitRate? rate = _evaluateRate(
        edges: edges,
        line: line,
        settings: settings,
        bitSamples: bitSamples,
        maxFrames: maxFrames,
      );
      if (rate != null && (best == null || rate.isBetterThan(best))) {
        best = rate;
      }
    }
    return best;
  }

  static double? _snappedBitSamples(DigitalEdgeList edges, double bitSamples) {
    final int? snapped = _snapBaudRate(edges, bitSamples);
    if (snapped == null) return null;
    return _bitSamplesFor(edges, snapped);
  }

  static int? _snapBaudRate(DigitalEdgeList edges, double bitSamples) {
    final double dt = edges.sampleIntervalSeconds;
    if (dt <= 0 || bitSamples <= 0) return null;
    final int raw = (1 / (bitSamples * dt)).round();
    var best = raw;
    var bestDiff = double.infinity;
    for (final rate in uartStandardBaudRates) {
      final double diff = (rate - raw).abs() / rate;
      if (diff < bestDiff) {
        bestDiff = diff;
        best = rate;
      }
    }
    return bestDiff <= 0.04 ? best : raw;
  }

  static _UartBitRate? _evaluateRate({
    required DigitalEdgeList edges,
    required _UartLine line,
    required UartDecoderSettings settings,
    required double bitSamples,
    required int maxFrames,
  }) {
    if (bitSamples < _minSamplesPerBit) return null;
    final int minPulse = math.max(2, (bitSamples * 0.25).round());
    final filtered = minPulse > 2 ? _UartLine.filtered(edges, minPulse) : line;
    final result = _decodeLine(
      line: filtered,
      edges: edges,
      role: ProtocolRole.rx,
      settings: settings,
      bitSamples: bitSamples,
      maxFrames: maxFrames,
    );
    if (result.items.isEmpty) return null;
    final int score = result.items.length - result.framingErrors * 2;
    if (score <= 0) return null;
    final double dt = edges.sampleIntervalSeconds;
    final int rawBaud = dt > 0 ? (1 / (bitSamples * dt)).round() : 0;
    final int? snapped = _snapBaudRate(edges, bitSamples);
    final bool standard =
        (snapped != null && snapped != rawBaud) ||
        uartStandardBaudRates.contains(rawBaud);
    final int baudRate = snapped ?? rawBaud;
    final double snapDistance = standard
        ? (baudRate - rawBaud).abs() / math.max(1, baudRate)
        : 1.0;
    return _UartBitRate(
      bitSamples: bitSamples,
      baudRate: baudRate,
      standard: standard,
      score: score,
      frames: result.items.length,
      errors: result.framingErrors,
      snapDistance: snapDistance,
    );
  }

  /// Decodes every frame of [line].
  ///
  /// The sampling positions are the centres of the data, parity and stop
  /// bits. A start edge only counts when the line idled for at least three
  /// quarters of a bit before it, and transitions inside an evaluated frame
  /// are skipped.
  static _UartLineResult _decodeLine({
    required _UartLine line,
    required DigitalEdgeList edges,
    required ProtocolRole role,
    required UartDecoderSettings settings,
    required double bitSamples,
    int maxFrames = 100000,
  }) {
    final bool idleHigh = settings.idleHigh;
    final int dataBits = settings.dataBits;
    final int parityBits = settings.parityBits;
    final double frameSamples = settings.frameBits * bitSamples;
    final int stopBase = 1 + dataBits + parityBits;
    final List<double> stopCenters = switch (settings.stopBits) {
      UartStopBits.one => const <double>[0.5],
      UartStopBits.oneAndHalf => const <double>[0.5, 1.0],
      UartStopBits.two => const <double>[0.5, 1.5],
    };

    final items = <DecodedItem>[];
    var framingErrors = 0;
    var parityErrors = 0;
    var incompleteFrames = 0;
    var startEdges = 0;
    var nextAllowed = 0.0;

    final Uint32List transitions = line.transitions;
    for (var index = 0; index < transitions.length; index++) {
      final int edge = transitions[index];
      // A start bit leaves the idle level.
      if (line.levelAfter(index) == idleHigh) continue;
      if (edge < nextAllowed) continue;
      final int previous = index > 0 ? transitions[index - 1] : 0;
      if (edge - previous < bitSamples * 0.75) continue;
      startEdges++;

      var value = 0;
      var ones = 0;
      var covered = true;
      for (var bitIndex = 0; bitIndex < dataBits; bitIndex++) {
        final double sampleAt = edge + (1.5 + bitIndex) * bitSamples;
        if (!_covers(edges, sampleAt)) {
          covered = false;
          break;
        }
        final bool mark = line.levelAt(sampleAt.round()) == idleHigh;
        final int bit = mark ? 1 : 0;
        if (bit == 1) ones++;
        value = settings.msbFirst
            ? (value << 1) | bit
            : value | (bit << bitIndex);
      }
      if (!covered) {
        incompleteFrames++;
        break;
      }

      var parityOk = true;
      if (parityBits > 0) {
        final double sampleAt = edge + (1.5 + dataBits) * bitSamples;
        if (!_covers(edges, sampleAt)) {
          incompleteFrames++;
          break;
        }
        final bool parityMark = line.levelAt(sampleAt.round()) == idleHigh;
        final bool expectedMark = settings.parity == UartParity.even
            ? ones.isOdd
            : ones.isEven;
        parityOk = parityMark == expectedMark;
      }

      var stopOk = true;
      for (final double center in stopCenters) {
        final double sampleAt = edge + (stopBase + center) * bitSamples;
        if (!_covers(edges, sampleAt)) {
          covered = false;
          break;
        }
        if (line.levelAt(sampleAt.round()) != idleHigh) {
          stopOk = false;
          break;
        }
      }
      if (!covered) {
        incompleteFrames++;
        break;
      }

      nextAllowed = edge + frameSamples - bitSamples * 0.25;
      if (!stopOk) {
        framingErrors++;
        continue;
      }
      if (!parityOk) parityErrors++;

      final int endSample = math.min(
        (edge + frameSamples).round(),
        edges.pointCount - 1,
      );
      items.add(
        DecodedItem(
          protocol: DigitalProtocol.uart,
          channel: edges.channel,
          startSeconds: edges.timeForSample(edge),
          endSeconds: edges.timeForSample(endSample),
          label: _frameLabel(value, parityOk),
          value: value,
          bitCount: dataBits,
          role: role,
          metadata: <String, Object?>{
            'kind': 'data',
            'line': role.name,
            'baudRate': settings.baudRate,
            'dataBits': dataBits,
            'parity': settings.parity.name,
            'stopBits': settings.stopBits.bits,
            'bitOrder': settings.msbFirst ? 'msbFirst' : 'lsbFirst',
            'idleLevel': idleHigh ? 1 : 0,
            'parityOk': parityOk,
            if (value >= 0x20 && value <= 0x7E)
              'character': String.fromCharCode(value),
          },
        ),
      );
      if (items.length >= maxFrames) break;
    }

    return _UartLineResult(
      items: items,
      framingErrors: framingErrors,
      parityErrors: parityErrors,
      incompleteFrames: incompleteFrames,
      startEdges: startEdges,
    );
  }

  static bool _covers(DigitalEdgeList edges, double sample) =>
      edges.coversSample(sample.round());

  static String _frameLabel(int value, bool parityOk) {
    final String hex = value.toRadixString(16).toUpperCase().padLeft(2, '0');
    final String text = value >= 0x20 && value <= 0x7E
        ? "0x$hex '${String.fromCharCode(value)}'"
        : '0x$hex';
    return parityOk ? text : '$text !';
  }

  static List<String> _warningsFor({
    required UartDecoderSettings settings,
    required double bitSamples,
    required _UartLineResult result,
    required bool fullResolution,
    required bool capped,
    required bool inferred,
  }) {
    final warnings = <String>[];
    if (inferred) {
      warnings.add(
        'Baud rate inferred from the signal: ${settings.baudRate} bit/s.',
      );
    }
    if (result.framingErrors > 0) {
      warnings.add(
        '${result.framingErrors} frame(s) had an invalid stop bit and were '
        'ignored.',
      );
    }
    if (result.parityErrors > 0) {
      warnings.add('${result.parityErrors} frame(s) failed the parity check.');
    }
    if (result.incompleteFrames > 0) {
      warnings.add(
        '${result.incompleteFrames} frame(s) were incomplete and ignored.',
      );
    }
    if (bitSamples < 5) {
      warnings.add(
        'Only ${bitSamples.toStringAsFixed(1)} samples per bit; increase the '
        'sample rate for reliable decoding.',
      );
    } else if (bitSamples < 10) {
      warnings.add(
        '${bitSamples.toStringAsFixed(1)} samples per bit; edge timing is '
        'marginal.',
      );
    }
    if (!fullResolution) {
      warnings.add(
        'Part of the capture was decimated; bit timing may be inaccurate.',
      );
    }
    if (capped) {
      warnings.add('The capture was truncated; decoding may be incomplete.');
    }
    return warnings;
  }
}

/// Detects UART traffic on a single line and decodes it for validation.
///
/// Detection infers the idle level, the bit rate and the frame format from
/// the capture. The direction of a line is not visible in the signal, so a
/// detected line is assigned to the RX role; a second line is added manually.
class UartProtocolDetector
    implements DigitalProtocolDetector, DigitalProtocolDecoder {
  const UartProtocolDetector();

  @override
  DigitalProtocol get protocol => DigitalProtocol.uart;

  @override
  ProtocolDecodeResult? decode(
    DigitalCapture capture,
    ProtocolAssignment assignment,
  ) => const UartProtocolDecoder().decode(capture, assignment);

  @override
  List<ProtocolDetection> detect(
    DigitalCapture capture,
    List<ChannelSignalFeatures?> features,
  ) {
    final timebase = capture.timebase;
    if (timebase == null || timebase.sampleInterval <= 0) return const [];

    final detections = <ProtocolDetection>[];
    for (final feature in features) {
      if (feature == null || feature.edgeCount < 6) continue;
      final edges =
          SignalFeatureExtractor.buildEdges(
            capture,
            feature.channel,
            fullResolution: true,
          ) ??
          feature.edges;
      final auto = UartProtocolDecoder.inferSettings(edges, maxFrames: 256);
      if (auto == null || auto.validFrames < 3) continue;
      final int total = auto.validFrames + auto.framingErrors;
      final double validFraction = total > 0 ? auto.validFrames / total : 0;
      if (validFraction < 0.8) continue;

      final settings = auto.settings;
      final assignment = ProtocolAssignment(
        protocol: DigitalProtocol.uart,
        channels: <ProtocolRole, int>{ProtocolRole.rx: feature.channel},
        settings: settings.toMap(),
      );
      final decode = UartProtocolDecoder.decodeFromEdges(
        assignment: assignment,
        settings: settings,
        line: edges,
      );
      if (decode == null || decode.items.length < 3) continue;

      final double samplesPerBit = auto.bitSamples;
      final double frameScore = (decode.items.length / 16).clamp(0.0, 1.0);
      final double baudScore = auto.standardBaud ? 1.0 : 0.6;
      var confidence =
          0.30 * validFraction + 0.30 * frameScore + 0.15 * baudScore + 0.25;
      if (feature.isClockLike) confidence *= 0.5;
      if (samplesPerBit < 5) confidence *= 0.7;

      final warnings = <String>[...decode.warnings];
      if (feature.isClockLike) {
        warnings.add(
          'The line is periodic; a UART decode of a clock-like signal can be '
          'coincidental. Check that the line really carries serial data.',
        );
      }

      final evidence = <String>[
        '${digitalChannelName(feature.channel)}: '
            'idle ${settings.idleHigh ? 'high' : 'low'}, '
            '${uartFrameFormatLabel(settings)} at ${settings.baudRate} bit/s',
        'Bit period: ${samplesPerBit.toStringAsFixed(2)} samples',
        'Decoded ${decode.items.length} frame(s) from ${auto.startEdges} '
            'start edge(s); framing errors ${auto.framingErrors}, parity '
            'errors ${auto.parityErrors}',
        'Bit order is not visible in the timing; LSB first is assumed',
        'RX/TX direction is not visible in the timing; the line is assigned '
            'to RX',
      ];

      detections.add(
        ProtocolDetection(
          assignment: decode.assignment,
          confidence: confidence.clamp(0.0, 0.85).toDouble(),
          evidence: List<String>.unmodifiable(evidence),
          decode: decode,
          warnings: List<String>.unmodifiable(warnings),
        ),
      );
    }
    return List<ProtocolDetection>.unmodifiable(detections);
  }
}

/// One assigned line of a UART decode.
@immutable
class _UartSource {
  const _UartSource({required this.role, required this.channel});

  final ProtocolRole role;
  final int channel;
}

/// One line after narrow-pulse filtering.
@immutable
class _UartLine {
  const _UartLine({required this.transitions, required this.initialLevel});

  /// Builds the transition list of [edges], dropping pulses shorter than
  /// [minPulseSamples]. Dropping a pulse removes both of its transitions, so
  /// the parity of the remaining list is unchanged.
  factory _UartLine.filtered(DigitalEdgeList edges, int minPulseSamples) {
    final Uint32List merged = edges.mergedSamples();
    if (merged.length < 2 || minPulseSamples <= 0) {
      return _UartLine(transitions: merged, initialLevel: edges.initialLevel);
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
    return _UartLine(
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
}

/// One decoded line with its error counters.
@immutable
class _UartLineResult {
  const _UartLineResult({
    required this.items,
    required this.framingErrors,
    required this.parityErrors,
    required this.incompleteFrames,
    required this.startEdges,
  });

  final List<DecodedItem> items;
  final int framingErrors;
  final int parityErrors;
  final int incompleteFrames;
  final int startEdges;
}

/// One candidate bit rate of the automatic search.
@immutable
class _UartBitRate {
  const _UartBitRate({
    required this.bitSamples,
    required this.baudRate,
    required this.standard,
    required this.score,
    required this.frames,
    required this.errors,
    required this.snapDistance,
  });

  final double bitSamples;
  final int baudRate;
  final bool standard;
  final int score;
  final int frames;
  final int errors;
  final double snapDistance;

  bool isBetterThan(_UartBitRate other) {
    if (score != other.score) return score > other.score;
    if (standard != other.standard) return standard;
    if (frames != other.frames) return frames > other.frames;
    return snapDistance < other.snapDistance;
  }
}

/// One candidate frame format of the automatic search.
@immutable
class _UartFormatCandidate {
  const _UartFormatCandidate({
    required this.settings,
    required this.score,
    required this.result,
  });

  final UartDecoderSettings settings;
  final int score;
  final _UartLineResult result;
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
