import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import 'ai_assistant_button.dart';
import 'animated_sync_icon.dart';
import 'osci_knob_widgets.dart';
import 'section_frame.dart';
import '../ai/ai_settings.dart';
import '../ai/control_panel_chat_controller.dart';
import '../app/app_config.dart' show KnobId, autoSetupButtonLabel;
import '../app/pdf_report_store.dart';
import '../app/screen_settings.dart';
import '../devices/device_agent_context.dart';
import '../timelapse/timelapse_playback_controller.dart';
import '../voice/voice_input_service.dart';
import 'control_panel_chat_overlay.dart';
import 'report_viewer_button.dart';
import 'timelapse_player_overlay.dart';

/// A widget that renders a physical oscilloscope control panel overlay
/// on top of a screenshot image.
class PhysicalControlPanel extends StatelessWidget {
  /// Fixed brightness offset added to the live VNC frame.
  ///
  /// The instrument's VNC stream is darker than a screenshot, so the offset
  /// keeps both views visually equal under the default settings.
  static const double vncLiveBrightnessBoost = 0.20;

  final bool isOnline;
  final bool isProcessingEvent;
  final Uint8List screenshot;
  final bool ch1Enabled;
  final bool ch2Enabled;

  /// Number of analog channels the connected instrument provides.
  final int channelCount;

  /// Channel the shared vertical knobs act on in the four-channel layout.
  final int selectedChannel;

  final ValueChanged<String> onChannelToggle;
  final ValueChanged<int>? onSoftKeyPressed;
  final VoidCallback? onMenuPressed;
  final void Function(KnobId knob, double newValue)? onKnobChanged;

  /// Reports a finished knob drag as signed 30° steps.
  ///
  /// Positive steps turn the knob clockwise. [newValue] is the visual value
  /// after the drag.
  final void Function(KnobId knob, int steps, double newValue)? onKnobStepped;

  final void Function(KnobId knob)? onKnobTapped;
  final ValueChanged<String>? onMenuButtonPressed;
  final ValueChanged<String>? onVerticalButtonPressed;
  final ValueChanged<String>? onNavigationButtonPressed;
  final ValueChanged<String>? onHorizontalButtonPressed;
  final ValueChanged<String>? onTriggerButtonPressed;

  /// Whether the periodic screen capture (every 4 seconds) is enabled.
  final bool autoCaptureEnabled;

  /// Called when the automatic screen capture toggle is pressed.
  final ValueChanged<bool>? onAutoCaptureChanged;

  /// Whether a timelapse run is active; the button then stops the run.
  final bool timelapseRunning;

  /// Starts or stops a timelapse run; null disables the button.
  final VoidCallback? onTimelapsePressed;

  /// Whether the live screen (VNC) toggle is offered at all.
  ///
  /// Only four-channel instruments connected over IP whose built-in VNC
  /// server answers qualify.
  final bool showLiveButton;

  /// Whether the live screen is currently displayed instead of the captured
  /// screenshot.
  final bool liveEnabled;

  /// Whether the live screen can be switched on. False after the VNC server
  /// went away; the button stays visible but disabled.
  final bool liveAvailable;

  /// Called when the live screen toggle is pressed.
  final ValueChanged<bool>? onLiveChanged;

  /// Latest VNC frame shown while [liveEnabled] is true.
  final ui.Image? liveScreen;

  /// Brightness and contrast applied to the displayed screenshot and live
  /// frame.
  final ScreenSettings screenSettings;

  /// Called when the screenshot is right-clicked; receives the global
  /// position of the secondary tap.
  final ValueChanged<Offset>? onDisplaySettingsRequested;

  /// AI provider/token/model settings for the Control Panel assistant.
  ///
  /// Null when the AI is not configured; the AI button is then disabled.
  final AiSettings? aiSettings;

  /// Controller that owns the Control Panel AI conversation.
  ///
  /// When null, no chat overlay is built and the AI button stays disabled.
  final ControlPanelChatController? chatController;

  /// Instrument address used by the Control Panel assistant.
  final String? vxi11Host;

  /// Active device profile context for command validation.
  final DeviceAgentContext? instrumentDeviceContext;

  /// Shared microphone service for the Control Panel assistant.
  final VoiceInputService? voiceInput;

  /// Playback state of a saved timelapse shown in place of the screenshot.
  ///
  /// When null, the player overlay and the white frame border are disabled.
  final TimelapsePlaybackController? timelapsePlayback;

  const PhysicalControlPanel({
    super.key,
    required this.isOnline,
    this.isProcessingEvent = false,
    required this.screenshot,
    required this.ch1Enabled,
    required this.ch2Enabled,
    this.channelCount = 2,
    this.selectedChannel = 1,
    required this.onChannelToggle,
    this.onSoftKeyPressed,
    this.onMenuPressed,
    this.onKnobChanged,
    this.onKnobStepped,
    this.onKnobTapped,
    this.onMenuButtonPressed,
    this.onVerticalButtonPressed,
    this.onNavigationButtonPressed,
    this.onHorizontalButtonPressed,
    this.onTriggerButtonPressed,
    this.autoCaptureEnabled = false,
    this.onAutoCaptureChanged,
    this.timelapseRunning = false,
    this.onTimelapsePressed,
    this.showLiveButton = false,
    this.liveEnabled = false,
    this.liveAvailable = true,
    this.onLiveChanged,
    this.liveScreen,
    this.screenSettings = ScreenSettings.defaults,
    this.onDisplaySettingsRequested,
    this.aiSettings,
    this.chatController,
    this.vxi11Host,
    this.instrumentDeviceContext,
    this.voiceInput,
    this.timelapsePlayback,
  });

