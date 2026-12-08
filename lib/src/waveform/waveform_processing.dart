import 'dart:typed_data';

import 'package:image/image.dart' as img;

import 'waveform_converter.dart';
import 'waveform_models.dart';

/// Processes a raw screenshot (BMP) by decoding it, applying slight contrast
/// reduction, and re-encoding as PNG.
///
/// This function is designed to be used with [Isolate.spawn] / [compute].
Uint8List processScreenshot(Uint8List data) {
  final img.Image? decoded = img.decodeImage(data);
  if (decoded == null) return data;
  // Apply slight contrast reduction for better visibility
  img.contrast(decoded, contrast: 90);
  return Uint8List.fromList(img.encodePng(decoded));
}

/// Converts raw waveform data for a single channel into a [WaveformData].
///
/// Returns `null` if any required parameter is missing or [rawData] is empty.
///
/// The display keeps every second transferred sample, as before. For deep
/// memory records [maxDisplayPoints] caps the result: the decimation step
/// grows so a 14 Mpts acquisition still yields only a few hundred thousand
/// points for the painter. The conversion streams over the raw bytes instead
/// of materialising a `(time, voltage)` record for every sample, which would
/// need more than a gigabyte for a full record.
WaveformData? convertChannel({
  required Uint8List? rawData,
  required double? vdiv,
  required double? voffset,
  required double trdl,
  required double timebase,
  required double sampleRate,
  required int triggerPosition,
  int sparsing = 1,
  int maxDisplayPoints = 0,
}) {
  if (rawData == null || vdiv == null || voffset == null || rawData.isEmpty) {
    return null;
  }
  final int length = rawData.length;
  const int baseStep = 2;
  int step = baseStep;
  if (maxDisplayPoints > 0 && length > maxDisplayPoints * baseStep) {
    step = (length / maxDisplayPoints).ceil();
    if (step < baseStep) step = baseStep;
  }
  // The first samples of the acquisition memory can contain a transient
  // artifact (visible as a vertical spike/offset at the left plot edge).
  // Drop them while keeping the time axis aligned.
  const int leadingSamplesToSkip = 8;
  final int start = length > leadingSamplesToSkip * 4
      ? leadingSamplesToSkip
      : 0;

  final (tStart, dt) = WaveformConverter.computeTimeAxisOrigin(
    length,
    trdl,
    timebase,
    sampleRate,
    triggerPosition: triggerPosition,
    sparsing: sparsing,
  );

  final points = <(double, double)>[];
  for (var index = start; index < length; index += step) {
    points.add((
      tStart + index * dt,
      WaveformConverter.toVoltage(rawData[index], vdiv, voffset),
    ));
  }
  return WaveformData(points: points);
}

/// Converts raw waveform data for all channels into [WaveformData] objects
/// and a [DeviceParams] snapshot.
///
/// Channels that were not acquired come back as `null`. [maxDisplayPoints]
/// limits the points per channel so deep-memory acquisitions stay responsive;
/// zero keeps the historical 2:1 display decimation only.
(WaveformData?, WaveformData?, WaveformData?, WaveformData?, DeviceParams)
convertRawData(WaveformRawData raw, {int maxDisplayPoints = 0}) {
  final ch1 = convertChannel(
    rawData: raw.ch1Raw,
    vdiv: raw.vdivCh1,
    voffset: raw.voffsetCh1,
    trdl: raw.trdl,
    timebase: raw.timebase,
    sampleRate: raw.sampleRate,
    triggerPosition: raw.triggerPosition,
    sparsing: raw.sparsing,
    maxDisplayPoints: maxDisplayPoints,
  );
  final ch2 = convertChannel(
    rawData: raw.ch2Raw,
    vdiv: raw.vdivCh2,
    voffset: raw.voffsetCh2,
    trdl: raw.trdl,
    timebase: raw.timebase,
    sampleRate: raw.sampleRate,
    triggerPosition: raw.triggerPosition,
    sparsing: raw.sparsing,
    maxDisplayPoints: maxDisplayPoints,
  );
  final ch3 = convertChannel(
    rawData: raw.ch3Raw,
    vdiv: raw.vdivCh3,
    voffset: raw.voffsetCh3,
    trdl: raw.trdl,
    timebase: raw.timebase,
    sampleRate: raw.sampleRate,
    triggerPosition: raw.triggerPosition,
    sparsing: raw.sparsing,
    maxDisplayPoints: maxDisplayPoints,
  );
  final ch4 = convertChannel(
    rawData: raw.ch4Raw,
    vdiv: raw.vdivCh4,
    voffset: raw.voffsetCh4,
    trdl: raw.trdl,
    timebase: raw.timebase,
    sampleRate: raw.sampleRate,
    triggerPosition: raw.triggerPosition,
    sparsing: raw.sparsing,
    maxDisplayPoints: maxDisplayPoints,
  );

  final params = DeviceParams(
    vdivCh1: raw.vdivCh1,
    voffsetCh1: raw.voffsetCh1,
    vdivCh2: raw.vdivCh2,
    voffsetCh2: raw.voffsetCh2,
    vdivCh3: raw.vdivCh3,
    voffsetCh3: raw.voffsetCh3,
    vdivCh4: raw.vdivCh4,
    voffsetCh4: raw.voffsetCh4,
    timebase: raw.timebase,
    trdl: raw.trdl,
    sampleRate: raw.sampleRate,
  );

  return (ch1, ch2, ch3, ch4, params);
}
