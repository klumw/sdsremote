import 'dart:async';

import 'package:flutter/foundation.dart' show compute;

import '../core/logger.dart';
import '../digital/digital_acquisition.dart';
import '../digital/digital_acquisition_controller.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/scpi_parser.dart';
import '../spectrum/spectrum_controller.dart';
import 'reference_waveform_controller.dart';
import 'measurement_gate.dart';
import 'waveform_acquisition.dart';
import 'waveform_acquisition_controller.dart';
import 'waveform_models.dart';
import 'waveform_processing.dart';

/// Drives the screenshot and waveform acquisition flows.
///
/// The orchestrator owns the sequencing (panel switching, live-screen
/// handover, SCPI transfer, result application); the home page supplies the
/// instrument access, the state setters, and the controllers that hold the
/// resulting data.
class AcquisitionOrchestrator {
  AcquisitionOrchestrator({
    required this.acquisition,
    required this.spectrum,
    required this.reference,
    required this.digital,
    required this.getInstrument,
    required this.closeInstrument,
    required this.host,
    required this.channelCount,
    required this.isChannelEnabled,
    required this.measurementGate,
    required this.isTimelapseRunning,
    required this.isDataLoggerPanelActive,
    required this.isMounted,
    required this.resetPanels,
    required this.stopDataLogger,
    required this.stopBode,
    required this.stopAutoCapture,
    required this.stopLive,
    required this.refreshLive,
    required this.setOnline,
    required this.setDeviceParams,
    required this.setWaveformAcquired,
    required this.setDigitalAcquired,
    required this.setDigitalSupported,
    required this.setTriggerSourceChannel,
    required this.isSpectrumView,
    required this.hasEnoughSpectrumData,
    required this.resetViewMode,
    required this.resetZoom,
    required this.recomputeReferenceAnalysis,
    required this.clearMathResults,
    required this.recomputeMathTraces,
    required this.showError,
    required this.notify,
  });

  final WaveformAcquisitionController acquisition;
  final SpectrumController spectrum;
  final ReferenceWaveformController reference;
  final DigitalAcquisitionController digital;

  final Future<Vxi11Instrument?> Function() getInstrument;
  final void Function() closeInstrument;
  final String Function() host;
  final int Function() channelCount;
  final bool Function(int channel) isChannelEnabled;
  final MeasurementGate Function() measurementGate;
  final bool Function() isTimelapseRunning;
  final bool Function() isDataLoggerPanelActive;
  final bool Function() isMounted;

  final void Function() resetPanels;
  final void Function() stopDataLogger;
  final void Function() stopBode;
  final void Function() stopAutoCapture;
  final void Function() stopLive;
  final Future<void> Function() refreshLive;

  final void Function(bool online) setOnline;
  final void Function(DeviceParams? params) setDeviceParams;
  final void Function(bool acquired) setWaveformAcquired;
  final void Function(bool acquired) setDigitalAcquired;
  final void Function(bool supported) setDigitalSupported;
  final void Function(String? channel) setTriggerSourceChannel;
  final bool Function() isSpectrumView;
  final bool Function() hasEnoughSpectrumData;
  final void Function() resetViewMode;
  final void Function() resetZoom;

  final void Function() recomputeReferenceAnalysis;
  final void Function() clearMathResults;
  final void Function() recomputeMathTraces;
  final void Function(String message) showError;
  final void Function() notify;

