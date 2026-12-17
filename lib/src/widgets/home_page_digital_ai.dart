part of 'home_page.dart';

// Digital Panel AI assistant: analyzer providers and refresh handling.
//
// The providers read the current digital acquisition and the user-assigned
// line labels. They never change the acquisition; the assistant changes the
// instrument only through the SCPI sub-agent after a confirmation.

extension _HomeDigitalAi on _OsciHomePageState {
  /// Label of a digital line, or `null` when it has none.
  String? _digitalLineLabel(int channel) {
    if (channel < 0 || channel >= _digitalChannelLabels.length) return null;
    final label = _digitalChannelLabels[channel]?.trim();
    return label == null || label.isEmpty ? null : label;
  }

  /// Map of every non-empty line label, keyed by `D<n>`.
  Map<String, String> _digitalLineLabelsJson() {
    final labels = <String, String>{};
    for (var channel = 0; channel < _digitalChannelLabels.length; channel++) {
      final label = _digitalLineLabel(channel);
      if (label != null) labels[digitalChannelName(channel)] = label;
    }
    return labels;
  }

  /// Error result when no digital or analog acquisition is available.
  Map<String, dynamic>? _analyzerNoAcquisitionError() {
    final controller = _digitalController;
    if (controller.lastRaw == null || !controller.hasAnyLogicTrace) {
      return <String, dynamic>{
        'error':
            'No acquisition is available. Switch on at least one analog or '
            'digital channel and press Refresh in the Digital Panel first.',
      };
    }
    if (controller.timebase == null) {
      return <String, dynamic>{
        'error':
            'The current digital acquisition has no time base. Refresh the '
            'Digital Panel first.',
      };
    }
    return null;
  }

  /// Resolves a channel token, a protocol role name or a user label.
  ///
  /// The resolution order is: Dn/number, then the protocol role from the
  /// current decode assignment (SCLK, CS, MOSI, MISO, BCLK, WS, SD, RX, TX),
  /// then the user-assigned line labels. This prevents the assistant from
  /// guessing the Dn mapping of a protocol role.
  int? _resolveLineToken(Object? token) => resolveDigitalLineToken(
    token,
    assignment: _digitalController.activeProtocolAssignment,
    labels: _digitalChannelLabels,
  );

  /// Returns the invalid tokens of a channel list, or an empty list.
  List<String> _invalidLineTokens(Iterable<String> tokens) => <String>[
    for (final token in tokens)
      if (_resolveLineToken(token) == null) token,
  ];

  /// Resolves channel tokens, roles or labels to unique channel indices.
  List<int> _resolveLineTokens(Iterable<String> tokens) {
    final channels = <int>[];
    for (final token in tokens) {
      final channel = _resolveLineToken(token);
      if (channel == null || channels.contains(channel)) continue;
      channels.add(channel);
    }
    return channels;
  }

  /// Lists the lines with data and their labels for error messages.
  ///
  /// This lets the assistant correct a wrong line name or label without a
  /// second summary call.
  String _availableLinesHint(DigitalCapture capture) {
    final parts = <String>[];
    for (var channel = 0; channel < capture.channelCount; channel++) {
      if (!capture.isChannelPresent(channel)) continue;
      final label = _digitalLineLabel(channel);
      parts.add(
        label == null
            ? digitalChannelName(channel)
            : '${digitalChannelName(channel)} ($label)',
      );
    }
    return parts.isEmpty
        ? 'No line with data is available.'
        : 'Lines with data: ${parts.join(', ')}.';
  }

  /// Acquisition start and end in seconds, for window diagnostics.
  (double?, double?) _acquisitionTimeRange(DigitalCapture capture) {
    final timebase = capture.timebase;
    if (timebase == null || timebase.pointCount <= 0) return (null, null);
    return (
      timebase.startTime,
      timebase.timeForSample(timebase.pointCount - 1),
    );
  }

  /// Loads the user manual for the Digital Panel assistant's help tool.
  ///
  /// The manual is loaded asynchronously at startup and attached to the chat
  /// controller. When it arrives after the agent was configured, the
  /// controller recreates the agent so the `help_agent` tool becomes
  /// available.
  Future<void> _loadDigitalPanelHelpManual() async {
    try {
      final manual = await rootBundle.loadString(
        'assets/manuals/sds_manual.md',
      );
      if (!mounted || manual.trim().isEmpty) return;
      _digitalPanelChatController.attachHelpManual(manual);
    } on Object catch (error) {
      AppLogger(agentName: 'DigitalPanelAgent', toolName: 'loadManual').warning(
        'The user manual for the Digital Panel assistant could not be '
        'loaded: $error',
      );
    }
  }

