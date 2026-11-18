import 'dart:typed_data';

import 'digital_models.dart';

/// Returns the level of [sample] in [payload].
///
/// Samples are packed eight per byte, least-significant bit first, matching
/// the Siglent `D<n>:WF? DAT2` payload.
bool digitalBitAt(Uint8List payload, int sample) {
  if (sample < 0) return false;
  final int byteIndex = sample >> 3;
  if (byteIndex >= payload.length) return false;
  return ((payload[byteIndex] >> (sample & 7)) & 1) != 0;
}

/// Decodes a packed digital payload into a transition list.
///
/// [pointCount] is the number of valid samples (header value from the
/// waveform block). Bits beyond [pointCount] in the last byte are padding and
/// are ignored. When the record exceeds [maxDecodePoints], every
/// `stride`-th sample is decoded and the trace is marked [DigitalTrace.truncated].
DigitalTrace decodeDigitalTrace(
  int channel,
  Uint8List payload,
  int pointCount, {
  int maxDecodePoints = 250000,
}) {
  final int validPoints = pointCount > 0 ? pointCount : payload.length * 8;
  if (validPoints <= 0) {
    return DigitalTrace(
      channel: channel,
      pointCount: 0,
      transitionSamples: Uint32List(0),
      initialLevel: false,
    );
  }

  final int cap = maxDecodePoints > 0 ? maxDecodePoints : validPoints;
  final bool truncated = validPoints > cap;
  final int stride = truncated ? (validPoints / cap).ceil() : 1;

  final transitions = <int>[];
  bool previous = digitalBitAt(payload, 0);
  for (int sample = stride; sample < validPoints; sample += stride) {
    final bool level = digitalBitAt(payload, sample);
    if (level != previous) {
      transitions.add(sample ~/ stride);
      previous = level;
    }
  }

  return DigitalTrace(
    channel: channel,
    pointCount: validPoints,
    transitionSamples: Uint32List.fromList(transitions),
    initialLevel: digitalBitAt(payload, 0),
    stride: stride,
    truncated: truncated,
  );
}
