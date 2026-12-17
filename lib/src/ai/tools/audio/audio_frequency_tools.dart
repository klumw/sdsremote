/// Frequency-domain tools for the audio analysis agent.
///
/// Peak, hum and interference analysis use the current FFT. Frequency
/// response and bandwidth use an injected Bode/frequency-sweep provider; the
/// bandwidth tool falls back to a spectrum-based occupied-bandwidth estimate
/// when no sweep is available.
library;

import 'dart:math' as math;

import 'package:dartantic_ai/dartantic_ai.dart';

import 'audio_analysis_context.dart';
import 'audio_spectrum.dart';
import 'audio_sweep_analysis.dart';
import 'audio_tool_support.dart';

/// Creates the frequency-analysis tool group (C).
List<Tool<Map<String, dynamic>>> createAudioFrequencyTools({
  AudioAnalysisContextProvider? context,
  AudioSweepProvider? sweep,
  AudioFrequencySeriesProvider? series,
  String agentName = 'unknown',
  bool Function()? measureThdRequested,
  Set<String> Function()? requestedMeasurements,
}) {
  return [
    _measureFrequencyResponse(
      sweep,
      agentName,
      measureThdRequested,
      requestedMeasurements,
    ),
    _measureFrequencySeries(series, agentName),
    _detectHum(context, agentName),
    _detectInterference(context, agentName),
    _analyzeSpectralPeaks(context, agentName),
    _measureBandwidth(context, sweep, agentName),
  ];
}