  Future<void> acquireScreenshot({bool keepPanels = false}) async {
    if (acquisition.isAcquiring ||
        acquisition.isAcquiringWaveform ||
        digital.isAcquiringDigital ||
        isTimelapseRunning()) {
      return;
    }

    // Stop the Data Logger immediately when switching away from it
    if (!keepPanels && isDataLoggerPanelActive()) {
      stopDataLogger();
      stopBode();
    }

    acquisition.isAcquiring = true;
    if (!keepPanels) resetPanels();
    notify();

    try {
      final instr = await getInstrument();
      if (instr == null) return;

      setOnline(true);
      notify();
      final data = await instr.getScreenshot();

      final processedData = await compute(processScreenshot, data);

      if (isMounted()) {
        acquisition.screenshot = processedData;
        acquisition.screenshotCapturedAt = DateTime.now();
        acquisition.ch1 = null;
        acquisition.ch2 = null;
        acquisition.ch3 = null;
        acquisition.ch4 = null;
        acquisition.measurementsCh1 = null;
        acquisition.measurementsCh2 = null;
        acquisition.measurementsCh3 = null;
        acquisition.measurementsCh4 = null;
        acquisition.historyCh1.clear();
        acquisition.historyCh2.clear();
        acquisition.historyCh3.clear();
        acquisition.historyCh4.clear();
        reference.clearAnalysis();
        clearMathResults();
        setDeviceParams(null);
        setOnline(true);
        setWaveformAcquired(false);
        setDigitalAcquired(false);
        notify();
        // Opening the Control Panel is the moment the Live toggle matters;
        // probe right away instead of waiting for the next ping tick, and
        // restore the live screen when it was active before.
        if (!keepPanels) {
          unawaited(refreshLive());
        }
      }
    } catch (e) {
      if (isMounted()) {
        AppLogger().error('Acquire display error: $e');
        // If it's a connection error, close the instrument so we retry next time
        closeInstrument();
      }
      setOnline(false);
      notify();
      stopLive();
    } finally {
      if (isMounted()) {
        acquisition.isAcquiring = false;
        notify();
      }
    }
  }

