part of 'home_page.dart';

// Screenshot hotkey: captures the diagram of the visible panel and writes it
// as a numbered PNG under `screenshots/<panel>/` or copies it to the
// clipboard, as configured.

/// Pixel ratio used for panel captures; matches the PDF report images.
const double _panelScreenshotPixelRatio = 2.0;

/// The diagrams the screenshot hotkey can capture.
enum _ScreenshotTarget { control, waveform, spectrum, digital, logger, bode }

extension _HomeScreenshots on _OsciHomePageState {
  /// Restores the configured screenshot shortcut and destination.
  Future<void> _loadScreenshotSettings() async {
    final storedShortcut = await AppPreferences.getString(
      'screenshot_shortcut',
    );
    final storedDestination = await AppPreferences.getString(
      'screenshot_destination',
    );
    if (!mounted) return;
    final shortcut = KeyboardShortcut.fromPreference(
      storedShortcut,
      fallback: ShortcutAction.screenshot.defaultShortcut,
    );
    final destination = ScreenshotDestination.fromPreference(storedDestination);
    _setState(() {
      _screenshotShortcut = shortcut;
      _screenshotDestination = destination;
    });
  }

  bool _handleScreenshotShortcut(KeyEvent event) {
    if (!_screenshotShortcut.matches(event)) return false;
    unawaited(_captureActiveScreenshot());
    return true;
  }

  /// The diagram currently on screen, or null when the visible panel has no
  /// capturable diagram.
  _ScreenshotTarget? _activeScreenshotTarget() {
    if (_activePanel == ActivePanel.bode) return _ScreenshotTarget.bode;
    if (_activePanel == ActivePanel.dataLogger) return _ScreenshotTarget.logger;
    if (_activePanel != ActivePanel.none) return null;
    if (_digitalAcquired) return _ScreenshotTarget.digital;
    if (_waveformAcquired) {
      return switch (_effectiveWaveformViewMode) {
        _WaveformViewMode.time => _ScreenshotTarget.waveform,
        _WaveformViewMode.spectrum => _ScreenshotTarget.spectrum,
        // The debug-only analysis view has no waveform diagram of its own.
        _WaveformViewMode.analysis => null,
      };
    }
    if (_screenshot != null) return _ScreenshotTarget.control;
    return null;
  }

  Future<void> _captureActiveScreenshot() async {
    if (_screenshotCaptureInProgress) return;
    _screenshotCaptureInProgress = true;
    try {
      final target = _activeScreenshotTarget();
      if (target == null) {
        _showInfoSnackBar('No diagram is visible to capture.');
        return;
      }
      switch (target) {
        case _ScreenshotTarget.control:
          await _captureScopeScreenshot();
        case _ScreenshotTarget.waveform:
          await _capturePanelBoundary(_waveformKey, 'waveform');
        case _ScreenshotTarget.spectrum:
          await _capturePanelBoundary(_spectrumKey, 'waveform');
        case _ScreenshotTarget.digital:
          await _capturePanelBoundary(_digitalChartKey, 'digital');
        case _ScreenshotTarget.logger:
          await _capturePanelBoundary(_dlPlotKey, 'logger');
        case _ScreenshotTarget.bode:
          await _capturePanelBoundary(_bodePlotKey, 'bode');
      }
    } catch (e) {
      AppLogger().warning('Screenshot hotkey failed: $e');
      _showErrorSnackBar('Screenshot failed: $e');
    } finally {
      _screenshotCaptureInProgress = false;
    }
  }

  /// Captures the Control Panel: only the oscilloscope screen, not the panel.
  Future<void> _captureScopeScreenshot() async {
    final liveImage = _vncLive ? _liveScreenImage : null;

    if (_screenshotDestination == ScreenshotDestination.clipboard) {
      if (liveImage != null) {
        final data = await liveImage.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        if (data == null) {
          throw Exception('Failed to read the live screen.');
        }
        await _copyImageToClipboard(
          data.buffer.asUint8List(),
          liveImage.width,
          liveImage.height,
        );
        return;
      }
      final png = _screenshot;
      if (png == null) throw Exception('No scope screenshot available.');
      final decoded = img.decodePng(png);
      if (decoded == null) {
        throw Exception('Failed to decode the scope screenshot.');
      }
      await _copyImageToClipboard(
        decoded.getBytes(order: img.ChannelOrder.rgba),
        decoded.width,
        decoded.height,
      );
      return;
    }

    final Uint8List pngBytes;
    if (liveImage != null) {
      // While live, the SCDP screenshot is stale — use the current frame.
      final data = await liveImage.toByteData(format: ui.ImageByteFormat.png);
      if (data == null) throw Exception('Failed to encode the live screen.');
      pngBytes = data.buffer.asUint8List();
    } else {
      final png = _screenshot;
      if (png == null) throw Exception('No scope screenshot available.');
      pngBytes = png;
    }
    await _savePanelScreenshot('control', pngBytes);
  }

  /// Captures the [RepaintBoundary] behind [key] into `screenshots/<folder>/`.
  Future<void> _capturePanelBoundary(GlobalKey key, String folder) async {
    final boundary =
        key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) {
      throw Exception('The diagram is not visible.');
    }
    final image = await boundary.toImage(
      pixelRatio: _panelScreenshotPixelRatio,
    );
    try {
      if (_screenshotDestination == ScreenshotDestination.clipboard) {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data == null) {
          throw Exception('Failed to read the screenshot image.');
        }
        await _copyImageToClipboard(
          data.buffer.asUint8List(),
          image.width,
          image.height,
        );
      } else {
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data == null) {
          throw Exception('Failed to encode the screenshot.');
        }
        await _savePanelScreenshot(folder, data.buffer.asUint8List());
      }
    } finally {
      image.dispose();
    }
  }

  Future<void> _copyImageToClipboard(
    Uint8List rgbaBytes,
    int width,
    int height,
  ) async {
    await const ClipboardImageService().setImage(
      bytes: rgbaBytes,
      width: width,
      height: height,
    );
    _showInfoSnackBar('Screenshot copied to clipboard.');
  }

  Future<void> _savePanelScreenshot(String folder, Uint8List pngBytes) async {
    final directory = await AppPaths.getOrCreatePanelScreenshotsDir(folder);
    final file = await AppPaths.getUniqueFilePath(
      directory,
      'screenshot',
      'png',
    );
    await file.writeAsBytes(pngBytes);
    if (!mounted) return;
    _showInfoSnackBar(
      'Saved ${file.uri.pathSegments.last} in screenshots/$folder.',
    );
  }
}
