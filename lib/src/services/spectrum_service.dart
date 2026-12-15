import 'dart:collection';

import 'package:flutter/foundation.dart' show compute;

import '../spectrum/spectrum_analysis.dart';
import '../spectrum/spectrum_models.dart';
import '../spectrum/windows.dart';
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
    final request = SpectrumRequest(
      channels: inputs,
      sampleRate: record.raw.effectiveSampleRate,
      settings: settings,
    );
    final result = await compute(computeSpectrum, request);
    _cache.remove(record.id);
    _cache[record.id] = result;
    while (_cache.length > maxCachedResults) {
      _cache.remove(_cache.keys.first);
    }
    return result;
  }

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