  /// Runs one AnalyzerData request for the Digital Panel assistant.
  Future<Map<String, dynamic>> _analyzerDataForAi(
    AnalyzerDataRequest request,
  ) async {
    final noData = _analyzerNoAcquisitionError();
    if (noData != null) return noData;
    final capture = _digitalController.protocolCapture;
    final labels = List<String?>.of(_digitalChannelLabels);
    switch (request.action) {
      case AnalyzerDataAction.summary:
        return _analyzerSummaryForAi(capture, labels);
      case AnalyzerDataAction.transitions:
        return _analyzerTransitionsForAi(capture, request);
      case AnalyzerDataAction.levels:
        return _analyzerLevelsForAi(capture, labels, request);
      case AnalyzerDataAction.decode:
        return _analyzerDecodeForAi(labels, request);
    }
  }

  Map<String, dynamic> _analyzerSummaryForAi(
    DigitalCapture capture,
    List<String?> labels,
  ) {
    final controller = _digitalController;
    final activeChannels = <int>[];
    final lines = <Map<String, dynamic>>[];
    final linesWithoutData = <String>[];
    for (var channel = 0; channel < capture.channelCount; channel++) {
      if (capture.isChannelPresent(channel)) {
        activeChannels.add(channel);
        lines.add(
          digitalSignalStatistics(
            capture,
            channel,
            label: _digitalLineLabel(channel),
          ),
        );
      } else {
        linesWithoutData.add(digitalChannelName(channel));
      }
    }
    final visibleLines = <String>[
      for (
        var channel = 0;
        channel < controller.channelVisible.length;
        channel++
      )
        if (controller.channelVisible[channel]) digitalChannelName(channel),
      for (var analog = 0; analog < controller.analogChannelCount; analog++)
        if (analog < controller.analogChannelVisible.length &&
            controller.analogChannelVisible[analog])
          digitalChannelName(channelIndexForAnalog(analog)),
    ];
    final timebase = controller.timebase;
    final (timeRangeStart, timeRangeEnd) = _acquisitionTimeRange(capture);
    final thresholds = <String, dynamic>{
      'lowGroupL8': _digitalThresholdJson(controller.lowThreshold),
      'highGroupH8': _digitalThresholdJson(controller.highThreshold),
    };
    final decode = controller.activeProtocolDecode;
    final detection = controller.protocolDetection;
    final assignment = controller.activeProtocolAssignment;
    final decodeSettings = controller.decodeSettings;
    final boundary = _decodeBoundaryForAi(capture, assignment);
    return <String, dynamic>{
      'available': activeChannels.isNotEmpty,
      'acquisition': <String, dynamic>{
        'digitalEnabled': controller.digitalEnabled,
        'timebaseSecondsPerDiv': controller.tdDiv,
        'triggerDelaySeconds': controller.trdl,
        'sampleRatePerSecond': controller.sampleRate,
        'recordPoints': controller.recordPoints,
        'transferredPoints': controller.transferredPoints,
        'acquiredAt': controller.acquiredAt?.toIso8601String(),
        'startTimeSeconds': timeRangeStart ?? timebase?.startTime,
        'endTimeSeconds': timeRangeEnd,
        'sampleIntervalSeconds': timebase?.sampleInterval,
        'thresholds': thresholds,
      },
      'activeLines': <String>[
        for (final channel in activeChannels) digitalChannelName(channel),
      ],
      'lines': lines,
      'linesWithoutData': linesWithoutData,
      'visibleLines': visibleLines,
      'labels': _digitalLineLabelsJson(),
      'decode': <String, dynamic>{
        'enabled': decodeSettings.enabled,
        'autoDetect': decodeSettings.autoDetect,
        'protocolSetting': decodeSettings.protocol.label,
        'assignmentSource': decodeSettings.assignment != null
            ? 'manual'
            : (detection != null ? 'auto' : 'none'),
        'hasDecode': decode != null,
        if (assignment != null)
          'roles': <Map<String, dynamic>>[
            for (final entry in assignment.channels.entries)
              <String, dynamic>{
                'role': protocolRoleDisplayLabel(entry.key, assignment),
                'channel': digitalChannelName(entry.value),
                'label': _digitalLineLabel(entry.value),
              },
          ],
        if (assignment != null && assignment.protocol == DigitalProtocol.can)
          'lineMode': assignment.hasRole(ProtocolRole.canLow)
              ? 'differential'
              : 'single',
        if (boundary != null) 'boundary': boundary,
        if (decode != null) ...<String, dynamic>{
          'protocol': decode.assignment.protocol.label,
          'frameCount': decode.frameCount,
          'framesPerSecond': decode.framesPerSecond,
          'wordLength': decode.wordLength,
          'decodedItemCount': decode.items.length,
          'warnings': decode.warnings,
        },
        if (detection != null) ...<String, dynamic>{
          'detectionConfidence': detection.confidence,
          'detectionEvidence': detection.evidence,
          'detectionWarnings': detection.warnings,
        },
      },
      'note':
          'Values come from the last digital acquisition. After a scope '
          'change the record is stale until the user presses Refresh.',
    };
  }

