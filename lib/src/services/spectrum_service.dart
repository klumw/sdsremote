import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;

import '../spectrum/spectrum_analysis.dart';
import '../spectrum/spectrum_models.dart';
import '../spectrum/windows.dart';
import '../waveform/clock_detection.dart';
import '../waveform/waveform_measurements.dart';
import '../waveform/waveform_models.dart';
import 'acquisition_store.dart';
import 'service_exceptions.dart';
import 'waveform_service.dart';

/// Headless FFT analysis over stored acquisitions.
class SpectrumService {
  SpectrumService({
    required this.store,
    required this.waveforms,
    this.defaultBins = 1000,
    this.maxBinsPerRequest = 4096,
    this.maxCachedResults = 16,
  });

  final AcquisitionStore store;
  final WaveformService waveforms;
  final int defaultBins;
  final int maxBinsPerRequest;
  final int maxCachedResults;

  final LinkedHashMap<String, SpectrumResult> _cache =
      LinkedHashMap<String, SpectrumResult>();

  /// Accumulated power state per acquisition for MCP averaging modes.
  final LinkedHashMap<String, _SpectrumPowerEntry> _powerStates =
      LinkedHashMap<String, _SpectrumPowerEntry>();

  Future<SpectrumResult> analyze({
    String? acquisitionId,
    List<int>? channels,
    String? window,
    int fftSize = 0,
    String? unit,
    bool removeDc = true,
    bool welch = false,
    int peakCount = 5,
    int harmonicCount = 10,
    String? averaging,
  }) async {
    final record = waveforms.requireRecord(acquisitionId);
    final selected =
        channels == null
              ? record.acquiredChannels.toList()
              : channels.toSet().toList()
          ..sort();

    final inputs = <SpectrumChannelInput>[];
    for (final channel in selected) {
      final data = record.rawForChannel(channel);
      if (data == null || data.bytes.isEmpty) {
        throw ServiceValidationException(
          'Channel CH$channel has no waveform data for the spectrum.',
        );
      }
      inputs.add(
        SpectrumChannelInput(
          label: 'ch$channel',
          raw: data.bytes,
          vdiv: data.vdiv,
          voffset: data.offset,
        ),
      );
    }
    if (inputs.isEmpty) {
      throw const ServiceValidationException(
        'No channel with waveform data is available for the spectrum.',
      );
    }
    if (record.raw.effectiveSampleRate <= 0) {
      throw const ServiceValidationException(
        'The acquisition has no valid sample rate.',
      );
    }
    if (fftSize < 0 || (fftSize != 0 && (fftSize & (fftSize - 1)) != 0)) {
      throw const ServiceValidationException(
        'fft_size must be 0 (automatic) or a power of two.',
      );
    }
    if (peakCount < 1 || peakCount > 20) {
      throw const ServiceValidationException(
        'peak_count must be between 1 and 20.',
      );
    }
    if (harmonicCount < 1 || harmonicCount > 50) {
      throw const ServiceValidationException(
        'harmonic_count must be between 1 and 50.',
      );
    }

    final parsedWindow = window == null
        ? SpectrumWindow.hann
        : _parseWindow(window);
    final parsedUnit = unit == null ? SpectrumUnit.dbfs : _parseUnit(unit);
    final parsedAveraging = averaging == null
        ? SpectrumAveraging.off
        : _parseAveraging(averaging);

    final settings = SpectrumSettings(
      window: parsedWindow,
      fftSize: fftSize,
      unit: parsedUnit,
      removeDc: removeDc,
      peakCount: peakCount,
      harmonicCount: harmonicCount,
      welch: welch,
      averaging: parsedAveraging,
    );
    final powerSignature = _powerSignature(settings);
    Map<String, SpectrumPowerState> previousPower =
        const <String, SpectrumPowerState>{};
    if (settings.averaging != SpectrumAveraging.off) {
      final entry = _powerStates.remove(record.id);
      if (entry != null && entry.signature == powerSignature) {
        previousPower = entry.states;
      }
    }
    final request = SpectrumRequest(
      channels: inputs,
      sampleRate: record.raw.effectiveSampleRate,
      settings: settings,
      previousPower: previousPower,
    );
    final result = await compute(computeSpectrum, request);
    _powerStates.remove(record.id);
    if (settings.averaging != SpectrumAveraging.off) {
      _powerStates[record.id] = _SpectrumPowerEntry(
        powerSignature,
        powerStatesFromResult(result),
      );
      while (_powerStates.length > maxCachedResults) {
        _powerStates.remove(_powerStates.keys.first);
      }
    }
    _cache.remove(record.id);
    _cache[record.id] = result;
    while (_cache.length > maxCachedResults) {
      _cache.remove(_cache.keys.first);
    }
    return result;
  }

