import 'dart:math' as math;
import 'dart:typed_data';

import 'package:sdsremote/src/digital/digital_converter.dart';
import 'package:sdsremote/src/digital/digital_models.dart';
import 'package:sdsremote/src/digital/protocols/protocol_models.dart';

import 'digital_test_signals.dart';

/// One classic/CAN FD frame described for the test generator.
class CanFdFrameSpec {
  CanFdFrameSpec({
    required this.identifier,
    this.extended = false,
    this.fd = true,
    this.brs = true,
    this.esi = false,
    this.dlc = 8,
    this.data = const <int>[],
    this.remote = false,
    this.crcError = false,
    this.stuffError = false,
    this.fixedStuffError = false,
    this.stuffCountError = false,
    this.stuffCountParityError = false,
    this.rrsRecessive = false,
    this.resRecessive = false,
    this.dominantCrcDelimiter = false,
    this.iso = true,
  }) : assert(!fd || !remote, 'CAN FD has no remote frames');

  final int identifier;
  final bool extended;
  final bool fd;
  final bool brs;
  final bool esi;
  final int dlc;
  final List<int> data;
  final bool remote;
  final bool crcError;
  final bool stuffError;
  final bool fixedStuffError;
  final bool stuffCountError;
  final bool stuffCountParityError;
  final bool rrsRecessive;
  final bool resRecessive;
  final bool dominantCrcDelimiter;
  final bool iso;

  /// Payload length selected by the DLC.
  int get dataLength {
    if (!fd) return remote ? 0 : math.min(dlc, 8);
    const lengths = <int>[
      0,
      1,
      2,
      3,
      4,
      5,
      6,
      7,
      8,
      12,
      16,
      20,
      24,
      32,
      48,
      64,
    ];
    return lengths[dlc & 0xF];
  }
}

enum _BitRole { nominal, data, brs, crcDelimiter }

class _Bit {
  _Bit(this.value, this.role);

  int value;
  _BitRole role;
}

/// Physical bit stream of one generated frame.
class CanFdBitStream {
  CanFdBitStream({
    required this.values,
    required this.bitDurationsSeconds,
    required this.stuffBitIndices,
    required this.stuffCountBits,
    required this.crcType,
    required this.crcValue,
  });

  /// Physical bit values: 0 = dominant, 1 = recessive.
  final List<int> values;
  final List<double> bitDurationsSeconds;
  final Set<int> stuffBitIndices;
  final List<int> stuffCountBits;
  final int crcType;
  final int crcValue;

  int get length => values.length;
}

