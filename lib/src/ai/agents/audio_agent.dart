import 'dart:async';

import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:meta/meta.dart';

import '../../core/logger.dart';
import '../../instrument/scope_run_state.dart';
import '../../instrument/vertical_scale.dart';
import '../audio_macro_sequence_detection.dart';
import '../cancellation.dart';
import '../sweep_measurement_detection.dart';
import '../tools/acquire_waveform_tool.dart';
import '../tools/audio/audio_tools.dart';
import '../tools/audio/macro_measurement_tool.dart';
import '../tools/fit_vertical_scale_tool.dart';
import '../tools/scpi_agent_tool.dart';
import 'instrument_agent.dart';
import 'submission_result.dart';
import 'systemprompts.dart';

/// Audio measurement specialist and sub-agent of the Waveform Agent.
///
/// The agent receives the current acquisition through injected providers,
/// runs the deterministic audio tools, and may use the InstrumentAgent for
/// live scope/generator changes when the Waveform Agent granted autonomous
/// permission. It returns one structured result through
/// `submit_audio_analysis`; the Waveform Agent presents it to the user.
///
/// The agent keeps no conversation between calls: every request starts with a
/// fresh system prompt. It caches one Bode sweep per user request so several
/// sweep tools share a single hardware run; the Waveform Agent clears the
/// cache at the start of every request.
class AudioAgent {
  static const String defaultModel = 'deepseek:deepseek-flash';

  /// Enough budget for several audio tools, instrument queries, an optional
  /// acquisition and the final submission.
  static const int defaultMaxToolCalls = 22;

  final AudioAnalysisContextProvider _contextProvider;
  final AudioSweepProvider? _sweepProvider;
  final AudioFrequencySeriesProvider? _seriesProvider;
  final MacroMeasurementPlanProvider? _macroMeasurementPlan;
  final ScopeRunStateProvider? _ensureScopeRunning;
  final bool _sweepAvailable;
  final bool _instrumentAvailable;
  final bool _acquireAvailable;
  late final List<Tool> _tools;
  late final Agent _agent;
  Map<String, dynamic>? _lastSubmission;
  final List<Map<String, dynamic>> _partialResults = <Map<String, dynamic>>[];
  AudioSweepData? _cachedSweep;
  String? _cachedSweepKey;
  bool _sweepUsedInAnalysis = false;
  CancellationToken? _activeCancelToken;
  void Function()? _onSubmissionReceived;
  bool _analysisCancelled = false;
  String _currentRequest = '';
  bool _autonomous = false;
  int _macroMeasurementCalls = 0;
  Map<String, dynamic>? _lastMacroMeasurement;
  String _originalRequest = '';
  bool _isForcedMacroSequence = false;

  /// Original user text plus the delegated request, used for deterministic
  /// routing and guard decisions.
  String get _detectionText => '$_originalRequest\n$_currentRequest';

  bool _isThdRequested() => _requestedMeasurements().contains('thdPercent');

  /// Whether the request explicitly asks for a level (Vpp/Vrms) measurement
  /// that legitimately uses the host-managed level series.
  ///
  /// The generator amplitude in a THD step also mentions Vpp; only the words
  /// level/pegel identify a level measurement here.
  bool _isLevelRequested() {
    return RegExp(
      r'\b(level|pegel)\b',
      caseSensitive: false,
    ).hasMatch(_currentRequest);
  }

  /// Parses all predefined sweep measurements named by the current request.
  ///
  /// The tool arguments stay authoritative, but this makes the requested
  /// extras deterministic even when the model omits the `measurements`
  /// argument.
  Set<String> _requestedMeasurements() =>
      detectSweepMeasurements(_detectionText);

  /// Tools registered with the agent, exposed for diagnostics and tests.
  List<String> get toolNames => _tools.map((tool) => tool.name).toList();

  /// Registered tools, exposed for diagnostics and tests.
  List<Tool> get tools => List<Tool>.unmodifiable(_tools);