Tool<Map<String, dynamic>> _measureFrequencySeries(
  AudioFrequencySeriesProvider? seriesProvider,
  String agentName,
) {
  return createAudioTool(
    name: 'measure_frequency_series',
    agentName: agentName,
    description:
        'Measures the level (Vpp or Vrms) on one scope channel at an explicit '
        'list of frequencies. The host switches the generator output on, runs '
        'Auto Setup (ASET) on the oscilloscope, adjusts the scope timebase and '
        'vertical scale for each point, restores the previous settings '
        'afterwards and turns the generator output off. This is a level '
        'measurement only: never use it for THD, THD+N or harmonic analysis. '
        'For a single frequency use measure_thd; for an explicit THD or '
        'harmonic frequency list use macro_agent ONCE when it is available and '
        'autonomous, otherwise measure_thd per frequency. Use this tool for a '
        'level-only frequency list (one or more discrete frequencies). Do not '
        'use it for a continuous frequency response or Bode sweep; use '
        'analyze_frequency_sweep for a complete response, or '
        'measure_frequency_response only for a focused gain-response follow-up.',
    properties: {
      'frequenciesHz': {
        'type': 'array',
        'minItems': 1,
        'maxItems': 50,
        'items': {'type': 'number', 'minimum': 0.001},
        'description': 'Frequencies in Hz, in measurement order.',
      },
      'channel': audioChannelProperty('Scope channel with the DUT output.'),
      'quantity': {
        'type': 'string',
        'enum': ['vpp', 'vrms'],
        'description': 'Measured level quantity.',
      },
      'useCurrentSettings': {
        'type': 'boolean',
        'description':
            'True keeps the generator waveform, amplitude and offset that are '
            'currently set and only steps the frequency. False applies '
            'amplitudeVpp and waveform before the series.',
      },
      'waveform': {
        'type': 'string',
        'enum': ['sine', 'square', 'triangle', 'ramp', 'pulse'],
        'description':
            'Generator waveform used when useCurrentSettings is false.',
      },
      'amplitudeVpp': audioNumberProperty(
        'Generator amplitude in Vpp used when useCurrentSettings is false.',
        minimum: 0.001,
        maximum: 20,
      ),
      'generatorChannel': audioIntegerProperty(
        'Generator channel (1 or 2).',
        minimum: 1,
        maximum: 2,
      ),
      'settlingMs': audioIntegerProperty(
        'Settling time after each frequency change in milliseconds.',
        minimum: 100,
        maximum: 10000,
      ),
    },
    required: const ['frequenciesHz'],
    handler: (args) async {
      if (seriesProvider == null) return audioSeriesError();
      final raw = args['frequenciesHz'];
      final frequencies = <double>[];
      if (raw is Iterable) {
        for (final entry in raw) {
          if (entry is num && entry.isFinite && entry > 0) {
            frequencies.add(entry.toDouble());
          }
        }
      }
      if (frequencies.isEmpty) {
        return {'error': 'Enter at least one positive frequency in Hz.'};
      }
      if (frequencies.length > 50) {
        return {'error': 'At most 50 frequencies are supported.'};
      }
      final channel = audioStringOr(args, 'channel', 'ch1');
      final quantity = audioStringOr(args, 'quantity', 'vpp');
      if (quantity != 'vpp' && quantity != 'vrms') {
        return {'error': 'quantity must be vpp or vrms.'};
      }
      final useCurrentSettings = args['useCurrentSettings'] == true;
      final amplitude = audioNumberArg(args, 'amplitudeVpp');
      if (!useCurrentSettings &&
          (amplitude == null || !amplitude.isFinite || amplitude <= 0)) {
        return {
          'error':
              'amplitudeVpp is required unless useCurrentSettings is true.',
        };
      }
      final waveform = audioStringOr(args, 'waveform', 'sine');
      if (waveform != 'sine' &&
          waveform != 'square' &&
          waveform != 'triangle' &&
          waveform != 'ramp' &&
          waveform != 'pulse') {
        return {
          'error': 'waveform must be sine, square, triangle, ramp or pulse.',
        };
      }
      final generatorChannel = audioIntOr(args, 'generatorChannel', 1);
      if (generatorChannel != 1 && generatorChannel != 2) {
        return {'error': 'generatorChannel must be 1 or 2.'};
      }
      final settling = audioIntOr(args, 'settlingMs', 1000);
      final data = await seriesProvider(
        AudioFrequencySeriesRequest(
          frequenciesHz: frequencies,
          channel: channel,
          quantity: quantity,
          amplitudeVpp: useCurrentSettings ? null : amplitude,
          waveform: waveform,
          useCurrentSettings: useCurrentSettings,
          generatorChannel: generatorChannel,
          settlingMs: settling,
        ),
      );
      if (data == null) return audioSeriesError();
      final values = <double>[
        for (final point in data.points)
          if (point.valid && point.value != null) point.value!,
      ];
      return {
        'source': data.source,
        'configSummary': data.configSummary,
        'quantity': data.quantity,
        'pointCount': data.points.length,
        'validPointCount': values.length,
        'points': [
          for (final point in data.points)
            {
              'frequencyHz': point.frequencyHz,
              'value': point.value,
              'unit': point.unit,
              'valid': point.valid,
              'note': point.note,
            },
        ],
        'minValue': values.isEmpty ? null : values.reduce(math.min),
        'maxValue': values.isEmpty ? null : values.reduce(math.max),
        'meanValue': values.isEmpty
            ? null
            : values.reduce((a, b) => a + b) / values.length,
        'method': 'host_frequency_series',
      };
    },
  );
}