  Map<String, dynamic> _digitalThresholdJson(DigitalGroupThreshold threshold) {
    return <String, dynamic>{
      'family': threshold.family.label,
      'customVolts': threshold.family == DigitalLogicFamily.custom
          ? threshold.customVolts
          : null,
    };
  }

  /// Truncation summary of the lines used by [assignment].
  ///
  /// A line that is not at its idle level at the record start or end is cut
  /// by the capture window. Its partial frames are truncated, not faulty.
  Map<String, dynamic>? _decodeBoundaryForAi(
    DigitalCapture capture,
    ProtocolAssignment? assignment,
  ) {
    if (assignment == null || assignment.channels.isEmpty) return null;
    final lines = <String>[];
    var truncatedAtStart = false;
    var truncatedAtEnd = false;
    for (final entry in assignment.channels.entries) {
      final info = digitalLineBoundaryInfo(capture, entry.value);
      if (info == null || info['truncated'] != true) continue;
      if (info['truncatedAtStart'] == true) truncatedAtStart = true;
      if (info['truncatedAtEnd'] == true) truncatedAtEnd = true;
      lines.add(
        '${digitalChannelName(entry.value)} '
        '(${protocolRoleDisplayLabel(entry.key, assignment)})',
      );
    }
    if (lines.isEmpty) return <String, dynamic>{'truncated': false};
    return <String, dynamic>{
      'truncated': true,
      'truncatedAtStart': truncatedAtStart,
      'truncatedAtEnd': truncatedAtEnd,
      'lines': lines,
      'note':
          'The capture window cuts the signal at the record boundary. Frames '
          'and transitions at the boundary are truncated, not faulty. '
          'Re-acquire with a longer timebase or record, or move the trigger '
          'position, to see the complete activity.',
    };
  }

  Map<String, dynamic> _analyzerTransitionsForAi(
    DigitalCapture capture,
    AnalyzerDataRequest request,
  ) {
    final invalid = _invalidLineTokens(request.channels);
    if (invalid.isNotEmpty) {
      return <String, dynamic>{
        'error':
            'Invalid line name(s): ${invalid.join(', ')}. Use D0 to D15, '
            'CH1 to CH4 (CH1-CH2 on a two-channel instrument), a protocol '
            'role or the line label. ${_availableLinesHint(capture)}',
      };
    }
    final requested = _resolveLineTokens(request.channels);
    final channels = requested.isEmpty ? capture.activeChannels : requested;
    if (channels.isEmpty) {
      return <String, dynamic>{
        'error': 'No line with data is available in the current acquisition.',
      };
    }
    final entries = <Map<String, dynamic>>[];
    for (final channel in channels) {
      final series = digitalEdges(
        capture,
        channel,
        edge: request.edge,
        startSeconds: request.startSeconds,
        endSeconds: request.endSeconds,
        maxEdges: request.maxItems,
      );
      entries.add(<String, dynamic>{
        'channel': digitalChannelName(channel),
        'label': _digitalLineLabel(channel),
        'edge': request.edge,
        'edgeCount': series.totalCount,
        'truncated': series.truncated,
        'fullResolution': series.fullResolution,
        'timingResolutionSeconds': series.resolutionSeconds,
        'edges': <Map<String, dynamic>>[
          for (final edge in series.edges) edge.toJson(),
        ],
      });
    }
    return <String, dynamic>{
      'action': 'transitions',
      'window': <String, dynamic>{
        'startSeconds': request.startSeconds,
        'endSeconds': request.endSeconds,
      },
      'lines': entries,
    };
  }