  AudioAgent({
    String model = defaultModel,
    required AudioAnalysisContextProvider contextProvider,
    AudioSweepProvider? sweepProvider,
    AudioFrequencySeriesProvider? seriesProvider,
    WaveformAcquisitionProvider? acquireWaveform,
    InstrumentAgent? instrumentAgent,
    VerticalScaleFitProvider? fitVerticalScale,
    MacroMeasurementPlanProvider? macroMeasurementPlan,
    ScopeRunStateProvider? ensureScopeRunning,
    int maxToolCalls = defaultMaxToolCalls,
  }) : _contextProvider = contextProvider,
       _sweepProvider = sweepProvider,
       _seriesProvider = seriesProvider,
       _macroMeasurementPlan = macroMeasurementPlan,
       _ensureScopeRunning = ensureScopeRunning,
       _sweepAvailable = sweepProvider != null,
       _instrumentAvailable = instrumentAgent != null,
       _acquireAvailable = acquireWaveform != null {
    final audioTools = createAudioTools(
      context: contextProvider,
      sweep: _sweepProvider == null ? null : _cachedSweepProvider,
      series: _seriesProvider,
      agentName: 'AudioAgent',
      measureThdRequested: _isThdRequested,
      requestedMeasurements: _requestedMeasurements,
    );
    _tools = [
      for (final tool in audioTools) _recordingTool(tool),
      _guardedTool(
        createAcquireWaveformTool(
          acquire: acquireWaveform,
          agentName: 'AudioAgent',
        ),
      ),
      _recordingTool(
        createFitVerticalScaleTool(
          fit: fitVerticalScale,
          agentName: 'AudioAgent',
        ),
      ),
      if (instrumentAgent != null)
        _guardedTool(
          createScpiAgentTool(instrumentAgent, agentName: 'AudioAgent'),
        ),
      if (macroMeasurementPlan != null)
        _guardedTool(
          createMacroMeasurementAgentTool(
            runPlan: macroMeasurementPlan,
            autonomous: () => _autonomous,
            isCancelled: () =>
                _analysisCancelled || (_activeCancelToken?.isCancelled == true),
            cancelToken: () => _activeCancelToken,
            onResult: (result) {
              _lastMacroMeasurement = result;
            },
            canCall: () => _macroMeasurementCalls < 2,
            countCall: () => _macroMeasurementCalls++,
            agentName: 'AudioAgent',
          ),
        ),
      _guardedTool(_submissionTool()),
    ];
    _agent = Agent(
      model,
      displayName: 'AudioAgent',
      agentKey: 'audio_agent',
      maxToolCalls: maxToolCalls,
      tools: _tools,
    );
  }