/// Builds a bit stream with an implementation that is independent of the
/// production decoder.
CanFdBitStream buildCanFdBitStream({
  required CanFdFrameSpec spec,
  required int nominalBitRate,
  required int dataBitRate,
  required double nominalSamplePoint,
  required double dataSamplePoint,
}) {
  final bits = <_Bit>[];
  final double tn = 1 / nominalBitRate;
  final double td = 1 / dataBitRate;
  final _BitRole dataRole = spec.fd && spec.brs
      ? _BitRole.data
      : _BitRole.nominal;

  void add(int value, _BitRole role) => bits.add(_Bit(value, role));

  add(0, _BitRole.nominal); // SOF
  final int baseIdentifier = spec.extended
      ? (spec.identifier >> 18) & 0x7FF
      : spec.identifier & 0x7FF;
  for (final int bit in _bits(baseIdentifier, 11)) {
    add(bit, _BitRole.nominal);
  }
  if (!spec.extended) {
    add(spec.rrsRecessive ? 1 : (spec.remote ? 1 : 0), _BitRole.nominal);
    add(0, _BitRole.nominal); // IDE
    add(spec.fd ? 1 : 0, _BitRole.nominal); // FDF / r0
    if (!spec.fd) {
      for (final int bit in _bits(spec.dlc, 4)) {
        add(bit, _BitRole.nominal);
      }
    } else {
      add(spec.resRecessive ? 1 : 0, _BitRole.nominal);
      add(spec.brs ? 1 : 0, _BitRole.brs);
      add(spec.esi ? 1 : 0, dataRole);
      for (final int bit in _bits(spec.dlc, 4)) {
        add(bit, dataRole);
      }
    }
  } else {
    add(1, _BitRole.nominal); // SRR
    add(1, _BitRole.nominal); // IDE
    for (final int bit in _bits(spec.identifier & 0x3FFFF, 18)) {
      add(bit, _BitRole.nominal);
    }
    add(spec.rrsRecessive ? 1 : (spec.remote ? 1 : 0), _BitRole.nominal);
    add(spec.fd ? 1 : 0, _BitRole.nominal); // FDF / r1
    if (!spec.fd) {
      add(0, _BitRole.nominal); // r0
      for (final int bit in _bits(spec.dlc, 4)) {
        add(bit, _BitRole.nominal);
      }
    } else {
      add(spec.resRecessive ? 1 : 0, _BitRole.nominal);
      add(spec.brs ? 1 : 0, _BitRole.brs);
      add(spec.esi ? 1 : 0, dataRole);
      for (final int bit in _bits(spec.dlc, 4)) {
        add(bit, dataRole);
      }
    }
  }

  final data = List<int>.generate(
    spec.dataLength,
    (index) => index < spec.data.length ? spec.data[index] & 0xFF : 0,
  );
  for (final int byte in data) {
    for (final int bit in _bits(byte, 8)) {
      add(bit, dataRole);
    }
  }

  final values = <int>[for (final _Bit bit in bits) bit.value];
  final stuffIndices = <int>{};
  final stuffCountBits = <int>[];
  final fixedIndices = <int>[];
  final crcBitIndices = <int>[];
  var stuffCountStart = -1;
  var crcType = 15;
  var crcValue = 0;

  List<_Bit> stuffed;
  if (!spec.fd) {
    crcValue = _crc(values, 0x4599, 15, 0);
    crcType = 15;
    for (final int bit in _bits(crcValue, 15)) {
      bits.add(_Bit(bit, _BitRole.nominal));
    }
    final result = _dynamicStuff(bits, allowTrailing: true);
    stuffed = result.$1;
    stuffIndices.addAll(result.$2);
  } else {
    final result = _dynamicStuff(bits, allowTrailing: false);
    final raw = result.$1;
    stuffIndices.addAll(result.$2);
    final int dynamicCount = result.$2.length;
    final int gray = _gray(dynamicCount & 0x7);
    final int parity = _parity(gray);
    stuffCountBits.addAll(<int>[..._bits(gray, 3), parity]);
    crcType = spec.dataLength <= 16 ? 17 : 21;
    final List<int> crcInput;
    if (spec.iso) {
      crcInput = <int>[
        for (final _Bit bit in raw) bit.value,
        ...stuffCountBits,
      ];
    } else {
      crcInput = List<int>.of(values);
    }
    crcValue = spec.dataLength <= 16
        ? _crc(crcInput, 0x1685B, 17, 1 << 16)
        : _crc(crcInput, 0x102899, 21, 1 << 20);
    if (!spec.iso) {
      crcValue = spec.dataLength <= 16
          ? _crc(crcInput, 0x1685B, 17, 0)
          : _crc(crcInput, 0x102899, 21, 0);
    }
    final crcBits = _bits(crcValue, crcType);
    stuffed = List<_Bit>.of(raw);
    var lastValue = stuffed.isEmpty ? 1 : stuffed.last.value;
    void fixed(int value, _BitRole role) {
      stuffed.add(_Bit(value, role));
      lastValue = value;
    }

    if (spec.iso) {
      fixed(1 - lastValue, dataRole);
      fixedIndices.add(stuffed.length - 1);
      stuffCountStart = stuffed.length;
      for (final int bit in stuffCountBits) {
        fixed(bit, dataRole);
      }
    }
    for (var index = 0; index < crcBits.length;) {
      fixed(1 - lastValue, dataRole);
      fixedIndices.add(stuffed.length - 1);
      final int group = math.min(4, crcBits.length - index);
      for (var bit = 0; bit < group; bit++) {
        fixed(crcBits[index++], dataRole);
        crcBitIndices.add(stuffed.length - 1);
      }
    }
  }

  // Fixed tail.
  final int crcDelimiterIndex = stuffed.length;
  stuffed.add(
    _Bit(
      spec.dominantCrcDelimiter ? 0 : 1,
      dataRole == _BitRole.data ? _BitRole.crcDelimiter : _BitRole.nominal,
    ),
  );
  stuffed.add(_Bit(0, _BitRole.nominal)); // ACK
  stuffed.add(_Bit(1, _BitRole.nominal)); // ACK delimiter
  for (var index = 0; index < 7; index++) {
    stuffed.add(_Bit(1, _BitRole.nominal));
  }
  for (var index = 0; index < 3; index++) {
    stuffed.add(_Bit(1, _BitRole.nominal));
  }

  final doubled = List<_Bit>.of(stuffed);
  if (spec.fixedStuffError && fixedIndices.isNotEmpty) {
    final int index = fixedIndices.first;
    doubled[index].value = doubled[index - 1].value;
  }
  if (spec.crcError) {
    if (crcBitIndices.isNotEmpty) {
      final int index = crcBitIndices.first;
      doubled[index].value = 1 - doubled[index].value;
    } else {
      _flipSafeDataBit(doubled, crcDelimiterIndex, stuffIndices);
    }
  }
  if (spec.stuffError && stuffIndices.isNotEmpty) {
    final int index = stuffIndices.first;
    if (index > 0 && index < doubled.length) {
      doubled[index].value = doubled[index - 1].value;
    }
  }
  if (spec.fd && spec.stuffCountError && stuffCountStart >= 0) {
    doubled[stuffCountStart].value = 1 - doubled[stuffCountStart].value;
    doubled[stuffCountStart + 3].value = _parity(
      _bitsToInt(
        <int>[
          doubled[stuffCountStart].value,
          doubled[stuffCountStart + 1].value,
          doubled[stuffCountStart + 2].value,
        ],
        0,
        3,
      ),
    );
  }
  if (spec.fd && spec.stuffCountParityError && stuffCountStart >= 0) {
    doubled[stuffCountStart + 3].value = 1 - doubled[stuffCountStart + 3].value;
  }

  final durations = <double>[
    for (final _Bit bit in doubled)
      switch (bit.role) {
        _BitRole.brs when spec.fd && spec.brs =>
          nominalSamplePoint * tn + (1 - dataSamplePoint) * td,
        _BitRole.crcDelimiter when spec.fd && spec.brs =>
          dataSamplePoint * td + (1 - nominalSamplePoint) * tn,
        _BitRole.data => td,
        _ => tn,
      },
  ];
  return CanFdBitStream(
    values: <int>[for (final _Bit bit in doubled) bit.value],
    bitDurationsSeconds: durations,
    stuffBitIndices: stuffIndices,
    stuffCountBits: stuffCountBits,
    crcType: crcType,
    crcValue: crcValue,
  );
}

