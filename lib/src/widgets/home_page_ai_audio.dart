part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeAiAudio on _OsciHomePageState {
  /// `analyze_waveform_faults` provider for the Waveform AI.
  ///
  /// The analysis runs on the complete raw acquisition, not on the decimated
  /// display copy. A background isolate keeps the UI responsive for long
  /// records.
  /// Builds the audio analysis snapshot for the AudioAgent.
  ///
  /// The snapshot contains every acquired channel as a uniformly sampled
  /// voltage record. The known leading acquisition artifact is removed and
  /// the full scale is derived from V/div, matching the spectrum analysis.
  AudioAnalysisContext? _audioAnalysisContextForAi() {
    final raw = _lastRawData;
    if (!_waveformAcquired || raw == null) return null;
    final channels = <String, AudioChannelData>{};
    for (final id in const ['ch1', 'ch2', 'ch3', 'ch4']) {
      final bytes = switch (id) {
        'ch1' => raw.ch1Raw,
        'ch2' => raw.ch2Raw,
        'ch3' => raw.ch3Raw,
        'ch4' => raw.ch4Raw,
        _ => null,
      };
      final vdiv = _rawVdiv(raw, id);
      final voffset = _rawVoffset(raw, id);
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
      for (var i = 0; i < count; i++) {
        samples[i] = voltages[start + i];
      }
      channels[id] = AudioChannelData(
        label: id,
        samples: samples,
        sampleRateHz: raw.effectiveSampleRate,
        fullScaleVolts: adcFullScaleCodes * vdiv / 25.0,
        verticalScaleVoltsPerDiv: vdiv,
        verticalOffsetVolts: voffset,
        leadingSamplesRemoved: start,
      );
    }
    if (channels.isEmpty) return null;
    return AudioAnalysisContext(
      channels: channels,
      deviceName: _deviceName ?? _ipAddress,
      adcBits: 8,
    );
  }

  /// Puts the oscilloscope into a running trigger mode before an AudioAgent
  /// measurement.
  Future<void> _ensureScopeRunningForAi({int? triggerChannel}) async {
    final instrument = await _getInstrument();
    if (instrument == null) {
      throw const ScopeRunStateException('The oscilloscope is not connected.');
    }
    await ensureScopeRunning(
      query: instrument.queryString,
      write: instrument.writeString,
      triggerChannel: triggerChannel,
      source: 'AudioAgent',
    );
  }

  /// Runs a Bode sweep for the AudioAgent's sweep-based tools.
  ///
  /// The sweep uses a dedicated service so the Bode panel keeps its own
  /// state. The generator detector and panel are paused during the sweep,
  /// and the service restores the scope state in its own cleanup path.
  ///
  /// Throws [AudioSweepException] with the concrete cause when the sweep
  /// cannot run, so the audio tools can report the missing prerequisite
  /// instead of a generic "not available" message.
  Future<AudioSweepData?> _audioSweepForAi(AudioSweepRequest request) async {
    final generator = _sigGenService;
    if (generator == null) {
      throw const AudioSweepException(
        'The signal generator is not configured. Select a JDS6600 or FY6900 '
        'in the settings before starting a Bode sweep.',
        code: 'SWEEP_NO_GENERATOR',
      );
    }
    if (!generator.isConnected) {
      throw const AudioSweepException(
        'The signal generator is not connected. Check its USB connection and '
        'the selected serial port, then retry the sweep.',
        code: 'SWEEP_GENERATOR_OFFLINE',
      );
    }
    if (_bodeIsRunning) {
      throw const AudioSweepException(
        'Another Bode sweep is already running. Wait for it to finish, then '
        'retry the sweep.',
        code: 'SWEEP_BUSY',
      );
    }
    final cancelToken = request.cancelToken;
    if (cancelToken?.isCancelled == true) {
      throw const AudioSweepException(
        'The Bode sweep was cancelled.',
        code: 'SWEEP_CANCELLED',
      );
    }
    final requestedPoints = request.pointCount;
    final points = requestedPoints.clamp(2, 50).toInt();
    final amplitudeSweep = request.mode == AudioSweepMode.amplitude;
    final generatorChannel = request.generatorChannel;
    // The sweep changes the generator waveform, frequency, amplitude and
    // offset. Refresh and snapshot them so the host can restore them without a
    // separate agent tool round trip after the sweep.
    try {
      await generator.refreshAll();
    } on Object catch (error) {
      AppLogger().warning('Generator refresh before Bode sweep failed: $error');
    }
    final generatorBefore = generator.channel(generatorChannel);
    final service = BodePlotService(
      signalGenerator: generator,
      scope: Vxi11BodeScope(_getInstrument),
    );
    void stopSweep() {
      unawaited(service.stop());
    }

    cancelToken?.addListener(stopSweep);
    _bodeIsRunning = true;
    _sigGenDetector?.setPaused(true);
    generator.setPanelActive(false);
    if (mounted) _setState(() {});
    try {
      final useCurrentSettings =
          !amplitudeSweep && request.useCurrentGeneratorSettings;
      final currentSettings = generator.channel(generatorChannel);
      final parsedWaveform = Jds6600Waveform.fromScpi(request.waveform);
      final Jds6600Waveform effectiveWaveform;
      final double effectiveOffset;
      final double frequencySweepAmplitude;
      if (amplitudeSweep) {
        if (parsedWaveform == null) {
          throw AudioSweepException(
            'The generator waveform "${request.waveform}" is not supported.',
            code: 'SWEEP_INVALID_WAVEFORM',
          );
        }
        final frequency = request.sweepFrequencyHz;
        if (!frequency.isFinite || frequency <= 0) {
          throw const AudioSweepException(
            'The amplitude sweep needs a positive fixed frequency.',
            code: 'SWEEP_INVALID_FREQUENCY',
          );
        }
        final start = request.startAmplitudeVpp;
        final stop = request.stopAmplitudeVpp;
        if (!start.isFinite || start < 0.1) {
          throw const AudioSweepException(
            'The amplitude sweep needs a start amplitude of at least '
            '0.1 Vpp.',
            code: 'SWEEP_INVALID_AMPLITUDE',
          );
        }
        if (!stop.isFinite || stop <= start) {
          throw const AudioSweepException(
            'The amplitude sweep stop amplitude must be above the start '
            'amplitude.',
            code: 'SWEEP_INVALID_AMPLITUDE',
          );
        }
        effectiveWaveform = parsedWaveform;
        effectiveOffset = request.offsetV ?? 0;
        frequencySweepAmplitude = start;
      } else {
        if (!useCurrentSettings && parsedWaveform == null) {
          throw AudioSweepException(
            'The generator waveform "${request.waveform}" is not supported.',
            code: 'SWEEP_INVALID_WAVEFORM',
          );
        }
        final amplitude = useCurrentSettings
            ? currentSettings.amplitudeVpp
            : request.amplitudeVpp;
        if (amplitude == null || !amplitude.isFinite || amplitude <= 0) {
          throw const AudioSweepException(
            'The generator amplitude is not usable. Set a positive amplitude '
            'or keep a configured generator signal.',
            code: 'SWEEP_INVALID_AMPLITUDE',
          );
        }
        effectiveWaveform = useCurrentSettings
            ? currentSettings.waveform
            : parsedWaveform!;
        effectiveOffset = useCurrentSettings
            ? currentSettings.offsetV
            : (request.offsetV ?? 0);
        frequencySweepAmplitude = amplitude;
      }
      final measurements = request.measurements
          .map(BodeMetric.fromKey)
          .whereType<BodeMetric>()
          .toSet();
      if (request.measureThd) measurements.add(BodeMetric.thdPercent);
      // THD, THD+N, SNR and SINAD are spectral values, so they always run in
      // frequency-analysis mode; a gain/phase sweep uses the time domain.
      final frequencyAnalysis =
          request.measureThd ||
          measurements.any((metric) => metric.requiresFrequencyAnalysis);
      AppLogger(agentName: 'AudioSweep', toolName: 'request').log(
        amplitudeSweep
            ? 'Amplitude sweep request: frequency=${request.sweepFrequencyHz} '
                  'Hz, start=${request.startAmplitudeVpp} Vpp, '
                  'stop=${request.stopAmplitudeVpp} Vpp, points=$points, '
                  'waveform=${effectiveWaveform.name}, '
                  'offset=$effectiveOffset V, '
                  'generatorChannel=$generatorChannel, '
                  'measureThd=${request.measureThd}, '
                  'analysis=${frequencyAnalysis ? 'frequency' : 'time'}, '
                  'measurements=${measurements.map((metric) => metric.key).join('|')}'
            : 'Sweep request: start=${request.startFrequencyHz} Hz, '
                  'stop=${request.stopFrequencyHz} Hz, points=$points, '
                  'useCurrentGeneratorSettings=$useCurrentSettings, '
                  'waveform=${effectiveWaveform.name}, '
                  'amplitude=$frequencySweepAmplitude Vpp, '
                  'offset=$effectiveOffset V, '
                  'generatorChannel=$generatorChannel, '
                  'measureThd=${request.measureThd}, '
                  'analysis=${frequencyAnalysis ? 'frequency' : 'time'}, '
                  'measurements=${measurements.map((metric) => metric.key).join('|')}',
      );
      await service.start(
        BodeConfig(
          mode: amplitudeSweep
              ? BodeMode.amplitudeSweep
              : BodeMode.frequencySweep,
          startFrequencyHz: request.startFrequencyHz,
          stopFrequencyHz: request.stopFrequencyHz,
          sweepFrequencyHz: request.sweepFrequencyHz,
          pointCount: points,
          spacing: request.spacing == AudioSweepSpacing.logarithmic
              ? BodeSpacing.logarithmic
              : BodeSpacing.linear,
          amplitudeSpacing:
              request.amplitudeSpacing == AudioSweepSpacing.logarithmic
              ? BodeSpacing.logarithmic
              : BodeSpacing.linear,
          measurePhase: amplitudeSweep ? false : request.measurePhase,
          measureThd: request.measureThd,
          measurements: measurements,
          amplitudeVpp: frequencySweepAmplitude,
          startAmplitudeVpp: request.startAmplitudeVpp,
          stopAmplitudeVpp: request.stopAmplitudeVpp,
          offsetV: effectiveOffset,
          waveform: effectiveWaveform,
          useCurrentGeneratorSettings: useCurrentSettings,
          settling: const Duration(milliseconds: 1000),
          vinChannel: 1,
          voutChannel: 2,
          generatorChannel: generatorChannel,
          turnOffOutputsAfterSweep: true,
        ),
      );
      if (service.status == BodeStatus.error) {
        throw AudioSweepException(
          service.errorMessage ?? 'The Bode sweep failed.',
          code: 'SWEEP_FAILED',
          hint:
              'The sweep needs a connected signal generator, the generator '
              'signal on CH1 (Vin) and the DUT output on CH2 (Vout). The '
              'scope traces are enabled by the sweep.',
        );
      }
      if (service.status == BodeStatus.cancelled) {
        throw const AudioSweepException(
          'The Bode sweep was cancelled.',
          code: 'SWEEP_CANCELLED',
        );
      }
      if (service.status != BodeStatus.completed) {
        throw AudioSweepException(
          'The Bode sweep did not complete (status: ${service.status.name}).',
          code: 'SWEEP_INCOMPLETE',
        );
      }
      if (service.points.isEmpty) {
        throw const AudioSweepException(
          'The Bode sweep completed without any measurement points.',
          code: 'SWEEP_EMPTY',
        );
      }
      return AudioSweepData(
        mode: request.mode,
        points: [
          for (final point in service.points)
            AudioSweepPoint(
              frequencyHz: point.frequencyHz,
              amplitudeVpp: point.amplitudeVpp,
              gainDb: point.gainDb,
              phaseDeg: point.phaseDeg,
              vinRms: point.vinRms,
              voutRms: point.voutRms,
              vinVpp: point.vinVpp,
              voutVpp: point.voutVpp,
              thdPercent: point.thdPercent ?? point.measurements['thdPercent'],
              measurements: point.measurements,
              valid: point.valid,
              note: point.note,
            ),
        ],
        source: amplitudeSweep ? 'bode_amplitude_sweep' : 'bode_sweep',
        frequencyAnalysis: frequencyAnalysis,
        configSummary: amplitudeSweep
            ? '${request.sweepFrequencyHz} Hz fixed, '
                  '${request.startAmplitudeVpp}…${request.stopAmplitudeVpp} '
                  'Vpp, $points points'
                  '${points != requestedPoints ? ' (clamped from $requestedPoints)' : ''}, '
                  'waveform=${effectiveWaveform.name}, '
                  'offset $effectiveOffset V, '
                  'spacing=${request.amplitudeSpacing.name}, '
                  'generator=configured, '
                  'analysis=${frequencyAnalysis ? 'frequency' : 'time'}'
            : '${request.startFrequencyHz}…${request.stopFrequencyHz} Hz, '
                  '$points points'
                  '${points != requestedPoints ? ' (clamped from $requestedPoints)' : ''}, '
                  'phase=${request.measurePhase}, '
                  'generator=${useCurrentSettings ? 'current' : 'configured'} '
                  '(${effectiveWaveform.name}, $frequencySweepAmplitude Vpp, '
                  'offset $effectiveOffset V), '
                  'analysis=${frequencyAnalysis ? 'frequency' : 'time'}',
      );
    } on AudioSweepException {
      rethrow;
    } on Object catch (error) {
      AppLogger().warning('Audio sweep for AI failed: $error');
      throw AudioSweepException(
        'The Bode sweep failed: $error',
        code: 'SWEEP_FAILED',
      );
    } finally {
      cancelToken?.removeListener(stopSweep);
      _bodeIsRunning = false;
      _sigGenDetector?.setPaused(false);
      generator.setPanelActive(_sigGenWindowCoordinator.isOpen);
      // Restore the pre-sweep generator parameters here so the agent does not
      // need an extra generator tool call after the sweep. Outputs stay off
      // for safety (the sweep config above uses turnOffOutputsAfterSweep).
      try {
        await generator.setWaveform(generatorChannel, generatorBefore.waveform);
        await generator.setAmplitude(
          generatorChannel,
          generatorBefore.amplitudeVpp,
        );
        await generator.setOffset(generatorChannel, generatorBefore.offsetV);
        await generator.setFrequency(
          generatorChannel,
          generatorBefore.frequencyHz,
        );
      } on Object catch (error) {
        AppLogger().warning(
          'Generator restore after Bode sweep failed: $error',
        );
      }
      service.dispose();
      if (mounted) _setState(() {});
    }
  }

  /// Runs a host-managed level series at explicit frequencies for the
  /// AudioAgent. The service configures the generator, adjusts the scope and
  /// restores both afterwards.
  Future<AudioFrequencySeriesData?> _audioFrequencySeriesForAi(
    AudioFrequencySeriesRequest request,
  ) async {
    final generator = _sigGenService;
    if (generator == null) {
      throw const AudioFrequencySeriesException(
        'The signal generator is not configured. Select a JDS6600 or FY6900 '
        'in the settings before starting a frequency series.',
        code: 'SERIES_NO_GENERATOR',
      );
    }
    if (!generator.isConnected) {
      throw const AudioFrequencySeriesException(
        'The signal generator is not connected. Check its USB connection and '
        'the selected serial port, then retry.',
        code: 'SERIES_GENERATOR_OFFLINE',
      );
    }
    final channel = int.tryParse(
      request.channel.replaceAll(RegExp(r'[^0-9]'), ''),
    );
    if (channel == null || channel < 1 || channel > 4) {
      throw const AudioFrequencySeriesException(
        'Choose a scope channel between ch1 and ch4.',
        code: 'SERIES_INVALID_CHANNEL',
      );
    }

    _sigGenDetector?.setPaused(true);
    generator.setPanelActive(false);
    if (mounted) _setState(() {});
    try {
      final service = FrequencySeriesService(
        signalGenerator: generator,
        scope: Vxi11FrequencySeriesScope(_getInstrument),
      );
      final waveform = Jds6600Waveform.fromScpi(request.waveform);
      if (!request.useCurrentSettings && waveform == null) {
        throw AudioFrequencySeriesException(
          'The generator waveform "${request.waveform}" is not supported.',
          code: 'SERIES_INVALID_WAVEFORM',
        );
      }
      final result = await service.run(
        FrequencySeriesConfig(
          frequenciesHz: request.frequenciesHz,
          channel: channel,
          quantity: request.quantity,
          amplitudeVpp: request.amplitudeVpp,
          waveform: waveform ?? Jds6600Waveform.sine,
          useCurrentGeneratorSettings: request.useCurrentSettings,
          generatorChannel: request.generatorChannel,
          settling: Duration(milliseconds: request.settlingMs),
        ),
        cancelToken: request.cancelToken,
      );
      final unit = request.quantity == 'vrms' ? 'Vrms' : 'Vpp';
      return AudioFrequencySeriesData(
        points: [
          for (final point in result.points)
            AudioFrequencySeriesPoint(
              frequencyHz: point.frequencyHz,
              value: point.value,
              unit: unit,
              valid: point.valid,
              note: point.note,
            ),
        ],
        quantity: result.quantity,
        configSummary: result.configSummary,
      );
    } on AudioFrequencySeriesException catch (error) {
      AppLogger().warning(
        'Frequency series for AI failed: ${error.code}: ${error.message}',
      );
      rethrow;
    } on Object catch (error) {
      AppLogger().warning('Frequency series for AI failed: $error');
      throw AudioFrequencySeriesException(
        'The frequency series failed: $error',
        code: 'SERIES_FAILED',
      );
    } finally {
      _sigGenDetector?.setPaused(false);
      generator.setPanelActive(_sigGenWindowCoordinator.isOpen);
      if (mounted) _setState(() {});
    }
  }
}
