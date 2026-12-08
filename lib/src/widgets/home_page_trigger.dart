part of 'home_page.dart';

// Trigger setup wiring for the Digital Panel and the Wave Tools panel. Kept in
// a separate part so the view files do not grow another device-specific
// branch.

extension _HomeTrigger on _OsciHomePageState {
  /// The driver used by the panel; created once so the pattern-selection probe
  /// result survives across dialog sessions.
  TriggerDriver get _triggerDriverInstance => _triggerDriver ??= TriggerDriver(
    write: _sendCommand,
    query: _queryTriggerInstrument,
  );

  /// Analog channels the trigger editors may offer.
  int get _triggerAnalogChannelCount => _numChannels >= 4 ? 4 : 2;

  /// Whether the digital lines D0–D15 can be trigger sources.
  bool get _triggerDigitalChannelsAvailable =>
      _digitalController.digitalChannelsAvailable;

  /// Queries the instrument for the trigger driver.
  ///
  /// The instrument is resolved on every call, so a reconnect does not leave
  /// the driver with a stale connection.
  Future<String> _queryTriggerInstrument(
    String command, {
    int maxLen = 256,
    Duration? timeout,
  }) async {
    final instrument = await _getInstrument();
    if (instrument == null) {
      throw const TriggerReadException('Device is offline.');
    }
    return instrument.queryString(command, maxLen: maxLen, timeout: timeout);
  }

  /// Opens the trigger setup popup.
  Future<void> _openTriggerSetup() async {
    if (!_isOnline) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final TriggerDriver driver = _triggerDriverInstance;

    TriggerSnapshot snapshot;
    try {
      snapshot = await _readTriggerConfig();
    } on Object catch (error) {
      _showErrorSnackBar('Could not read the trigger: $error');
      snapshot = TriggerSnapshot(
        config: (_triggerConfig ?? TriggerConfig.defaults).restrictToChannels(
          analogChannelCount: _triggerAnalogChannelCount,
          digitalChannelsAvailable: _triggerDigitalChannelsAvailable,
        ),
        activeTypeToken: _triggerActiveTypeToken,
        warnings: <String>['Could not read the trigger: $error'],
      );
    }
    if (!mounted) return;

    await showTriggerSetupPanel(
      context,
      snapshot: snapshot,
      isOnline: _isOnline,
      onLoad: _readTriggerConfig,
      onApply: _applyTriggerConfig,
      onSet50: driver.autoSet50,
      onOpenAdvanced: _openAdvancedTriggerSetup,
      onEnableDecode: _enableSerialDecode,
      levelBoundsFor: _triggerLevelBoundsFor,
      thresholdBounds: _triggerThresholdBounds,
      channelLabels: _digitalChannelLabels,
      analogChannelCount: _triggerAnalogChannelCount,
      digitalChannelsAvailable: _triggerDigitalChannelsAvailable,
    );
    if (mounted) _setState(() {});
  }

  /// Opens the advanced-trigger dialog for pulse, slope, interval, runt,
  /// dropout, video and window triggers.
  Future<void> _openAdvancedTriggerSetup() async {
    if (!_isOnline) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final instrument = await _getInstrument();
    if (instrument == null) {
      _showErrorSnackBar('Device is offline');
      return;
    }
    final ScpiAdvancedTriggerGateway gateway = ScpiAdvancedTriggerGateway(
      query: (command, {int maxLen = 256, Duration? timeout}) =>
          instrument.queryString(command, maxLen: maxLen, timeout: timeout),
      write: (command) => instrument.writeString(command),
    );
    final TriggerConfig config = (_triggerConfig ?? TriggerConfig.defaults)
        .restrictToChannels(
          analogChannelCount: _triggerAnalogChannelCount,
          digitalChannelsAvailable: _triggerDigitalChannelsAvailable,
        );
    final TriggerSource source = config.source.isAnalogChannel
        ? config.source
        : TriggerSource.ch1;
    final AdvancedTriggerSettings fallback = AdvancedTriggerSettings(
      type: AdvancedTriggerType.slope,
      source: source,
      mode: config.mode,
      coupling: config.coupling,
      slope: config.slope == TriggerSlope.either
          ? TriggerSlope.rising
          : config.slope,
      level1Volts: config.levelVolts + 1,
      level2Volts: config.levelVolts - 1,
      condition: AdvancedTriggerCondition.less,
      time1Seconds: 1e-6,
      time2Seconds: 1e-5,
      windowHeightVolts: 1,
      videoStandard: videoStandards.first,
      videoSync: videoSyncModes.first,
    );
    final double tolerance = math.max(
      0.01,
      (_deviceParams?.vdivFor(source.channelKey) ?? 2.0) * 0.03,
    );
    if (!mounted) return;
    await showAdvancedTriggerDialog(
      context,
      gateway: gateway,
      fallback: fallback,
      levelToleranceVolts: tolerance,
      analogChannelCount: _triggerAnalogChannelCount,
    );
  }

