part of 'home_page.dart';

// Stage A extraction from home_page.dart. Do not add imports here.

extension _HomeSettings on _OsciHomePageState {
  Widget _buildSettingsPanel() {
    return SettingsPanel(
      offset: _settingsOffset,
      ipAddress: _ipAddress,
      isUsb: _isUsb,
      signalGenerator: _signalGenerator,
      onSignalGeneratorChanged: (value) async {
        final changed = value != _signalGenerator;
        _setState(() => _signalGenerator = value);
        await AppPreferences.setString('siggen_device', value);
        if (changed) {
          // The Bode service is bound to the service instance; stop it and
          // return to the configuration form before the family changes.
          _stopBodeIfRunning();
          if (_activePanel == ActivePanel.bode) {
            _setState(() => _activePanel = ActivePanel.none);
          }
        }
        _configureSigGenDetection();
        if (changed && _sigGenWindowCoordinator.isOpen) {
          // Bring the already open window forward after the host has been
          // rebound, so the user sees the new generator state immediately.
          unawaited(_sigGenWindowCoordinator.openOrFocus());
        }
      },
      onOpenShortcuts: _openKeyboardShortcutsDialog,
      onOpenAiConfiguration: _openAiConfigurationDialog,
      screenshotDestination: _screenshotDestination.id,
      onScreenshotDestinationChanged: (value) async {
        final destination = ScreenshotDestination.fromPreference(value);
        if (destination == _screenshotDestination) return;
        _setState(() => _screenshotDestination = destination);
        await AppPreferences.setString(
          'screenshot_destination',
          destination.id,
        );
      },
      saveWithParams: _saveWithParams,
      askForFilenamePrefix: _askForFilenamePrefix,
      callbacks: SettingsPanelCallbacks(
        onSave: (newIp, newIsUsb) async {
          final logger = AppLogger(agentName: 'main', toolName: 'onSave');
          logger.log('Saving config: ip=$newIp, isUsb=$newIsUsb');

          // The live session belongs to the old address/mode.
          _restoreLiveOnPanelReturn = false;
          _stopVncLive(fetchScreen: false, restoreAutoCapture: false);
          _clearVncAvailability();

          _setState(() {
            _ipAddress = newIp;
            _isUsb = newIsUsb;
            Vxi11Instrument.isUsbMode = newIsUsb;
            _deviceName = null;
            _deviceModel = null;
            _firmwareCompatibility = null;
            _numChannels = 2;
            _selectedChannel = 1;
            _showSettings = false;
          });
          await _saveConfig();
          _configureWaveformAi();
          _startPingTimer();

          if (_isAiEnabled) {
            logger.log(
              'AI is enabled, calling _configureAiService() for the new '
              'device address',
            );
            _configureAiService();
          }
        },
        onClose: () => _setState(() => _showSettings = false),
        onDrag: (delta) => _setState(() => _settingsOffset += delta),
      ),
      onSaveWithParamsChanged: (v) async {
        _setState(() => _saveWithParams = v);
        await AppPreferences.setBool('save_with_params', v);
      },
      onAskForFilenamePrefixChanged: (v) async {
        _setState(() => _askForFilenamePrefix = v);
        await AppPreferences.setBool('ask_for_filename_prefix', v);
      },
    );
  }

  /// Opens the AI configuration dialog for provider, token, model, MCP server
  /// and skills.
  Future<void> _openAiConfigurationDialog() async {
    final result = await showAiConfigurationDialog(
      context,
      providerNames: providerConfigs
          .map((config) => config.providerName)
          .toList(),
      providerName: _aiProvider,
      apiToken: _aiApiToken,
      modelName: _llmModel,
      skillsController: SkillsController.instance,
      onOpenMcpConfiguration: _mcpManager == null
          ? null
          : () => showMcpConfigurationDialog(context, _mcpManager!),
    );
    if (result == null || !mounted) return;
    await _applyAiConfiguration(result);
  }

  /// Persists the AI settings saved in the AI configuration dialog and
  /// reconfigures the AI features for the new provider, token and model.
  Future<void> _applyAiConfiguration(AiConfigurationResult result) async {
    final logger = AppLogger(
      agentName: 'main',
      toolName: '_applyAiConfiguration',
    );
    logger.log(
      'Saving AI config: provider=${result.providerName}, '
      'token length=${result.apiToken.length}, model="${result.modelName}"',
    );

    _setState(() {
      _aiProvider = result.providerName;
      _aiApiToken = result.apiToken;
      _llmModel = result.modelName;
    });
    await _saveConfig();
    _configureWaveformAi();

    if (_isAiEnabled) {
      _configureAiService();
    } else {
      // Provider, token or model is incomplete; stop the agent so no AI
      // request is sent with the previous configuration.
      _aiChatService.deactivate();
      if (mounted) {
        _setState(() {});
      }
    }
  }

