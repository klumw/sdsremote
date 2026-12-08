import 'dart:typed_data';

import 'waveform_converter.dart';
import 'waveform_models.dart';

/// Builds the CSV content for saved waveform data.
///
/// This is a pure function with no Flutter or I/O dependency — it only
/// produces the string that will later be written to disk.
String buildWaveformCsv({
  required WaveformData? ch1,
  required WaveformData? ch2,
  WaveformData? ch3,
  WaveformData? ch4,
  required DeviceParams params,
  required String deviceName,
  required CursorState cursorState,
  int channelCount = 2,
}) {
  final bool fourChannels = channelCount >= 4;
  final csvBuffer = StringBuffer();
  csvBuffer.writeln('# SDS-Remote Waveform Data');
  csvBuffer.writeln('# Format Version: 2');
  csvBuffer.writeln('# Time axis: sample time');
  csvBuffer.writeln('# Saved: ${DateTime.now().toIso8601String()}');
  csvBuffer.writeln('# Device: $deviceName');
  csvBuffer.writeln('# Timebase: ${params.timebase} s/div');
  csvBuffer.writeln('# Trigger Delay: ${params.trdl} s');
  csvBuffer.writeln('# Sample Rate: ${params.sampleRate} Sa/s');
  if (params.vdivCh1 != null) {
    csvBuffer.writeln('# CH1 V/div: ${params.vdivCh1} V');
    csvBuffer.writeln('# CH1 Offset: ${params.voffsetCh1} V');
  }
  if (params.vdivCh2 != null) {
    csvBuffer.writeln('# CH2 V/div: ${params.vdivCh2} V');
    csvBuffer.writeln('# CH2 Offset: ${params.voffsetCh2} V');
  }
  if (params.vdivCh3 != null) {
    csvBuffer.writeln('# CH3 V/div: ${params.vdivCh3} V');
    csvBuffer.writeln('# CH3 Offset: ${params.voffsetCh3} V');
  }
  if (params.vdivCh4 != null) {
    csvBuffer.writeln('# CH4 V/div: ${params.vdivCh4} V');
    csvBuffer.writeln('# CH4 Offset: ${params.voffsetCh4} V');
  }
  csvBuffer.writeln('# Cursors X Enabled: ${cursorState.cursorsXEnabled}');
  csvBuffer.writeln('# Cursors Y Enabled: ${cursorState.cursorsYEnabled}');
  csvBuffer.writeln('#');
  csvBuffer.writeln(
    fourChannels
        ? 'Time (s),CH1 (V),CH2 (V),CH3 (V),CH4 (V)'
        : 'Time (s),CH1 (V),CH2 (V)',
  );

  // Determine the maximum number of points across all acquired channels.
  final int maxPoints = [
    if (ch1 != null) ch1.points.length,
    if (ch2 != null) ch2.points.length,
    if (ch3 != null) ch3.points.length,
    if (ch4 != null) ch4.points.length,
  ].fold(0, (a, b) => a > b ? a : b);

  String voltageAt(WaveformData? data, int index) =>
      data != null && index < data.points.length
      ? data.points[index].$2.toStringAsFixed(6)
      : '';

  // The points already carry their real timestamps and the display path
  // decimates them 2:1, so deriving the time step from `1 / sampleRate`
  // would halve the exported time axis. Use the actual timestamps of the
  // first acquired channel and normalise its first point to 0; the reference
  // loader aligns relative to the live waveform anyway.
  final timeSource = ch1 ?? ch2 ?? ch3 ?? ch4;
  final timePoints = timeSource?.points ?? const <(double, double)>[];
  final double t0 = timePoints.isEmpty ? 0.0 : timePoints.first.$1;
  final double fallbackDt = params.sampleRate > 0 ? 1 / params.sampleRate : 0.0;

  double timeAt(int index) {
    if (index < timePoints.length) {
      return timePoints[index].$1 - t0;
    }
    if (timePoints.isEmpty) return index * fallbackDt;
    final lastTime = timePoints.last.$1 - t0;
    final previousTime = timePoints.length > 1
        ? timePoints[timePoints.length - 2].$1 - t0
        : lastTime;
    final lastStep = lastTime - previousTime;
    final step = lastStep > 0 ? lastStep : fallbackDt;
    return lastTime + (index - timePoints.length + 1) * step;
  }

  for (int i = 0; i < maxPoints; i++) {
    final time = timeAt(i);
    final row = StringBuffer('$time,${voltageAt(ch1, i)},${voltageAt(ch2, i)}');
    if (fourChannels) {
      row.write(',${voltageAt(ch3, i)},${voltageAt(ch4, i)}');
    }
    csvBuffer.writeln(row);
  }

  return csvBuffer.toString();
}