  /// Acquires a new waveform and updates the analysis view.
  ///
  /// [keepPanels] keeps the currently open panel (for example the main AI
  /// chat) instead of switching to the waveform view. Background refreshes
  /// triggered by an AI scope command use it so the acquisition never
  /// navigates the user away from the conversation.
  ///
  /// [fullMemory] overrides the user preference for the transfer mode. By
  /// default, explicit acquisitions honour the "full memory" switch while
  /// background refreshes always use the regular chart-sized transfer.
  Future<void> acquireWaveform({
    bool keepPanels = false,
    bool? fullMemory,
  }) async {
    if (isTimelapseRunning() || digital.isAcquiringDigital) return;
    // Stop the Data Logger immediately when switching away from it
    stopDataLogger();
    stopBode();
    stopAutoCapture();
    stopLive();

    final bool useFullMemory =
        fullMemory ?? (acquisition.fullMemoryTransfer && !keepPanels);
    acquisition.isAcquiringWaveform = true;
    if (useFullMemory) {
      acquisition.waveformTransferRunning = true;
      acquisition.waveformTransferDone = 0;
      acquisition.waveformTransferTotal = 0;
      acquisition.waveformTransferStartedAt = DateTime.now();
      acquisition.waveformCancelRequested = false;
    }
    if (!keepPanels) resetPanels();
    // Archive the previous live measurements before clearing them so the
    // per-channel history reflects completed acquisitions only. A failed
    // acquisition leaves the history unchanged.
    final previousMeasurements = acquisition.currentMeasurementRecord;
    // Clear the previous capture immediately: while the new acquisition is
    // in flight the chart and measurement cards must not keep showing the
    // old trace. The device parameters stay so the grid and axes remain.
    acquisition.ch1 = null;
    acquisition.ch2 = null;
    acquisition.ch3 = null;
    acquisition.ch4 = null;
    acquisition.measurementsCh1 = null;
    acquisition.measurementsCh2 = null;
    acquisition.measurementsCh3 = null;
    acquisition.measurementsCh4 = null;
    acquisition.lastRawData = null;
    spectrum.clearResultSilently();
    reference.clearAnalysis();
    clearMathResults();
    notify();

    try {
      final instr = await getInstrument();
      final bool fourChannel = channelCount() >= 4;
      // Coarse progress updates for the transfer bar. USB reports very small
      // chunks, so throttle the UI notifications instead of rebuilding the
      // page for every 8 KB.
      var lastProgressNotify = DateTime.fromMillisecondsSinceEpoch(0);
      void handleTransferProgress(int done, int total) {
        acquisition.waveformTransferDone = done;
        acquisition.waveformTransferTotal = total;
        final now = DateTime.now();
        if (done >= total ||
            now.difference(lastProgressNotify) >=
                const Duration(milliseconds: 100)) {
          lastProgressNotify = now;
          if (isMounted()) notify();
        }
      }

      final raw = await WaveformAcquisition(host()).acquire(
        ch1: isChannelEnabled(1),
        ch2: isChannelEnabled(2),
        ch3: fourChannel && isChannelEnabled(3),
        ch4: fourChannel && isChannelEnabled(4),
        instr: instr,
        fullMemory: useFullMemory,
        onProgress: useFullMemory ? handleTransferProgress : null,
        isCancelled: useFullMemory
            ? () => acquisition.waveformCancelRequested
            : null,
      );

      String? triggerSourceChannel;
      var triggerSourceQueried = false;
      try {
        final triggerResponse = await instr?.queryString('TRSE?');
        if (triggerResponse != null) {
          triggerSourceChannel = ScpiParser.parseTriggerSourceChannel(
            triggerResponse,
          );
          triggerSourceQueried = true;
        }
      } catch (e) {
        AppLogger().warning('Failed to query trigger source: $e');
      }

      // Run conversion on the main thread instead of via compute() because
      // Dart's isolate serialization does not support record types
      // ((double, double) pairs) — they get silently truncated to ~726 points
      // instead of the full 1201 points sent by the scope (WFSU NP=1201).
      // A full-memory record is decimated to a bounded number of display
      // points so the painter and this conversion stay fast.
      final result = convertRawData(
        raw,
        maxDisplayPoints: useFullMemory ? _fullMemoryDisplayPoints : 0,
      );
      // Measure the raw samples before the display decimation so rise/fall
      // times and overshoot keep the full acquisition resolution. A full
      // memory record is measured in a background isolate: the plain values
      // of WaveformRawData and WaveformMeasurements are sendable, and the
      // 14 Mpts scan would otherwise freeze the UI for about two seconds.
      // Use compute() with a top-level callback and a request object instead
      // of Isolate.run(): a closure here would share its context with the
      // local progress callback, which captures the home page (and its
      // Timers) and is therefore not sendable.
      final gate = measurementGate();
      final measurements = useFullMemory
          ? await compute(
              measureRawChannelsForIsolate,
              RawMeasurementRequest(raw: raw, gate: gate),
            )
          : acquisition.measureRawChannels(raw, gate: gate);

      acquisition.ch1 = result.$1;
      acquisition.ch2 = result.$2;
      acquisition.ch3 = result.$3;
      acquisition.ch4 = result.$4;
      acquisition.measurementsCh1 = measurements.$1;
      acquisition.measurementsCh2 = measurements.$2;
      acquisition.measurementsCh3 = measurements.$3;
      acquisition.measurementsCh4 = measurements.$4;
      acquisition.recordMeasurementHistory(previousMeasurements);
      setDeviceParams(result.$5);
      if (triggerSourceQueried) {
        setTriggerSourceChannel(triggerSourceChannel);
      }
      acquisition.screenshot = null;
      acquisition.screenshotCapturedAt = null;
      setOnline(true);
      setWaveformAcquired(true);
      setDigitalAcquired(false);
      acquisition.lastRawData = raw;
      // Invalidate an in-flight spectrum computation from the previous
      // acquisition so it cannot publish stale FFT values.
      spectrum.invalidateSilently();
      if (isSpectrumView() && !hasEnoughSpectrumData()) {
        resetViewMode();
      }
      acquisition.acquisitionGeneration++;
      // Reset zoom state on every new acquisition so the user sees the full
      // waveform (14 divisions) instead of a zoomed-in view from a previous
      // interaction that showed only ~4 waves.
      resetZoom();
      notify();

      acquisition.logWaveformMeasurements();
      recomputeReferenceAnalysis();
      recomputeMathTraces();
      if (isSpectrumView()) {
        unawaited(spectrum.recompute());
      }
    } on WaveformAcquisitionCancelled {
      AppLogger().warning('Full-memory waveform acquisition cancelled');
    } catch (e) {
      AppLogger().error('Acquire waveform error: $e');
      final reason = e is AcquisitionException ? e.reason : e.toString();
      AppLogger().error('Popup: Waveform error: $reason');
      showError('Waveform error: $reason');
    } finally {
      if (isMounted()) {
        acquisition.isAcquiringWaveform = false;
        acquisition.resetWaveformTransfer();
        notify();
      }
    }
  }

  /// Maximum number of points per channel after converting a full-memory
  /// record for the chart. The painter draws every point, so 14 Mpts per
  /// channel would freeze the UI; 200k points keep the same visual resolution
  /// as the regular transfer.
  static const int _fullMemoryDisplayPoints = 200000;