  /// Runs one audio request and returns the structured submission.
  ///
  /// [autonomous] is true for a measurement the user requested. It allows the
  /// agent to change the scope/generator settings and run the sweeps that
  /// measurement needs; no separate permission question is required.
  Future<Map<String, dynamic>> analyze({
    required String request,
    bool autonomous = false,
    String? channel,
    String? focus,
    String? originalRequest,
    CancellationToken? cancelToken,
  }) async {
    _analysisCancelled = cancelToken?.isCancelled == true;
    if (_analysisCancelled) {
      return <String, dynamic>{
        'cancelled': true,
        'error': 'The audio analysis was cancelled.',
      };
    }
    final trimmed = request.trim();
    if (trimmed.isEmpty) {
      return <String, dynamic>{'error': 'The audio request is empty.'};
    }
    _currentRequest = trimmed;
    _originalRequest = originalRequest?.trim() ?? '';
    _autonomous = autonomous;
    _macroMeasurementCalls = 0;
    _lastMacroMeasurement = null;
    _isForcedMacroSequence =
        _macroMeasurementPlan != null &&
        shouldForceMacroSequence(_detectionText);

    final context = _contextProvider();
    final contextAvailable =
        context != null && context.availableChannels.isNotEmpty;
    if (!contextAvailable && _macroMeasurementPlan == null) {
      return <String, dynamic>{
        'error':
            'No usable audio acquisition is available. Acquire a waveform '
            'first.',
      };
    }

    final requestedChannel = channel?.trim();
    if (autonomous && _ensureScopeRunning != null) {
      try {
        await _ensureScopeRunning(
          triggerChannel: _channelNumber(requestedChannel),
        );
      } on Object catch (error) {
        AppLogger(
          agentName: 'AudioAgent',
          toolName: 'ensureScopeRunning',
        ).error('Scope run state failed: $error');
        return <String, dynamic>{
          'ok': false,
          'error_code': 'SCOPE_NOT_RUNNING',
          'error':
              'The oscilloscope could not be put into a running trigger '
              'mode: $error',
          'needsInput':
              'Start the oscilloscope acquisition (or check the connection) '
              'and retry the measurement.',
        };
      }
    }

    final prompt = StringBuffer();
    if (_originalRequest.isNotEmpty) {
      prompt
        ..writeln('ORIGINAL USER REQUEST:')
        ..writeln(_originalRequest)
        ..writeln();
    }
    prompt
      ..writeln('AUDIO REQUEST FROM THE WAVEFORM AGENT:')
      ..writeln(trimmed)
      ..writeln()
      ..writeln(
        'AUTONOMOUS_PERMISSION: '
        '${autonomous ? 'granted' : 'not granted'}',
      )
      ..writeln(
        'REQUESTED_CHANNEL: '
        '${requestedChannel == null || requestedChannel.isEmpty ? 'not specified' : requestedChannel}',
      )
      ..writeln(
        'FOCUS: ${focus?.trim().isNotEmpty == true ? focus!.trim() : 'full'}',
      )
      ..writeln(
        'MACRO_SEQUENCE_RUNNER: '
        '${_macroMeasurementPlan != null ? 'available' : 'not available'}',
      )
      ..writeln()
      ..writeln('CURRENT ACQUISITION CONTEXT:');
    if (contextAvailable) {
      prompt.writeln(_contextSummary(context));
    } else {
      prompt.writeln(
        'None. The macro sequence runner manages its own acquisitions. '
        'Single-value audio tools are unavailable until a waveform is '
        'acquired.',
      );
    }
    prompt.writeln(
      'Run all measurements needed for this request. If autonomous '
      'permission is granted, you may change the oscilloscope or signal '
      'generator through scpi_instrument_agent and run a Bode sweep when '
      'the measurement requires it. For an explicit multi-point sequence, '
      'call macro_agent once with the complete explicit value list or a '
      'start/stop range with a point count and the requested metrics; the '
      'host returns the point rows and sweep analysis. Call acquire_waveform '
      'once after a change. Call submit_audio_analysis exactly once with the '
      'structured result. Write the summary in the language of the request.',
    );

    _lastSubmission = null;
    _partialResults.clear();
    _sweepUsedInAnalysis = false;
    _activeCancelToken = cancelToken;
    final logger = AppLogger(agentName: 'AudioAgent', toolName: 'analyze');
    logger.log(
      'Audio analysis started '
      '(autonomous=$autonomous, channel=${requestedChannel ?? 'auto'}, '
      'chars=${trimmed.length}, forcedMacro=$_isForcedMacroSequence)',
    );
    logger.debug('Audio detection text: $_detectionText');

    String response = '';
    StreamSubscription<ChatResult<String>>? subscription;
    final done = Completer<void>();
    final chunks = <String>[];
    void cancelAnalysis() {
      _analysisCancelled = true;
      final current = subscription;
      if (current != null) {
        unawaited(current.cancel());
      }
      if (!done.isCompleted) {
        done.completeError(const _AudioAnalysisCancelled());
      }
    }

    // Stop the model stream as soon as the structured result has arrived.
    // Continuing after the submission would cost one more full model turn
    // that cannot change the result.
    _onSubmissionReceived = () {
      if (!done.isCompleted) done.complete();
    };

    try {
      subscription = _agent
          .sendStream(
            prompt.toString(),
            history: [ChatMessage.system(audioAgentSystemPrompt)],
          )
          .listen(
            (result) => chunks.add(result.output),
            onError: (Object error, StackTrace stackTrace) {
              if (!done.isCompleted) done.completeError(error, stackTrace);
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );
      cancelToken?.addListener(cancelAnalysis);
      await done.future;
      response = chunks.join().trim();
    } on _AudioAnalysisCancelled {
      logger.log('Audio analysis cancelled');
      return <String, dynamic>{
        'cancelled': true,
        'error': 'The audio analysis was cancelled.',
      };
    } on Object catch (error) {
      if (_lastSubmission != null) {
        // The submission arrived and the model stream was stopped early; the
        // resulting cancellation error is expected and must not discard the
        // structured result.
        logger.log('Audio analysis submission received; stream stopped early');
      } else {
        logger.error('Audio analysis failed: $error');
        final partial = _partialResults.length > 12
            ? _partialResults.sublist(_partialResults.length - 12)
            : List<Map<String, dynamic>>.of(_partialResults);
        if (partial.isEmpty) {
          return <String, dynamic>{
            'error': 'The AudioAgent request failed ($error).',
            ..._macroResultFields(),
          };
        }
        // A malformed structured submission (for example an unescaped quote in
        // a JSON string) must not discard measurements that already completed:
        // returning the recorded tool results lets the Waveform Agent present
        // the sweep without re-running it.
        return <String, dynamic>{
          'ok': false,
          'error':
              'The AudioAgent could not encode its structured result ($error).',
          'partialResults': partial,
          ..._macroResultFields(),
          'limitations': const [
            'The structured submission failed; the values below come from the '
                'completed tool calls and were not re-measured.',
          ],
          'needsInput':
              'Present the completed measurements from partialResults and ask '
              'whether the remaining analysis should be continued.',
        };
      }
    } finally {
      _onSubmissionReceived = null;
      cancelToken?.removeListener(cancelAnalysis);
      final current = subscription;
      if (current != null) unawaited(current.cancel());
      if (identical(_activeCancelToken, cancelToken)) {
        _activeCancelToken = null;
      }
    }

    final submission = _lastSubmission;
    if (submission == null) {
      final partial = _partialResults.length > 12
          ? _partialResults.sublist(_partialResults.length - 12)
          : List<Map<String, dynamic>>.of(_partialResults);
      logger.error(
        'AudioAgent did not submit a structured result '
        '(partial tool results=${_partialResults.length}).',
      );
      return <String, dynamic>{
        'ok': false,
        'error': 'The AudioAgent did not submit a structured result.',
        if (response.isNotEmpty) 'detail': response,
        if (partial.isNotEmpty) 'partialResults': partial,
        ..._macroResultFields(),
        'needsInput': partial.isEmpty
            ? 'The audio analysis could not be completed. Should I split it '
                  'into focused blocks?'
            : 'Some measurements completed. Should I continue with the '
                  'remaining blocks?',
        'limitations': const [
          'The AudioAgent reached its measurement limit before submitting a '
              'structured result.',
        ],
      };
    }

    final measurementCount = submission['measurements'] is List
        ? (submission['measurements'] as List).length
        : 0;
    logger.log(
      'Audio analysis completed '
      '(measurements=$measurementCount, autonomous=$autonomous)',
    );
    final hasError = submissionHasError(submission);
    final cleaned = normalizedSubmission(submission);
    final availableChannels =
        context?.availableChannels ??
        ((_lastMacroMeasurement?['availableChannels'] as List?)
                ?.cast<String>() ??
            const <String>[]);
    return <String, dynamic>{
      'ok': !hasError,
      ...cleaned,
      // The host attaches the complete sequence so the Waveform Agent can show
      // every measured point, independent of how compact the model's
      // submission is. Macro rows take precedence over a cached Bode sweep.
      if (_lastMacroMeasurement != null) ..._macroResultFields(),
      if (_lastMacroMeasurement == null &&
          _sweepUsedInAnalysis &&
          _cachedSweep != null)
        'sweepMode': _cachedSweep!.mode.name,
      if (_lastMacroMeasurement == null &&
          _sweepUsedInAnalysis &&
          _cachedSweep != null &&
          _cachedSweep!.configSummary != null)
        'sweepConfig': _cachedSweep!.configSummary,
      if (_lastMacroMeasurement == null &&
          _sweepUsedInAnalysis &&
          _cachedSweep != null)
        'sweepPoints': [
          for (final point in _cachedSweep!.points)
            {
              'frequencyHz': point.frequencyHz,
              if (point.amplitudeVpp != null)
                'amplitudeVpp': point.amplitudeVpp,
              if (point.gainDb != null) 'gainDb': point.gainDb,
              if (point.phaseDeg != null) 'phaseDeg': point.phaseDeg,
              if (point.vinRms != null) 'vinRms': point.vinRms,
              if (point.voutRms != null) 'voutRms': point.voutRms,
              if (point.vinVpp != null) 'vinVpp': point.vinVpp,
              if (point.voutVpp != null) 'voutVpp': point.voutVpp,
              if (point.thdPercent != null) 'thdPercent': point.thdPercent,
              if (point.measurements.isNotEmpty)
                'measurements': point.measurements,
              if (!point.valid) 'valid': false,
              if (point.note != null) 'note': point.note,
            },
        ],
      'autonomous': autonomous,
      'availableChannels': availableChannels,
      if (requestedChannel != null && requestedChannel.isNotEmpty)
        'requestedChannel': requestedChannel,
    };
  }

  /// Fields that attach the latest macro sequence to an analysis result.
  Map<String, dynamic> _macroResultFields() {
    final macro = _lastMacroMeasurement;
    if (macro == null) return const <String, dynamic>{};
    final analyses = macro['analyses'];
    if (analyses is List) {
      return <String, dynamic>{
        'macroMode': 'audio_analysis',
        'audioAnalyses': analyses,
        'macroSummary': macro['summary'],
        'macroWarnings': macro['warnings'],
      };
    }
    final points = macro['points'];
    if (points is! List) return const <String, dynamic>{};
    return <String, dynamic>{
      'sweepMode': macro['mode'] == 'amplitude_sweep'
          ? 'macro_amplitude'
          : 'macro_frequency',
      'sweepConfig': <String, dynamic>{
        'source': 'macro',
        'pointCount': macro['pointCount'],
        'requestedMetrics': macro['requestedMetrics'],
      },
      'sweepPoints': points,
      if (macro['analysis'] is Map) 'sweepAnalysis': macro['analysis'],
      'macroSummary': macro['summary'],
      'macroWarnings': macro['warnings'],
    };
  }

  /// Clears the sweep cache for a new user request.
  ///
  /// The Waveform Agent calls this once per request so all audio sub-agent
  /// calls within that request can share one Bode sweep, while a later
  /// request never reuses stale data.
  void clearSweepCache() {
    _cachedSweep = null;
    _cachedSweepKey = null;
    _lastMacroMeasurement = null;
  }

  /// Returns the sweep provider with a one-analysis cache.
  ///
  /// Phase is always measured so the gain, phase, group-delay and bandwidth
  /// tools can share one sweep when they use the same range and point count.
  /// The cache is cleared at the start of every user request.
  Future<AudioSweepData?> _cachedSweepProvider(
    AudioSweepRequest request,
  ) async {
    final provider = _sweepProvider;
    if (provider == null) return null;
    final cancelToken = _activeCancelToken;
    if (cancelToken?.isCancelled == true) {
      throw const AudioSweepException(
        'The Bode sweep was cancelled.',
        code: 'SWEEP_CANCELLED',
      );
    }
    final points = request.pointCount.clamp(2, 50).toInt();
    _sweepUsedInAnalysis = true;
    final effective = buildAudioAgentSweepRequest(
      request,
      cancelToken: cancelToken,
    );
    final measurementKey = (request.measurements.toList()..sort()).join(',');
    final key =
        '${effective.mode.name}|'
        '${effective.startFrequencyHz}|${effective.stopFrequencyHz}|'
        '${effective.sweepFrequencyHz}|$points|'
        '${effective.amplitudeSpacing.name}|'
        '${effective.startAmplitudeVpp}|${effective.stopAmplitudeVpp}|'
        '${effective.useCurrentGeneratorSettings}|'
        '${effective.waveform}|${effective.amplitudeVpp}|'
        '${effective.offsetV}|${effective.generatorChannel}|'
        '${effective.measureThd}|$measurementKey';
    final cached = _cachedSweep;
    if (cached != null && _cachedSweepKey == key) return cached;
    final data = await provider(effective);
    if (data != null) {
      _cachedSweep = data;
      _cachedSweepKey = key;
    }
    return data;
  }

  String _contextSummary(AudioAnalysisContext context) {
    final buffer = StringBuffer()
      ..writeln('Device: ${context.deviceName ?? 'unknown'}')
      ..writeln('ADC bits: ${context.adcBits}');
    for (final id in context.availableChannels) {
      final data = context.channels[id];
      if (data == null) continue;
      final vpp = _sampleVpp(data.samples);
      final vdiv =
          data.verticalScaleVoltsPerDiv ??
          (data.fullScaleVolts > 0
              ? data.fullScaleVolts * adcCodesPerDivision / adcFullScaleCodes
              : null);
      final assessment = vpp != null && vdiv != null && vdiv > 0
          ? assessAdcRange(vpp: vpp, vdiv: vdiv)
          : null;
      final usage = assessment?.usageFraction;
      final vppText = vpp == null ? 'unknown' : '${vpp.toStringAsFixed(6)} V';
      buffer.writeln(
        '$id: ${data.sampleCount} samples, '
        '${data.sampleRateHz.toStringAsFixed(1)} Sa/s, '
        '${data.durationSeconds.toStringAsFixed(6)} s, '
        'full scale ${data.fullScaleVolts.toStringAsFixed(6)} V, '
        'Vpp $vppText, '
        'ADC usage '
        '${usage == null ? 'unknown' : '${(usage * 100).toStringAsFixed(1)} %'}'
        '${assessment == null
            ? ''
            : assessment.shapeReliable
            ? ' (shape reliable)'
            : ' (fit the vertical scale before judging the shape)'}',
      );
    }
    buffer
      ..writeln(
        'Sweep provider registered: $_sweepAvailable'
        '${_sweepAvailable ? ' (a sweep also needs a connected signal '
                  'generator and enabled CH1/CH2 traces)' : ''}',
      )
      ..writeln('Instrument agent available: $_instrumentAvailable')
      ..writeln('Acquire waveform available: $_acquireAvailable');
    return buffer.toString();
  }