/// Builds the CSV content of the complete transferred record.
///
/// Unlike [buildWaveformCsv], this conversion starts from the raw acquisition
/// bytes and writes every transferred sample, before the display path drops
/// the first eight samples and keeps every second point. The time axis follows
/// the WFSU sparsing factor and trigger position. When the instrument sparsed
/// the transfer, the header contains a warning comment.
String buildWaveformCsvFromRaw({
  required WaveformRawData raw,
  required String deviceName,
  required CursorState cursorState,
  int channelCount = 2,
}) {
  final bool fourChannels = channelCount >= 4;
  final channels = <(Uint8List?, double?, double?)>[
    (raw.ch1Raw, raw.vdivCh1, raw.voffsetCh1),
    (raw.ch2Raw, raw.vdivCh2, raw.voffsetCh2),
    (raw.ch3Raw, raw.vdivCh3, raw.voffsetCh3),
    (raw.ch4Raw, raw.vdivCh4, raw.voffsetCh4),
  ];
  var maxPoints = 0;
  for (final channel in channels) {
    final length = channel.$1?.length ?? 0;
    if (length > maxPoints) maxPoints = length;
  }
  final times = WaveformConverter.computeTimeAxis(
    maxPoints,
    raw.trdl,
    raw.timebase,
    raw.sampleRate,
    triggerPosition: raw.triggerPosition,
    sparsing: raw.sparsing,
  );
  final double t0 = times.isEmpty ? 0.0 : times.first;

  final csvBuffer = StringBuffer();
  csvBuffer.writeln('# SDS-Remote Waveform Data');
  csvBuffer.writeln('# Format Version: 3');
  csvBuffer.writeln('# Time axis: sample time (all transferred points)');
  csvBuffer.writeln('# Source: full transferred record');
  csvBuffer.writeln('# Saved: ${DateTime.now().toIso8601String()}');
  csvBuffer.writeln('# Device: $deviceName');
  csvBuffer.writeln('# Timebase: ${raw.timebase} s/div');
  csvBuffer.writeln('# Trigger Delay: ${raw.trdl} s');
  csvBuffer.writeln('# Trigger Position: ${raw.triggerPosition}');
  csvBuffer.writeln('# Sample Rate: ${raw.sampleRate} Sa/s');
  csvBuffer.writeln('# Transfer Sparsing: ${raw.sparsing}');
  csvBuffer.writeln('# Effective Sample Rate: ${raw.effectiveSampleRate} Sa/s');
  csvBuffer.writeln('# Transferred Points: $maxPoints');
  if (raw.sparsing > 1) {
    csvBuffer.writeln(
      '# WARNING: The scope sparsed the transfer 1:${raw.sparsing}. '
      'The CSV contains all $maxPoints transferred points; samples between '
      'them were not captured.',
    );
  }
  for (var channel = 0; channel < 4; channel++) {
    final vdiv = channels[channel].$2;
    final offset = channels[channel].$3;
    if (vdiv == null) continue;
    csvBuffer.writeln('# CH${channel + 1} V/div: $vdiv V');
    csvBuffer.writeln('# CH${channel + 1} Offset: ${offset ?? 0} V');
  }
  csvBuffer.writeln('# Cursors X Enabled: ${cursorState.cursorsXEnabled}');
  csvBuffer.writeln('# Cursors Y Enabled: ${cursorState.cursorsYEnabled}');
  csvBuffer.writeln('#');
  csvBuffer.writeln(
    fourChannels
        ? 'Time (s),CH1 (V),CH2 (V),CH3 (V),CH4 (V)'
        : 'Time (s),CH1 (V),CH2 (V)',
  );

  void addChannel(
    StringBuffer row,
    (Uint8List?, double?, double?) channel,
    int index,
  ) {
    final data = channel.$1;
    final vdiv = channel.$2;
    final offset = channel.$3;
    if (data == null ||
        vdiv == null ||
        offset == null ||
        index >= data.length) {
      row.write(',');
      return;
    }
    row
      ..write(',')
      ..write(
        WaveformConverter.toVoltage(
          data[index],
          vdiv,
          offset,
        ).toStringAsFixed(6),
      );
  }

  for (var index = 0; index < maxPoints; index++) {
    final time = times.isEmpty ? 0.0 : times[index] - t0;
    final row = StringBuffer(time.toStringAsFixed(9));
    addChannel(row, channels[0], index);
    addChannel(row, channels[1], index);
    if (fourChannels) {
      addChannel(row, channels[2], index);
      addChannel(row, channels[3], index);
    }
    csvBuffer.writeln(row);
  }
  return csvBuffer.toString();
}
