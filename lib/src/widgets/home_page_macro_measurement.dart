part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeMacroMeasurement on _OsciHomePageState {
  /// Runs a measurement macro for the Audio Agent.
  ///
  /// The macro uses the same generator service and macro signal-generator
  /// connector as manual macro playback. The Bode flag, the generator detector
  /// and the generator panel are paused for the duration; the open Macro Editor
  /// content is never touched.
  Future<MacroMeasurementRunResult> _runMacroMeasurement(
    MacroMeasurementRunRequest request,
  ) async {
    final expectedPoints = request.spec.expectedPoints;
    final generator = _sigGenService;
    if (request.spec.usesGenerator) {
      if (generator == null) {
        return MacroMeasurementRunResult.failure(
          error:
              'The signal generator is not configured. Select a JDS6600 or '
              'FY6900 in the settings before running a measurement sequence.',
          expectedPoints: expectedPoints,
          script: request.script,
        );
      }
      if (!generator.isConnected) {
        return MacroMeasurementRunResult.failure(
          error:
              'The signal generator is not connected. Check its USB '
              'connection and the selected serial port, then retry.',
          expectedPoints: expectedPoints,
          script: request.script,
        );
      }
    }
    if (!_isOnline) {
      return MacroMeasurementRunResult.failure(
        error: 'The oscilloscope is not connected.',
        expectedPoints: expectedPoints,
        script: request.script,
      );
    }
    if (_bodeIsRunning) {
      return MacroMeasurementRunResult.failure(
        error:
            'Another sweep is already running. Wait for it to finish, then '
            'retry the measurement sequence.',
        expectedPoints: expectedPoints,
        script: request.script,
      );
    }

    final runner = AppMacroMeasurementRunner(
      readHost: () => _ipAddress,
      isUsb: () => _isUsb,
      siggenConnector: _connectMacroSignalGenerator,
      measurementConnector: measureMacroWaveform,
      gainConnector: measureMacroGain,
    );

    _bodeIsRunning = true;
    _sigGenDetector?.setPaused(true);
    generator?.setPanelActive(false);
    if (mounted) _setState(() {});
    try {
      return await runner.run(request);
    } on Object catch (error) {
      AppLogger().error('Macro measurement run failed: $error');
      return MacroMeasurementRunResult.failure(
        error: 'The measurement sequence failed: $error',
        expectedPoints: expectedPoints,
        script: request.script,
      );
    } finally {
      _bodeIsRunning = false;
      _sigGenDetector?.setPaused(false);
      generator?.setPanelActive(_sigGenWindowCoordinator.isOpen);
      if (mounted) _setState(() {});
    }
  }
}
