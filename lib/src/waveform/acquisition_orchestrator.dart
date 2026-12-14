import 'dart:async';

import 'package:flutter/foundation.dart' show compute;

import '../core/logger.dart';
import '../digital/digital_acquisition.dart';
import '../digital/digital_acquisition_controller.dart';
import '../digital/digital_models.dart';
import '../instrument/dart_vxi11.dart';
import '../instrument/scope_worker_queue.dart';
import '../instrument/scpi_parser.dart';
import '../spectrum/spectrum_controller.dart';
import 'reference_waveform_controller.dart';
import 'measurement_gate.dart';
import 'waveform_acquisition.dart';
import 'waveform_acquisition_controller.dart';
import 'waveform_history.dart';
import 'waveform_models.dart';
import 'waveform_processing.dart';

/// Drives the screenshot and waveform acquisition flows.
///
/// The orchestrator owns the sequencing (panel switching, live-screen
/// handover, SCPI transfer, result application); the home page supplies the
/// instrument access, the state setters, and the controllers that hold the
/// resulting data.
///
/// Every acquisition runs as a job of the [ScopeWorkerQueue]. The queue
/// serialises the jobs and keeps them away from macro playback, the Data
/// Logger, a Bode sweep and a timelapse capture, so the multi-step SCPI
/// sequences of different instrument users never interleave.
class AcquisitionOrchestrator {
  AcquisitionOrchestrator({
    required this.queue,
    required this.history,
    required this.readCursorState,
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
    required this.isMounted,
    required this.resetPanels,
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
    required this.showInfo,
    required this.notify,
  });

  /// Serialises the acquisition work and owns the session coordination.
  final ScopeWorkerQueue queue;

  /// Bounded history of completed captures, filled after every acquisition.
  final WaveformHistoryController history;

  /// Reads the analog cursor state stored with a history entry.
  final CursorState Function() readCursorState;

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
  final bool Function() isMounted;

  final void Function() resetPanels;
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
  final void Function(String message) showInfo;
  final void Function() notify;

  /// Queues a screen capture.
  ///
  /// [keepPanels] marks the capture as a background refresh: it never takes
  /// the instrument away from a Data Logger recording or a Bode sweep and is
  /// skipped while one of them runs.
  Future<ScopeJobResult> acquireScreenshot({bool keepPanels = false}) {
    final background = keepPanels;
    return queue
        .enqueue(
          ScopeWorkRequest(
            kind: ScopeJobKind.screenshot,
            label: 'Screen capture',
            priority: background
                ? ScopeJobPriority.background
                : ScopeJobPriority.user,
            coalesceKey: 'screenshot',
            run: (context) => _runScreenshot(context, keepPanels: keepPanels),
          ),
        )
        .then((result) {
          _reportQueueResult(result, 'Screen capture', notifyUser: !background);
          return result;
        });
  }

  Future<ScopeJobResult> _runScreenshot(
    ScopeJobContext context, {
    required bool keepPanels,
  }) async {
    if (context.isCancelled) return const ScopeJobResult.cancelled();
    acquisition.isAcquiring = true;
    if (!keepPanels) resetPanels();
    notify();

    try {
      context.reportProgress(message: 'Capturing the screen');
      final instr = await getInstrument();
      if (instr == null) {
        return const ScopeJobResult.failed(
          'The oscilloscope is not available.',
        );
      }

      setOnline(true);
      notify();
      final data = await instr.getScreenshot();
      if (context.isCancelled) return const ScopeJobResult.cancelled();

      final processedData = await compute(processScreenshot, data);
      if (context.isCancelled) return const ScopeJobResult.cancelled();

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
      return const ScopeJobResult.completed();
    } catch (e) {
      if (isMounted()) {
        AppLogger().error('Acquire display error: $e');
        // If it's a connection error, close the instrument so we retry next time
        closeInstrument();
      }
      setOnline(false);
      notify();
      stopLive();
      return ScopeJobResult.failed(e);
    } finally {
      if (isMounted()) {
        acquisition.isAcquiring = false;
        notify();
      }
    }
  }