  /// Whether a signal generator family is selected in the settings.
  bool get _hasSignalGenerator =>
      _signalGenerator == 'jds6600' || _signalGenerator == 'fy6900';

  /// Opens the central keyboard shortcut dialog and applies changes
  /// immediately.
  ///
  /// Without a selected signal generator the generator window cannot open, so
  /// its shortcut is not listed.
  Future<void> _openKeyboardShortcutsDialog() async {
    if (_keyboardShortcutDialogOpen) return;
    _keyboardShortcutDialogOpen = true;
    try {
      await showKeyboardShortcutDialog(
        context,
        actions: [
          if (_hasSignalGenerator) ShortcutAction.signalGenerator,
          ShortcutAction.calculator,
          ShortcutAction.screenshot,
        ],
        shortcuts: {
          ShortcutAction.signalGenerator: _signalGeneratorShortcut,
          ShortcutAction.calculator: _calculatorShortcut,
          ShortcutAction.screenshot: _screenshotShortcut,
        },
        onShortcutChanged: _applyShortcut,
      );
    } finally {
      _keyboardShortcutDialogOpen = false;
    }
  }

  /// Applies and persists a shortcut selected in the central dialog.
  void _applyShortcut(ShortcutAction action, KeyboardShortcut shortcut) {
    if (!mounted) return;
    if (_shortcutFor(action).id == shortcut.id) return;
    _setState(() {
      switch (action) {
        case ShortcutAction.signalGenerator:
          _signalGeneratorShortcut = shortcut;
        case ShortcutAction.calculator:
          _calculatorShortcut = shortcut;
        case ShortcutAction.screenshot:
          _screenshotShortcut = shortcut;
      }
    });
    unawaited(AppPreferences.setString(action.preferenceKey, shortcut.id));
  }

  KeyboardShortcut _shortcutFor(ShortcutAction action) => switch (action) {
    ShortcutAction.signalGenerator => _signalGeneratorShortcut,
    ShortcutAction.calculator => _calculatorShortcut,
    ShortcutAction.screenshot => _screenshotShortcut,
  };

  /// Opens the floating display adjustment panel at [globalPosition].
  void _openDisplayAdjustPanel(Offset globalPosition) {
    _setState(() {
      _displayAdjustOriginal = _screenSettings;
      _displayAdjustOffset = _clampDisplayAdjustOffset(globalPosition);
      _showDisplayAdjust = true;
    });
  }

  /// Restores the settings that were active when the panel was opened.
  void _cancelDisplayAdjust() {
    _setState(() {
      final original = _displayAdjustOriginal;
      if (original != null) _screenSettings = original;
      _showDisplayAdjust = false;
      _displayAdjustOriginal = null;
    });
  }

  /// Applies the values selected in the panel and persists them.
  void _saveDisplayAdjust(ScreenSettings settings) {
    _setState(() {
      _screenSettings = settings;
      _showDisplayAdjust = false;
      _displayAdjustOriginal = null;
    });
    unawaited(ScreenSettingsStore.save(settings));
  }

  /// Keeps the floating panel inside the window.
  Offset _clampDisplayAdjustOffset(Offset position) {
    final size = MediaQuery.sizeOf(context);
    const margin = 8.0;
    final maxX = size.width - displayAdjustPanelWidth - margin;
    final maxY = size.height - displayAdjustPanelApproximateHeight - margin;
    return Offset(
      position.dx.clamp(margin, maxX < margin ? margin : maxX).toDouble(),
      position.dy.clamp(margin, maxY < margin ? margin : maxY).toDouble(),
    );
  }

  Widget _buildDisplayAdjustPanel() {
    return DisplayAdjustPanel(
      offset: _displayAdjustOffset,
      settings: _screenSettings,
      onChanged: (settings) => _setState(() => _screenSettings = settings),
      onSave: _saveDisplayAdjust,
      onCancel: _cancelDisplayAdjust,
      onDrag: (delta) => _setState(
        () => _displayAdjustOffset = _clampDisplayAdjustOffset(
          _displayAdjustOffset + delta,
        ),
      ),
    );
  }
}