  /// Reads the trigger state and stores it for the side-panel summary.
  Future<TriggerSnapshot> _readTriggerConfig() async {
    final TriggerSnapshot snapshot = _restrictTriggerSnapshot(
      _withCachedDigitalPattern(
        await _triggerDriverInstance.read(serialBus: _triggerSerialBus),
      ),
    );
    if (mounted) {
      _setState(() {
        _triggerConfig = snapshot.config;
        _triggerActiveTypeToken = snapshot.activeTypeToken;
        _triggerSerialBus = snapshot.config.serial.bus;
      });
    }
    return snapshot;
  }

  /// Reads the trigger state for the Digital Panel assistant.
  ///
  /// Unlike [_readTriggerConfig] this does not merge the digital pattern
  /// states the app remembers: the assistant must report only what the
  /// instrument actually returned. The driver records which pattern channels
  /// the reply contained, and the `trigger_settings` tool omits the rest and
  /// marks the digital states as unavailable.
  Future<TriggerSnapshot> _readTriggerConfigForAi() async {
    final TriggerSnapshot snapshot = _restrictTriggerSnapshot(
      await _triggerDriverInstance.read(serialBus: _triggerSerialBus),
    );
    if (mounted) {
      _setState(() {
        _triggerConfig = snapshot.config;
        _triggerActiveTypeToken = snapshot.activeTypeToken;
        _triggerSerialBus = snapshot.config.serial.bus;
      });
    }
    return snapshot;
  }

  /// Drops trigger sources the connected instrument does not provide.
  TriggerSnapshot _restrictTriggerSnapshot(TriggerSnapshot snapshot) =>
      TriggerSnapshot(
        config: snapshot.config.restrictToChannels(
          analogChannelCount: _triggerAnalogChannelCount,
          digitalChannelsAvailable: _triggerDigitalChannelsAvailable,
        ),
        activeTypeToken: snapshot.activeTypeToken,
        warnings: snapshot.warnings,
        reportedPatternChannels: snapshot.reportedPatternChannels,
        rawPatternResponse: snapshot.rawPatternResponse,
      );

  /// Restores the digital states the app wrote last.
  ///
  /// The instrument does not report them through `TRPA?`, so an unfilled
  /// snapshot would otherwise reset the rows to don't-care on every open.
  TriggerSnapshot _withCachedDigitalPattern(TriggerSnapshot snapshot) {
    if (!_triggerDigitalChannelsAvailable ||
        snapshot.config.type != TriggerType.pattern ||
        _triggerDigitalPattern.isEmpty) {
      return snapshot;
    }
    TriggerConfig merged = snapshot.config;
    for (final entry in _triggerDigitalPattern.entries) {
      merged = merged.withPatternState(entry.key, entry.value);
    }
    return TriggerSnapshot(
      config: merged,
      activeTypeToken: snapshot.activeTypeToken,
      warnings: snapshot.warnings,
      reportedPatternChannels: snapshot.reportedPatternChannels,
      rawPatternResponse: snapshot.rawPatternResponse,
    );
  }

  /// Remembers the digital states that were sent to the instrument.
  void _rememberDigitalPattern(TriggerConfig config) {
    if (!_triggerDigitalChannelsAvailable ||
        config.type != TriggerType.pattern) {
      return;
    }
    _triggerDigitalPattern.clear();
    for (final channel in PatternChannel.digital) {
      _triggerDigitalPattern[channel] = config.stateFor(channel);
    }
  }