  /// Queues a new waveform acquisition and updates the analysis view.
  ///
  /// [keepPanels] keeps the currently open panel (for example the main AI
  /// chat) instead of switching to the waveform view. Background refreshes
  /// triggered by an AI scope command use it so the acquisition never
  /// navigates the user away from the conversation and never interrupts a
  /// long-running Data Logger recording or Bode sweep.
  ///
  /// [fullMemory] overrides the user preference for the transfer mode. By
  /// default, explicit acquisitions honour the "full memory" switch while
  /// background refreshes always use the regular chart-sized transfer.
  Future<ScopeJobResult> acquireWaveform({
    bool keepPanels = false,
    bool? fullMemory,
  }) {
    final background = keepPanels;
    final useFullMemory =
        fullMemory ?? (acquisition.fullMemoryTransfer && !keepPanels);
    return queue
        .enqueue(
          ScopeWorkRequest(
            kind: ScopeJobKind.waveform,
            label: useFullMemory
                ? 'Full-memory waveform acquisition'
                : 'Waveform acquisition',
            priority: background
                ? ScopeJobPriority.background
                : ScopeJobPriority.user,
            coalesceKey: 'waveform',
            run: (context) => _runWaveform(
              context,
              keepPanels: keepPanels,
              useFullMemory: useFullMemory,
            ),
          ),
        )
        .then((result) {
          _reportQueueResult(
            result,
            'Waveform acquisition',
            notifyUser: !background,
          );
          return result;
        });
  }