Tool<Map<String, dynamic>> _measureFrequencyResponse(
  AudioSweepProvider? sweepProvider,
  String agentName,
  bool Function()? measureThdRequested,
  Set<String> Function()? requestedMeasurements,
) {
  return createAudioTool(
    name: 'measure_frequency_response',
    agentName: agentName,
    description:
        'Runs a Bode/frequency sweep and returns the gain response. The host '
        'application performs the sweep through the connected signal '
        'generator and oscilloscope; this tool only interprets the measured '
        'points. Returns gain versus frequency plus peak gain, −3 dB '
        'crossings, bandwidth, Q factor and unity crossover. When requested '
        'through measureThd or measurements, THD, THD+N, SNR and SINAD are '
        'computed in frequency-analysis mode; other requested values use the '
        'time domain. Use analyze_frequency_sweep for a complete response with '
        'phase, group delay and bandwidth; this tool is a focused gain-response '
        'follow-up when no full sweep was run. Starts its own sweep and requires '
        'autonomous permission, the sweep provider and connected hardware.',
    properties: {
      'startFrequencyHz': audioNumberProperty(
        'Sweep start frequency.',
        minimum: 0.001,
      ),
      'stopFrequencyHz': audioNumberProperty(
        'Sweep stop frequency.',
        minimum: 0.002,
      ),
      'pointCount': audioIntegerProperty(
        'Number of sweep points.',
        minimum: 2,
        maximum: 50,
      ),
      'useCurrentSettings': audioBooleanProperty(
        'Keep the current generator waveform, amplitude and offset and only '
        'step the frequency.',
      ),
      'waveform': audioEnumProperty(
        'Generator waveform when useCurrentSettings is false.',
        ['sine', 'square', 'triangle', 'ramp', 'pulse'],
      ),
      'amplitudeVpp': audioNumberProperty(
        'Generator amplitude when useCurrentSettings is false.',
        minimum: 0.001,
      ),
      'offsetV': audioNumberProperty(
        'Generator offset when useCurrentSettings is false.',
      ),
      'measurePhase': audioBooleanProperty(
        'Also measure phase during the sweep.',
      ),
      'measureThd': audioBooleanProperty(
        'Also measure THD at every sweep point.',
      ),
      'measurements': audioSweepMeasurementsProperty(),
    },
    handler: (args) async {
      if (sweepProvider == null) return audioSweepError();
      final start = audioDoubleOr(args, 'startFrequencyHz', 20);
      final stop = audioDoubleOr(args, 'stopFrequencyHz', 20000);
      final points = audioIntOr(args, 'pointCount', 20);
      final validation = _validateSweep(start, stop, points);
      if (validation != null) return {'error': validation};
      final useCurrentSettings = args['useCurrentSettings'] == true;
      final amplitude = audioNumberArg(args, 'amplitudeVpp');
      if (!useCurrentSettings &&
          (amplitude == null || !amplitude.isFinite || amplitude <= 0)) {
        return {
          'error':
              'amplitudeVpp is required unless useCurrentSettings is true.',
        };
      }
      final requested = <String>{
        ...audioStringSetArg(args, 'measurements'),
        ...?requestedMeasurements?.call(),
      };
      final measureThd =
          audioBoolArg(args, 'measureThd') ||
          (measureThdRequested?.call() ?? false) ||
          requested.contains('thdPercent');
      if (measureThd) requested.add('thdPercent');
      final data = await sweepProvider(
        AudioSweepRequest(
          startFrequencyHz: start,
          stopFrequencyHz: stop,
          pointCount: points,
          measurePhase: audioBoolArg(args, 'measurePhase'),
          measureThd: measureThd,
          measurements: requested,
          useCurrentGeneratorSettings: useCurrentSettings,
          waveform: audioStringOr(args, 'waveform', 'sine'),
          amplitudeVpp: amplitude,
          offsetV: audioNumberArg(args, 'offsetV'),
        ),
      );
      if (data == null) return audioSweepError();
      final summary = analyzeAudioSweepGain(data);
      return {
        'source': data.source,
        'configSummary': data.configSummary,
        'analysisMode': data.frequencyAnalysis
            ? 'frequencyAnalysis'
            : 'timeDomain',
        'pointCount': data.points.length,
        'validPointCount': data.points.where((point) => point.valid).length,
        'points': [
          for (final point in data.points)
            {
              'frequencyHz': point.frequencyHz,
              'gainDb': point.gainDb,
              'vinRms': point.vinRms,
              'voutRms': point.voutRms,
              if (point.phaseDeg != null) 'phaseDeg': point.phaseDeg,
              if (point.thdPercent != null) 'thdPercent': point.thdPercent,
              if (point.measurements.isNotEmpty)
                'measurements': point.measurements,
              'valid': point.valid,
              'note': point.note,
            },
        ],
        'peakGainDb': summary.peakGainDb,
        'peakFrequencyHz': summary.peakFrequencyHz,
        'minus3DbFrequencyHz': summary.minus3DbFrequencyHz,
        'lowerMinus3DbFrequencyHz': summary.lowerMinus3DbFrequencyHz,
        'bandwidthHz': audioSweepBandwidth(data),
        'qFactor': summary.qFactor,
        'unityCrossoverHz': summary.unityCrossoverHz,
        'notes': summary.notes,
        'method': 'bode_sweep_gain',
      };
    },
  );
}