  /// Returns the numeric channel of `ch1`/`C1`/`1`, or null.
  int? _channelNumber(String? channel) {
    if (channel == null) return null;
    final match = RegExp(r'([1-4])').firstMatch(channel);
    return match == null ? null : int.parse(match.group(1)!);
  }

  Map<String, dynamic> _macroSequenceRequired(String toolName) =>
      <String, dynamic>{
        'error_code': 'USE_MACRO_SEQUENCE',
        'error':
            'This request asks for multiple distinct macro-capable metrics at '
            'every point of an explicit frequency or amplitude sequence. Call '
            'macro_agent once with the complete explicit value list, metrics, '
            'output/input channels and generator settings. Other measurement '
            'and instrument tools are disabled for this sequence.',
      };

  Tool<Map<String, dynamic>> _recordingTool(Tool<Map<String, dynamic>> tool) {
    return Tool<Map<String, dynamic>>(
      name: tool.name,
      description: tool.description,
      inputSchema: tool.inputSchema,
      onCall: (args) async {
        if (_analysisCancelled) return _cancelledToolResult();
        if (_isForcedMacroSequence) {
          final blocked = _macroSequenceRequired(tool.name);
          _partialResults.add({'tool': tool.name, 'result': blocked});
          return blocked;
        }
        if (!_autonomous && _requiresAutonomousPermission(tool.name, args)) {
          return _autonomyRequiredResult(tool.name);
        }
        // The host-managed level series switches the generator output off when
        // it finishes. It cannot measure THD, and calling it in a THD-only
        // request leaves the following measure_thd running with the output off.
        if (tool.name == 'measure_frequency_series' &&
            _isThdRequested() &&
            !_isLevelRequested()) {
          final blocked = <String, dynamic>{
            'error_code': 'SERIES_LEVEL_ONLY',
            'error':
                'measure_frequency_series measures only Vpp or Vrms levels and '
                'switches the generator output off afterwards; it cannot '
                'measure THD. For a single frequency use measure_thd; for an '
                'explicit THD frequency list use macro_agent once when it is '
                'available and autonomous, otherwise measure_thd per frequency.',
          };
          _partialResults.add({'tool': tool.name, 'result': blocked});
          return blocked;
        }
        final result = await tool.onCall(args);
        if (result is Map<String, dynamic>) {
          _partialResults.add({'tool': tool.name, 'result': result});
        }
        return result;
      },
    );
  }