void _flipSafeDataBit(List<_Bit> bits, int beforeIndex, Set<int> stuffIndices) {
  for (var index = 1; index + 1 < beforeIndex; index++) {
    if (stuffIndices.contains(index)) continue;
    final int flipped = 1 - bits[index].value;
    if (bits[index - 1].value != flipped && bits[index + 1].value != flipped) {
      bits[index].value = flipped;
      return;
    }
  }
  if (beforeIndex > 1) {
    bits[beforeIndex - 1].value = 1 - bits[beforeIndex - 1].value;
  }
}

(List<_Bit>, Set<int>) _dynamicStuff(
  List<_Bit> bits, {
  required bool allowTrailing,
}) {
  final out = <_Bit>[];
  final indices = <int>{};
  var run = 0;
  var last = -1;
  for (var index = 0; index < bits.length; index++) {
    final _Bit bit = _Bit(bits[index].value, bits[index].role);
    out.add(bit);
    if (bit.value == last) {
      run++;
    } else {
      last = bit.value;
      run = 1;
    }
    if (run == 5 && (allowTrailing || index < bits.length - 1)) {
      final _BitRole role = index + 1 < bits.length
          ? bits[index + 1].role
          : bits[index].role;
      out.add(_Bit(1 - bit.value, role));
      indices.add(out.length - 1);
      run = 0;
    }
  }
  return (out, indices);
}