Tool<Map<String, dynamic>> _detectHum(
  AudioAnalysisContextProvider? contextProvider,
  String agentName,
) {
  return createAudioTool(
    name: 'detect_hum',
    agentName: agentName,
    description:
        'Detects mains hum in one acquired channel. It checks 50 Hz or '
        '60 Hz and their harmonics, reports each component in dBc relative '
        'to the fundamental and flags components above the supplied '
        'threshold. Omit mainsFrequencyHz to evaluate both 50 and 60 Hz. If '
        'the fundamental itself is a hum harmonic, that component is '
        'excluded and a warning is returned. Use this tool for a dedicated hum '
        'question; for arbitrary non-harmonic spurs use detect_interference, '
        'and for the complete peak table use analyze_spectral_peaks.',
    properties: {
      'channel': audioChannelProperty(
        'Channel to analyse. Omit it to use the first acquired channel.',
      ),
      'mainsFrequencyHz': audioNumberProperty(
        'Mains base frequency (50 or 60). Omit it to evaluate both.',
        minimum: 1,
        maximum: 1000,
      ),
      'thresholdDbc': audioNumberProperty(
        'Component level above which hum is reported, in dBc.',
        minimum: -200,
        maximum: 0,
      ),
      'harmonicCount': audioIntegerProperty(
        'Highest mains harmonic to check.',
        minimum: 1,
        maximum: 30,
      ),
      'fftSize': audioIntegerProperty(
        'Requested FFT size (0 = automatic largest power of two).',
        minimum: 0,
      ),
    },
    handler: (args) async {
      final context = audioContext(contextProvider);
      if (context == null) return audioContextError();
      final requested = audioStringArg(args, 'channel');
      final channel = audioChannel(context, requested);
      if (channel == null) return audioChannelError(requested);

      final spectrum = computeAudioSpectrum(
        channel,
        requestedFftSize: audioIntOr(args, 'fftSize', 0),
        peakCount: 20,
      );
      if (spectrum == null) {
        return {
          'channel': channel.label,
          'error': 'The channel has too few samples for a spectrum.',
        };
      }
      final fundamental = spectrum.metrics.fundamentalHz;
      if (!fundamental.isFinite || fundamental <= 0) {
        return {
          'channel': channel.label,
          'error': 'No fundamental frequency is available for dBc reference.',
        };
      }
      final threshold = audioDoubleOr(args, 'thresholdDbc', -60);
      final count = audioIntOr(args, 'harmonicCount', 10);
      final requestedBase = audioNumberArg(args, 'mainsFrequencyHz');
      final bases = requestedBase != null && requestedBase > 0
          ? [requestedBase]
          : [50.0, 60.0];
      final tolerance = math.max(0.5, spectrum.resolutionHz * 2);
      final warnings = <String>[];
      var best = _HumCandidate.empty();

      for (final base in bases) {
        final components = <Map<String, dynamic>>[];
        double? worst;
        for (var harmonic = 1; harmonic <= count; harmonic++) {
          final target = harmonic * base;
          if (target >= spectrum.nyquistHz) break;
          if ((fundamental - target).abs() <= tolerance * 2) {
            warnings.add(
              'the fundamental lies on the $harmonic. mains harmonic at '
              '${target.toStringAsFixed(1)} Hz; that component was excluded',
            );
            continue;
          }
          final peak = peakNearFrequency(
            spectrum,
            target,
            toleranceHz: tolerance,
          );
          if (peak == null || peak.amplitudeVpk <= 0) continue;
          final dbc = dbcRelativeToFundamental(spectrum, peak.amplitudeVpk);
          if (dbc == null) continue;
          if (worst == null || dbc > worst) worst = dbc;
          components.add({
            'harmonic': harmonic,
            'frequencyHz': peak.frequencyHz,
            'targetHz': target,
            'amplitudeVpk': peak.amplitudeVpk,
            'dbc': dbc,
            'dbfs': dbfsFromAmplitude(
              peak.amplitudeVpk,
              spectrum.fullScaleVolts,
            ),
          });
        }
        if (worst != null && worst > best.worstDbc) {
          best = _HumCandidate(
            baseFrequencyHz: base,
            worstDbc: worst,
            components: components,
          );
        }
      }

      return {
        'channel': channel.label,
        'mainsFrequencyHz': best.baseFrequencyHz,
        'humDetected': best.worstDbc >= threshold,
        'thresholdDbc': threshold,
        'worstDbc': best.worstDbc == -double.infinity ? null : best.worstDbc,
        'components': best.components,
        'fundamentalHz': fundamental,
        'resolutionHz': spectrum.resolutionHz,
        'method': 'fft_mains_harmonic_search',
        'warnings': warnings,
      };
    },
  );
}