  /// Settings that affect the bin powers; a change starts a fresh averaging
  /// run, matching the UI controller when its spectrum settings change.
  String _powerSignature(SpectrumSettings settings) =>
      '${settings.window.name}|${settings.fftSize}|${settings.maxFftSize}|'
      '${settings.removeDc}|${settings.welch}|'
      '${settings.leadingSamplesToSkip}';

  SpectrumWindow _parseWindow(String raw) {
    final normalized = raw
        .trim()
        .toLowerCase()
        .replaceAll('_', '')
        .replaceAll('-', '');
    for (final window in SpectrumWindow.values) {
      if (window.name.toLowerCase() == normalized) return window;
    }
    throw ServiceValidationException(
      'Unknown window "$raw". Use one of: '
      '${SpectrumWindow.values.map((window) => window.name).join(', ')}.',
    );
  }

  SpectrumUnit _parseUnit(String raw) {
    final normalized = raw.trim().toLowerCase();
    for (final unit in SpectrumUnit.values) {
      if (unit.name.toLowerCase() == normalized) return unit;
    }
    throw const ServiceValidationException(
      'Unknown unit. Use dbfs, dbv, dbm50, psdDbmPerHz or psdV2PerHz.',
    );
  }

  SpectrumAveraging _parseAveraging(String raw) {
    final normalized = raw.trim().toLowerCase().replaceAll('_', '');
    for (final averaging in SpectrumAveraging.values) {
      if (averaging.name.toLowerCase() == normalized) return averaging;
    }
    throw const ServiceValidationException(
      'Unknown averaging mode. Use off, average, peakHold or minHold.',
    );
  }

  /// Whether [raw] has enough usable samples and at least one channel with
  /// enough full periods for a useful spectrum.
  bool hasEnoughData({
    required WaveformRawData? raw,
    required Map<String, WaveformMeasurements> measurements,
    required SpectrumSettings settings,
  }) {
    if (raw == null) return false;

    final rawByChannel = <String, Uint8List?>{
      'ch1': raw.ch1Raw,
      'ch2': raw.ch2Raw,
      'ch3': raw.ch3Raw,
      'ch4': raw.ch4Raw,
    };
    var hasUsableSamples = false;
    var sawMeasurement = false;

    for (final entry in rawByChannel.entries) {
      final bytes = entry.value;
      if (bytes == null) continue;
      final skip = bytes.length > settings.leadingSamplesToSkip * 4
          ? settings.leadingSamplesToSkip
          : 0;
      if (bytes.length - skip < minSpectrumSamples) continue;

      final measurement = measurements[entry.key];
      // A signal below the level threshold is excluded from the spectrum, so
      // it must not keep the spectrum tab enabled either.
      if (measurement != null && !hasEnoughSpectrumSignalLevel(measurement)) {
        continue;
      }
      hasUsableSamples = true;
      if (measurement == null) return true;
      sawMeasurement = true;
      if (hasEnoughFftPeriods(measurement)) return true;
    }

    return hasUsableSamples && !sawMeasurement;
  }

