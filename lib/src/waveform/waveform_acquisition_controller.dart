import 'dart:typed_data';

import '../core/logger.dart';
import '../instrument/vertical_scale.dart';
import 'measurement_gate.dart';
import 'waveform_measurements.dart';
import 'waveform_models.dart';

/// Owns the acquisition state, the derived measurement maps, and the bounded
/// per-channel measurement history.
///
/// The acquisition orchestration (SCPI transfer, panel switching, live-screen
/// handover) stays in the home page; this controller holds the data those
/// steps produce and the measurement helpers derived from it.
class WaveformAcquisitionController {
  WaveformAcquisitionController({
    required this.isChannelEnabled,
    required this.channelCount,
  });

  /// Whether the given 1-based channel is enabled for display.
  final bool Function(int channel) isChannelEnabled;

  /// Number of analog channels of the connected instrument.
  final int Function() channelCount;

  /// Maximum number of previous acquisitions kept per channel.
  static const int measurementHistoryLimit = 4;

  bool isAcquiring = false;
  bool isAcquiringWaveform = false;
  Uint8List? screenshot;

  /// Whether the next explicit waveform acquisition transfers the complete
  /// acquisition memory (up to 14 Mpts) instead of the chart-sized excerpt.
  ///
  /// Background refreshes (AI commands, auto capture) always use the regular
  /// transfer so they stay fast.
  bool fullMemoryTransfer = false;

  /// Progress of a running full-memory transfer, in transferred bytes of all
  /// channels. [waveformTransferTotal] is zero outside a full-memory transfer.
  bool waveformTransferRunning = false;
  int waveformTransferDone = 0;
  int waveformTransferTotal = 0;

  /// Wall-clock start of the running full-memory transfer, used for the
  /// estimated remaining time.
  DateTime? waveformTransferStartedAt;

  /// Set by the Cancel button; polled by the acquisition between read chunks.
  bool waveformCancelRequested = false;

  /// Requests cancellation of the running full-memory transfer.
  void cancelWaveformTransfer() {
    if (!waveformTransferRunning) return;
    waveformCancelRequested = true;
  }

  /// Clears the progress state after a transfer finished or failed.
  void resetWaveformTransfer() {
    waveformTransferRunning = false;
    waveformTransferDone = 0;
    waveformTransferTotal = 0;
    waveformTransferStartedAt = null;
    waveformCancelRequested = false;
  }

  /// Time the current [screenshot] was captured, shown in the PDF report.
  DateTime? screenshotCapturedAt;

  WaveformData? ch1;
  WaveformData? ch2;
  WaveformData? ch3;
  WaveformData? ch4;

  /// Raw samples of the last acquisition, retained for the spectrum analysis
  /// and the PDF report. Invalidated by a new acquisition.
  WaveformRawData? lastRawData;

  /// Time-domain measurements of the last acquisition, computed from the raw
  /// samples before the display decimation.
  WaveformMeasurements? measurementsCh1;
  WaveformMeasurements? measurementsCh2;
  WaveformMeasurements? measurementsCh3;
  WaveformMeasurements? measurementsCh4;

  /// Bounded history of the previous acquisitions per channel, newest first.
  ///
  /// The live acquisition is not part of these lists; it is shown as
  /// `current` in the measurement panel. Every new acquisition shifts the
  /// previous current measurement to index 0 and drops the oldest entry once
  /// [measurementHistoryLimit] is reached.
  final List<WaveformMeasurements> historyCh1 = [];
  final List<WaveformMeasurements> historyCh2 = [];
  final List<WaveformMeasurements> historyCh3 = [];
  final List<WaveformMeasurements> historyCh4 = [];

  /// Incremented after every successful acquisition so the AI acquisition
  /// tool can distinguish success from a handled failure.
  int acquisitionGeneration = 0;