Tool<Map<String, dynamic>> _detectInterference(
  AudioAnalysisContextProvider? contextProvider,
  String agentName,
) {
  return createAudioTool(
    name: 'detect_interference',
    agentName: agentName,
    description:
        'Finds spectral peaks that are not harmonics of the fundamental and '
        'reports them in dBc. Each peak is marked as hum-related (near a '
        '50/60 Hz harmonic) or other interference. Use thresholdDbc to '
        'control which spurs are reported; the default is −60 dBc. Use '
        'detect_hum for a dedicated 50/60 Hz hum check and analyze_spectral_peaks '
        'for the full peak table; do not run all three tools for the same '
        'question.',
    properties: {
      'channel': audioChannelProperty(
        'Channel to analyse. Omit it to use the first acquired channel.',
      ),
      'thresholdDbc': audioNumberProperty(
        'Minimum level relative to the fundamental for a reported spur.',
        minimum: -200,
        maximum: 0,
      ),
      'maxPeaks': audioIntegerProperty(
        'Maximum number of interference peaks to report.',
        minimum: 1,
        maximum: 30,
      ),
      'fftSize': audioIntegerProperty(
        'Requested FFT size (0 = automatic largest power of two).',
        minimum: 0,
      ),
    },
    handler: (args) async {
      final context = audioContext(contextProvider);
      if (context == null) return audioContextError();
      final requested = audioStringArg(args, 'channel');
      final channel = audioChannel(context, requested);
      if (channel == null) return audioChannelError(requested);

      final maxPeaks = audioIntOr(args, 'maxPeaks', 10);
      final spectrum = computeAudioSpectrum(
        channel,
        requestedFftSize: audioIntOr(args, 'fftSize', 0),
        peakCount: maxPeaks + 1,
      );
      if (spectrum == null) {
        return {
          'channel': channel.label,
          'error': 'The channel has too few samples for a spectrum.',
        };
      }
      final fundamental = spectrum.metrics.fundamentalHz;
      if (!fundamental.isFinite || fundamental <= 0) {
        return {
          'channel': channel.label,
          'error': 'No fundamental frequency is available for dBc reference.',
        };
      }
      final threshold = audioDoubleOr(args, 'thresholdDbc', -60);
      final peaks = <Map<String, dynamic>>[];
      for (final peak in spectrum.peaks.skip(1)) {
        if (_isHarmonic(peak.frequencyHz, fundamental)) continue;
        final dbc = dbcRelativeToFundamental(spectrum, peak.amplitudeVpk);
        if (dbc == null || dbc < threshold) continue;
        peaks.add({
          'frequencyHz': peak.frequencyHz,
          'amplitudeVpk': peak.amplitudeVpk,
          'dbfs': peak.dbfs,
          'dbc': dbc,
          'humRelated': _isHumRelated(peak.frequencyHz),
        });
      }
      peaks.sort((a, b) => (b['dbc'] as double).compareTo(a['dbc'] as double));
      return {
        'channel': channel.label,
        'interferenceDetected': peaks.isNotEmpty,
        'thresholdDbc': threshold,
        'fundamentalHz': fundamental,
        'peaks': peaks.take(maxPeaks).toList(),
        'noiseFloorDbfs': spectrum.metrics.noiseFloorDbfs,
        'resolutionHz': spectrum.resolutionHz,
        'method': 'fft_non_harmonic_peak_search',
        'warnings': peaks.isEmpty
            ? const ['no non-harmonic peak above the threshold']
            : const <String>[],
      };
    },
  );
}

