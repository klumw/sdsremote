/// Shared data model for the audio analysis tools.
///
/// The tools are deterministic: the caller supplies an immutable snapshot of
/// the current acquisition and the tools compute from it. No file or device
/// I/O happens in this folder.
library;

import 'dart:typed_data';

import '../../cancellation.dart';

/// One acquired channel, already converted to volts.
///
/// [samples] contain the complete usable record in volts. The caller removes
/// the known leading acquisition artifact before constructing the channel;
/// [leadingSamplesRemoved] documents how many samples were dropped.
class AudioChannelData {
  const AudioChannelData({
    required this.label,
    required this.samples,
    required this.sampleRateHz,
    required this.fullScaleVolts,
    this.verticalScaleVoltsPerDiv,
    this.verticalOffsetVolts,
    this.leadingSamplesRemoved = 0,
  });

  /// Channel label, e.g. `ch1`.
  final String label;

  /// Uniformly sampled voltage values.
  final Float64List samples;

  /// Effective sample rate of [samples] in samples per second.
  final double sampleRateHz;

  /// Peak full scale of the acquisition in volts.
  ///
  /// This is the reference for dBFS values. It is derived from the vertical
  /// scale by the provider, not guessed by the tools.
  final double fullScaleVolts;

  /// Vertical scale in volts per division, when known.
  final double? verticalScaleVoltsPerDiv;

  /// Vertical offset in volts, when known.
  final double? verticalOffsetVolts;

  /// Number of leading acquisition samples removed by the provider.
  final int leadingSamplesRemoved;

  int get sampleCount => samples.length;

  double get durationSeconds =>
      sampleRateHz > 0 ? samples.length / sampleRateHz : 0;

  double get sampleIntervalSeconds => sampleRateHz > 0 ? 1 / sampleRateHz : 0;

  bool get isUsable =>
      samples.length >= 16 && sampleRateHz > 0 && fullScaleVolts > 0;
}

/// Measurement method of a Bode sweep requested by the audio tools.
enum AudioSweepMode { frequency, amplitude }

/// Spacing of the measurement points in a sweep.
enum AudioSweepSpacing { linear, logarithmic }

/// One point of a Bode frequency or amplitude sweep.
class AudioSweepPoint {
  const AudioSweepPoint({
    required this.frequencyHz,
    this.amplitudeVpp,
    this.gainDb,
    this.phaseDeg,
    this.vinRms,
    this.voutRms,
    this.vinVpp,
    this.voutVpp,
    this.thdPercent,
    this.measurements = const <String, double?>{},
    this.valid = true,
    this.note,
  });

  final double frequencyHz;

  /// Generator amplitude setpoint in Vpp; set for amplitude-sweep points.
  final double? amplitudeVpp;

  final double? gainDb;
  final double? phaseDeg;
  final double? vinRms;
  final double? voutRms;
  final double? vinVpp;
  final double? voutVpp;

  /// Output THD in percent, when the sweep requested it.
  final double? thdPercent;

  /// All additional values measured at this point.
  ///
  /// Keys are the stable measurement identifiers such as `thdPercent`,
  /// `thdPlusNoisePercent`, `snrDb`, `sinadDb`, `vinVpp` or `voutVrms`.
  final Map<String, double?> measurements;

  final bool valid;
  final String? note;
}

/// Result of a Bode frequency or amplitude sweep.
class AudioSweepData {
  const AudioSweepData({
    required this.points,
    this.mode = AudioSweepMode.frequency,
    this.source = 'bode_sweep',
    this.configSummary,
    this.frequencyAnalysis = false,
  });

  final List<AudioSweepPoint> points;

  /// Which measurement the points belong to.
  final AudioSweepMode mode;

  final String source;
  final String? configSummary;

  /// Whether the host measured the points in frequency-analysis mode.
  ///
  /// THD, THD+N, SNR and SINAD force this mode; a gain-only sweep normally
  /// uses the time domain.
  final bool frequencyAnalysis;
}

/// Parameters for requesting a new sweep from the host application.
///
/// A frequency sweep steps [startFrequencyHz]…[stopFrequencyHz] at the
/// configured generator amplitude. An amplitude sweep keeps
/// [sweepFrequencyHz] fixed and steps the generator
/// [startAmplitudeVpp]…[stopAmplitudeVpp].
class AudioSweepRequest {
  const AudioSweepRequest({
    this.mode = AudioSweepMode.frequency,
    this.startFrequencyHz = 20,
    this.stopFrequencyHz = 20000,
    this.pointCount = 20,
    this.sweepFrequencyHz = 1000,
    this.spacing = AudioSweepSpacing.logarithmic,
    this.amplitudeSpacing = AudioSweepSpacing.linear,
    this.startAmplitudeVpp = 1,
    this.stopAmplitudeVpp = 10,
    this.measurePhase = false,
    this.measureThd = false,
    this.measurements = const <String>{},
    this.useCurrentGeneratorSettings = false,
    this.waveform = 'sine',
    this.amplitudeVpp,
    this.offsetV,
    this.generatorChannel = 1,
    this.cancelToken,
  });

  /// Measurement method: frequency or amplitude sweep.
  final AudioSweepMode mode;

  final double startFrequencyHz;
  final double stopFrequencyHz;

  /// Fixed generator frequency used by an amplitude sweep.
  final double sweepFrequencyHz;

  final int pointCount;

  /// Spacing of the frequency points.
  final AudioSweepSpacing spacing;

  /// Spacing of the amplitude points.
  final AudioSweepSpacing amplitudeSpacing;

  /// First generator amplitude of an amplitude sweep, in Vpp.
  final double startAmplitudeVpp;

