import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dartantic_ai/dartantic_ai.dart';

import '../ai/tools/audio/audio_analysis_context.dart';
import '../ai/tools/audio/audio_tools.dart';
import '../bode/bode_math.dart';
import '../bode/waveform_phase.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/vertical_scale.dart'
    show adcCodesPerDivision, adcFullScaleCodes;
import '../waveform/analysis/sweep_point_measurements.dart';
import '../waveform/waveform_acquisition.dart';
import '../waveform/waveform_converter.dart';
import '../waveform/waveform_models.dart';
import 'macro_measurement.dart';

/// Acquires one waveform from [instrument] and computes THD, SINAD and the
/// other sweep metrics for [channel].
///
/// This mirrors the per-point extras acquisition of the Bode plot; the
/// acquisition temporarily changes the trigger mode and restores it.
Future<SweepWaveformMetrics?> measureMacroWaveform({
  required Vxi11Instrument instrument,
  required int channel,
  required double expectedFundamentalHz,
}) async {
  if (channel < 1 ||
      channel > 4 ||
      !expectedFundamentalHz.isFinite ||
      expectedFundamentalHz <= 0) {
    return null;
  }
  final raw = await WaveformAcquisition('').acquire(
    ch1: channel == 1,
    ch2: channel == 2,
    ch3: channel == 3,
    ch4: channel == 4,
    instr: instrument,
    maxTransferPoints: 250000,
  );
  return measureSweepWaveformFromRaw(
    raw: raw,
    channel: channel,
    expectedFundamentalHz: expectedFundamentalHz,
  );
}

/// Acquires the output and reference channels in one acquisition and computes
/// the AC-RMS gain and phase between them.
///
/// The gain is `20*log10(output.acRms / reference.acRms)`, the same value the
/// Bode sweep reports. The phase uses the same sign convention as the Bode
/// sweep (positive = output leads). Both traces must be enabled before the
/// acquisition.
Future<MacroGainMetrics?> measureMacroGain({
  required Vxi11Instrument instrument,
  required int outputChannel,
  required int referenceChannel,
  required double expectedFundamentalHz,
}) async {
  if (outputChannel < 1 ||
      outputChannel > 4 ||
      referenceChannel < 1 ||
      referenceChannel > 4 ||
      outputChannel == referenceChannel ||
      !expectedFundamentalHz.isFinite ||
      expectedFundamentalHz <= 0) {
    return null;
  }
  final raw = await WaveformAcquisition('').acquire(
    ch1: outputChannel == 1 || referenceChannel == 1,
    ch2: outputChannel == 2 || referenceChannel == 2,
    ch3: outputChannel == 3 || referenceChannel == 3,
    ch4: outputChannel == 4 || referenceChannel == 4,
    instr: instrument,
    maxTransferPoints: 250000,
  );
  final output = measureSweepWaveformFromRaw(
    raw: raw,
    channel: outputChannel,
    expectedFundamentalHz: expectedFundamentalHz,
  );
  final reference = measureSweepWaveformFromRaw(
    raw: raw,
    channel: referenceChannel,
    expectedFundamentalHz: expectedFundamentalHz,
  );
  if (output == null || reference == null) return null;
  final gainDb = bodeGainDb(reference.acRms, output.acRms);
  final gainRatio = gainDb == null
      ? null
      : math.pow(10, gainDb / 20).toDouble();
  final phaseDeg = estimatePhaseFromRaw(
    raw: raw,
    frequencyHz: expectedFundamentalHz,
    vinChannel: referenceChannel,
    voutChannel: outputChannel,
  );
  return MacroGainMetrics(
    output: output,
    reference: reference,
    gainDb: gainDb,
    gainRatio: gainRatio,
    phaseDeg: phaseDeg,
  );
}

/// Opens a read-only audio analysis session bound to one fresh acquisition.
Future<MacroAudioAnalysisSession> measureMacroAudioAnalysis({
  required Vxi11Instrument instrument,
}) async => _MacroAudioAnalysisSession(instrument);

class _MacroAudioAnalysisSession implements MacroAudioAnalysisSession {
  _MacroAudioAnalysisSession(this._instrument);

  final Vxi11Instrument _instrument;
  AudioAnalysisContext? _context;
  Map<String, Tool<Map<String, dynamic>>>? _tools;