  /// Blocks a tool call after the analysis has been cancelled.
  Tool<Map<String, dynamic>> _guardedTool(Tool<Map<String, dynamic>> tool) {
    return Tool<Map<String, dynamic>>(
      name: tool.name,
      description: tool.description,
      inputSchema: tool.inputSchema,
      onCall: (args) async {
        if (_analysisCancelled) return _cancelledToolResult();
        if (_isForcedMacroSequence &&
            tool.name != 'macro_agent' &&
            tool.name != 'submit_audio_analysis') {
          return _macroSequenceRequired(tool.name);
        }
        if (!_autonomous && _requiresAutonomousPermission(tool.name, args)) {
          return _autonomyRequiredResult(tool.name);
        }
        return tool.onCall(args);
      },
    );
  }

  /// Tools that change scope or generator settings and need permission.
  static const Set<String> _autonomousAudioTools = <String>{
    'fit_vertical_scale',
    'measure_frequency_series',
    'measure_frequency_response',
    'measure_phase_response',
    'measure_group_delay',
    'analyze_frequency_sweep',
    'measure_amplitude_sweep',
  };

  bool _requiresAutonomousPermission(
    String toolName,
    Map<String, dynamic> args,
  ) {
    if (_autonomousAudioTools.contains(toolName)) return true;
    if (toolName == 'measure_bandwidth') {
      return _sweepAvailable && args['method'] != 'spectrum';
    }
    return false;
  }