  /// Acquires all 16 digital channels and switches the main view to the
  /// Digital panel.
  Future<void> acquireDigital() async {
    if (isTimelapseRunning() ||
        digital.isAcquiringDigital ||
        acquisition.isAcquiring ||
        acquisition.isAcquiringWaveform) {
      return;
    }

    stopDataLogger();
    stopBode();
    stopAutoCapture();
    stopLive();

    digital.isAcquiringDigital = true;
    digital.lastError = null;
    digital.progressDone = 0;
    final selected = digital.selectedChannels;
    digital.progressTotal = selected.isEmpty ? 16 : selected.length;
    resetPanels();
    setWaveformAcquired(false);
    setDigitalAcquired(true);

    // Clear the previous analog capture immediately so the view never shows
    // stale traces while the digital transfer is in flight.
    acquisition.screenshot = null;
    acquisition.screenshotCapturedAt = null;
    acquisition.ch1 = null;
    acquisition.ch2 = null;
    acquisition.ch3 = null;
    acquisition.ch4 = null;
    acquisition.measurementsCh1 = null;
    acquisition.measurementsCh2 = null;
    acquisition.measurementsCh3 = null;
    acquisition.measurementsCh4 = null;
    acquisition.lastRawData = null;
    spectrum.clearResultSilently();
    reference.clearAnalysis();
    clearMathResults();
    setDeviceParams(null);
    notify();

    try {
      final instr = await getInstrument();
      final raw = await DigitalAcquisition(host()).acquire(
        instr: instr,
        channels: digital.channelVisible,
        onProgress: (done, total) {
          digital.progressDone = done;
          digital.progressTotal = total;
          if (isMounted()) notify();
        },
      );
      if (isMounted()) {
        digital.apply(raw, channels: selected);
        setOnline(true);
        resetZoom();
        notify();
      }
    } on DigitalUnsupportedException catch (e) {
      setDigitalSupported(false);
      digital.lastError = 'Digital mode is not available on this instrument.';
      AppLogger().error('Digital unsupported: ${e.reason}');
      if (isMounted()) notify();
    } catch (e) {
      final reason = e is AcquisitionException ? e.reason : e.toString();
      AppLogger().error('Acquire digital error: $reason');
      digital.lastError = 'Digital error: $reason';
      showError('Digital error: $reason');
      if (isMounted()) notify();
    } finally {
      digital.isAcquiringDigital = false;
      if (isMounted()) notify();
    }
  }

  /// Reads only [channels] while the digital view stays open.
  ///
  /// Used when the user switches a channel on: the channel selection of the
  /// other channels and their cached traces stay untouched.
  Future<void> acquireDigitalChannels(List<int> channels) async {
    final unique = channels.toSet().where((c) => c >= 0 && c < 16).toList()
      ..sort();
    if (unique.isEmpty ||
        isTimelapseRunning() ||
        digital.isAcquiringDigital ||
        acquisition.isAcquiring ||
        acquisition.isAcquiringWaveform) {
      return;
    }

    final selection = List<bool>.filled(16, false);
    for (final channel in unique) {
      selection[channel] = true;
    }

    digital.isAcquiringDigital = true;
    digital.lastError = null;
    digital.progressDone = 0;
    digital.progressTotal = unique.length;
    notify();

    try {
      final instr = await getInstrument();
      final raw = await DigitalAcquisition(host()).acquire(
        instr: instr,
        channels: selection,
        onProgress: (done, total) {
          digital.progressDone = done;
          digital.progressTotal = total;
          if (isMounted()) notify();
        },
      );
      if (isMounted()) {
        digital.apply(raw, channels: unique);
        setOnline(true);
        notify();
      }
    } on DigitalUnsupportedException catch (e) {
      setDigitalSupported(false);
      digital.lastError = 'Digital mode is not available on this instrument.';
      AppLogger().error('Digital unsupported: ${e.reason}');
      if (isMounted()) notify();
    } catch (e) {
      final reason = e is AcquisitionException ? e.reason : e.toString();
      AppLogger().error('Acquire digital channels error: $reason');
      digital.lastError = 'Digital error: $reason';
      showError('Digital error: $reason');
      if (isMounted()) notify();
    } finally {
      digital.isAcquiringDigital = false;
      if (isMounted()) notify();
    }
  }
}