  /// Applies a configuration and stores the verified read-back.
  Future<TriggerApplyResult> _applyTriggerConfig(TriggerConfig config) async {
    if (!_isOnline) {
      return const TriggerApplyResult(
        success: false,
        errors: <String>['Device is offline.'],
      );
    }
    final TriggerConfig effective = config.restrictToChannels(
      analogChannelCount: _triggerAnalogChannelCount,
      digitalChannelsAvailable: _triggerDigitalChannelsAvailable,
    );
    // The instrument snaps levels and thresholds to steps of about 1/50 of a
    // division (2 V/div reads 1.5 V back as 1.52 V). Serial sources may sit
    // on channels with a larger scale than the edge source, so widen the
    // tolerance to the largest one in use.
    double tolerance = math.max(
      0.01,
      (_deviceParams?.vdivFor(effective.source.channelKey) ?? 2.0) * 0.03,
    );
    if (effective.type == TriggerType.serial) {
      for (final SerialSource source in effective.serial.sources) {
        if (source.isDigital) continue;
        final double sourceVdiv =
            _deviceParams?.vdivFor(source.analog?.channelKey) ?? 2.0;
        tolerance = math.max(tolerance, sourceVdiv * 0.03);
      }
    }
    final TriggerApplyResult result = await _triggerDriverInstance.apply(
      effective,
      analogChannelCount: _triggerAnalogChannelCount,
      levelToleranceVolts: tolerance,
    );
    if (result.success) _rememberDigitalPattern(effective);
    final TriggerSnapshot? verified = result.verified;
    if (verified != null && mounted) {
      _setState(() {
        _triggerConfig = _restrictTriggerSnapshot(verified).config;
        _triggerActiveTypeToken = verified.activeTypeToken;
        _triggerSerialBus = verified.config.serial.bus;
      });
    }
    // Keep the stored panel state close to the instrument instead of waiting
    // for the next application shutdown.
    if (result.success) unawaited(_persistTriggerSettings());
    return result;
  }

  /// Applies trigger settings requested by the Digital Panel assistant.
  ///
  /// Uses the same driver, verification and persistence as the Trigger Setup
  /// window, then schedules a fresh digital acquisition so the assistant sees
  /// the result of the trigger change.
  Future<TriggerApplyResult> _applyTriggerConfigForAi(
    TriggerConfig config,
  ) async {
    final TriggerApplyResult result = await _applyTriggerConfig(config);
    if (result.success) _onDigitalPanelAiCommand('trigger_settings', 'write');
    return result;
  }

  /// Copies the active serial trigger to decode bus 1 and switches decode on.
  ///
  /// The firmware rejects the documented per-bus decode parameter commands;
  /// the accepted copy sequence is documented in [DecodeScpi]. Only `DCST?`
  /// has a query form, so the error queue and the reported decode state are
  /// the verification.
  Future<DecodeEnableResult> _enableSerialDecode(
    SerialTriggerConfig serial,
  ) async {
    if (!_isOnline) {
      return const DecodeEnableResult(
        success: false,
        errors: <String>['Device is offline.'],
      );
    }

    final List<String> warnings = <String>[];
    final List<String> sent = <String>[];

    // Clear stale queue entries so an earlier error is not blamed on the
    // decode setup.
    await _sendCommand('*CLS');

    // The copy uses the trigger currently active on the instrument. Its
    // analog channels must be switched on, otherwise the firmware ignores
    // them.
    for (final TriggerSource channel in serial.analogChannels) {
      final String command = '${channel.scpiToken}:TRA ON';
      sent.add(command);
      if (!await _sendCommand(command)) {
        return DecodeEnableResult(
          success: false,
          errors: <String>['Failed to send "$command".'],
          warnings: warnings,
          sentCommands: sent,
        );
      }
    }

    for (final String command in DecodeScpi.enableCommands()) {
      sent.add(command);
      if (!await _sendCommand(command)) {
        return DecodeEnableResult(
          success: false,
          errors: <String>['Failed to send "$command".'],
          warnings: warnings,
          sentCommands: sent,
        );
      }
    }

    final String? scpiError = await _triggerDriverInstance.lastScpiError();
    if (scpiError != null) {
      return DecodeEnableResult(
        success: false,
        errors: <String>[
          'The instrument rejected the decode settings: $scpiError',
        ],
        warnings: warnings,
        sentCommands: sent,
      );
    }

    try {
      final String raw = await _queryTriggerInstrument('DCST?');
      if (raw.toUpperCase().contains('OFF')) {
        warnings.add(
          'The instrument reports decode OFF after the enable command.',
        );
      }
    } on Object catch (error) {
      warnings.add('Could not verify the decode state: $error');
    }

    return DecodeEnableResult(
      success: true,
      warnings: warnings,
      sentCommands: sent,
    );
  }

  /// Level slider bounds of [source], derived from the channel scale.
  TriggerLevelBounds _triggerLevelBoundsFor(TriggerSource source) {
    final DeviceParams? params = _deviceParams;
    final String? key = source.channelKey;
    return TriggerLevelBounds.forChannel(
      offsetVolts: params?.voffsetFor(key),
      voltsPerDiv: params?.vdivFor(key),
      levelVolts: _triggerConfig?.levelVolts ?? 0,
    );
  }

  /// Generic threshold bounds used by the serial source rows.
  TriggerLevelBounds? get _triggerThresholdBounds {
    final DeviceParams? params = _deviceParams;
    if (params == null) return null;
    return TriggerLevelBounds.forChannel(
      offsetVolts: params.voffsetFor('ch1'),
      voltsPerDiv: params.vdivFor('ch1'),
      levelVolts: 0,
    );
  }
}