  /// Enabled channels that cannot produce a spectrum trace.
  List<SpectrumChannelNotice> channelNotices({
    required WaveformRawData? raw,
    required Map<String, WaveformMeasurements> measurements,
    required SpectrumSettings settings,
    required bool Function(int channel) isChannelEnabled,
    required int channelCount,
  }) {
    if (raw == null) return const [];
    final notices = <SpectrumChannelNotice>[];

    void checkChannel(
      int number,
      bool enabled,
      Uint8List? bytes,
      double? vdiv,
    ) {
      if (!enabled) return;
      if (bytes == null || bytes.isEmpty || vdiv == null || vdiv <= 0) {
        notices.add(
          SpectrumChannelNotice(
            channel: 'ch$number',
            issue: SpectrumChannelIssue.noData,
          ),
        );
        return;
      }
      final skip = bytes.length > settings.leadingSamplesToSkip * 4
          ? settings.leadingSamplesToSkip
          : 0;
      if (bytes.length - skip < minSpectrumSamples) {
        notices.add(
          SpectrumChannelNotice(
            channel: 'ch$number',
            issue: SpectrumChannelIssue.tooFewSamples,
          ),
        );
        return;
      }
      final measurement = measurements['ch$number'];
      if (measurement != null && !hasEnoughSpectrumSignalLevel(measurement)) {
        notices.add(
          SpectrumChannelNotice(
            channel: 'ch$number',
            issue: SpectrumChannelIssue.signalTooSmall,
          ),
        );
        return;
      }
      if (measurement != null && !hasEnoughFftPeriods(measurement)) {
        notices.add(
          SpectrumChannelNotice(
            channel: 'ch$number',
            issue: SpectrumChannelIssue.tooFewPeriods,
          ),
        );
      }
    }

    checkChannel(1, isChannelEnabled(1), raw.ch1Raw, raw.vdivCh1);
    checkChannel(2, isChannelEnabled(2), raw.ch2Raw, raw.vdivCh2);
    if (channelCount >= 4) {
      checkChannel(3, isChannelEnabled(3), raw.ch3Raw, raw.vdivCh3);
      checkChannel(4, isChannelEnabled(4), raw.ch4Raw, raw.vdivCh4);
    }
    return notices;
  }

  /// Computes the spectrum of [raw] in an isolate.
  ///
  /// Channels are filtered with the same signal-level and period gates the UI
  /// uses. Returns null when no channel is usable. The FFT itself runs in
  /// [computeSpectrum]; this method only builds the request.
  Future<SpectrumResult?> computeFromRaw({
    required WaveformRawData? raw,
    required Map<String, WaveformMeasurements> measurements,
    required SpectrumSettings settings,
    Map<String, SpectrumPowerState> previousPower = const {},
  }) async {
    if (raw == null ||
        !hasEnoughData(
          raw: raw,
          measurements: measurements,
          settings: settings,
        )) {
      return null;
    }

    final channels = <SpectrumChannelInput>[];
    void addChannel(
      int number,
      Uint8List? bytes,
      double? vdiv,
      double? voffset,
    ) {
      if (bytes == null || bytes.isEmpty || vdiv == null || vdiv <= 0) return;
      final measurement = measurements['ch$number'];
      if (measurement != null && !hasEnoughSpectrumSignalLevel(measurement)) {
        return;
      }
      if (measurement != null && !hasEnoughFftPeriods(measurement)) {
        return;
      }
      channels.add(
        SpectrumChannelInput(
          label: 'ch$number',
          raw: bytes,
          vdiv: vdiv,
          voffset: voffset ?? 0,
        ),
      );
    }

    addChannel(1, raw.ch1Raw, raw.vdivCh1, raw.voffsetCh1);
    addChannel(2, raw.ch2Raw, raw.vdivCh2, raw.voffsetCh2);
    addChannel(3, raw.ch3Raw, raw.vdivCh3, raw.voffsetCh3);
    addChannel(4, raw.ch4Raw, raw.vdivCh4, raw.voffsetCh4);
    // The scope may sparse the transfer (WFSU SP); the stored raw bytes are
    // therefore sampled at the effective rate, not at the acquisition rate.
    final effectiveSampleRate = raw.effectiveSampleRate;
    if (channels.isEmpty || effectiveSampleRate <= 0) return null;

    final request = SpectrumRequest(
      channels: channels,
      sampleRate: effectiveSampleRate,
      settings: settings,
      previousPower: settings.averaging == SpectrumAveraging.off
          ? const <String, SpectrumPowerState>{}
          : Map<String, SpectrumPowerState>.of(previousPower),
    );
    return compute(computeSpectrum, request);
  }