  Map<String, dynamic> _autonomyRequiredResult(String toolName) =>
      <String, dynamic>{
        'ok': false,
        'error_code': 'AUTONOMOUS_PERMISSION_REQUIRED',
        'error':
            '$toolName changes the oscilloscope or signal generator state and '
            'requires autonomous permission. Do not call it; return '
            'requestedAction with the exact proposed change.',
      };

  Map<String, dynamic> _cancelledToolResult() => <String, dynamic>{
    'error': 'The audio analysis was cancelled.',
    'error_code': 'CANCELLED',
  };

  Tool<Map<String, dynamic>> _submissionTool() {
    return Tool<Map<String, dynamic>>(
      name: 'submit_audio_analysis',
      description:
          'Submits the final structured audio analysis to the Waveform '
          'Agent. Call it exactly once after all measurements are complete. '
          'Include one measurement entry per reported metric with its unit, '
          'channel and method; use at most 10 entries. For a sweep report '
          'the aggregate gain/phase/bandwidth/Q metrics; the host attaches '
          'the complete point list separately as sweepPoints, so never add '
          'one entry per sweep point. Keep all '
          'strings short and free of quotation marks so the JSON encoding '
          'stays valid. Do not dump raw tool output. If the request '
          'cannot be completed, set `error` or `needsInput` and explain the '
          'limitation. The summary must be in the language of the audio '
          'request.',
      inputSchema: _submissionSchema(),
      onCall: (args) async {
        _lastSubmission = Map<String, dynamic>.from(args);
        final measurements = args['measurements'];
        final warnings = args['warnings'];
        _onSubmissionReceived?.call();
        return <String, dynamic>{
          'accepted': true,
          'measurementCount': measurements is List ? measurements.length : 0,
          'warningCount': warnings is List ? warnings.length : 0,
        };
      },
    );
  }
}

