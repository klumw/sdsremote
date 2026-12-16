part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeSaveExport on _OsciHomePageState {
  /// Whether the standard save (screenshot or waveform) is available.
  bool get _canSaveStandard =>
      _activePanel == ActivePanel.none &&
      !_digitalAcquired &&
      (_screenshot != null || _waveformAcquired);

  /// Whether the current waveform can be exported in an external format.
  bool get _canExportWaveform =>
      _activePanel == ActivePanel.none &&
      _waveformAcquired &&
      (_waveformCh1 != null ||
          _waveformCh2 != null ||
          _waveformCh3 != null ||
          _waveformCh4 != null);

  /// Whether a Bode plot report can be saved.
  bool get _canSaveBodeReport =>
      _activePanel == ActivePanel.bode &&
      (_savedBodeStatus == BodeStatus.completed ||
          _savedBodeStatus == BodeStatus.cancelled) &&
      (_savedBodePoints?.any((point) => point.valid) ?? false);

  /// Whether a PDF report of the current digital capture can be saved.
  bool get _canSaveDigitalReport =>
      _activePanel == ActivePanel.none &&
      _digitalAcquired &&
      !_digitalController.isAcquiringDigital &&
      _digitalController.hasAnyLogicTrace;

  Future<void> _saveCurrentView() async {
    if (_canSaveDigitalReport) {
      await _saveDigitalReport();
    } else if (_canSaveBodeReport) {
      await _saveBodeReport();
    } else if (_canSaveDataLoggerReport) {
      await _saveDataLoggerReport();
    } else if (_screenshot != null) {
      await _saveScreenReport();
    } else if (_waveformCh1 != null ||
        _waveformCh2 != null ||
        _waveformCh3 != null ||
        _waveformCh4 != null) {
      await _saveWaveform();
    }
  }

  /// Captures the digital chart and writes the digital PDF report.
  ///
  /// The report contains the chart screenshot, the per-channel measurements,
  /// the lane layout, the markers, the acquisition metadata and, when a
  /// protocol is decoded, its configuration, decoded elements and deviations.
  Future<void> _saveDigitalReport() async {
    try {
      final prefix = await _askForFilenamePrefixIfNeeded();
      if (prefix == null) return; // user cancelled
      final baseName = prefix.isNotEmpty ? prefix : 'digital_report';

      final boundary =
          _digitalChartKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Digital chart not rendered yet');
      }
      final uiImage = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await uiImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) {
        throw Exception('Failed to capture digital chart');
      }
      final image = img.Image.fromBytes(
        width: uiImage.width,
        height: uiImage.height,
        bytes: byteData.buffer,
        numChannels: 4,
      );
      // The chart background is dark; brighten it so the printed report stays
      // readable on paper (same treatment as the Bode and logger reports).
      for (final pixel in image) {
        pixel.r = (pixel.r * 2.5).clamp(0, 255).toInt();
        pixel.g = (pixel.g * 2.5).clamp(0, 255).toInt();
        pixel.b = (pixel.b * 2.5).clamp(0, 255).toInt();
      }

      final pdfBytes = await DigitalReport.generatePdf(
        chartImageBytes: img.encodePng(image),
        data: _buildDigitalReportData(
          reportName: prefix.isEmpty ? null : prefix,
        ),
      );

      final dir = await AppPaths.getOrCreateDigitalReportsDir();
      final file = await AppPaths.getUniqueFilePath(dir, baseName, 'pdf');
      await file.writeAsBytes(pdfBytes);
      PdfReportStore.notifyChanged(PdfReportCategory.digital);
      _showInfoSnackBar('Saved ${file.uri.pathSegments.last}');
    } catch (e) {
      _showErrorSnackBar('Save failed: $e');
    }
  }

  /// Collects the current digital capture, measurements and decode for the
  /// report.
  DigitalReportData _buildDigitalReportData({required String? reportName}) {
    final controller = _digitalController;
    final capture = controller.protocolCapture;
    final features = controller.hasAnyLogicTrace
        ? controller.protocolEngine.featuresFor(capture)
        : null;

    final channels = <DigitalReportChannel>[];
    for (var channel = 0; channel < capture.channelCount; channel++) {
      final bool analog = channel >= digitalChannelCount;
      final int analogIndex = channel - digitalChannelCount;
      final trace = analog
          ? (analogIndex < controller.analogLogicTraces.length
                ? controller.analogLogicTraces[analogIndex]
                : null)
          : controller.traces[channel];
      if (trace == null) continue;
      final feature = features != null && channel < features.length
          ? features[channel]
          : null;
      channels.add(
        DigitalReportChannel(
          channel: channel,
          label: analog ? null : _digitalChannelLabels[channel],
          visible: analog
              ? (analogIndex < controller.analogChannelVisible.length &&
                    controller.analogChannelVisible[analogIndex])
              : controller.channelVisible[channel],
          frequencyHz: feature?.medianFrequencyHz,
          periodSeconds: feature?.medianPeriodSeconds,
          dutyPercent: feature?.dutyPercent,
          jitterPercent: feature?.periodJitterPercent,
          highFractionPercent: feature == null
              ? null
              : feature.idleHighFraction * 100,
          edgeCount: feature?.edgeCount,
          pointCount: trace.pointCount,
        ),
      );
    }

    final markers = <DigitalReportMarker>[
      for (var index = 0; index < _digitalMarkers.length; index++)
        DigitalReportMarker(
          timeSeconds: _digitalMarkers[index],
          label: index < _digitalMarkerLabels.length
              ? _digitalMarkerLabels[index]
              : null,
          deltaSeconds: index == 0
              ? null
              : _digitalMarkers[index] - _digitalMarkers[index - 1],
        ),
    ];

    return DigitalReportData(
      deviceName: _deviceName ?? _deviceModel ?? _ipAddress,
      reportName: reportName,
      timestamp: DateTime.now(),
      digitalEnabled: controller.digitalEnabled,
      sampleRate: controller.sampleRate,
      recordPoints: controller.recordPoints,
      transferredPoints: controller.transferredPoints,
      tdDiv: controller.tdDiv,
      trdl: controller.trdl,
      timebase: controller.timebase,
      acquiredAt: controller.acquiredAt,
      lowThreshold: controller.lowThreshold,
      highThreshold: controller.highThreshold,
      channels: channels,
      markers: markers,
      decodeSettings: controller.decodeSettings,
      assignment: controller.activeProtocolAssignment,
      decode: controller.activeProtocolDecode,
      detection: controller.protocolDetection,
    );
  }

  /// Captures the Bode plot as a PNG image, generates a PDF report, and
  /// saves it to the application's default save directory. When "Save csv
  /// data" is enabled, the sweep data is written as CSV as well.
  Future<void> _saveBodeReport() async {
    try {
      final prefix = await _askForFilenamePrefixIfNeeded();
      if (prefix == null) return; // user cancelled
      final pdfBaseName = prefix.isNotEmpty ? prefix : 'bode_plot_report';
      final csvBaseName = prefix.isNotEmpty ? prefix : 'bode_plot_data';

      final points = _savedBodePoints;
      final config = _savedBodeConfig;
      if (points == null || config == null || points.isEmpty) {
        throw Exception('No Bode plot data available');
      }

      // Capture the plot image from the RepaintBoundary
      final boundary =
          _bodePlotKey.currentContext?.findRenderObject()
              as RenderRepaintBoundary?;
      if (boundary == null) {
        throw Exception('Bode plot not rendered yet');
      }

      // Capture at higher pixel ratio for better quality
      final uiImage = await boundary.toImage(pixelRatio: 2.0);
      final byteData = await uiImage.toByteData(
        format: ui.ImageByteFormat.rawRgba,
      );
      if (byteData == null) {
        throw Exception('Failed to capture Bode plot');
      }
      final rgba = byteData.buffer.asUint8List();

      // Brighten each pixel the same way the Data Logger report does, so the
      // dark plot background stays readable in the printed PDF.
      final image = img.Image.fromBytes(
        width: uiImage.width,
        height: uiImage.height,
        bytes: rgba.buffer,
        numChannels: 4,
      );
      for (final pixel in image) {
        pixel.r = (pixel.r * 2.5).clamp(0, 255).toInt();
        pixel.g = (pixel.g * 2.5).clamp(0, 255).toInt();
        pixel.b = (pixel.b * 2.5).clamp(0, 255).toInt();
      }
      final chartImageBytes = img.encodePng(image);

      final info = _sigGenService?.deviceInfo;
      final generatorIdentity = info?.scpiIdentity ?? 'Signal Generator';
      final deviceName = _deviceModel ?? _deviceName ?? _ipAddress;

      // Generate the PDF report
      final pdfBytes = await BodeReport.generatePdf(
        config: config,
        points: points,
        chartImageBytes: chartImageBytes,
        deviceName: deviceName,
        generatorIdentity: generatorIdentity,
        generatorFamily: info?.family,
      );

      // Write to the Bode reports subdirectory
      final dir = await AppPaths.getOrCreateBodeReportsDir();
      final file = await AppPaths.getUniqueFilePath(dir, pdfBaseName, 'pdf');
      await file.writeAsBytes(pdfBytes);
      PdfReportStore.notifyChanged(PdfReportCategory.bode);
      final pdfName = file.uri.pathSegments.last;

      // If "Save csv data" is enabled, also write the sweep data as CSV
      String? csvName;
      if (_saveWithParams) {
        final csvDir = await AppPaths.getOrCreateBodeCsvDir();
        final csvFile = await AppPaths.getUniqueFilePath(
          csvDir,
          csvBaseName,
          'csv',
        );
        await csvFile.writeAsString(
          buildBodeCsv(
            config: config,
            points: points,
            deviceName: deviceName,
            generatorIdentity: generatorIdentity,
          ),
        );
        csvName = csvFile.uri.pathSegments.last;
      }

      if (mounted) {
        final msg = _saveWithParams
            ? 'Saved $pdfName + $csvName'
            : 'Saved $pdfName';
        _showInfoSnackBar(msg);
      }
    } catch (e) {
      _showErrorSnackBar('Save failed: $e');
    }
  }

  /// Shows the filename prefix dialog when [askForFilenamePrefix] is enabled.
  ///
  /// Returns the user-entered prefix, or null if the user cancelled.
  /// Returns an empty string when the flag is disabled (meaning "use default").
  Future<String?> _askForFilenamePrefixIfNeeded({String? initialValue}) async {
    if (!_askForFilenamePrefix) return '';
    if (!mounted) return null;
    return showDialog<String>(
      context: context,
      builder: (_) => FilenamePrefixDialog(initialValue: initialValue),
    );
  }

  /// Saves the Control Panel screenshot as a PDF report.
  ///
  /// The report embeds the screenshot and records the capture time, the
  /// instrument identity and the channel settings read from the instrument.
  Future<void> _saveScreenReport() async {
    try {
      final prefix = await _askForFilenamePrefixIfNeeded();
      if (prefix == null) return; // user cancelled
      final baseName = prefix.isNotEmpty ? prefix : 'screenshot_report';

      final liveImage = _vncLive ? _liveScreenImage : null;
      final Uint8List screenshotBytes;
      final DateTime capturedAt;
      if (liveImage != null) {
        // While live, the SCDP screenshot is stale — use the current frame.
        final data = await liveImage.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw Exception('Failed to encode live screen');
        }
        screenshotBytes = data.buffer.asUint8List();
        capturedAt = _liveScreenCapturedAt ?? DateTime.now();
      } else {
        final captured = _screenshot;
        if (captured == null) {
          throw Exception('No screenshot available');
        }
        screenshotBytes = captured;
        capturedAt = _screenshotCapturedAt ?? DateTime.now();
      }

      final info = await _collectScreenReportInfo(
        capturedAt: capturedAt,
        live: liveImage != null,
      );
      AppLogger().debug(
        'Screenshot report: device=${info.deviceName}, '
        'serial=${info.serialNumber}, firmware=${info.firmware}, '
        'captured=${info.capturedAt}, live=${info.live}, '
        'channels=${info.channels.length}',
      );

      final pdfBytes = await ScreenReport.generatePdf(
        screenshotBytes: screenshotBytes,
        info: info,
      );

      final dir = await AppPaths.getOrCreateScreenshotReportsDir();
      final file = await AppPaths.getUniqueFilePath(dir, baseName, 'pdf');
      await file.writeAsBytes(pdfBytes);
      PdfReportStore.notifyChanged(PdfReportCategory.screenshot);
      final fileName = file.uri.pathSegments.last;
      _showInfoSnackBar('Saved $fileName');
    } catch (e) {
      _showErrorSnackBar('Save failed: $e');
    }
  }

  /// Collects the metadata for a Control Panel screenshot report.
  ///
  /// The channel settings are read from the instrument when it is reachable.
  /// A failed query leaves the affected value unknown instead of failing the
  /// save.
  Future<ScreenReportInfo> _collectScreenReportInfo({
    required DateTime capturedAt,
    required bool live,
  }) async {
    String? serialNumber;
    String? firmware;
    double? timebase;
    double? triggerDelay;
    String? bandwidthResponse;
    final channels = <ScreenChannelSettings>[];

    Vxi11Instrument? instrument = _instrument;
    if (instrument == null && _isOnline) {
      instrument = await _getInstrument();
    }

    if (instrument != null) {
      final connection = instrument;
      Future<String?> query(String command) async {
        try {
          return await connection.queryString(command);
        } catch (e) {
          AppLogger().warning('Screenshot report: $command failed: $e');
          return null;
        }
      }

      final idn = await query('*IDN?');
      if (idn != null) {
        final parts = idn.split(',');
        if (parts.length >= 4) {
          serialNumber = parts[2].trim();
          firmware = parts[3].trim();
        }
      }
      timebase = _parseScpiValue(await query('TDIV?'));
      triggerDelay = _parseScpiValue(await query('TRDL?'));
      bandwidthResponse = await query('BWL?');

      for (var channel = 1; channel <= _numChannels; channel++) {
        final trace = await query('C$channel:TRA?');
        final coupling = await query('C$channel:CPL?');
        final attenuation = await query('C$channel:ATTN?');
        final vdiv = await query('C$channel:VDIV?');
        final offset = await query('C$channel:OFST?');
        channels.add(
          ScreenChannelSettings(
            channel: channel,
            enabled: _parseTraceState(trace),
            coupling: coupling == null ? null : parseCouplingResponse(coupling),
            bandwidthLimit: bandwidthResponse == null
                ? null
                : parseBandwidthLimitResponse(bandwidthResponse, channel),
            probeAttenuation: _parseScpiValue(attenuation),
            voltsPerDiv: _parseScpiValue(vdiv),
            offsetVolts: _parseScpiValue(offset),
          ),
        );
      }
    } else {
      for (var channel = 1; channel <= _numChannels; channel++) {
        channels.add(ScreenChannelSettings(channel: channel));
      }
    }

    return ScreenReportInfo(
      capturedAt: capturedAt,
      deviceName:
          _deviceName ??
          _deviceModel ??
          (_isUsb ? 'USB instrument' : _ipAddress),
      deviceModel: _deviceModel,
      serialNumber: serialNumber,
      firmware: firmware,
      connection: _isUsb ? 'USB' : '$_ipAddress (VXI-11)',
      live: live,
      timebaseSeconds: timebase,
      triggerDelaySeconds: triggerDelay,
      channels: channels,
    );
  }

  /// Whether the trace is displayed, parsed from a `C<n>:TRA?` response.
  static bool? _parseTraceState(String? response) {
    if (response == null || response.trim().isEmpty) return null;
    return ScpiParser.parseStatus(response);
  }

  /// Numeric value from a SCPI response, or null when it cannot be parsed.
  static double? _parseScpiValue(String? response) {
    if (response == null) return null;
    try {
      return ScpiParser.parseValue(response);
    } on FormatException {
      return null;
    }
  }

  /// Asks whether a full-memory record should really be written as CSV.
  ///
  /// A 14 Mpts record produces a CSV with several hundred megabytes; the
  /// conversion runs as one large string and blocks the UI for many seconds.
  Future<bool> _confirmLargeRecordSave(int points) async {
    final formatted = points >= 1000000
        ? '${(points / 1000000).toStringAsFixed(1)} million'
        : '$points';
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF172A45),
        title: const Text(
          'Save full record?',
          style: TextStyle(color: Colors.white),
        ),
        content: Text(
          'The acquisition contains $formatted points per channel. The CSV '
          'file can be several hundred megabytes and takes a while to write. '
          'The PDF report is created as usual.',
          style: const TextStyle(color: Colors.white70),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  /// Saves the waveform measurement report (PDF) and the CSV data.
  ///
  /// The chart is captured only as the report image; no standalone image file
  /// is written.
  Future<void> _saveWaveform() async {
    try {
      final prefix = await _askForFilenamePrefixIfNeeded();
      if (prefix == null) return; // user cancelled
      final csvBaseName = prefix.isNotEmpty ? prefix : 'waveform_data';

      // A full-memory record turns the CSV into hundreds of megabytes and
      // takes a long time to build. Ask before spending that time and memory.
      final raw = _lastRawData;
      final transferredPoints = [
        raw?.ch1Raw?.length ?? 0,
        raw?.ch2Raw?.length ?? 0,
        raw?.ch3Raw?.length ?? 0,
        raw?.ch4Raw?.length ?? 0,
      ].fold(0, (a, b) => a > b ? a : b);
      if (transferredPoints > 2000000) {
        final proceed = await _confirmLargeRecordSave(transferredPoints);
        if (proceed != true) return;
      }

      final report = await _writeWaveformReportPdf(
        reportName: prefix.isEmpty ? null : prefix,
      );
      final reportName = report.fileName;

      // Build the CSV from the full transferred record when it is available.
      // The display channels are already decimated 2:1; the raw bytes keep
      // every transferred point, including the first samples that the display
      // drops as a leading transient.
      final csvContent = raw != null
          ? buildWaveformCsvFromRaw(
              raw: raw,
              deviceName: _deviceName ?? _ipAddress,
              cursorState: _cursorState,
              channelCount: _numChannels,
            )
          : buildWaveformCsv(
              ch1: _waveformCh1,
              ch2: _waveformCh2,
              ch3: _waveformCh3,
              ch4: _waveformCh4,
              params: _deviceParams!,
              deviceName: _deviceName ?? _ipAddress,
              cursorState: _cursorState,
              channelCount: _numChannels,
            );

      final csvDir = await AppPaths.getOrCreateWaveformCsvDir();
      final csvFile = await AppPaths.getUniqueFilePath(
        csvDir,
        csvBaseName,
        'csv',
      );
      await csvFile.writeAsString(csvContent);
      final csvName = csvFile.uri.pathSegments.last;

      final int sparsing = raw?.sparsing ?? 1;
      if (mounted) {
        if (sparsing > 1) {
          _showInfoSnackBar(
            'Saved $reportName + $csvName. The scope sparsed the transfer '
            '1:$sparsing; the CSV contains all transferred points.',
            backgroundColor: Colors.orange,
            duration: const Duration(seconds: 6),
          );
        } else {
          _showInfoSnackBar('Saved $reportName + $csvName');
        }
      }
    } catch (e) {
      _showErrorSnackBar('Save failed: $e');
    }
  }

  /// Creates the waveform PDF report for the Waveform Agent.
  ///
  /// When "Ask for filename on save" is enabled, the filename dialog is shown
  /// before the report is written. Returns `cancelled` when the user closes
  /// the dialog without a name.
  Future<Map<String, dynamic>> _createWaveformReportForAi({
    String? reportName,
    String? analysis,
  }) async {
    if (!_waveformAcquired || _deviceParams == null) {
      return {'error': 'No waveform is displayed. Acquire a waveform first.'};
    }

    final prefix = await _askForFilenamePrefixIfNeeded(
      initialValue: reportName,
    );
    if (prefix == null) {
      return {
        'cancelled': true,
        'error':
            'The user cancelled the report filename dialog. No report was '
            'saved.',
      };
    }
    final effectiveReportName = prefix.isNotEmpty ? prefix : reportName;

    try {
      final report = await _writeWaveformReportPdf(
        reportName: effectiveReportName,
        agentAnalysis: analysis,
      );
      return {'saved': true, 'fileName': report.fileName, 'path': report.path};
    } catch (e) {
      AppLogger().warning('Waveform report for AI failed: $e');
      return {'error': 'Report generation failed: $e'};
    }
  }

  /// Captures the current chart and writes the waveform PDF report.
  ///
  /// Reused by the manual save action and by the Waveform Agent's
  /// `create_waveform_report` tool.
  Future<({String fileName, String path})> _writeWaveformReportPdf({
    String? reportName,
    String? agentAnalysis,
  }) async {
    final params = _deviceParams;
    if (params == null) {
      throw Exception('No device parameters available');
    }

    final chartKey = _effectiveWaveformViewMode == _WaveformViewMode.spectrum
        ? _spectrumKey
        : _waveformKey;
    return _reportExportController.writeWaveformReportPdf(
      chartKey: chartKey,
      params: params,
      measurements: _acquiredMeasurements(),
      phaseDelays: _phaseDelays,
      markers: _analogMarkers,
      readSpectrum: _spectrumForReport,
      comparison: _comparison,
      maskResult: _maskSettings.enabled ? _maskResult : null,
      agentAnalysis: agentAnalysis,
      labNote: _labNoteText.trim().isEmpty ? null : _labNoteText,
      reportName: reportName,
      deviceName: _deviceName ?? _ipAddress,
    );
  }

  /// Acquired waveform channels with their display points.
  Map<String, WaveformData> _acquiredWaveformChannels() => {
    'ch1': ?_waveformCh1,
    'ch2': ?_waveformCh2,
    'ch3': ?_waveformCh3,
    'ch4': ?_waveformCh4,
  };

  Future<void> _showWaveformExportDialog() async {
    final channels = _acquiredWaveformChannels();
    if (channels.isEmpty) {
      _showInfoSnackBar('No waveform data available.');
      return;
    }
    final request = await showDialog<WaveformExportRequest>(
      context: context,
      builder: (_) => WaveformExportDialog(
        channels: channels.keys.toList(),
        transferSparsing: _lastRawData?.sparsing ?? 1,
        transferPoints: [
          _lastRawData?.ch1Raw?.length ?? 0,
          _lastRawData?.ch2Raw?.length ?? 0,
          _lastRawData?.ch3Raw?.length ?? 0,
          _lastRawData?.ch4Raw?.length ?? 0,
        ].fold(0, (a, b) => a > b ? a : b),
      ),
    );
    if (request == null || !mounted) return;
    await _performWaveformExport(request);
  }

  Future<void> _performWaveformExport(WaveformExportRequest request) async {
    try {
      await _reportExportController.performWaveformExport(
        request: request,
        channels: _acquiredWaveformChannels(),
        measurements: _acquiredMeasurements(),
        raw: _lastRawData,
        deviceName: _deviceName ?? _ipAddress,
        cursorState: _cursorState,
        channelCount: _numChannels,
        phaseDelays: _phaseDelays,
        defaultSampleRate: _deviceParams?.sampleRate ?? 1000,
        showInfo: (message) {
          final sparsing = _lastRawData?.sparsing ?? 1;
          if (request.format == WaveformExportFormat.waveformCsv &&
              sparsing > 1) {
            _showInfoSnackBar(
              '$message The scope sparsed the transfer 1:$sparsing; the CSV '
              'contains all transferred points.',
              backgroundColor: Colors.orange,
              duration: const Duration(seconds: 6),
            );
          } else {
            _showInfoSnackBar(message);
          }
        },
      );
    } catch (e) {
      _showErrorSnackBar('Export failed: $e');
    }
  }
}