  /// Stores the power spectrum of [result] for the next average/hold step.
  Map<String, SpectrumPowerState> powerStatesFromResult(SpectrumResult result) {
    final next = <String, SpectrumPowerState>{};
    for (final trace in result.traces) {
      final powers = trace.powers;
      if (powers == null) continue;
      next[trace.channel] = SpectrumPowerState(
        powers: powers,
        count: trace.acquisitionCount,
        fullScaleVolts: trace.fullScaleVolts,
        sampleRate: trace.sampleRate,
      );
    }
    return next;
  }

  Future<SpectrumResult> _ensure(String? acquisitionId) async {
    final record = waveforms.requireRecord(acquisitionId);
    final cached = _cache.remove(record.id);
    if (cached != null) {
      _cache[record.id] = cached;
      return cached;
    }
    return analyze(acquisitionId: record.id);
  }

  Map<String, dynamic> _peaksJson(SpectrumTrace trace) => {
    'channel': 'CH${trace.channel.replaceFirst('ch', '')}',
    'peaks': [
      for (final peak in trace.peaks)
        {
          'marker': peak.marker,
          'frequency_hz': peak.frequencyHz,
          'amplitude_vpk': peak.amplitudeVpk,
          'level_db': peak.levelDb,
          'dbfs': peak.dbfs,
          'relative_to_fundamental_db': peak.relativeToFundamentalDb,
          'is_fundamental': peak.isFundamental,
        },
    ],
  };

  Map<String, dynamic> _metricsJson(SpectrumMetrics m) => {
    'fundamental_hz': m.fundamentalHz,
    'fundamental_vpk': m.fundamentalVpk,
    'fundamental_dbfs': m.fundamentalDbfs,
    'thd_percent': m.thdPercent,
    'thd_db': m.thdDb,
    'thd_plus_n_db': m.thdPlusNDb,
    'snr_db': m.snrDb,
    'sinad_db': m.sinadDb,
    'enob_bits': m.enobBits,
    'sfdr_db': m.sfdrDb,
    'noise_floor_dbfs': m.noiseFloorDbfs,
    'harmonics_used': m.harmonicsUsed,
    'nyquist_hz': m.nyquistHz,
    'resolution_hz': m.resolutionHz,
  };

  Map<String, dynamic> _traceSummaryJson(SpectrumTrace trace) => {
    'channel': 'CH${trace.channel.replaceFirst('ch', '')}',
    'fft_size': trace.fftSize,
    'sample_rate': trace.sampleRate,
    'resolution_hz': trace.resolutionHz,
    'full_scale_volts': trace.fullScaleVolts,
    'bins': trace.frequenciesHz.length,
    'acquisition_count': trace.acquisitionCount,
    'welch_segments': trace.welchSegments,
    'peaks': _peaksJson(trace)['peaks'],
    'metrics': _metricsJson(trace.metrics),
  };

  Future<Map<String, dynamic>> analyzeSummary({
    String? acquisitionId,
    List<int>? channels,
    String? window,
    int fftSize = 0,
    String? unit,
    bool removeDc = true,
    bool welch = false,
    int peakCount = 5,
    int harmonicCount = 10,
    String? averaging,
  }) async {
    final result = await analyze(
      acquisitionId: acquisitionId,
      channels: channels,
      window: window,
      fftSize: fftSize,
      unit: unit,
      removeDc: removeDc,
      welch: welch,
      peakCount: peakCount,
      harmonicCount: harmonicCount,
      averaging: averaging,
    );
    return _summary(acquisitionId, result);
  }

