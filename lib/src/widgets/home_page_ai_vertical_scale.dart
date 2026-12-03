part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeAiVerticalScale on _OsciHomePageState {
  /// `fit_vertical_scale` provider for the AudioAgent and DigitalAgent.
  ///
  /// Fits the selected channel to the ADC range without changing the timebase,
  /// re-acquires the waveform and returns the fresh measurement summary. The
  /// fit itself is deterministic; this adapter only supplies the live scope
  /// connection and the app's acquisition.
  Future<Map<String, dynamic>> _fitVerticalScaleForAi({String? channel}) async {
    final instrument = await _getInstrument();
    if (instrument == null) {
      return <String, dynamic>{
        'error_code': 'VERTICAL_SCALE_NO_SCOPE',
        'error': 'The oscilloscope is offline.',
      };
    }
    final summary = _waveformSummaryForAi();
    if (summary == null) {
      return <String, dynamic>{
        'error_code': 'VERTICAL_SCALE_NO_WAVEFORM',
        'error':
            'No waveform is displayed. Acquire a waveform before fitting the '
            'vertical scale.',
      };
    }
    final channels = summary['channels'];
    final channelNames = channels is Map
        ? channels.keys.map((key) => key.toString()).toList(growable: false)
        : const <String>[];
    final requested = channel?.trim().toLowerCase();
    final target = requested == null || requested.isEmpty
        ? (channelNames.isEmpty ? null : channelNames.first)
        : requested;
    if (target == null) {
      return <String, dynamic>{
        'error_code': 'VERTICAL_SCALE_NO_CHANNEL',
        'error':
            'No acquired channel is available. Acquire a waveform before '
            'fitting the vertical scale.',
      };
    }

    // The AI waveform tool still fits against the full ADC range so the
    // waveform uses most of the 8-bit resolution for shape conclusions. The
    // macro helper uses the same routine with the display-range defaults.
    final result = await fitVerticalScale(
      channel: target,
      query: instrument.queryString,
      write: instrument.writeString,
      verticalDivisions: adcFullScaleDivisions,
      targetUtilization: maximumFitAdcUsage,
      lowerThreshold: minimumShapeAdcUsage,
      minimumUtilization: minimumFitAdcUsage,
      upperThreshold: 1,
    );
    final map = result.toMap();
    if (!result.succeeded || !result.changed) return map;

    final update = await _acquireWaveformForAi();
    final error = update['error'];
    if (error != null) {
      map['warnings'] = <String>[
        ..._stringList(map['warnings']),
        'The fresh acquisition after the vertical-scale change failed: '
            '$error.',
      ];
      return map;
    }
    final measurements = update['measurements'];
    if (measurements is Map) {
      map['measurements'] = measurements;
      final freshChannels = measurements['channels'];
      final fresh = freshChannels is Map ? freshChannels[target] : null;
      if (fresh is Map) {
        map['measurement'] = fresh;
        final adcRange = fresh['adcRange'];
        if (adcRange is Map) {
          map['adcUsagePercent'] = adcRange['usagePercent'];
          map['adcUsageReliable'] = adcRange['shapeReliable'];
        }
      }
    }
    map['acquired'] = true;
    return map;
  }

  List<String> _stringList(Object? value) {
    if (value is! Iterable) return const <String>[];
    return <String>[for (final item in value) item.toString()];
  }
}