Tool<Map<String, dynamic>> _analyzeSpectralPeaks(
  AudioAnalysisContextProvider? contextProvider,
  String agentName,
) {
  return createAudioTool(
    name: 'analyze_spectral_peaks',
    agentName: agentName,
    description:
        'Returns the strongest spectral peaks of one acquired channel with '
        'frequency, amplitude, dBFS, dBc and their relation to the '
        'fundamental (fundamental, harmonic or non-harmonic). Use it as the '
        'deterministic basis for peak and spur interpretation. For a dedicated '
        'mains-hum check prefer detect_hum; for non-harmonic interference spurs '
        'prefer detect_interference.',
    properties: {
      'channel': audioChannelProperty(
        'Channel to analyse. Omit it to use the first acquired channel.',
      ),
      'peakCount': audioIntegerProperty(
        'Number of peaks to return.',
        minimum: 1,
        maximum: 30,
      ),
      'thresholdDbc': audioNumberProperty(
        'Minimum level relative to the fundamental.',
        minimum: -200,
        maximum: 0,
      ),
      'fftSize': audioIntegerProperty(
        'Requested FFT size (0 = automatic largest power of two).',
        minimum: 0,
      ),
    },
    handler: (args) async {
      final context = audioContext(contextProvider);
      if (context == null) return audioContextError();
      final requested = audioStringArg(args, 'channel');
      final channel = audioChannel(context, requested);
      if (channel == null) return audioChannelError(requested);

      final peakCount = audioIntOr(args, 'peakCount', 10);
      final spectrum = computeAudioSpectrum(
        channel,
        requestedFftSize: audioIntOr(args, 'fftSize', 0),
        peakCount: peakCount,
      );
      if (spectrum == null) {
        return {
          'channel': channel.label,
          'error': 'The channel has too few samples for a spectrum.',
        };
      }
      final fundamental = spectrum.metrics.fundamentalHz;
      final threshold = audioDoubleOr(args, 'thresholdDbc', -120);
      final rows = <Map<String, dynamic>>[];
      for (final peak in spectrum.peaks) {
        final dbc = peak.isFundamental
            ? 0.0
            : dbcRelativeToFundamental(spectrum, peak.amplitudeVpk);
        if (dbc != null && dbc < threshold) continue;
        final harmonicNumber = peak.isFundamental || !fundamental.isFinite
            ? null
            : _harmonicNumber(peak.frequencyHz, fundamental);
        rows.add({
          'marker': peak.marker,
          'frequencyHz': peak.frequencyHz,
          'amplitudeVpk': peak.amplitudeVpk,
          'dbfs': peak.dbfs,
          'dbc': dbc,
          'relation': peak.isFundamental
              ? 'fundamental'
              : harmonicNumber != null
              ? 'harmonic'
              : 'non_harmonic',
          'harmonicNumber': harmonicNumber,
        });
      }
      return {
        'channel': channel.label,
        'fundamentalHz': fundamental.isFinite ? fundamental : null,
        'peaks': rows,
        'noiseFloorDbfs': spectrum.metrics.noiseFloorDbfs,
        'resolutionHz': spectrum.resolutionHz,
        'fftSize': spectrum.fftSize,
        'method': 'fft_peak_markers',
      };
    },
  );
}

