part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeInitConfig on _OsciHomePageState {
  Future<void> _initialize() async {
    await _loadConfig();
    // Load the device profiles before the agents are configured so the
    // instrument agent has its command registry and knowledge from the start.
    await _ensureDeviceProfilesLoaded();
    await _checkNewsNotification();
    _loadProfileFiles();
    _startPingTimer();
    _configureSigGenDetection();
    _configureWaveformAi();
    // Configure AI agent on startup if provider, token, and model are valid
    if (_isAiEnabled) {
      _configureAiService();
    }
  }

  /// Loads all device profiles once and keeps the oscilloscope context.
  ///
  /// Profile failures are logged but do not stop the application: the affected
  /// feature reports a controlled [DeviceErrorCode] when it is used.
  Future<void> _ensureDeviceProfilesLoaded() {
    final existing = _deviceProfileLoad;
    if (existing != null) return existing;
    final future = _loadDeviceProfiles();
    _deviceProfileLoad = future;
    return future;
  }

  Future<void> _loadDeviceProfiles() async {
    final logger = AppLogger(agentName: 'main', toolName: 'loadDeviceProfiles');
    final store = DeviceProfileStore(
      assetSource: const FlutterDeviceAssetSource(),
    );
    DeviceAgentContext? sdsContext;
    try {
      final report = await store.loadAll();
      for (final entry in report.errors.entries) {
        logger.warning(
          'Device profile "${entry.key}" failed to load: ${entry.value}',
        );
      }
      final sds = store.getProfile(DeviceProfileIds.sds1000xe);
      sdsContext = sds == null
          ? null
          : DeviceAgentContext(
              profile: sds,
              identity: store.resolveModel(
                _deviceModel,
                configuredDevice: sds.profileId,
              ),
            );
      logger.log(
        'Loaded device profiles: ${store.loadedProfileIds.join(', ')}',
      );
    } catch (error) {
      // A profile failure must not stop application startup. The affected
      // features report PROFILE_NOT_LOADED when they are used.
      logger.error('Device profile initialization failed: $error');
    }
    if (mounted) {
      _setState(() {
        _deviceProfileStore = store;
        _sdsDeviceContext = sdsContext;
      });
    } else {
      _deviceProfileStore = store;
      _sdsDeviceContext = sdsContext;
    }
  }

  /// Returns the profile store, loading it on first use if necessary.
  Future<DeviceProfileStore?> _deviceProfiles() async {
    await _ensureDeviceProfilesLoaded();
    return _deviceProfileStore;
  }

  Future<void> _loadConfig() async {
    // Move a plaintext token from an older version into secure storage before
    // any AI setting is read.
    await SecretStore.initialize();
    final ip = await AppPreferences.getString('osci_ip');
    final isUsb = await AppPreferences.getBool('osci_is_usb');
    final provider = await AppPreferences.getString('ai_provider');
    final token = await SecretStore.readToken();
    final model = await AppPreferences.getString('llm_model');
    final saveWithParams = await AppPreferences.getBool('save_with_params');
    final askForFilenamePrefix = await AppPreferences.getBool(
      'ask_for_filename_prefix',
    );
    final signalGenerator = await AppPreferences.getString('siggen_device');
    final sigGenPort = await AppPreferences.getString('siggen_port');
    final fullMemoryTransfer = await AppPreferences.getBool(
      'waveform_full_memory',
    );
    final digitalChannelVisibility = await AppPreferences.getString(
      'digital_channel_visibility',
    );
    final digitalChannelOffsets = await AppPreferences.getString(
      'digital_channel_offsets',
    );
    final analogChannelVisibility = await AppPreferences.getString(
      'digital_analog_channel_visibility',
    );
    final analogChannelOffsets = await AppPreferences.getString(
      'digital_analog_channel_offsets',
    );
    final digitalMarkers = await AppPreferences.getString('digital_markers');
    final digitalChannelLabels = await AppPreferences.getString(
      'digital_channel_labels',
    );
    final digitalDecode = await AppPreferences.getString('digital_decode');
    final triggerPanel = await AppPreferences.getString(
      'digital_trigger_panel',
    );
    final screenSettings = await ScreenSettingsStore.load();
    _setState(() {
      _ipAddress = ip ?? '192.168.1.100';
      _isUsb = isUsb ?? false;
      Vxi11Instrument.isUsbMode = _isUsb;
      _aiProvider = provider ?? '';
      _aiApiToken = token ?? '';
      _llmModel = model ?? '';
      _saveWithParams = saveWithParams ?? false;
      _askForFilenamePrefix = askForFilenamePrefix ?? false;
      _signalGenerator =
          signalGenerator == 'jds6600' || signalGenerator == 'fy6900'
          ? signalGenerator!
          : 'none';
      _sigGenPort = sigGenPort;
      _acquisitionController.fullMemoryTransfer = fullMemoryTransfer ?? false;
      _screenSettings = screenSettings;
      _restoreDigitalChannelVisibility(digitalChannelVisibility);
      _restoreDigitalChannelOffsets(digitalChannelOffsets);
      _restoreAnalogChannelVisibility(analogChannelVisibility);
      _restoreAnalogChannelOffsets(analogChannelOffsets);
      _restoreDigitalAnnotations(digitalMarkers, digitalChannelLabels);
      _restoreDigitalDecodeSettings(digitalDecode);
      _restoreTriggerSettings(triggerPanel);
    });
    await _spectrumController.loadSettings();
  }

  Future<void> _saveConfig() async {
    // The token belongs in the OS credential store. preferences.json keeps
    // only the reference; the plaintext key is a last resort when no secure
    // backend is available, so the AI configuration is never lost.
    final tokenStored = await SecretStore.writeToken(_aiApiToken);
    await AppPreferences.setAll({
      'osci_ip': _ipAddress,
      'osci_is_usb': _isUsb,
      'ai_provider': _aiProvider,
      if (!tokenStored && _aiApiToken.trim().isNotEmpty)
        aiApiTokenLegacyPreferenceKey: _aiApiToken,
      'llm_model': _llmModel,
      'siggen_device': _signalGenerator,
      'waveform_full_memory': _acquisitionController.fullMemoryTransfer,
      'digital_channel_visibility': _digitalChannelVisibilityPreference(),
      'digital_channel_offsets': _digitalChannelOffsetsPreference(),
      'digital_analog_channel_visibility': _analogChannelVisibilityPreference(),
      'digital_analog_channel_offsets': _analogChannelOffsetsPreference(),
      'digital_decode': jsonEncode(_digitalController.decodeSettings.toJson()),
      ..._spectrumPreferenceEntries(),
    });
  }

  /// Restores the persisted digital channel selection from [stored], a
  /// 16-character string of `0`/`1` flags. Invalid values are ignored.
  void _restoreDigitalChannelVisibility(String? stored) {
    if (stored == null || stored.length != 16) return;
    for (var channel = 0; channel < 16; channel++) {
      _digitalController.setChannelVisible(channel, stored[channel] == '1');
    }
  }

  String _digitalChannelVisibilityPreference() => [
    for (final visible in _digitalController.channelVisible)
      visible ? '1' : '0',
  ].join();

  Future<void> _persistDigitalChannelVisibility() async {
    await AppPreferences.setString(
      'digital_channel_visibility',
      _digitalChannelVisibilityPreference(),
    );
  }

  /// JSON list of the D0–D15 lane offsets, in lane-height units.
  String _digitalChannelOffsetsPreference() =>
      jsonEncode(_digitalController.channelOffsets);

  /// Persists the lane positions so they survive an application restart.
  Future<void> _persistDigitalChannelOffsets() async {
    await AppPreferences.setString(
      'digital_channel_offsets',
      _digitalChannelOffsetsPreference(),
    );
  }

  /// Restores the persisted D0–D15 lane positions from [stored]. A value with
  /// the wrong shape is ignored.
  void _restoreDigitalChannelOffsets(String? stored) {
    if (stored == null || stored.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(stored);
      if (decoded is! List || decoded.length != 16) return;
      final offsets = <double>[];
      for (final dynamic value in decoded) {
        if (value is! num || !value.isFinite) return;
        offsets.add(value.toDouble());
      }
      _digitalController.setChannelOffsets(offsets);
    } catch (_) {
      // Ignore malformed persisted state.
    }
  }

  /// Restores the persisted analog channel selection from [stored], a
  /// 4-character string of `0`/`1` flags. Invalid values are ignored.
  void _restoreAnalogChannelVisibility(String? stored) {
    if (stored == null || stored.length != 4) return;
    for (var channel = 0; channel < 4; channel++) {
      _digitalController.setAnalogChannelVisible(
        channel,
        stored[channel] == '1',
      );
    }
  }

  String _analogChannelVisibilityPreference() => [
    for (final visible in _digitalController.analogChannelVisible)
      visible ? '1' : '0',
  ].join();

  Future<void> _persistAnalogChannelVisibility() async {
    await AppPreferences.setString(
      'digital_analog_channel_visibility',
      _analogChannelVisibilityPreference(),
    );
  }

  /// JSON list of the CH1–CH4 lane offsets, in lane-height units.
  String _analogChannelOffsetsPreference() =>
      jsonEncode(_digitalController.analogChannelOffsets);

  /// Persists the analog lane positions so they survive a restart.
  Future<void> _persistAnalogChannelOffsets() async {
    await AppPreferences.setString(
      'digital_analog_channel_offsets',
      _analogChannelOffsetsPreference(),
    );
  }

  /// Restores the persisted analog lane positions from [stored].
  void _restoreAnalogChannelOffsets(String? stored) {
    if (stored == null || stored.isEmpty) return;
    try {
      final dynamic decoded = jsonDecode(stored);
      if (decoded is! List || decoded.length != 4) return;
      final offsets = <double>[];
      for (final dynamic value in decoded) {
        if (value is! num || !value.isFinite) return;
        offsets.add(value.toDouble());
      }
      _digitalController.setAnalogChannelOffsets(offsets);
    } catch (_) {
      // Ignore malformed persisted state.
    }
  }

  String _digitalMarkersPreference() => jsonEncode([
    for (var index = 0; index < _digitalMarkers.length; index++)
      {
        'time': _digitalMarkers[index],
        'label': index < _digitalMarkerLabels.length
            ? _digitalMarkerLabels[index]
            : null,
      },
  ]);

  String _digitalChannelLabelsPreference() => jsonEncode(_digitalChannelLabels);

  /// Persists marker positions/labels and the D0–D15 labels.
  Future<void> _persistDigitalAnnotations() async {
    await AppPreferences.setAll(<String, dynamic>{
      'digital_markers': _digitalMarkersPreference(),
      'digital_channel_labels': _digitalChannelLabelsPreference(),
    });
  }

  /// Restores marker positions/labels and the D0–D15 labels. Malformed
  /// persisted state is ignored.
  void _restoreDigitalAnnotations(String? markersJson, String? labelsJson) {
    if (markersJson != null) {
      try {
        final dynamic decoded = jsonDecode(markersJson);
        if (decoded is List) {
          _digitalMarkers.clear();
          _digitalMarkerLabels.clear();
          for (final dynamic entry in decoded) {
            if (_digitalMarkers.length >= _maxDigitalMarkers) break;
            if (entry is! Map) continue;
            final dynamic time = entry['time'];
            if (time is! num) continue;
            _digitalMarkers.add(time.toDouble());
            final dynamic label = entry['label'];
            _digitalMarkerLabels.add(
              label is String && label.isNotEmpty ? label : null,
            );
          }
        }
      } catch (_) {
        // Ignore malformed persisted state.
      }
    }
    if (labelsJson != null) {
      try {
        final dynamic decoded = jsonDecode(labelsJson);
        if (decoded is List && decoded.length == 16) {
          for (var channel = 0; channel < 16; channel++) {
            final dynamic value = decoded[channel];
            _digitalChannelLabels[channel] = value is String && value.isNotEmpty
                ? value
                : null;
          }
        }
      } catch (_) {
        // Ignore malformed persisted state.
      }
    }
  }

  /// Persists the protocol decode configuration.
  Future<void> _persistDigitalDecodeSettings() async {
    await AppPreferences.setString(
      'digital_decode',
      jsonEncode(_digitalController.decodeSettings.toJson()),
    );
  }

  /// Restores the protocol decode configuration. Malformed state is ignored.
  void _restoreDigitalDecodeSettings(String? stored) {
    if (stored == null || stored.isEmpty) return;
    try {
      final settings = DigitalDecodeSettings.tryFromJson(jsonDecode(stored));
      if (settings != null) _digitalController.setDecodeSettings(settings);
    } catch (_) {
      // Ignore malformed persisted state.
    }
  }

  /// Restores the trigger setup panel state from [stored].
  ///
  /// The instrument keeps the applied trigger itself; this restores the cached
  /// configuration and the values it cannot report back: the active serial
  /// bus and the digital pattern states. Malformed state is ignored.
  void _restoreTriggerSettings(String? stored) {
    if (stored == null || stored.isEmpty) return;
    try {
      final settings = TriggerPanelSettings.tryFromJson(jsonDecode(stored));
      if (settings == null) return;
      _triggerConfig = settings.config;
      _triggerActiveTypeToken = settings.activeTypeToken;
      _triggerSerialBus = settings.config.serial.bus;
      _triggerDigitalPattern
        ..clear()
        ..addAll(settings.digitalPattern);
    } catch (_) {
      // Ignore malformed persisted state.
    }
  }

  /// Persists the trigger setup panel state for the next start.
  Future<void> _persistTriggerSettings() async {
    final settings = TriggerPanelSettings(
      config: _triggerConfig ?? TriggerConfig.defaults,
      activeTypeToken: _triggerActiveTypeToken,
      digitalPattern: Map<PatternChannel, PatternState>.of(
        _triggerDigitalPattern,
      ),
    );
    await AppPreferences.setString(
      'digital_trigger_panel',
      jsonEncode(settings.toJson()),
    );
  }

  void _showConfigDialog(BuildContext context) {
    _setState(() {
      _showSettings = !_showSettings;
      if (_showSettings) {
        // Calculate center position for the settings panel
        // Panel width is 400, we need to position it in the center of the window
        // We'll get the window size and calculate the center
        _calculateAndSetCenterPosition();
      }
    });
  }

  Future<void> _calculateAndSetCenterPosition() async {
    try {
      final windowSize = await windowManager.getSize();
      final panelWidth = settingsPanelWidth;
      // Approximate height including the signal-generator section.
      final panelHeight = settingsPanelApproximateHeight;

      final centerX = ((windowSize.width - panelWidth) / 2)
          .clamp(20.0, 1e9)
          .toDouble();
      final centerY = ((windowSize.height - panelHeight) / 2)
          .clamp(20.0, 1e9)
          .toDouble();

      _setState(() {
        _settingsOffset = Offset(centerX, centerY);
      });
    } catch (e) {
      // Fallback to a reasonable position if we can't get window size
      _setState(() {
        _settingsOffset = const Offset(100, 100);
      });
    }
  }
}