int _crc(List<int> bits, int polynomial, int width, int initialValue) {
  final int mask = (1 << width) - 1;
  var crc = initialValue & mask;
  for (final int bit in bits) {
    final int feedback = ((crc >> (width - 1)) & 1) ^ (bit & 1);
    crc = (crc << 1) & mask;
    if (feedback != 0) crc ^= polynomial;
  }
  return crc;
}

int _gray(int value) {
  final int masked = value & 0x7;
  return masked ^ (masked >> 1);
}

int _parity(int value) {
  var parity = 0;
  var remaining = value;
  while (remaining != 0) {
    parity ^= remaining & 1;
    remaining >>= 1;
  }
  return parity;
}

List<int> _bits(int value, int count) => <int>[
  for (var bit = count - 1; bit >= 0; bit--) (value >> bit) & 1,
];

int _bitsToInt(List<int> bits, int start, int count) {
  var value = 0;
  for (var index = 0; index < count; index++) {
    value = (value << 1) | bits[start + index];
  }
  return value;
}

/// Payload length selected by [dlc] for classic or FD frames.
int canFdDataLengthForDlc(int dlc, {required bool fd, bool remote = false}) {
  if (!fd) return remote ? 0 : math.min(dlc, 8);
  const lengths = <int>[0, 1, 2, 3, 4, 5, 6, 7, 8, 12, 16, 20, 24, 32, 48, 64];
  return lengths[dlc & 0xF];
}

/// Builds a digital capture with several frames and optional idle gaps.
DigitalCapture canFdDigitalSequenceCapture({
  required List<CanFdFrameSpec> specs,
  int nominalBitRate = 500000,
  int dataBitRate = 2000000,
  double nominalSamplePoint = 0.8,
  double dataSamplePoint = 0.75,
  int samplesPerNominalBit = 64,
  int channel = 0,
  int lowChannel = 1,
  bool differential = true,
  int leadingIdleBits = 12,
  int interFrameIdleBits = 12,
  int trailingIdleBits = 12,
  int dropLastSamples = 0,
  int dropLastFrameBits = 0,
}) {
  final sampleInterval = 1 / (nominalBitRate * samplesPerNominalBit);
  final high = <bool>[];
  final low = <bool>[];
  void addIdle(int bits) {
    final int samples = bits * samplesPerNominalBit;
    for (var index = 0; index < samples; index++) {
      high.add(false);
      low.add(true);
    }
  }

  addIdle(leadingIdleBits);
  for (var frameIndex = 0; frameIndex < specs.length; frameIndex++) {
    final stream = buildCanFdBitStream(
      spec: specs[frameIndex],
      nominalBitRate: nominalBitRate,
      dataBitRate: dataBitRate,
      nominalSamplePoint: nominalSamplePoint,
      dataSamplePoint: dataSamplePoint,
    );
    final int count = frameIndex == specs.length - 1
        ? stream.length - dropLastFrameBits
        : stream.length;
    for (var index = 0; index < math.max(0, count); index++) {
      final double seconds = stream.bitDurationsSeconds[index];
      final int samples = math.max(1, (seconds / sampleInterval).round());
      final bool dominant = stream.values[index] == 0;
      for (var sample = 0; sample < samples; sample++) {
        high.add(dominant);
        low.add(!dominant);
      }
    }
    if (frameIndex < specs.length - 1) addIdle(interFrameIdleBits);
  }
  addIdle(trailingIdleBits);
  if (dropLastSamples > 0 && dropLastSamples < high.length) {
    high.removeRange(high.length - dropLastSamples, high.length);
    low.removeRange(low.length - dropLastSamples, low.length);
  }
  return captureFromBits(
    channels: <int, List<bool>>{
      channel: high,
      if (differential) lowChannel: low,
    },
    sampleIntervalSeconds: sampleInterval,
  );
}