Schema _submissionSchema() => Schema.fromMap({
  'type': 'object',
  'properties': {
    'summary': {
      'type': 'string',
      'description':
          'Concise result summary in the language of the request. Lead with '
          'the measured result; do not repeat the full tool output.',
    },
    'measurements': {
      'type': 'array',
      'description':
          'One entry per measured metric. Omit metrics that could not be '
          'measured and explain them in warnings instead.',
      'items': {
        'type': 'object',
        'properties': {
          'name': {
            'type': 'string',
            'description':
                'Metric name, for example thdPercent, snrDb, gainDb, '
                'frequencyHz, rmsVolts.',
          },
          'value': {'type': 'number', 'description': 'Measured numeric value.'},
          'unit': {
            'type': 'string',
            'description': 'Unit, for example %, dB, dBFS, V, Hz, s.',
          },
          'channel': {
            'type': 'string',
            'description': 'Channel the value belongs to (ch1-ch4), if any.',
          },
          'method': {
            'type': 'string',
            'description':
                'Measurement method or tool, for example fft_thd or '
                'bode_sweep_minus_3db.',
          },
          'notes': {
            'type': 'string',
            'description': 'Short caveat or measurement limitation.',
          },
        },
        'required': ['name', 'value'],
      },
    },
    'warnings': {
      'type': 'array',
      'items': {'type': 'string'},
      'description': 'Measurement warnings and limitations.',
    },
    'limitations': {
      'type': 'array',
      'items': {'type': 'string'},
      'description': 'Known limits such as FFT resolution or 8-bit ADC.',
    },
    'toolsUsed': {
      'type': 'array',
      'items': {'type': 'string'},
      'description': 'Audio and instrument tools used for this result.',
    },
    'requestedAction': {
      'type': 'object',
      'description':
          'A change or extra step that requires the Waveform Agent or user. '
          'Use it when autonomous permission is not granted or the action '
          'needs a decision.',
      'properties': {
        'type': {
          'type': 'string',
          'enum': [
            'instrument_change',
            'generator_change',
            'sweep',
            'acquire',
            'user_input',
          ],
        },
        'description': {'type': 'string'},
        'channel': {'type': 'string'},
        'parameter': {'type': 'string'},
        'value': {'type': 'string'},
        'unit': {'type': 'string'},
        'reason': {'type': 'string'},
      },
      'required': ['type', 'description'],
    },
    'needsInput': {
      'type': 'string',
      'description':
          'One specific question for the user when the measurement cannot '
          'continue without information.',
    },
    'error': {
      'type': 'string',
      'description':
          'Set when the request cannot be fulfilled at all. Explain why.',
    },
  },
  'required': ['summary'],
});