  /// Last generator amplitude of an amplitude sweep, in Vpp.
  final double stopAmplitudeVpp;

  final bool measurePhase;

  /// Whether THD is measured at every sweep point.
  final bool measureThd;

  /// Additional predefined values measured at every sweep point.
  ///
  /// Entries use the keys of the host sweep metric catalog, for example
  /// `thdPercent`, `thdPlusNoisePercent`, `snrDb`, `sinadDb`, `voutVpp`,
  /// `voutVrms`, `voutDcV`, `crestFactor` or `fundamentalHz`.
  final Set<String> measurements;

  /// Whether the current generator waveform, amplitude and offset stay.
  ///
  /// Applies to a frequency sweep only; an amplitude sweep always configures
  /// the generator with the requested waveform, offset and amplitude range.
  final bool useCurrentGeneratorSettings;

  /// Generator waveform when the current settings are not kept.
  final String waveform;

  /// Generator amplitude when the current settings are not kept.
  final double? amplitudeVpp;

  /// Generator offset when the current settings are not kept.
  final double? offsetV;

  final int generatorChannel;

  /// Cancels a running sweep immediately when the chat request is cancelled.
  final CancellationToken? cancelToken;
}

/// Reports why a Bode/frequency sweep could not run or complete.
///
/// The host provider throws this exception instead of returning null so the
/// audio tools can pass the concrete cause, such as a disabled output channel
/// or a disconnected generator, to the agent and the user.
class AudioSweepException implements Exception {
  const AudioSweepException(
    this.message, {
    this.code = 'SWEEP_FAILED',
    this.hint,
  });

  /// User-facing explanation of the failure.
  final String message;

  /// Stable machine-readable error code.
  final String code;

  /// Optional next step that resolves the failure.
  final String? hint;

  @override
  String toString() => message;
}

/// Snapshot of the current acquisition for the audio tools.
class AudioAnalysisContext {
  const AudioAnalysisContext({
    required this.channels,
    this.deviceName,
    this.capturedAt,
    this.adcBits = 8,
  });

  /// Channels keyed by `ch1` … `ch4`.
  final Map<String, AudioChannelData> channels;

  final String? deviceName;
  final DateTime? capturedAt;
  final int adcBits;

  List<String> get availableChannels => [
    for (final id in const ['ch1', 'ch2', 'ch3', 'ch4'])
      if (channels[id]?.isUsable == true) id,
  ];

  /// Returns [id], or the first usable channel when [id] is null/empty.
  AudioChannelData? channel(String? id) {
    final requested = id?.trim().toLowerCase();
    if (requested == null || requested.isEmpty) {
      for (final candidate in const ['ch1', 'ch2', 'ch3', 'ch4']) {
        final data = channels[candidate];
        if (data != null && data.isUsable) return data;
      }
      return null;
    }
    final data = channels[requested];
    return data != null && data.isUsable ? data : null;
  }
}

/// Supplies the current acquisition to the audio tools.
typedef AudioAnalysisContextProvider = AudioAnalysisContext? Function();

/// Runs a Bode/frequency sweep and returns its points.
///
/// The host application implements this with the existing Bode service. The
/// provider is optional; sweep-only tools return a structured error when it is
/// not registered. When a sweep cannot start or does not complete, the
/// provider throws an [AudioSweepException] with the concrete cause.
typedef AudioSweepProvider =
    Future<AudioSweepData?> Function(AudioSweepRequest request);

/// One level measurement of a host-managed frequency series.
class AudioFrequencySeriesPoint {
  const AudioFrequencySeriesPoint({
    required this.frequencyHz,
    this.value,
    this.unit = 'Vpp',
    this.valid = true,
    this.note,
  });

  final double frequencyHz;
  final double? value;
  final String unit;
  final bool valid;
  final String? note;
}

/// Result of a host-managed frequency series.
class AudioFrequencySeriesData {
  const AudioFrequencySeriesData({
    required this.points,
    this.quantity = 'vpp',
    this.source = 'frequency_series',
    this.configSummary,
  });

  final List<AudioFrequencySeriesPoint> points;
  final String quantity;
  final String source;
  final String? configSummary;
}

/// Parameters for a host-managed level measurement at explicit frequencies.
class AudioFrequencySeriesRequest {
  const AudioFrequencySeriesRequest({
    required this.frequenciesHz,
    required this.channel,
    required this.quantity,
    this.amplitudeVpp,
    this.waveform = 'sine',
    this.useCurrentSettings = false,
    this.generatorChannel = 1,
    this.settlingMs = 1000,
    this.cancelToken,
  });

  final List<double> frequenciesHz;

  /// Scope channel label, for example `ch1`.
  final String channel;

  /// `vpp` or `vrms`.
  final String quantity;

  /// Generator amplitude when [useCurrentSettings] is false.
  final double? amplitudeVpp;

  /// Generator waveform when [useCurrentSettings] is false.
  final String waveform;

  /// Whether the current generator waveform, amplitude and offset stay.
  final bool useCurrentSettings;

  final int generatorChannel;
  final int settlingMs;
  final CancellationToken? cancelToken;
}

/// Reports why a host-managed frequency series could not run.
class AudioFrequencySeriesException implements Exception {
  const AudioFrequencySeriesException(
    this.message, {
    this.code = 'SERIES_FAILED',
    this.hint,
  });

  final String message;
  final String code;
  final String? hint;

  @override
  String toString() => message;
}

/// Runs a host-managed frequency series and returns the measured levels.
typedef AudioFrequencySeriesProvider =
    Future<AudioFrequencySeriesData?> Function(
      AudioFrequencySeriesRequest request,
    );