Tool<Map<String, dynamic>> _measureBandwidth(
  AudioAnalysisContextProvider? contextProvider,
  AudioSweepProvider? sweepProvider,
  String agentName,
) {
  return createAudioTool(
    name: 'measure_bandwidth',
    agentName: agentName,
    description:
        'Measures bandwidth for a focused bandwidth question. With a sweep '
        'provider it returns the −3 dB bandwidth from the Bode gain curve; '
        'without one it falls back to a single-capture spectrum estimate: 99 % '
        'occupied bandwidth and the half-power width of the dominant peak. '
        'Use analyze_frequency_sweep or measure_frequency_response for a '
        'complete response instead of combining this tool with them. Always '
        'quote the method, because the two definitions are not interchangeable. '
        'A sweep (method auto with a sweep provider, or method sweep) requires '
        'autonomous permission and starts its own sweep; method spectrum is '
        'read-only.',
    properties: {
      'channel': audioChannelProperty(
        'Channel for the spectrum fallback. Omit it to use the first '
        'acquired channel.',
      ),
      'method': audioEnumProperty(
        'Measurement method: auto, sweep or spectrum.',
        ['auto', 'sweep', 'spectrum'],
      ),
      'startFrequencyHz': audioNumberProperty(
        'Sweep start frequency.',
        minimum: 0.001,
      ),
      'stopFrequencyHz': audioNumberProperty(
        'Sweep stop frequency.',
        minimum: 0.002,
      ),
      'pointCount': audioIntegerProperty(
        'Number of sweep points.',
        minimum: 2,
        maximum: 50,
      ),
    },
    handler: (args) async {
      final method = audioStringOr(args, 'method', 'auto');
      final notes = <String>[];
      String? sweepError;
      String? sweepErrorCode;
      String? sweepHint;
      if (method != 'spectrum' && sweepProvider != null) {
        final start = audioDoubleOr(args, 'startFrequencyHz', 20);
        final stop = audioDoubleOr(args, 'stopFrequencyHz', 20000);
        final points = audioIntOr(args, 'pointCount', 20);
        final validation = _validateSweep(start, stop, points);
        if (validation != null) return {'error': validation};
        try {
          final data = await sweepProvider(
            AudioSweepRequest(
              startFrequencyHz: start,
              stopFrequencyHz: stop,
              pointCount: points,
              useCurrentGeneratorSettings: true,
            ),
          );
          if (data != null) {
            final summary = analyzeAudioSweepGain(data);
            if (summary.hasData) {
              return {
                'method': 'bode_sweep_minus_3db',
                'source': data.source,
                'bandwidthHz': audioSweepBandwidth(data),
                'minus3DbFrequencyHz': summary.minus3DbFrequencyHz,
                'lowerMinus3DbFrequencyHz': summary.lowerMinus3DbFrequencyHz,
                'peakGainDb': summary.peakGainDb,
                'peakFrequencyHz': summary.peakFrequencyHz,
                'qFactor': summary.qFactor,
                'unityCrossoverHz': summary.unityCrossoverHz,
                'notes': summary.notes,
              };
            }
            notes.add('the sweep returned no valid gain points');
          } else {
            notes.add('the sweep provider returned no data');
          }
        } on AudioSweepException catch (error) {
          sweepError = error.message;
          sweepErrorCode = error.code;
          sweepHint = error.hint;
          notes.add('the sweep failed: ${error.message}');
        } on Object catch (error) {
          sweepError = '$error';
          sweepErrorCode = 'SWEEP_FAILED';
          notes.add('the sweep failed: $error');
        }
      }
      if (method == 'sweep') {
        return {
          'error': sweepError == null
              ? 'The Bode sweep is not available or returned no data.'
              : 'The Bode sweep failed: $sweepError',
          'error_code': ?sweepErrorCode,
          'hint': ?sweepHint,
          'notes': notes,
        };
      }

      final context = audioContext(contextProvider);
      if (context == null) return audioContextError();
      final requested = audioStringArg(args, 'channel');
      final channel = audioChannel(context, requested);
      if (channel == null) return audioChannelError(requested);
      final spectrum = computeAudioSpectrum(channel, peakCount: 20);
      if (spectrum == null) {
        return {
          'channel': channel.label,
          'error': 'The channel has too few samples for a spectrum.',
        };
      }
      final occupied = _occupiedBandwidth(spectrum);
      final halfPower = _halfPowerWidth(spectrum);
      return {
        'channel': channel.label,
        'method': 'spectrum_occupied_bandwidth',
        'occupiedBandwidthHz': occupied?.bandwidthHz,
        'occupiedBandLowerHz': occupied?.lowerHz,
        'occupiedBandUpperHz': occupied?.upperHz,
        'peakHalfPowerBandwidthHz': halfPower?.bandwidthHz,
        'peakHalfPowerLowerHz': halfPower?.lowerHz,
        'peakHalfPowerUpperHz': halfPower?.upperHz,
        'fundamentalHz': spectrum.metrics.fundamentalHz,
        'fftSize': spectrum.fftSize,
        'resolutionHz': spectrum.resolutionHz,
        'notes': [
          ...notes,
          'the spectrum fallback measures the acquired signal, not the '
              'transfer function of a device',
          if (occupied == null) '99 % occupied bandwidth is unavailable',
          if (halfPower == null) 'half-power width is unavailable',
        ],
      };
    },
  );
}