/// Builds a digital capture for [spec] on the given channels.
DigitalCapture canFdDigitalCapture({
  required CanFdFrameSpec spec,
  int nominalBitRate = 500000,
  int dataBitRate = 2000000,
  double nominalSamplePoint = 0.8,
  double dataSamplePoint = 0.75,
  int samplesPerNominalBit = 64,
  int channel = 0,
  int lowChannel = 1,
  bool differential = true,
  int idleBits = 12,
}) {
  final canFdBitStream = buildCanFdBitStream(
    spec: spec,
    nominalBitRate: nominalBitRate,
    dataBitRate: dataBitRate,
    nominalSamplePoint: nominalSamplePoint,
    dataSamplePoint: dataSamplePoint,
  );
  final sampleInterval = 1 / (nominalBitRate * samplesPerNominalBit);
  final high = <bool>[];
  final low = <bool>[];
  for (var index = 0; index < idleBits * samplesPerNominalBit; index++) {
    high.add(false);
    low.add(true);
  }
  for (var index = 0; index < canFdBitStream.length; index++) {
    final double seconds = canFdBitStream.bitDurationsSeconds[index];
    final int samples = math.max(1, (seconds / sampleInterval).round());
    final bool dominant = canFdBitStream.values[index] == 0;
    for (var sample = 0; sample < samples; sample++) {
      high.add(dominant);
      low.add(!dominant);
    }
  }
  for (var index = 0; index < idleBits * samplesPerNominalBit; index++) {
    high.add(false);
    low.add(true);
  }
  return captureFromBits(
    channels: <int, List<bool>>{
      channel: high,
      if (differential) lowChannel: low,
    },
    sampleIntervalSeconds: sampleInterval,
  );
}