  static const Set<String> _channelKeys = <String>{
    'channel',
    'channelA',
    'channelB',
    'inputChannel',
    'outputChannel',
    'aggressorChannel',
    'victimChannel',
  };

  @override
  Future<Map<String, dynamic>> analyze(
    String tool,
    Map<String, dynamic> arguments,
  ) async {
    if (!macroAudioAnalysisToolNames.contains(tool)) {
      throw MacroMeasurementException('Unknown audio analysis tool "$tool".');
    }
    await _ensureSnapshot();
    final tools = _tools ??= <String, Tool<Map<String, dynamic>>>{
      for (final entry in createAudioTools(
        context: () => _context,
        agentName: 'MacroAudioAnalysis',
      ))
        entry.name: entry,
    };
    final target = tools[tool];
    if (target == null) {
      throw MacroMeasurementException(
        'Audio analysis tool "$tool" is not available.',
      );
    }
    final result = await target.onCall(_normalizeArguments(arguments));
    return result is Map<String, dynamic>
        ? result
        : Map<String, dynamic>.from(result as Map);
  }

  Future<void> _ensureSnapshot() async {
    if (_context != null) return;
    final raw = await WaveformAcquisition('').acquire(
      ch1: true,
      ch2: true,
      ch3: true,
      ch4: true,
      instr: _instrument,
      maxTransferPoints: 250000,
    );
    _context = buildMacroAudioAnalysisContext(raw);
  }

  Map<String, dynamic> _normalizeArguments(Map<String, dynamic> arguments) {
    final normalized = <String, dynamic>{};
    for (final entry in arguments.entries) {
      if (_channelKeys.contains(entry.key)) {
        normalized[entry.key] = _normalizeChannel(entry.value) ?? entry.value;
      } else {
        normalized[entry.key] = entry.value;
      }
    }
    return normalized;
  }

  static String? _normalizeChannel(Object? value) {
    if (value is num && value.isFinite && value == value.roundToDouble()) {
      final number = value.toInt();
      return number >= 1 && number <= 4 ? 'ch$number' : null;
    }
    if (value is! String) return null;
    final match = RegExp(
      r'^c(?:h)?([1-4])$',
      caseSensitive: false,
    ).firstMatch(value.trim());
    return match == null ? null : 'ch${match.group(1)}';
  }

  @override
  Future<void> close() async {
    _context = null;
    _tools = null;
  }
}

/// Builds the audio analysis snapshot from one raw acquisition.
AudioAnalysisContext buildMacroAudioAnalysisContext(WaveformRawData raw) {
  final channels = <String, AudioChannelData>{};
  for (final id in const <String>['ch1', 'ch2', 'ch3', 'ch4']) {
    final bytes = switch (id) {
      'ch1' => raw.ch1Raw,
      'ch2' => raw.ch2Raw,
      'ch3' => raw.ch3Raw,
      _ => raw.ch4Raw,
    };
    final vdiv = switch (id) {
      'ch1' => raw.vdivCh1,
      'ch2' => raw.vdivCh2,
      'ch3' => raw.vdivCh3,
      _ => raw.vdivCh4,
    };
    final voffset = switch (id) {
      'ch1' => raw.voffsetCh1,
      'ch2' => raw.voffsetCh2,
      'ch3' => raw.voffsetCh3,
      _ => raw.voffsetCh4,
    };
    if (bytes == null || bytes.isEmpty || vdiv == null || voffset == null) {
      continue;
    }
    final voltages = WaveformConverter.convertVoltages(bytes, vdiv, voffset);
    const leadingSamplesToSkip = 8;
    final start = voltages.length > leadingSamplesToSkip * 4
        ? leadingSamplesToSkip
        : 0;
    final count = voltages.length - start;
    if (count < 16) continue;
    final samples = Float64List(count);
    for (var index = 0; index < count; index++) {
      samples[index] = voltages[start + index];
    }
    channels[id] = AudioChannelData(
      label: id,
      samples: samples,
      sampleRateHz: raw.effectiveSampleRate,
      fullScaleVolts: adcFullScaleCodes * vdiv / adcCodesPerDivision,
      verticalScaleVoltsPerDiv: vdiv,
      verticalOffsetVolts: voffset,
      leadingSamplesRemoved: start,
    );
  }
  return AudioAnalysisContext(channels: channels, adcBits: 8);
}