  /// All acquired measurements, regardless of the display channel toggles.
  Map<String, WaveformMeasurements> get acquiredMeasurements => {
    'ch1': ?measurementsCh1,
    'ch2': ?measurementsCh2,
    'ch3': ?measurementsCh3,
    'ch4': ?measurementsCh4,
  };

  /// Measurements of the channels currently enabled for display.
  Map<String, WaveformMeasurements> currentMeasurements() {
    final measurements = <String, WaveformMeasurements>{};
    void add(String channel, bool enabled, WaveformMeasurements? value) {
      if (enabled && value != null) measurements[channel] = value;
    }

    add('ch1', isChannelEnabled(1), measurementsCh1);
    add('ch2', isChannelEnabled(2), measurementsCh2);
    add('ch3', channelCount() >= 4 && isChannelEnabled(3), measurementsCh3);
    add('ch4', channelCount() >= 4 && isChannelEnabled(4), measurementsCh4);
    return measurements;
  }

  /// Enabled live channels that can serve as a reference.
  Map<String, WaveformData> enabledLiveChannels() {
    final channels = <String, WaveformData>{};
    void add(String channel, bool enabled, WaveformData? data) {
      if (enabled && data != null && data.points.isNotEmpty) {
        channels[channel] = data;
      }
    }

    add('ch1', isChannelEnabled(1), ch1);
    add('ch2', isChannelEnabled(2), ch2);
    add('ch3', channelCount() >= 4 && isChannelEnabled(3), ch3);
    add('ch4', channelCount() >= 4 && isChannelEnabled(4), ch4);
    return channels;
  }

  bool get hasCurrentWaveform => enabledLiveChannels().isNotEmpty;

  /// Measures every acquired raw channel before display decimation.
  ///
  /// Channels that were not acquired, or whose vertical settings are
  /// missing, yield `null`.
  (
    WaveformMeasurements?,
    WaveformMeasurements?,
    WaveformMeasurements?,
    WaveformMeasurements?,
  )
  measureRawChannels(
    WaveformRawData raw, {
    MeasurementGate gate = const MeasurementGate(),
  }) => measureRawChannelsOf(raw, gate: gate);

  /// Writes the latest waveform measurements to the debug log.
  void logWaveformMeasurements() {
    for (final measurement in [
      measurementsCh1,
      measurementsCh2,
      measurementsCh3,
      measurementsCh4,
    ]) {
      if (measurement == null) continue;
      AppLogger().debug(
        'Measurements ${measurement.channel}: '
        'Vpp=${measurement.vPp}, '
        'frequency=${measurement.frequencyHz}, '
        'duty=${measurement.dutyPercent}, '
        'samples=${measurement.sampleCount}, '
        'notes=${measurement.notes}',
      );
    }
  }

  /// The live acquisition measurements as a tuple.
  ///
  /// The orchestrator reads it before it clears the previous capture so the
  /// completed acquisition can be archived with [recordMeasurementHistory].
  (
    WaveformMeasurements?,
    WaveformMeasurements?,
    WaveformMeasurements?,
    WaveformMeasurements?,
  )
  get currentMeasurementRecord =>
      (measurementsCh1, measurementsCh2, measurementsCh3, measurementsCh4);

  /// Pushes the previous acquisition measurements into the bounded per-channel
  /// history.
  ///
  /// Entries are inserted newest first; once [measurementHistoryLimit] is
  /// reached the oldest entry is dropped and the remaining entries shift.
  void recordMeasurementHistory(
    (
      WaveformMeasurements?,
      WaveformMeasurements?,
      WaveformMeasurements?,
      WaveformMeasurements?,
    )
    measurements,
  ) {
    void add(List<WaveformMeasurements> history, WaveformMeasurements? value) {
      if (value == null) return;
      history.insert(0, value);
      if (history.length > measurementHistoryLimit) {
        history.removeLast();
      }
    }

    add(historyCh1, measurements.$1);
    add(historyCh2, measurements.$2);
    add(historyCh3, measurements.$3);
    add(historyCh4, measurements.$4);
  }