/// Builds an analog H/L capture with finite edges, noise, jitter, skew and a
/// common-mode offset.
DigitalCapture canFdAnalogCapture({
  required CanFdFrameSpec spec,
  int nominalBitRate = 500000,
  int dataBitRate = 2000000,
  double nominalSamplePoint = 0.8,
  double dataSamplePoint = 0.75,
  int samplesPerNominalBit = 96,
  double recessiveVolts = 2.5,
  double dominantHighVolts = 3.5,
  double dominantLowVolts = 1.5,
  double noiseVolts = 0,
  double commonModeOffsetVolts = 0,
  double skewSeconds = 0,
  double riseTimeSeconds = 0,
  double jitterSeconds = 0,
  int seed = 1,
  int idleBits = 12,
}) {
  final stream = buildCanFdBitStream(
    spec: spec,
    nominalBitRate: nominalBitRate,
    dataBitRate: dataBitRate,
    nominalSamplePoint: nominalSamplePoint,
    dataSamplePoint: dataSamplePoint,
  );
  final double tn = 1 / nominalBitRate;
  final double dt = tn / samplesPerNominalBit;
  final random = math.Random(seed);
  final totalSamples = <int>[];
  var total = idleBits * samplesPerNominalBit;
  totalSamples.add(total);
  for (var index = 0; index < stream.length; index++) {
    var samples = math.max(1, (stream.bitDurationsSeconds[index] / dt).round());
    if (jitterSeconds > 0) {
      final double jitter = (random.nextDouble() * 2 - 1) * jitterSeconds;
      samples = math.max(
        1,
        ((stream.bitDurationsSeconds[index] + jitter) / dt).round(),
      );
    }
    total += samples;
    totalSamples.add(total);
  }
  total += idleBits * samplesPerNominalBit;
  final int count = total;
  final high = Uint8List(count);
  final low = Uint8List(count);
  final double alpha = riseTimeSeconds > 0
      ? (1 - math.exp(-dt / (riseTimeSeconds / 2.2))).clamp(0.0, 1.0)
      : 1.0;
  var highState = recessiveVolts;
  var lowState = recessiveVolts;
  var segment = -1;

  for (var index = 0; index < count; index++) {
    while (segment + 1 < stream.length && index >= totalSamples[segment + 1]) {
      segment++;
    }
    final bool dominant =
        segment >= 0 &&
        segment < stream.length &&
        index >= totalSamples[segment] &&
        index < totalSamples[segment + 1] &&
        stream.values[segment] == 0;
    final double targetHigh = dominant ? dominantHighVolts : recessiveVolts;
    final double lowIndex = index - skewSeconds / dt;
    var lowSegment = segment;
    if (skewSeconds != 0) {
      lowSegment = -1;
      for (var candidate = 0; candidate < stream.length; candidate++) {
        if (lowIndex >= totalSamples[candidate] &&
            lowIndex < totalSamples[candidate + 1]) {
          lowSegment = candidate;
          break;
        }
      }
    }
    final bool lowDominant =
        lowSegment >= 0 &&
        lowSegment < stream.length &&
        stream.values[lowSegment] == 0;
    final double targetLow = lowDominant ? dominantLowVolts : recessiveVolts;
    highState += alpha * (targetHigh - highState);
    lowState += alpha * (targetLow - lowState);
    final double highNoise = noiseVolts > 0
        ? _gaussian(random) * noiseVolts
        : 0;
    final double lowNoise = noiseVolts > 0 ? _gaussian(random) * noiseVolts : 0;
    final double highVolts = highState + commonModeOffsetVolts + highNoise;
    final double lowVolts = lowState + commonModeOffsetVolts + lowNoise;
    high[index] = _voltageCode(highVolts, 1.0, 0);
    low[index] = _voltageCode(lowVolts, 1.0, 0);
  }

  final double recordSpan = count * dt;
  final raw = DigitalRawData(
    digitalEnabled: false,
    traceEnabled: List<bool>.filled(16, false),
    timebase: recordSpan / 14,
    trdl: recordSpan / 2,
    sampleRate: 0,
    recordPoints: count,
    sparsing: 1,
    packedChannels: List<Uint8List?>.filled(16, null),
    pointCounts: List<int>.filled(16, 0),
    analogPackedChannels: <Uint8List?>[high, low, null, null],
    analogVdiv: <double?>[1, 1, null, null],
    analogVoffset: <double?>[0, 0, null, null],
    analogSampleRate: 1 / dt,
    analogSparsing: 1,
    acquiredAt: DateTime.utc(2026, 1, 1),
  );
  final timebase = DigitalConverter.buildTimebase(raw);
  final analogTraces = DigitalConverter.buildAnalogLogicTraces(raw, timebase);
  final traces = List<DigitalTrace?>.filled(16, null, growable: true)
    ..addAll(analogTraces);
  return DigitalCapture(
    traces: traces,
    timebase: timebase,
    sampleRate: 0,
    analogChannelCount: 4,
    raw: raw,
  );
}

int _voltageCode(double volts, double vdiv, double voffset) {
  final int code = ((volts + voffset) * 25 / vdiv).round();
  return code.clamp(-128, 127) & 0xFF;
}

double _gaussian(math.Random random) {
  final double u1 = 1 - random.nextDouble();
  final double u2 = random.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

/// Canonical payload patterns for the parameterised tests.
List<int> canFdPattern(String pattern, int length) {
  switch (pattern) {
    case 'zeros':
      return List<int>.filled(length, 0);
    case 'ones':
      return List<int>.filled(length, 0xFF);
    case 'alternating':
      return List<int>.generate(length, (index) => index.isEven ? 0x55 : 0xAA);
    case 'stuffing':
      return List<int>.filled(length, 0x00);
    default:
      throw ArgumentError.value(pattern, 'pattern');
  }
}