  /// Input is locked while a SCPI event is being processed or while the
  /// automatic screen capture is enabled. The auto-capture toggle itself
  /// stays operable so it can be switched off again.
  bool get _inputLocked => isProcessingEvent || autoCaptureEnabled;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double totalWidth = constraints.maxWidth;
        final double totalHeight = constraints.maxHeight;
        final double leftWidth = totalWidth * 0.6;
        return SizedBox(
          width: totalWidth,
          height: totalHeight,
          child: CustomMultiChildLayout(
            delegate: _PhysicalPanelLayoutDelegate(
              leftWidth: leftWidth,
              rightWidth: totalWidth - leftWidth,
              softKeyHeight: 50,
            ),
            children: [
              // Left Side: Display Area (now contains the actual screenshot)
              LayoutId(
                id: _PhysicalPanelSlot.display,
                child: AspectRatio(
                  aspectRatio: _displayAspectRatio,
                  child: Container(
                    color: const Color(0xFF0A192F),
                    child: _buildDisplayArea(),
                  ),
                ),
              ),
              // Bottom Bar (Soft keys)
              LayoutId(
                id: _PhysicalPanelSlot.softKeys,
                child: Container(
                  height: 50, // Reduced height for tighter fit
                  color: const Color(0xFF2C3E50),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              flex: 2, // Reduced to half of original width
                              child: Container(
                                color: const Color(
                                  0xFF0A192F,
                                ), // Same as panel background
                              ),
                            ), // Half the previous width - blended with background
                            _buildSoftKey('M1', flex: 18),
                            _buildSoftKey('M2', flex: 18),
                            _buildSoftKey('M3', flex: 18),
                            _buildSoftKey('M4', flex: 18),
                            _buildSoftKey('M5', flex: 18),
                            _buildSoftKey('M6', flex: 18),
                            Expanded(
                              flex: 14,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 1.0,
                                ),
                                child: _buildRoundMenuButton(),
                              ),
                            ), // 70% of M6 width (20 flex)
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Right Side: Control Panel.
              LayoutId(
                id: _PhysicalPanelSlot.controls,
                child: Stack(
                  children: [
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      child: _buildBorderedSectionWithoutTitle(
                        Container(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Color(0xFF172A45), Color(0xFF0A192F)],
                            ),
                          ),
                          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
                          child: Column(
                            children: [
                              Expanded(
                                child: SingleChildScrollView(
                                  child: Column(
                                    children: [
                                      // Top Section: Intensity and Main Buttons
                                      Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          _buildKnobSection(
                                            'Intensity\nAdjust',
                                            60,
                                            onChanged: onKnobChanged != null
                                                ? (v) => onKnobChanged!(
                                                    KnobId.intensityAdjust,
                                                    v,
                                                  )
                                                : null,
                                            onStepped: onKnobStepped != null
                                                ? (steps, v) => onKnobStepped!(
                                                    KnobId.intensityAdjust,
                                                    steps,
                                                    v,
                                                  )
                                                : null,
                                            showCounter: false,
                                            onTap: onKnobTapped != null
                                                ? () => onKnobTapped!(
                                                    KnobId.intensityAdjust,
                                                  )
                                                : null,
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            flex: 4,
                                            child: _buildMenuGrid(),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            flex: 1,
                                            child: ConstrainedBox(
                                              constraints: const BoxConstraints(
                                                maxWidth: 100,
                                              ),
                                              child: _buildVerticalButtonGroup([
                                                'History',
                                                'Decode',
                                                'Run/Stop',
                                                autoSetupButtonLabel,
                                              ]),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (channelCount >= 4) ...[
                                        const SizedBox(height: 10),
                                        _buildFourChannelNavigationRow(),
                                      ],
                                      const SizedBox(height: 10),
                                      // Control Sections Row
                                      IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            // Vertical Section
                                            Expanded(
                                              flex: 2,
                                              child: _buildSectionWrapper(
                                                'Vertical',
                                                channelCount >= 4
                                                    ? _buildFourChannelVerticalLayout()
                                                    : Row(
                                                        mainAxisAlignment:
                                                            MainAxisAlignment
                                                                .center,
                                                        children: [
                                                          _buildChannelColumn(
                                                            'CH1',
                                                          ),
                                                          const SizedBox(
                                                            width: 20,
                                                          ),
                                                          _buildChannelColumn(
                                                            'CH2',
                                                          ),
                                                        ],
                                                      ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            // Horizontal Section
                                            Expanded(
                                              flex: 1,
                                              child: _buildSectionWrapper(
                                                'Horizontal',
                                                Column(
                                                  children: [
                                                    const Text(
                                                      's <-> ns',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    _buildKnob(
                                                      70,
                                                      onChanged:
                                                          onKnobChanged != null
                                                          ? (
                                                              v,
                                                            ) => onKnobChanged!(
                                                              KnobId
                                                                  .horizontalTime,
                                                              v,
                                                            )
                                                          : null,
                                                      onStepped:
                                                          onKnobStepped != null
                                                          ? (
                                                              steps,
                                                              v,
                                                            ) => onKnobStepped!(
                                                              KnobId
                                                                  .horizontalTime,
                                                              steps,
                                                              v,
                                                            )
                                                          : null,
                                                      showCounter: false,
                                                      invertArrows: true,
                                                      onTap:
                                                          onKnobTapped != null
                                                          ? () => onKnobTapped!(
                                                              KnobId
                                                                  .horizontalTime,
                                                            )
                                                          : null,
                                                    ),
                                                    const SizedBox(height: 25),
                                                    _buildOscButton(
                                                      'Roll',
                                                      onTap:
                                                          (isOnline &&
                                                              onHorizontalButtonPressed !=
                                                                  null &&
                                                              !_inputLocked)
                                                          ? () =>
                                                                onHorizontalButtonPressed!(
                                                                  'Roll',
                                                                )
                                                          : null,
                                                    ),
                                                    if (channelCount >= 4) ...[
                                                      const SizedBox(
                                                        height: 10,
                                                      ),
                                                      _buildOscButton(
                                                        'Search',
                                                        onTap:
                                                            (isOnline &&
                                                                onHorizontalButtonPressed !=
                                                                    null &&
                                                                !_inputLocked)
                                                            ? () =>
                                                                  onHorizontalButtonPressed!(
                                                                    'Search',
                                                                  )
                                                            : null,
                                                      ),
                                                    ],
                                                    const Spacer(),
                                                    const Text(
                                                      'Position',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    _buildKnob(
                                                      50,
                                                      onChanged:
                                                          onKnobChanged != null
                                                          ? (
                                                              v,
                                                            ) => onKnobChanged!(
                                                              KnobId
                                                                  .horizontalPosition,
                                                              v,
                                                            )
                                                          : null,
                                                      onStepped:
                                                          onKnobStepped != null
                                                          ? (
                                                              steps,
                                                              v,
                                                            ) => onKnobStepped!(
                                                              KnobId
                                                                  .horizontalPosition,
                                                              steps,
                                                              v,
                                                            )
                                                          : null,
                                                      showCounter: false,
                                                      onTap:
                                                          onKnobTapped != null
                                                          ? () => onKnobTapped!(
                                                              KnobId
                                                                  .horizontalPosition,
                                                            )
                                                          : null,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            // Trigger Section
                                            Expanded(
                                              flex: 1,
                                              child: _buildSectionWrapper(
                                                'Trigger',
                                                Column(
                                                  children: [
                                                    _buildOscButton(
                                                      'Setup',
                                                      onTap:
                                                          (isOnline &&
                                                              onTriggerButtonPressed !=
                                                                  null &&
                                                              !_inputLocked)
                                                          ? () =>
                                                                onTriggerButtonPressed!(
                                                                  'Setup',
                                                                )
                                                          : null,
                                                    ),
                                                    const SizedBox(height: 10),
                                                    _buildOscButton(
                                                      'Auto',
                                                      onTap:
                                                          (isOnline &&
                                                              onTriggerButtonPressed !=
                                                                  null &&
                                                              !_inputLocked)
                                                          ? () =>
                                                                onTriggerButtonPressed!(
                                                                  'Auto',
                                                                )
                                                          : null,
                                                    ),
                                                    const SizedBox(height: 10),
                                                    _buildOscButton(
                                                      'Normal',
                                                      onTap:
                                                          (isOnline &&
                                                              onTriggerButtonPressed !=
                                                                  null &&
                                                              !_inputLocked)
                                                          ? () =>
                                                                onTriggerButtonPressed!(
                                                                  'Normal',
                                                                )
                                                          : null,
                                                    ),
                                                    const SizedBox(height: 10),
                                                    _buildOscButton(
                                                      'Single',
                                                      onTap:
                                                          (isOnline &&
                                                              onTriggerButtonPressed !=
                                                                  null &&
                                                              !_inputLocked)
                                                          ? () =>
                                                                onTriggerButtonPressed!(
                                                                  'Single',
                                                                )
                                                          : null,
                                                    ),
                                                    if (channelCount >= 4) ...[
                                                      const SizedBox(
                                                        height: 10,
                                                      ),
                                                      _buildOscButton(
                                                        'Digital',
                                                        onTap:
                                                            (isOnline &&
                                                                onTriggerButtonPressed !=
                                                                    null &&
                                                                !_inputLocked)
                                                            ? () =>
                                                                  onTriggerButtonPressed!(
                                                                    'Digital',
                                                                  )
                                                            : null,
                                                      ),
                                                    ],
                                                    const Spacer(),
                                                    const Text(
                                                      'Level',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                      ),
                                                    ),
                                                    const SizedBox(height: 8),
                                                    _buildKnob(
                                                      50,
                                                      onChanged:
                                                          onKnobChanged != null
                                                          ? (
                                                              v,
                                                            ) => onKnobChanged!(
                                                              KnobId
                                                                  .triggerLevel,
                                                              v,
                                                            )
                                                          : null,
                                                      onStepped:
                                                          onKnobStepped != null
                                                          ? (
                                                              steps,
                                                              v,
                                                            ) => onKnobStepped!(
                                                              KnobId
                                                                  .triggerLevel,
                                                              steps,
                                                              v,
                                                            )
                                                          : null,
                                                      showCounter: false,
                                                      onTap:
                                                          onKnobTapped != null
                                                          ? () => onKnobTapped!(
                                                              KnobId
                                                                  .triggerLevel,
                                                            )
                                                          : null,
                                                    ),
                                                  ],
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              Padding(
                                padding: const EdgeInsets.only(top: 4),
                                child: Row(
                                  children: [
                                    const Spacer(),
                                    if (showLiveButton) ...[
                                      _buildLiveToggle(),
                                      const SizedBox(width: 6),
                                    ],
                                    _buildTimelapseButton(),
                                    const SizedBox(width: 6),
                                    _buildAutoCaptureToggle(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (!isOnline)
                      Positioned.fill(
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.6),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 24,
                                vertical: 12,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black,
                                border: Border.all(
                                  color: Colors.redAccent,
                                  width: 2,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: const Text(
                                'OFFLINE',
                                style: TextStyle(
                                  color: Colors.redAccent,
                                  fontSize: 32,
                                  fontWeight: FontWeight.bold,
                                  letterSpacing: 4,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    // Keep the report viewer and AI assistant reachable while
                    // the controls are covered by the OFFLINE overlay.
                    if (!isOnline)
                      Positioned(
                        top: 12,
                        right: 12,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const ReportViewerButton(
                              category: PdfReportCategory.screenshot,
                            ),
                            if (chatController != null) ...[
                              const SizedBox(width: 8),
                              _buildAiButton(),
                            ],
                          ],
                        ),
                      ),
                    if (chatController != null)
                      Positioned.fill(
                        child: ControlPanelChatOverlay(
                          controller: chatController!,
                          aiSettings: aiSettings,
                          vxi11Host: vxi11Host,
                          instrumentDeviceContext: instrumentDeviceContext,
                          voiceInput: voiceInput,
                        ),
                      ),
                  ],
                ),
              ),
              // The report viewer and AI assistant float above the bordered
              // button panel, at the top right of the panel area.
              if (isOnline)
                LayoutId(
                  id: _PhysicalPanelSlot.aiButton,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const ReportViewerButton(
                        category: PdfReportCategory.screenshot,
                      ),
                      const SizedBox(width: 8),
                      _buildAiButton(),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  /// Aspect ratio of the image shown in the screenshot window.
  ///
  /// The live frame's dimensions are known synchronously. For a screenshot
  /// the PNG header provides the dimensions before the image is decoded, so
  /// the display keeps its final size on the first frame. The default matches
  /// the SDS1000X-E screen size.
  double get _displayAspectRatio {
    final ui.Image? live = liveEnabled ? liveScreen : null;
    if (live != null && live.height > 0) {
      return live.width / live.height;
    }
    final double? png = _pngAspectRatio(screenshot);
    if (png != null && png.isFinite && png > 0) return png;
    return 800 / 480;
  }

  /// Builds the display area and rebuilds it when the timelapse playback
  /// state changes.
  Widget _buildDisplayArea() {
    final controller = timelapsePlayback;
    if (controller == null) return _buildDisplayContent();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => _buildDisplayContent(),
    );
  }

  /// Renders the screenshot/live view or the active timelapse frame with its
  /// control overlay. The white border marks a timelapse image.
  Widget _buildDisplayContent() {
    final controller = timelapsePlayback;
    final bool playbackActive = controller?.isActive ?? false;
    return Row(
      children: [
        Expanded(
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onSecondaryTapDown: onDisplaySettingsRequested == null
                ? null
                : (details) {
                    controller?.dismiss();
                    onDisplaySettingsRequested!(details.globalPosition);
                  },
            child: Container(
              key: const ValueKey('control_panel_display'),
              decoration: BoxDecoration(
                border: Border.all(
                  color: playbackActive
                      ? Colors.white
                      : const Color(0xFF475569),
                  width: 2.0,
                ),
              ),
              child: Stack(
                fit: StackFit.passthrough,
                children: [
                  if (playbackActive)
                    _buildPlaybackFrame(controller!)
                  else
                    _buildScreenImage(),
                  if (playbackActive)
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: TimelapsePlayerOverlay(controller: controller!),
                    ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Renders the current timelapse frame from disk.
  Widget _buildPlaybackFrame(TimelapsePlaybackController controller) {
    final file = controller.currentFrame;
    final Widget image;
    if (file == null) {
      image = _buildFrameErrorPlaceholder();
    } else {
      image = Image.file(
        file,
        fit: BoxFit.contain,
        filterQuality: FilterQuality.high,
        gaplessPlayback: true,
        errorBuilder: (context, error, stackTrace) =>
            _buildFrameErrorPlaceholder(),
      );
    }
    if (screenSettings.isNeutral) return image;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(screenSettings.toColorMatrix()),
      child: image,
    );
  }

  Widget _buildFrameErrorPlaceholder() {
    return Container(
      color: const Color(0xFF0A192F),
      alignment: Alignment.center,
      padding: const EdgeInsets.all(24),
      child: const Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: Colors.white54, size: 40),
          SizedBox(height: 8),
          Text(
            'Unable to load frame',
            style: TextStyle(color: Colors.white54, fontSize: 12),
          ),
        ],
      ),
    );
  }

  /// Renders the live VNC frame or the last screenshot.
  ///
  /// The display brightness and contrast are applied with a GPU color matrix,
  /// so slider changes take effect without re-encoding the image. Neutral
  /// settings skip the filter layer entirely.
  Widget _buildScreenImage() {
    final bool live = liveEnabled && liveScreen != null;
    final Widget image = live
        ? RawImage(
            image: liveScreen,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
          )
        : Image.memory(
            screenshot,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.high,
            gaplessPlayback: true,
          );
    // The VNC stream is darker than a screenshot, so the live view gets a
    // fixed brightness offset on top of the shared display settings.
    final settings = live
        ? ScreenSettings(
            brightness: screenSettings.brightness + vncLiveBrightnessBoost,
            contrast: screenSettings.contrast,
          ).clamped()
        : screenSettings;
    if (settings.isNeutral) return image;
    return ColorFiltered(
      colorFilter: ColorFilter.matrix(settings.toColorMatrix()),
      child: image,
    );
  }

  Widget _buildRoundMenuButton() {
    final bool canPress = isOnline && onMenuPressed != null && !_inputLocked;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: canPress ? onMenuPressed : null,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          width: 32,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: isOnline
                  ? [const Color(0xFF475569), const Color(0xFF1E293B)]
                  : [const Color(0xFF2D3748), const Color(0xFF1A202C)],
            ),
            border: Border.all(color: isOnline ? Colors.white : Colors.white24),
            boxShadow: isOnline
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.5),
                      offset: const Offset(1, 1),
                      blurRadius: 2,
                    ),
                  ]
                : [],
          ),
          child: Center(
            child: Text(
              'Menu',
              style: TextStyle(
                color: isOnline ? Colors.white : Colors.white24,
                fontSize: 8,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSoftKey(String label, {int flex = 20}) {
    // Extract button number from label (M1 -> 1, M2 -> 2, etc.)
    final buttonNumber = int.tryParse(label.substring(1));
    final bool canPress =
        isOnline &&
        buttonNumber != null &&
        onSoftKeyPressed != null &&
        !_inputLocked;

    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3.2),
        child: _buildOscButton(
          label,
          height: double.infinity,
          onTap: canPress ? () => onSoftKeyPressed!(buttonNumber) : null,
          borderColor: isOnline ? Colors.white : Colors.white10,
          lowContrast: !isOnline || _inputLocked,
        ),
      ),
    );
  }

  Widget _buildKnobSection(
    String label,
    double size, {
    ValueChanged<double>? onChanged,
    void Function(int steps, double newValue)? onStepped,
    bool showCounter = true,
    VoidCallback? onTap,
  }) {
    return _buildBorderedSectionWithoutTitle(
      Column(
        children: [
          Text(
            label,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 5),
          _buildKnob(
            size,
            onChanged: onChanged,
            onStepped: onStepped,
            showCounter: showCounter,
            onTap: onTap,
          ),
        ],
      ),
    );
  }

  Widget _buildKnob(
    double size, {
    bool enabled = true,
    ValueChanged<double>? onChanged,
    void Function(int steps, double newValue)? onStepped,
    bool showCounter = true,
    VoidCallback? onTap,
    bool invertArrows = false,
  }) {
    final bool isDisabled = _inputLocked || !enabled;
    return KnobWithDisplay(
      size: size,
      enabled: !isDisabled,
      onChanged: isDisabled ? null : onChanged,
      onStepped: isDisabled ? null : onStepped,
      showCounter: showCounter,
      onTap: isDisabled ? null : onTap,
      invertArrowDirection: invertArrows,
    );
  }

  Widget _buildMenuGrid() {
    final bool canPress =
        isOnline && onMenuButtonPressed != null && !_inputLocked;
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            border: Border.all(color: const Color(0xFF475569)),
            borderRadius: BorderRadius.circular(4),
          ),
          child: GridView.count(
            shrinkWrap: true,
            crossAxisCount: 3,
            mainAxisSpacing: 4,
            crossAxisSpacing: 4,
            childAspectRatio: 3.0,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _buildOscButton(
                'Cursors',
                onTap: canPress ? () => onMenuButtonPressed!('Cursors') : null,
              ),
              _buildOscButton(
                'Acquire',
                onTap: canPress ? () => onMenuButtonPressed!('Acquire') : null,
              ),
              _buildOscButton(
                'Save/\nRecall',
                onTap: canPress
                    ? () => onMenuButtonPressed!('Save/Recall')
                    : null,
              ),
              _buildOscButton(
                'Measure',
                onTap: canPress ? () => onMenuButtonPressed!('Measure') : null,
              ),
              _buildOscButton(
                'Clear\nSweeps',
                onTap: canPress
                    ? () => onMenuButtonPressed!('Clear Sweeps')
                    : null,
              ),
              _buildOscButton(
                'Utility',
                onTap: canPress ? () => onMenuButtonPressed!('Utility') : null,
              ),
              _buildOscButton(
                'Default',
                color: Colors.cyan[700],
                onTap: canPress ? () => onMenuButtonPressed!('Default') : null,
              ),
              _buildOscButton(
                'Display/\nPersist',
                onTap: canPress
                    ? () => onMenuButtonPressed!('Display/Persist')
                    : null,
              ),
              _buildOscButton(
                'Print',
                color: Colors.lightBlue[300],
                onTap: canPress ? () => onMenuButtonPressed!('Print') : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildVerticalButtonGroup(List<String> labels) {
    final bool canPress =
        isOnline && onVerticalButtonPressed != null && !_inputLocked;
    return _buildBorderedSectionWithoutTitle(
      Column(
        children: [
          for (int i = 0; i < labels.length; i++)
            Padding(
              padding: EdgeInsets.only(
                bottom: i < labels.length - 1 ? 4.0 : 0.0,
              ),
              child: _buildOscButton(
                labels[i],
                height: 45,
                color: labels[i] == autoSetupButtonLabel
                    ? Colors.blue[900]
                    : null,
                onTap: canPress
                    ? () => onVerticalButtonPressed!(labels[i])
                    : null,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildChannelColumn(String ch) {
    final bool canPressVertical =
        isOnline && onVerticalButtonPressed != null && !_inputLocked;
    // Channel toggle is always allowed when online
    final bool canToggleChannel = isOnline && !_inputLocked;
    return Column(
      children: [
        // Top Knob Section
        Column(
          children: [
            const Text('V <-> mV', style: TextStyle(fontSize: 10)),
            const SizedBox(height: 8),
            _buildKnob(
              70,
              enabled: true,
              showCounter: false,
              invertArrows: true,
              onChanged: onKnobChanged != null
                  ? (v) => onKnobChanged!(
                      ch == 'CH1' ? KnobId.ch1Voltage : KnobId.ch2Voltage,
                      v,
                    )
                  : null,
              onStepped: onKnobStepped != null
                  ? (steps, v) => onKnobStepped!(
                      ch == 'CH1' ? KnobId.ch1Voltage : KnobId.ch2Voltage,
                      steps,
                      v,
                    )
                  : null,
              onTap: onKnobTapped != null
                  ? () => onKnobTapped!(
                      ch == 'CH1' ? KnobId.ch1Voltage : KnobId.ch2Voltage,
                    )
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 15),

        // Math/Ref Button
        _buildOscButton(
          ch == 'CH1' ? 'Math' : 'Ref',
          width: 50,
          color: Colors.blue[900],
          onTap: canPressVertical
              ? () => onVerticalButtonPressed!(ch == 'CH1' ? 'Math' : 'Ref')
              : null,
        ),
        const SizedBox(height: 10),

        // Channel Button
        _buildOscButton(
          ch,
          width: 50,
          color: ch == 'CH1' ? Colors.yellow[700] : Colors.purple[300],
          onTap: canToggleChannel ? () => onChannelToggle(ch) : null,
        ),
        const SizedBox(height: 15),

        const Spacer(),

        // Bottom Knob Section
        Column(
          children: [
            const Text('Position', style: TextStyle(fontSize: 10)),
            const SizedBox(height: 8),
            _buildKnob(
              50,
              enabled: true,
              showCounter: false,
              onChanged: onKnobChanged != null
                  ? (v) => onKnobChanged!(
                      ch == 'CH1' ? KnobId.ch1Position : KnobId.ch2Position,
                      v,
                    )
                  : null,
              onStepped: onKnobStepped != null
                  ? (steps, v) => onKnobStepped!(
                      ch == 'CH1' ? KnobId.ch1Position : KnobId.ch2Position,
                      steps,
                      v,
                    )
                  : null,
              onTap: onKnobTapped != null
                  ? () => onKnobTapped!(
                      ch == 'CH1' ? KnobId.ch1Position : KnobId.ch2Position,
                    )
                  : null,
            ),
          ],
        ),
      ],
    );
  }

  /// Channel the shared vertical knobs act on, clamped to a valid channel.
  int get _activeChannel =>
      (selectedChannel >= 1 && selectedChannel <= 4) ? selectedChannel : 1;

  /// Navigation and arrow buttons shown only on 4-channel models.
  ///
  /// The buttons form one compact bordered group in the same style as the
  /// Vertical, Horizontal and Trigger sections.
  Widget _buildFourChannelNavigationRow() {
    final bool canNavigate =
        isOnline && onNavigationButtonPressed != null && !_inputLocked;

    return Align(
      alignment: Alignment.centerLeft,
      child: _buildSectionWrapper(
        'Navigation',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 100,
              child: _buildOscButton(
                'Navigate',
                height: 34,
                onTap: canNavigate
                    ? () => onNavigationButtonPressed!('Navigate')
                    : null,
              ),
            ),
            const SizedBox(width: 8),
            _buildNavIconButton('Arrow Left', Icons.arrow_left, canNavigate),
            const SizedBox(width: 6),
            _buildNavIconButton('Square', Icons.crop_square, canNavigate),
            const SizedBox(width: 6),
            _buildNavIconButton('Arrow Right', Icons.arrow_right, canNavigate),
          ],
        ),
      ),
    );
  }

  Widget _buildNavIconButton(String label, IconData icon, bool enabled) {
    return Tooltip(
      message: label,
      child: _buildOscButton(
        '',
        icon: icon,
        width: 38,
        height: 34,
        onTap: enabled ? () => onNavigationButtonPressed!(label) : null,
      ),
    );
  }

  /// Vertical controls for a four-channel instrument.
  ///
  /// The front panel has one scale and one position knob that act on the
  /// selected channel, so no per-channel knobs are drawn. CH3 and CH4 sit
  /// directly below CH1 and CH2.
  Widget _buildFourChannelVerticalLayout() {
    final bool canPressVertical =
        isOnline && onVerticalButtonPressed != null && !_inputLocked;
    return Column(
      children: [
        const Text('V <-> mV', style: TextStyle(fontSize: 10)),
        const SizedBox(height: 8),
        _buildKnob(
          70,
          showCounter: false,
          invertArrows: true,
          onChanged: onKnobChanged != null
              ? (v) => onKnobChanged!(_voltageKnobFor(_activeChannel), v)
              : null,
          onStepped: onKnobStepped != null
              ? (steps, v) =>
                    onKnobStepped!(_voltageKnobFor(_activeChannel), steps, v)
              : null,
          onTap: onKnobTapped != null
              ? () => onKnobTapped!(_voltageKnobFor(_activeChannel))
              : null,
        ),
        const SizedBox(height: 15),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildOscButton(
              'Math',
              width: 50,
              color: Colors.blue[900],
              onTap: canPressVertical
                  ? () => onVerticalButtonPressed!('Math')
                  : null,
            ),
            const SizedBox(width: 20),
            _buildOscButton(
              'Ref',
              width: 50,
              color: Colors.blue[900],
              onTap: canPressVertical
                  ? () => onVerticalButtonPressed!('Ref')
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildChannelButton('CH1'),
            const SizedBox(width: 20),
            _buildChannelButton('CH2'),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            _buildChannelButton('CH3'),
            const SizedBox(width: 20),
            _buildChannelButton('CH4'),
          ],
        ),
        const Spacer(),
        const Text('Position', style: TextStyle(fontSize: 10)),
        const SizedBox(height: 8),
        _buildKnob(
          50,
          showCounter: false,
          onChanged: onKnobChanged != null
              ? (v) => onKnobChanged!(_positionKnobFor(_activeChannel), v)
              : null,
          onStepped: onKnobStepped != null
              ? (steps, v) =>
                    onKnobStepped!(_positionKnobFor(_activeChannel), steps, v)
              : null,
          onTap: onKnobTapped != null
              ? () => onKnobTapped!(_positionKnobFor(_activeChannel))
              : null,
        ),
      ],
    );
  }

  /// Channel on/off button. The selected channel is outlined so the shared
  /// knobs above and below are visibly bound to it.
  Widget _buildChannelButton(String ch) {
    final bool canToggleChannel = isOnline && !_inputLocked;
    return _buildOscButton(
      ch,
      width: 50,
      color: _channelColor(ch),
      borderColor: ch == 'CH$_activeChannel' ? Colors.white : null,
      onTap: canToggleChannel ? () => onChannelToggle(ch) : null,
    );
  }

  static Color? _channelColor(String ch) {
    switch (ch) {
      case 'CH1':
        return Colors.yellow[700];
      case 'CH2':
        return Colors.purple[300];
      case 'CH3':
        return Colors.lightBlue[300];
      case 'CH4':
        return Colors.green[400];
      default:
        return null;
    }
  }

  static KnobId _voltageKnobFor(int channel) {
    switch (channel) {
      case 2:
        return KnobId.ch2Voltage;
      case 3:
        return KnobId.ch3Voltage;
      case 4:
        return KnobId.ch4Voltage;
      default:
        return KnobId.ch1Voltage;
    }
  }

  static KnobId _positionKnobFor(int channel) {
    switch (channel) {
      case 2:
        return KnobId.ch2Position;
      case 3:
        return KnobId.ch3Position;
      case 4:
        return KnobId.ch4Position;
      default:
        return KnobId.ch1Position;
    }
  }

  Widget _buildOscButton(
    String label, {
    double? width,
    double? height,
    Color? color,
    VoidCallback? onTap,
    bool highContrast = false,
    bool lowContrast = false,
    Color? borderColor,
    IconData? icon,
  }) {
    final bool isDisabled = onTap == null;
    bool useBlackText =
        highContrast ||
        color == Colors.cyanAccent ||
        color == Colors.lightBlue[300];

    // Determine border color: use provided borderColor, or highContrast white, or default
    final Color actualBorderColor =
        borderColor ?? (highContrast ? Colors.white : const Color(0xFF475569));

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        child: Ink(
          width: width ?? double.infinity,
          height: height ?? 30,
          decoration: BoxDecoration(
            color: highContrast
                ? Colors.white
                : (color ?? const Color(0xFF334155)),
            borderRadius: BorderRadius.circular(4),
            boxShadow: isDisabled
                ? []
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      offset: const Offset(1, 1),
                      blurRadius: 2,
                    ),
                  ],
            border: Border.all(color: actualBorderColor, width: 0.5),
          ),
          child: Center(
            child: icon != null
                ? Icon(
                    icon,
                    size: 22,
                    color: (isDisabled || lowContrast)
                        ? Colors.white38
                        : (useBlackText ? Colors.black : Colors.white),
                  )
                : Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: (isDisabled || lowContrast)
                          ? Colors.white38
                          : (useBlackText ? Colors.black : Colors.white),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  /// AI assistant toggle. The button is disabled until the AI settings are
  /// configured and while the control panel is locked (automatic screen
  /// capture or a command in progress).
  Widget _buildAiButton() {
    final controller = chatController;
    if (controller == null) {
      return _buildAiButtonContent(
        null,
        available: false,
        open: false,
        unavailableTooltip: 'Configure AI settings first',
      );
    }
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final configured =
            aiSettings?.isConfigured == true && controller.isAvailable;
        final available = configured && !_inputLocked;
        final String unavailableTooltip;
        if (!configured) {
          unavailableTooltip = 'Configure AI settings first';
        } else if (autoCaptureEnabled) {
          unavailableTooltip = 'Disable automatic screen capture first';
        } else {
          unavailableTooltip = 'Wait until the current command finishes';
        }
        return _buildAiButtonContent(
          controller,
          available: available,
          open: controller.isOpen,
          unavailableTooltip: unavailableTooltip,
        );
      },
    );
  }

  Widget _buildAiButtonContent(
    ControlPanelChatController? controller, {
    required bool available,
    required bool open,
    required String unavailableTooltip,
  }) {
    return AiAssistantButton(
      tooltip: available
          ? (open ? 'Collapse AI Control Assistant' : 'AI Control Assistant')
          : unavailableTooltip,
      enabled: available,
      open: open,
      onPressed: available && controller != null
          ? () {
              timelapsePlayback?.dismiss();
              controller.toggleOpen();
            }
          : null,
    );
  }

  /// Starts or stops a timelapse run.
  ///
  /// Uses the same compact pill style as the automatic screen capture toggle:
  /// a clock icon plus an action label, tinted green while a run is active.
  ///
  /// While the periodic screen capture is enabled the button is disabled:
  /// auto capture must be switched off before a timelapse can be started. A
  /// running timelapse can always be stopped.
  Widget _buildTimelapseButton() {
    final bool running = timelapseRunning;
    // Auto capture and a timelapse never run at the same time; the periodic
    // capture has to be switched off explicitly first.
    final bool autoCaptureBlocks = autoCaptureEnabled && !running;
    final bool disabled = autoCaptureBlocks || onTimelapsePressed == null;
    final Color accent = disabled
        ? Colors.white24
        : (running ? const Color(0xFF22C55E) : const Color(0xFF94A3B8));

    final String tooltip;
    if (running) {
      tooltip = 'Stop timelapse';
    } else if (autoCaptureBlocks) {
      tooltip = 'Disable automatic screen capture first';
    } else if (!isOnline) {
      tooltip = 'Timelapse (device offline)';
    } else {
      tooltip = 'Timelapse';
    }

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: disabled
              ? null
              : () {
                  timelapsePlayback?.dismiss();
                  onTimelapsePressed!();
                },
          borderRadius: BorderRadius.circular(4),
          child: Ink(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF334155),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: accent, width: 0.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  offset: const Offset(1, 1),
                  blurRadius: 2,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                running
                    ? AnimatedSyncIcon(size: 16, color: accent)
                    : Icon(Icons.timelapse, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  running ? 'stop' : 'tl',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Toggle for the periodic screen capture. The label reflects the current
  /// state so the switch reads "off" when disabled and "on" when enabled.
  ///
  /// While the live screen is active the periodic capture is not available:
  /// the live stream replaces it, and both must never run at the same time.
  Widget _buildAutoCaptureToggle() {
    final bool enabled = autoCaptureEnabled;
    final bool disabled = liveEnabled || onAutoCaptureChanged == null;
    final Color accent = disabled
        ? Colors.white24
        : (enabled ? const Color(0xFF22C55E) : const Color(0xFF94A3B8));

    return Tooltip(
      message: liveEnabled
          ? 'Disabled while the live screen is active'
          : 'Automatic screen capture every 4 seconds',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: disabled
              ? null
              : () {
                  timelapsePlayback?.dismiss();
                  onAutoCaptureChanged!(!enabled);
                },
          borderRadius: BorderRadius.circular(4),
          child: Ink(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF334155),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: accent, width: 0.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  offset: const Offset(1, 1),
                  blurRadius: 2,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.camera_alt_outlined, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  enabled ? 'on' : 'off',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Toggle for the live screen streamed from the instrument's VNC server.
  ///
  /// The button is only rendered for four-channel instruments connected over
  /// IP whose VNC server answered ([showLiveButton]). When the VNC server goes
  /// away it stays visible but disabled ([liveAvailable] is false).
  Widget _buildLiveToggle() {
    final bool enabled = liveEnabled;
    final bool disabled = !liveAvailable || onLiveChanged == null;
    final Color accent = disabled
        ? Colors.white24
        : (enabled ? const Color(0xFF22C55E) : const Color(0xFF94A3B8));

    return Tooltip(
      message: 'Live Screen',
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: disabled
              ? null
              : () {
                  timelapsePlayback?.dismiss();
                  onLiveChanged!(!enabled);
                },
          borderRadius: BorderRadius.circular(4),
          child: Ink(
            height: 30,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            decoration: BoxDecoration(
              color: const Color(0xFF334155),
              borderRadius: BorderRadius.circular(4),
              border: Border.all(color: accent, width: 0.5),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.4),
                  offset: const Offset(1, 1),
                  blurRadius: 2,
                ),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.live_tv, size: 16, color: accent),
                const SizedBox(width: 6),
                Text(
                  enabled ? 'on' : 'off',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: accent,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Untitled structural frame; forwards to the shared [SectionFrame].
  Widget _buildBorderedSectionWithoutTitle(Widget child) {
    return SectionFrame(child: child);
  }

  /// Titled functional group; forwards to the shared [SectionFrame].
  Widget _buildSectionWrapper(String title, Widget child) {
    return SectionFrame(title: title, child: child);
  }
}

/// PNG aspect ratio from the IHDR header, or `null` for other data.
double? _pngAspectRatio(Uint8List bytes) {
  const List<int> signature = <int>[
    0x89,
    0x50,
    0x4E,
    0x47,
    0x0D,
    0x0A,
    0x1A,
    0x0A,
  ];
  if (bytes.length < 24) return null;
  for (var index = 0; index < signature.length; index++) {
    if (bytes[index] != signature[index]) return null;
  }
  final int width =
      (bytes[16] << 24) | (bytes[17] << 16) | (bytes[18] << 8) | bytes[19];
  final int height =
      (bytes[20] << 24) | (bytes[21] << 16) | (bytes[22] << 8) | bytes[23];
  if (width <= 0 || height <= 0) return null;
  return width / height;
}

/// Slots laid out by [_PhysicalPanelLayoutDelegate].
enum _PhysicalPanelSlot { display, softKeys, controls, aiButton }

/// Lays out the screenshot, the soft-key bar and the control panel.
///
/// The screenshot keeps its natural height for the available width (the image
/// is fitted with `BoxFit.contain`). The control panel starts at the
/// screenshot's top edge and reaches down to the bottom of the soft-key bar,
/// so its lower edge is flush with the menu function buttons.
class _PhysicalPanelLayoutDelegate extends MultiChildLayoutDelegate {
  _PhysicalPanelLayoutDelegate({
    required this.leftWidth,
    required this.rightWidth,
    required this.softKeyHeight,
  });

  final double leftWidth;
  final double rightWidth;
  final double softKeyHeight;

  @override
  void performLayout(Size size) {
    final double maxDisplayHeight = math.max(0, size.height - softKeyHeight);
    final Size display = layoutChild(
      _PhysicalPanelSlot.display,
      BoxConstraints(maxWidth: leftWidth, maxHeight: maxDisplayHeight),
    );
    // The display and the soft-key bar form one centered group, matching the
    // previous centered column.
    final double groupHeight = display.height + softKeyHeight;
    final double top = groupHeight < size.height
        ? (size.height - groupHeight) / 2
        : 0;
    positionChild(_PhysicalPanelSlot.display, Offset(0, top));
    layoutChild(
      _PhysicalPanelSlot.softKeys,
      BoxConstraints.tightFor(width: leftWidth, height: softKeyHeight),
    );
    positionChild(_PhysicalPanelSlot.softKeys, Offset(0, top + display.height));
    // The control panel starts at the screenshot's top edge and extends to
    // the bottom of the soft-key bar, so its lower edge is flush with the
    // menu function buttons.
    layoutChild(
      _PhysicalPanelSlot.controls,
      BoxConstraints.tightFor(
        width: rightWidth,
        height: display.height + softKeyHeight,
      ),
    );
    positionChild(_PhysicalPanelSlot.controls, Offset(leftWidth, top));
    if (hasChild(_PhysicalPanelSlot.aiButton)) {
      final Size button = layoutChild(
        _PhysicalPanelSlot.aiButton,
        BoxConstraints(maxWidth: rightWidth),
      );
      // Keep the button near the top and clear of the panel frame.
      final double buttonTop = math.max(
        0,
        math.min(8, top - button.height - 4),
      );
      positionChild(
        _PhysicalPanelSlot.aiButton,
        Offset(size.width - button.width - 8, buttonTop),
      );
    }
  }

  @override
  bool shouldRelayout(_PhysicalPanelLayoutDelegate oldDelegate) =>
      leftWidth != oldDelegate.leftWidth ||
      rightWidth != oldDelegate.rightWidth ||
      softKeyHeight != oldDelegate.softKeyHeight;
}