  /// Serializes one channel's measurements for the Waveform AI summary.
  ///
  /// [adcRange] reports how much of the 8-bit ADC range the capture uses. The
  /// agents use it to decide whether a waveform-shape conclusion is reliable
  /// before the vertical scale has been fitted.
  Map<String, dynamic> measurementSummaryForAi(
    WaveformMeasurements measurement,
    DeviceParams? params, {
    double? verticalScaleVoltsPerDiv,
    double? offsetVolts,
  }) {
    final vdiv =
        verticalScaleVoltsPerDiv ??
        measurement.verticalScaleVoltsPerDiv ??
        params?.vdivFor(measurement.channel);
    final offset =
        offsetVolts ??
        measurement.offsetVolts ??
        params?.voffsetFor(measurement.channel);
    final vpp = measurement.vPp;
    final adcRange = vdiv != null && vdiv > 0 && vpp != null && vpp.isFinite
        ? assessAdcRange(vpp: vpp, vdiv: vdiv).toMap()
        : null;
    return {
      'verticalScaleVoltsPerDiv': vdiv,
      'offsetVolts': offset,
      'vMaxVolts': measurement.vMax,
      'vMinVolts': measurement.vMin,
      'vppVolts': measurement.vPp,
      'meanVolts': measurement.vMean,
      'rmsVolts': measurement.vRms,
      'topVolts': measurement.vTop,
      'baseVolts': measurement.vBase,
      'frequencyHz': measurement.frequencyHz,
      'periodSeconds': measurement.periodSeconds,
      'dutyPercent': measurement.dutyPercent,
      'pulseWidthSeconds': measurement.pulseWidthSeconds,
      'riseTimeSeconds': measurement.riseTimeSeconds,
      'fallTimeSeconds': measurement.fallTimeSeconds,
      'overshootPercent': measurement.overshootPercent,
      'undershootPercent': measurement.undershootPercent,
      'risingEdgeCount': measurement.risingEdgeCount,
      'fallingEdgeCount': measurement.fallingEdgeCount,
      'sampleCount': measurement.sampleCount,
      'sampleIntervalSeconds': measurement.sampleIntervalSeconds,
      'notes': measurement.notes,
      'adcRange': ?adcRange,
    };
  }

  /// Statistics over the stored measurement history.
  ///
  /// Channels without a stored acquisition are omitted. A single entry is
  /// enough for the `mean`, `min` and `max` views; its standard deviation is
  /// `null`.
  Map<String, WaveformChannelStatistics> measurementStatistics() {
    final statistics = <String, WaveformChannelStatistics>{};
    void add(String channel, List<WaveformMeasurements> history) {
      if (history.isNotEmpty) {
        statistics[channel] = measureChannelStatistics(history);
      }
    }

    add('ch1', historyCh1);
    add('ch2', historyCh2);
    add('ch3', historyCh3);
    add('ch4', historyCh4);
    return statistics;
  }

  /// Stored previous acquisitions per channel, newest first.
  Map<String, List<WaveformMeasurements>> get measurementHistory => {
    'ch1': historyCh1,
    'ch2': historyCh2,
    'ch3': historyCh3,
    'ch4': historyCh4,
  };

  /// Serializes the stored per-channel measurement history for the
  /// `read_waveform_history` tool.
  ///
  /// The waveform measurement panel reads the same lists, so clearing the
  /// history there also clears it for the AI. Entries are ordered newest
  /// first; `entryNumber` 1 is the most recent previous acquisition.
  /// Channels without stored measurements are omitted.
  Map<String, List<Map<String, dynamic>>> measurementHistoryForAi() {
    final history = <String, List<Map<String, dynamic>>>{};
    for (final entry in measurementHistory.entries) {
      if (entry.value.isEmpty) continue;
      final entries = <Map<String, dynamic>>[];
      for (var index = 0; index < entry.value.length; index++) {
        final measurement = entry.value[index];
        entries.add(<String, dynamic>{
          'entryNumber': index + 1,
          // The stored entry carries the settings it was captured with; never
          // fall back to the current device settings for a history entry.
          ...measurementSummaryForAi(
            measurement,
            null,
            verticalScaleVoltsPerDiv: measurement.verticalScaleVoltsPerDiv,
            offsetVolts: measurement.offsetVolts,
          ),
        });
      }
      history[entry.key] = entries;
    }
    return history;
  }