  Map<String, dynamic> _analyzerLevelsForAi(
    DigitalCapture capture,
    List<String?> labels,
    AnalyzerDataRequest request,
  ) {
    final tokens = <String>[
      if (request.referenceChannel != null) request.referenceChannel!,
      ...request.targetChannels,
    ];
    final invalid = _invalidLineTokens(tokens);
    if (invalid.isNotEmpty) {
      return <String, dynamic>{
        'error':
            'Invalid line name(s): ${invalid.join(', ')}. Use D0 to D15, '
            'CH1 to CH4 (CH1-CH2 on a two-channel instrument), a protocol '
            'role or the line label. ${_availableLinesHint(capture)}',
      };
    }
    final active = capture.activeChannels;
    if (active.isEmpty) {
      return <String, dynamic>{
        'error': 'No line with data is available in the current acquisition.',
      };
    }
    final requestedReference = _resolveLineToken(request.referenceChannel);
    final reference = requestedReference ?? active.first;
    final requestedTargets = _resolveLineTokens(request.targetChannels);
    final targets =
        (requestedTargets.isEmpty
                ? active.where((channel) => channel != reference).toList()
                : requestedTargets.where((channel) => channel != reference))
            .toList(growable: false);
    if (targets.isEmpty) {
      return <String, dynamic>{
        'error':
            'The levels query needs at least one target line besides the '
            'reference line.',
      };
    }
    final result = analyzerLevelsAtEdges(
      capture,
      referenceChannel: reference,
      targetChannels: targets,
      edge: request.edge,
      labels: labels,
      windowSeconds: request.windowSeconds,
      maxReferenceEdges: request.maxItems,
    );
    if (result['error'] == null) {
      result['referenceDefaulted'] = requestedReference == null;
      result['targetsDefaulted'] = requestedTargets.isEmpty;
      result['visibleLines'] = <String>[
        for (
          var channel = 0;
          channel < _digitalController.channelVisible.length;
          channel++
        )
          if (_digitalController.channelVisible[channel])
            digitalChannelName(channel),
      ];
    }
    return result;
  }

  Map<String, dynamic> _analyzerDecodeForAi(
    List<String?> labels,
    AnalyzerDataRequest request,
  ) {
    final controller = _digitalController;
    final decodeSettings = controller.decodeSettings;
    final decode = controller.activeProtocolDecode;
    final detection = controller.protocolDetection;
    if (decode == null) {
      return <String, dynamic>{
        'decoded': false,
        'enabled': decodeSettings.enabled,
        'autoDetect': decodeSettings.autoDetect,
        'protocolSetting': decodeSettings.protocol.label,
        if (detection != null) ...<String, dynamic>{
          'detectionConfidence': detection.confidence,
          'detectionEvidence': detection.evidence,
          'detectionWarnings': detection.warnings,
        },
        'hint':
            'No protocol is decoded for the current acquisition. Enable auto '
            'detection or assign the protocol (analog channels are available '
            'as CH1-CH4, or CH1-CH2 on a two-channel instrument) in the '
            'Digital Panel, then press Refresh.',
      };
    }
    final boundary = _decodeBoundaryForAi(
      controller.protocolCapture,
      controller.activeProtocolAssignment,
    );
    final summary = analyzerDecodeSummary(
      decode,
      detection: identical(decode, detection?.decode) ? detection : null,
      labels: labels,
      maxItems: request.maxItems,
      boundary: boundary,
    );
    return <String, dynamic>{
      'decoded': true,
      'decodeEnabled': decodeSettings.enabled,
      'autoDetect': decodeSettings.autoDetect,
      'assignmentSource': decodeSettings.assignment != null ? 'manual' : 'auto',
      'protocolSetting': decodeSettings.protocol.label,
      ...summary,
    };
  }