  Map<String, dynamic> _summary(String? acquisitionId, SpectrumResult result) {
    final record = waveforms.requireRecord(acquisitionId);
    return {
      'acquisition_id': record.id,
      'window': result.settings.window.name,
      'unit': result.settings.unit.name,
      'settings': {
        'fft_size': result.settings.fftSize,
        'remove_dc': result.settings.removeDc,
        'welch': result.settings.welch,
        'averaging': result.settings.averaging.name,
        'peak_count': result.settings.peakCount,
        'harmonic_count': result.settings.harmonicCount,
      },
      'traces': [for (final trace in result.traces) _traceSummaryJson(trace)],
    };
  }

  Future<Map<String, dynamic>> getPeaks({
    String? acquisitionId,
    Object? channel,
  }) async {
    final result = await _ensure(acquisitionId);
    final record = waveforms.requireRecord(acquisitionId);
    final filter = channel == null
        ? null
        : 'ch${WaveformService.parseChannel(channel)}';
    final traces = filter == null
        ? result.traces
        : result.traces.where((trace) => trace.channel == filter).toList();
    if (traces.isEmpty) {
      throw const ServiceValidationException(
        'No spectrum is available for the requested channel.',
      );
    }
    return {
      'acquisition_id': record.id,
      'unit': result.settings.unit.name,
      'traces': [for (final trace in traces) _peaksJson(trace)],
    };
  }

  Future<Map<String, dynamic>> getSpectrumData({
    String? acquisitionId,
    Object? channel,
    int startBin = 0,
    int? count,
  }) async {
    final result = await _ensure(acquisitionId);
    final record = waveforms.requireRecord(acquisitionId);
    final channelNumber = channel == null
        ? 1
        : WaveformService.parseChannel(channel);
    final trace = result.traceFor('ch$channelNumber');
    if (trace == null) {
      throw ServiceValidationException(
        'No spectrum trace is available for CH$channelNumber.',
      );
    }
    final total = trace.frequenciesHz.length;
    if (startBin < 0 || startBin >= total) {
      throw RangeOutOfBoundsException(
        'start_bin $startBin is outside the $total spectrum bins.',
      );
    }
    final requested = count ?? defaultBins;
    if (requested < 1 || requested > maxBinsPerRequest) {
      throw ServiceValidationException(
        'count must be between 1 and $maxBinsPerRequest.',
      );
    }
    if (startBin + requested > total) {
      throw RangeOutOfBoundsException(
        'Requested bins $startBin..${startBin + requested - 1} exceed the '
        '$total available bins.',
      );
    }
    final end = startBin + requested;
    final next = end < total ? end : null;
    return {
      'acquisition_id': record.id,
      'channel': 'CH$channelNumber',
      'unit': result.settings.unit.name,
      'start_bin': startBin,
      'requested_count': requested,
      'returned_count': requested,
      'next_start_index': next,
      'total_bins': total,
      'frequency_hz': trace.frequenciesHz.sublist(startBin, end),
      'levels_db': trace.levelsDb.sublist(startBin, end),
      'dbfs': trace.dbfs.sublist(startBin, end),
      'amplitude_vpk': trace.amplitudesVpk.sublist(startBin, end),
    };
  }

  Future<Map<String, dynamic>> resourceSummary({
    required String acquisitionId,
  }) async {
    final result = await _ensure(acquisitionId);
    return _summary(acquisitionId, result);
  }
}

class _SpectrumPowerEntry {
  const _SpectrumPowerEntry(this.signature, this.states);

  final String signature;
  final Map<String, SpectrumPowerState> states;
}