  Future<ScopeJobResult> _runWaveform(
    ScopeJobContext context, {
    required bool keepPanels,
    required bool useFullMemory,
  }) async {
    if (context.isCancelled) return const ScopeJobResult.cancelled();
    if (isTimelapseRunning()) {
      return const ScopeJobResult.rejected('A timelapse capture is running.');
    }

    // Stop the periodic capture loops; they would only be rejected by the
    // queue while this job runs.
    stopAutoCapture();
    stopLive();

    // Timestamp of the capture start, used as the history entry time.
    final capturedAt = DateTime.now();
    acquisition.isAcquiringWaveform = true;
    if (useFullMemory) {
      acquisition.waveformTransferRunning = true;
      acquisition.waveformTransferDone = 0;
      acquisition.waveformTransferTotal = 0;
      acquisition.waveformTransferStartedAt = DateTime.now();
      acquisition.waveformCancelRequested = false;
    }
    if (!keepPanels) resetPanels();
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
          context.reportProgress(
            done: done,
            total: total,
            message: 'Reading the acquisition memory',
          );
          if (isMounted()) notify();
        }
      }

      context.reportProgress(message: 'Transferring the waveform');
      final raw = await WaveformAcquisition(host()).acquire(
        ch1: isChannelEnabled(1),
        ch2: isChannelEnabled(2),
        ch3: fourChannel && isChannelEnabled(3),
        ch4: fourChannel && isChannelEnabled(4),
        channelCount: channelCount(),
        instr: instr,
        fullMemory: useFullMemory,
        onProgress: useFullMemory ? handleTransferProgress : null,
        isCancelled: () =>
            acquisition.waveformCancelRequested || context.isCancelled,
      );
      if (context.isCancelled) return const ScopeJobResult.cancelled();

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

      context.reportProgress(message: 'Computing measurements');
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
      if (context.isCancelled) return const ScopeJobResult.cancelled();

      acquisition.ch1 = result.$1;
      acquisition.ch2 = result.$2;
      acquisition.ch3 = result.$3;
      acquisition.ch4 = result.$4;
      acquisition.measurementsCh1 = measurements.$1;
      acquisition.measurementsCh2 = measurements.$2;
      acquisition.measurementsCh3 = measurements.$3;
      acquisition.measurementsCh4 = measurements.$4;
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
      if (isMounted()) {
        history.add(
          capturedAt: capturedAt,
          raw: raw,
          ch1: result.$1,
          ch2: result.$2,
          ch3: result.$3,
          ch4: result.$4,
          measurementsCh1: measurements.$1,
          measurementsCh2: measurements.$2,
          measurementsCh3: measurements.$3,
          measurementsCh4: measurements.$4,
          params: result.$5,
          gate: gate,
          cursorState: readCursorState(),
          channelCount: channelCount(),
          triggerSourceChannel: triggerSourceQueried
              ? triggerSourceChannel
              : null,
          fullMemory: useFullMemory,
        );
      }
      return const ScopeJobResult.completed();
    } on WaveformAcquisitionCancelled {
      AppLogger().warning('Waveform acquisition cancelled');
      return const ScopeJobResult.cancelled();
    } catch (e) {
      AppLogger().error('Acquire waveform error: $e');
      final reason = e is AcquisitionException ? e.reason : e.toString();
      AppLogger().error('Popup: Waveform error: $reason');
      showError('Waveform error: $reason');
      return ScopeJobResult.failed(e);
    } finally {
      if (isMounted()) {
        acquisition.isAcquiringWaveform = false;
        acquisition.resetWaveformTransfer();
        notify();
      }
    }
  }

  /// Reports a job that never started to the user. Background refreshes stay
  /// silent so they do not interrupt the user's work with snackbars.
  void _reportQueueResult(
    ScopeJobResult result,
    String label, {
    required bool notifyUser,
  }) {
    if (!notifyUser || result.state != ScopeJobState.rejected) return;
    showInfo('$label skipped: ${result.message ?? 'the instrument is busy.'}');
  }

  /// Maximum number of points per channel after converting a full-memory
  /// record for the chart. The painter draws every point, so 14 Mpts per
  /// channel would freeze the UI; 200k points keep the same visual resolution
  /// as the regular transfer.
  static const int _fullMemoryDisplayPoints = 200000;

  /// Queues an acquisition of all selected digital channels and switches the
  /// main view to the Digital panel.
  ///
  /// [background] marks the refresh triggered by the Digital Panel assistant:
  /// it is skipped while a long-running session owns the instrument.
  Future<ScopeJobResult> acquireDigital({bool background = false}) {
    return queue
        .enqueue(
          ScopeWorkRequest(
            kind: ScopeJobKind.digital,
            label: 'Digital acquisition',
            priority: background
                ? ScopeJobPriority.background
                : ScopeJobPriority.user,
            coalesceKey: 'digital',
            run: _runDigital,
          ),
        )
        .then((result) {
          _reportQueueResult(
            result,
            'Digital acquisition',
            notifyUser: !background,
          );
          return result;
        });
  }

  Future<ScopeJobResult> _runDigital(ScopeJobContext context) async {
    if (context.isCancelled) return const ScopeJobResult.cancelled();
    if (isTimelapseRunning()) {
      return const ScopeJobResult.rejected('A timelapse capture is running.');
    }

    stopAutoCapture();
    stopLive();

    digital.isAcquiringDigital = true;
    digital.lastError = null;
    digital.progressDone = 0;
    final bool digitalChannelsAvailable = instrumentHasDigitalChannels(
      channelCount(),
    );
    final selected = digitalChannelsAvailable
        ? digital.selectedChannels
        : const <int>[];
    // Every analog channel of the instrument is read with the same frame, so
    // the lanes stay available when the user hides and shows them locally.
    final analogSelection = List<bool>.generate(
      4,
      (index) => index < channelCount(),
      growable: false,
    );
    digital.setInstrumentChannelCount(channelCount());
    digital.progressTotal =
        selected.length + analogSelection.where((selected) => selected).length;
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
      final String progressMessage = digitalChannelsAvailable
          ? 'Reading the digital channels'
          : 'Reading the analog channels';
      context.reportProgress(message: progressMessage);
      final raw = await DigitalAcquisition(host()).acquire(
        instr: instr,
        channels: digital.channelVisible,
        analogChannels: analogSelection,
        digitalChannelsAvailable: digitalChannelsAvailable,
        isCancelled: () => context.isCancelled,
        onProgress: (done, total) {
          digital.progressDone = done;
          digital.progressTotal = total;
          context.reportProgress(
            done: done,
            total: total,
            message: progressMessage,
          );
          if (isMounted()) notify();
        },
      );
      if (context.isCancelled) return const ScopeJobResult.cancelled();
      if (isMounted()) {
        digital.apply(raw, channels: selected);
        setOnline(true);
        resetZoom();
        notify();
      }
      return const ScopeJobResult.completed();
    } on DigitalAcquisitionCancelled {
      AppLogger().warning('Digital acquisition cancelled');
      return const ScopeJobResult.cancelled();
    } on DigitalUnsupportedException catch (e) {
      setDigitalSupported(false);
      digital.lastError = 'Digital mode is not available on this instrument.';
      AppLogger().error('Digital unsupported: ${e.reason}');
      if (isMounted()) notify();
      return ScopeJobResult.failed(e);
    } catch (e) {
      final reason = e is AcquisitionException ? e.reason : e.toString();
      AppLogger().error('Acquire digital error: $reason');
      digital.lastError = 'Digital error: $reason';
      showError('Digital error: $reason');
      if (isMounted()) notify();
      return ScopeJobResult.failed(e);
    } finally {
      digital.isAcquiringDigital = false;
      if (isMounted()) notify();
    }
  }

  /// Queues a read of only [channels] while the digital view stays open.
  ///
  /// Used when the user switches a channel on: the channel selection of the
  /// other channels and their cached traces stay untouched.
  Future<ScopeJobResult> acquireDigitalChannels(List<int> channels) {
    if (channelCount() < 4) {
      return Future<ScopeJobResult>.value(
        const ScopeJobResult.rejected('Digital channels are not available.'),
      );
    }
    final unique = channels.toSet().where((c) => c >= 0 && c < 16).toList()
      ..sort();
    if (unique.isEmpty) {
      return Future<ScopeJobResult>.value(
        const ScopeJobResult.rejected('No digital channel selected.'),
      );
    }
    return queue
        .enqueue(
          ScopeWorkRequest(
            kind: ScopeJobKind.digitalChannels,
            label: 'Digital channel update',
            coalesceKey: 'digital:channels:${unique.join(',')}',
            run: (context) => _runDigitalChannels(context, unique),
          ),
        )
        .then((result) {
          _reportQueueResult(
            result,
            'Digital channel update',
            notifyUser: true,
          );
          return result;
        });
  }

  Future<ScopeJobResult> _runDigitalChannels(
    ScopeJobContext context,
    List<int> unique,
  ) async {
    if (context.isCancelled) return const ScopeJobResult.cancelled();
    if (isTimelapseRunning()) {
      return const ScopeJobResult.rejected('A timelapse capture is running.');
    }

    final selection = List<bool>.filled(16, false);
    for (final channel in unique) {
      selection[channel] = true;
    }
    // Read the analog lanes with the same frame so their time base stays
    // aligned when a digital line is switched on or off.
    final analogSelection = List<bool>.generate(
      4,
      (index) => index < channelCount(),
      growable: false,
    );
    digital.setInstrumentChannelCount(channelCount());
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
        analogChannels: analogSelection,
        digitalChannelsAvailable: instrumentHasDigitalChannels(channelCount()),
        isCancelled: () => context.isCancelled,
        onProgress: (done, total) {
          digital.progressDone = done;
          digital.progressTotal = total;
          context.reportProgress(
            done: done,
            total: total,
            message: 'Reading the digital channels',
          );
          if (isMounted()) notify();
        },
      );
      if (context.isCancelled) return const ScopeJobResult.cancelled();
      if (isMounted()) {
        digital.apply(raw, channels: unique);
        setOnline(true);
        notify();
      }
      return const ScopeJobResult.completed();
    } on DigitalAcquisitionCancelled {
      AppLogger().warning('Digital channel acquisition cancelled');
      return const ScopeJobResult.cancelled();
    } on DigitalUnsupportedException catch (e) {
      setDigitalSupported(false);
      digital.lastError = 'Digital mode is not available on this instrument.';
      AppLogger().error('Digital unsupported: ${e.reason}');
      if (isMounted()) notify();
      return ScopeJobResult.failed(e);
    } catch (e) {
      final reason = e is AcquisitionException ? e.reason : e.toString();
      AppLogger().error('Acquire digital channels error: $reason');
      digital.lastError = 'Digital error: $reason';
      showError('Digital error: $reason');
      if (isMounted()) notify();
      return ScopeJobResult.failed(e);
    } finally {
      digital.isAcquiringDigital = false;
      if (isMounted()) notify();
    }
  }
}