/// Thrown internally when the chat request cancels the audio analysis.
class _AudioAnalysisCancelled implements Exception {
  const _AudioAnalysisCancelled();
}

/// Peak-to-peak voltage of a finite sample set, or null without samples.
double? _sampleVpp(Iterable<double> samples) {
  var min = double.infinity;
  var max = double.negativeInfinity;
  var found = false;
  for (final value in samples) {
    if (!value.isFinite) continue;
    found = true;
    if (value < min) min = value;
    if (value > max) max = value;
  }
  if (!found) return null;
  return max - min;
}

/// Builds the sweep request used by the AudioAgent's one-sweep cache.
///
/// The extra measurement list and the THD flag must survive this conversion;
/// dropping them silently disables every per-point value for all sweep tools.
@visibleForTesting
AudioSweepRequest buildAudioAgentSweepRequest(
  AudioSweepRequest request, {
  CancellationToken? cancelToken,
}) {
  return AudioSweepRequest(
    mode: request.mode,
    startFrequencyHz: request.startFrequencyHz,
    stopFrequencyHz: request.stopFrequencyHz,
    sweepFrequencyHz: request.sweepFrequencyHz,
    amplitudeSpacing: request.amplitudeSpacing,
    startAmplitudeVpp: request.startAmplitudeVpp,
    stopAmplitudeVpp: request.stopAmplitudeVpp,
    pointCount: request.pointCount.clamp(2, 50).toInt(),
    measurePhase: true,
    measureThd: request.measureThd,
    measurements: request.measurements,
    useCurrentGeneratorSettings: request.useCurrentGeneratorSettings,
    waveform: request.waveform,
    amplitudeVpp: request.amplitudeVpp,
    offsetV: request.offsetV,
    generatorChannel: request.generatorChannel,
    cancelToken: cancelToken,
  );
}