  /// Runs one AnalyzerMeasure request for the Digital Panel assistant.
  Future<Map<String, dynamic>> _analyzerMeasureForAi(
    AnalyzerMeasureRequest request,
  ) async {
    final noData = _analyzerNoAcquisitionError();
    if (noData != null) return noData;
    final capture = _digitalController.protocolCapture;
    final channel = _resolveLineToken(request.channel);
    if (channel == null) {
      return <String, dynamic>{
        'error':
            'Invalid line "${request.channel ?? ''}". Use D0 to D15, CH1 to '
            'CH4 (CH1-CH2 on a two-channel instrument), a protocol role '
            '(for example SCLK, CS, MOSI, BCLK, WS, SD, RX, TX, CAN H) or the '
            'line label. ${_availableLinesHint(capture)}',
      };
    }
    final channelB = request.channelB == null
        ? null
        : _resolveLineToken(request.channelB);
    if (request.channelB != null && channelB == null) {
      return <String, dynamic>{
        'error':
            'Invalid line B "${request.channelB}". Use D0 to D15, CH1 to CH4 '
            '(CH1-CH2 on a two-channel instrument), a protocol role or the '
            'line label. ${_availableLinesHint(capture)}',
      };
    }
    final (timeRangeStart, timeRangeEnd) = _acquisitionTimeRange(capture);
    Map<String, dynamic> result;
    switch (request.action) {
      case AnalyzerMeasureAction.edgeTimes:
        result = analyzerEdgeTimes(
          capture,
          channel,
          edge: request.edge,
          startSeconds: request.startSeconds,
          endSeconds: request.endSeconds,
          maxEdges: request.maxItems,
          label: _digitalLineLabel(channel),
          labels: _digitalChannelLabels,
        );
      case AnalyzerMeasureAction.edgeDelta:
        if (channelB == null) {
          return <String, dynamic>{
            'error': 'edge_delta needs channel and channel_b.',
          };
        }
        result = analyzerEdgeDelta(
          capture,
          channelA: channel,
          channelB: channelB,
          edgeA: request.edge,
          edgeB: request.edgeB,
          edgeIndex: request.edgeIndex,
          startSeconds: request.startSeconds,
          endSeconds: request.endSeconds,
        );
      case AnalyzerMeasureAction.edgeDelay:
        if (channelB == null) {
          return <String, dynamic>{
            'error': 'edge_delay needs channel and channel_b.',
          };
        }
        result = analyzerEdgeDelayStatistics(
          capture,
          channelA: channel,
          channelB: channelB,
          edgeA: request.edge,
          edgeB: request.edgeB,
          startSeconds: request.startSeconds,
          endSeconds: request.endSeconds,
          maxEdges: request.maxItems,
        );
      case AnalyzerMeasureAction.pulseWidth:
        result = analyzerPulseWidthStatistics(
          capture,
          channel,
          startSeconds: request.startSeconds,
          endSeconds: request.endSeconds,
        );
      case AnalyzerMeasureAction.period:
        result = analyzerPeriodStatistics(
          capture,
          channel,
          edge: request.edge,
          startSeconds: request.startSeconds,
          endSeconds: request.endSeconds,
          maxEdges: request.maxItems,
        );
    }
    if (result['error'] == null) {
      result['action'] = request.action.value;
      result['line'] = digitalChannelName(channel);
      result['label'] = _digitalLineLabel(channel);
      if (channelB != null) {
        result['lineB'] = digitalChannelName(channelB);
        result['labelB'] = _digitalLineLabel(channelB);
      }
      result['acquisitionStartSeconds'] = timeRangeStart;
      result['acquisitionEndSeconds'] = timeRangeEnd;
      result['window'] = <String, dynamic>{
        'startSeconds': request.startSeconds,
        'endSeconds': request.endSeconds,
      };
      result['note'] =
          'Times refer to the acquisition start. Values come from the last '
          'digital acquisition.';
    } else {
      result['acquisitionStartSeconds'] = timeRangeStart;
      result['acquisitionEndSeconds'] = timeRangeEnd;
      result['hint'] =
          'Times are relative to the acquisition start. Omit start_seconds '
          'and end_seconds to use the whole record. '
          '${_availableLinesHint(capture)}';
    }
    return result;
  }

  /// Schedules a fresh digital acquisition after the assistant changed an
  /// instrument setting.
  ///
  /// Writes are debounced, so several commands in one agent turn result in a
  /// single refresh after the last change. The refresh is skipped while the
  /// instrument is busy or another panel is active.
  void _onDigitalPanelAiCommand(String command, String operation) {
    if (operation != 'write') return;
    _digitalAiRefreshTimer?.cancel();
    _digitalAiRefreshTimer = Timer(
      const Duration(milliseconds: _OsciHomePageState._refreshDelayMs),
      () {
        if (!mounted || !_digitalAcquired || !_isOnline) return;
        if (_isMacroPlaying ||
            _timelapseRunning ||
            _isAcquiring ||
            _isAcquiringWaveform ||
            _digitalController.isAcquiringDigital) {
          return;
        }
        unawaited(_acquireDigital(background: true));
      },
    );
  }
}