class _HumCandidate {
  const _HumCandidate({
    required this.baseFrequencyHz,
    required this.worstDbc,
    required this.components,
  });

  const _HumCandidate.empty()
    : baseFrequencyHz = null,
      worstDbc = -double.infinity,
      components = const [];

  final double? baseFrequencyHz;
  final double worstDbc;
  final List<Map<String, dynamic>> components;
}

class _BandwidthRange {
  const _BandwidthRange({
    required this.lowerHz,
    required this.upperHz,
    required this.bandwidthHz,
  });

  final double lowerHz;
  final double upperHz;
  final double bandwidthHz;
}

_BandwidthRange? _occupiedBandwidth(AudioSpectrum spectrum) {
  var total = 0.0;
  for (var k = 1; k < spectrum.binCount; k++) {
    total += spectrum.powers[k];
  }
  if (!(total > 0)) return null;
  final lowTarget = total * 0.005;
  final highTarget = total * 0.995;
  var cumulative = 0.0;
  double? lower;
  double? upper;
  for (var k = 1; k < spectrum.binCount; k++) {
    cumulative += spectrum.powers[k];
    if (lower == null && cumulative >= lowTarget) {
      lower = spectrum.frequenciesHz[k];
    }
    if (cumulative >= highTarget) {
      upper = spectrum.frequenciesHz[k];
      break;
    }
  }
  if (lower == null || upper == null || upper <= lower) return null;
  return _BandwidthRange(
    lowerHz: lower,
    upperHz: upper,
    bandwidthHz: upper - lower,
  );
}

_BandwidthRange? _halfPowerWidth(AudioSpectrum spectrum) {
  final fundamental = spectrum.metrics.fundamentalHz;
  if (!fundamental.isFinite || fundamental <= 0) return null;
  final center = (fundamental / spectrum.resolutionHz).round();
  if (center <= 0 || center >= spectrum.binCount - 1) return null;
  final halfPower = spectrum.powers[center] / 2;
  if (!(halfPower > 0)) return null;
  var lowerBin = center;
  while (lowerBin > 1 && spectrum.powers[lowerBin] > halfPower) {
    lowerBin--;
  }
  var upperBin = center;
  while (upperBin < spectrum.binCount - 2 &&
      spectrum.powers[upperBin] > halfPower) {
    upperBin++;
  }
  final lower = spectrum.frequenciesHz[lowerBin];
  final upper = spectrum.frequenciesHz[upperBin];
  if (upper <= lower) return null;
  return _BandwidthRange(
    lowerHz: lower,
    upperHz: upper,
    bandwidthHz: upper - lower,
  );
}

String? _validateSweep(double start, double stop, int points) {
  if (!start.isFinite || !stop.isFinite || start <= 0 || stop <= start) {
    return 'The sweep needs 0 < startFrequencyHz < stopFrequencyHz.';
  }
  if (points < 2 || points > 200) {
    return 'pointCount must be between 2 and 50.';
  }
  return null;
}

bool _isHarmonic(double frequency, double fundamental) =>
    _harmonicNumber(frequency, fundamental) != null;

int? _harmonicNumber(double frequency, double fundamental) {
  if (!frequency.isFinite || !fundamental.isFinite || fundamental <= 0) {
    return null;
  }
  final ratio = frequency / fundamental;
  final nearest = ratio.round();
  if (nearest < 2) return null;
  return (ratio - nearest).abs() <= 0.02 * nearest ? nearest : null;
}

bool _isHumRelated(double frequency) {
  for (final base in const [50.0, 60.0]) {
    for (var harmonic = 1; harmonic <= 10; harmonic++) {
      final target = base * harmonic;
      if ((frequency - target).abs() <= math.max(0.5, target * 0.01)) {
        return true;
      }
    }
  }
  return false;
}