  /// Clears the per-channel measurement history.
  void clearHistory() {
    historyCh1.clear();
    historyCh2.clear();
    historyCh3.clear();
    historyCh4.clear();
  }
}

/// Measures all acquired channels of [raw] without display decimation.
///
/// This is the top-level form of [WaveformAcquisitionController.measureRawChannels],
/// so a full-memory acquisition can run it with `Isolate.run`: the arguments
/// and the [WaveformMeasurements] results are plain values that can be sent
/// between isolates. A 14 Mpts record would otherwise block the UI for about
/// two seconds after the transfer.
(
  WaveformMeasurements?,
  WaveformMeasurements?,
  WaveformMeasurements?,
  WaveformMeasurements?,
)
measureRawChannelsOf(
  WaveformRawData raw, {
  MeasurementGate gate = const MeasurementGate(),
}) {
  /// Effective interval between the transferred samples of a channel.
  ///
  /// With WFSU sparsing the record contains only every `sparsing`-th
  /// acquisition sample, so the spacing is `sparsing / sampleRate`. This
  /// mirrors `WaveformConverter.computeTimeAxis` and avoids stretching a
  /// short sparsed record over the 14-division display window, which would
  /// scale every measured frequency down by the sparsing factor.
  double? sampleIntervalFor(int rawLength) {
    if (rawLength < 2) return null;
    return raw.effectiveSampleRate > 0 ? 1 / raw.effectiveSampleRate : null;
  }

  WaveformMeasurements? measure(
    String channel,
    Uint8List? data,
    double? vdiv,
    double? voffset,
  ) {
    if (data == null || vdiv == null || voffset == null || data.isEmpty) {
      return null;
    }
    return measureRawChannel(
      channel: channel,
      rawData: data,
      vdiv: vdiv,
      voffset: voffset,
      sampleRate: raw.effectiveSampleRate,
      sampleIntervalSeconds: sampleIntervalFor(data.length),
      gate: gate,
    );
  }

  return (
    measure('ch1', raw.ch1Raw, raw.vdivCh1, raw.voffsetCh1),
    measure('ch2', raw.ch2Raw, raw.vdivCh2, raw.voffsetCh2),
    measure('ch3', raw.ch3Raw, raw.vdivCh3, raw.voffsetCh3),
    measure('ch4', raw.ch4Raw, raw.vdivCh4, raw.voffsetCh4),
  );
}

/// Argument for [measureRawChannelsForIsolate].
///
/// All fields are plain values, so the request can be sent to a background
/// isolate. The measurement must not be started with a closure created in an
/// instance method that also declares the transfer-progress callback: Dart
/// then shares one closure context between both closures, and the progress
/// callback pulls the home page (and its Timers) into the isolate message.
class RawMeasurementRequest {
  const RawMeasurementRequest({required this.raw, required this.gate});

  final WaveformRawData raw;
  final MeasurementGate gate;
}

/// Top-level isolate entry point for the full-memory measurement.
///
/// Use with `compute(measureRawChannelsForIsolate, request)` from the
/// orchestrator. A top-level callback plus a sendable argument avoids sending
/// any closure context from the UI layer; `Isolate.run` with a closure next to
/// the progress callback fails with "Illegal argument in isolate message:
/// object is unsendable - _Timer".
(
  WaveformMeasurements?,
  WaveformMeasurements?,
  WaveformMeasurements?,
  WaveformMeasurements?,
)
measureRawChannelsForIsolate(RawMeasurementRequest request) =>
    measureRawChannelsOf(request.raw, gate: request.gate);
