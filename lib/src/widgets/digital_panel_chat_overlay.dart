import 'dart:async';

import 'package:flutter/material.dart';

import '../ai/ai_settings.dart';
import '../ai/digital_panel_chat_controller.dart';
import '../devices/device_agent_context.dart';
import '../voice/voice_input_binding.dart';
import '../voice/voice_input_service.dart';
import 'chat_choice_prompt.dart';
import 'digital_control_panel.dart';
import 'measurement_form_prompt.dart';
import 'osci_chat_window.dart';

/// Overlay that hosts the Digital Panel's AI chat on top of the chart.
///
/// The widget is always present in the digital view's stack so it can
/// configure the shared [controller] when the view is mounted. It renders
/// nothing while the chat is collapsed and a full-size chat window while it is
/// open. The header's close button collapses the chat again.
///
/// The slide-in and slide-out use the same timing and S-curve as the Control
/// Panel assistant, so both assistants feel identical.
class DigitalPanelChatOverlay extends StatefulWidget {
  const DigitalPanelChatOverlay({
    super.key,
    required this.controller,
    this.aiSettings,
    this.vxi11Host,
    this.instrumentDeviceContext,
    this.voiceInput,
  });

  /// Owns the transcript and the agent for the Digital Panel chat.
  final DigitalPanelChatController controller;

  /// AI provider/token/model settings; null disables the assistant.
  final AiSettings? aiSettings;

  /// Instrument address used by the agent's instrument sub-agent.
  final String? vxi11Host;

  /// Active device profile context for command validation.
  final DeviceAgentContext? instrumentDeviceContext;

  /// Shared microphone service; null hides the assistant microphone.
  final VoiceInputService? voiceInput;

  @override
  State<DigitalPanelChatOverlay> createState() =>
      _DigitalPanelChatOverlayState();
}

class _DigitalPanelChatOverlayState extends State<DigitalPanelChatOverlay>
    with SingleTickerProviderStateMixin {
  /// Duration of the slide-in animation, matching the Control Panel assistant.
  static const Duration _showDuration = Duration(milliseconds: 2000);

  /// Duration of the slide-out animation.
  static const Duration _hideDuration = Duration(milliseconds: 1600);

  late final AnimationController _animationController;
  late final Animation<Offset> _slideAnimation;
  late final Animation<double> _fadeAnimation;

  /// Microphone binding of this assistant; null when voice input is disabled.
  VoiceInputBinding? _voice;

  @override
  void initState() {
    super.initState();
    _initVoiceInput();
    _animationController = AnimationController(
      vsync: this,
      duration: _showDuration,
      reverseDuration: _hideDuration,
    );
    final curved = CurvedAnimation(
      parent: _animationController,
      curve: Curves.easeInOutCubic,
      reverseCurve: Curves.easeInOutCubic,
    );
    _slideAnimation = Tween<Offset>(
      begin: const Offset(1, 0),
      end: Offset.zero,
    ).animate(curved);
    _fadeAnimation = curved;

    widget.controller.addListener(_onChatControllerChanged);
    _syncAnimation();
    _scheduleConfigure();
  }

  @override
  void didUpdateWidget(covariant DigitalPanelChatOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onChatControllerChanged);
      widget.controller.addListener(_onChatControllerChanged);
      _syncAnimation();
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.aiSettings != widget.aiSettings ||
        oldWidget.vxi11Host != widget.vxi11Host ||
        oldWidget.instrumentDeviceContext != widget.instrumentDeviceContext) {
      _scheduleConfigure();
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.voiceInput != widget.voiceInput) {
      unawaited(_voice?.detach());
      _initVoiceInput();
    }
  }

  @override
  void dispose() {
    unawaited(_voice?.detach());
    _voice = null;
    widget.controller.removeListener(_onChatControllerChanged);
    _animationController.dispose();
    super.dispose();
  }

  /// Creates the microphone binding for the shared voice input service.
  void _initVoiceInput() {
    final service = widget.voiceInput;
    _voice = service == null
        ? null
        : VoiceInputBinding(
            ownerId: 'digital_panel_ai',
            service: service,
            onTranscript: widget.controller.send,
          );
  }

  /// Starts the slide-in or slide-out animation and stops the microphone
  /// when the assistant is collapsed.
  void _onChatControllerChanged() {
    _syncAnimation();
    if (!widget.controller.isOpen) {
      unawaited(_voice?.detach());
    }
  }

  void _syncAnimation() {
    if (widget.controller.isOpen && widget.controller.isAvailable) {
      _animationController.forward();
    } else {
      _animationController.reverse();
    }
  }

  /// Configures the controller after the current frame.
  ///
  /// `configure` notifies its listeners; doing that from `initState` or
  /// `didUpdateWidget` would mark the AI button's [ListenableBuilder] dirty
  /// while the widget tree is still building.
  void _scheduleConfigure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.configure(
        widget.aiSettings,
        vxi11Host: widget.vxi11Host,
        instrumentDeviceContext: widget.instrumentDeviceContext,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animationController,
      builder: (context, _) {
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final visible =
                widget.controller.isAvailable &&
                (widget.controller.isOpen || _animationController.value > 0);
            if (!visible) return const SizedBox.shrink();

            return IgnorePointer(
              ignoring: !widget.controller.isOpen,
              child: Align(
                alignment: Alignment.centerRight,
                child: SlideTransition(
                  position: _slideAnimation,
                  child: FadeTransition(
                    opacity: _fadeAnimation,
                    child: SizedBox(
                      width: DigitalControlPanel.panelWidth * 2,
                      height: double.infinity,
                      child: _buildChatCard(),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  /// Returns the structured input widget shown directly above the chat input.
  ///
  /// The bundled form and the choice prompt share this bottom slot, matching
  /// the Waveform assistant. Only one tool prompt is active at a time; the
  /// order below is the priority if that ever changes.
  Widget? _buildInputBanner() {
    if (widget.controller.measurementForm.isVisible) {
      return MeasurementFormPrompt(
        controller: widget.controller.measurementForm,
      );
    }
    if (widget.controller.choicePrompt.isVisible) {
      return ChatChoicePrompt(
        request: widget.controller.choicePrompt.request!,
        onSelect: widget.controller.choicePrompt.selectAndSubmit,
        onTextChanged: widget.controller.choicePrompt.setText,
        onSubmit: widget.controller.choicePrompt.submit,
        canSubmit: widget.controller.choicePrompt.canSubmit,
        selectedValue: widget.controller.choicePrompt.selectedValue,
      );
    }
    return null;
  }

  Widget _buildChatCard() {
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        border: Border.all(color: const Color(0xFF475569)),
        borderRadius: BorderRadius.circular(8),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.45),
            blurRadius: 18,
            offset: const Offset(-6, 0),
          ),
        ],
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 4, 2),
            child: Row(
              children: [
                const Icon(
                  Icons.auto_awesome,
                  size: 16,
                  color: Colors.cyanAccent,
                ),
                const SizedBox(width: 8),
                const Text(
                  'Digital AI Assistant',
                  style: TextStyle(color: Colors.white70, fontSize: 12),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Clear session',
                  onPressed:
                      widget.controller.messages.isEmpty ||
                          widget.controller.isChatting
                      ? null
                      : widget.controller.clearSession,
                  icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                  color: Colors.white70,
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  icon: const Icon(
                    Icons.close,
                    color: Colors.white70,
                    size: 18,
                  ),
                  tooltip: 'Collapse AI Digital Assistant',
                  onPressed: widget.controller.toggleOpen,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                ),
              ],
            ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: ChatWindow(
                chatMessages: widget.controller.messages,
                isChatting: widget.controller.isChatting,
                isInitialized: widget.controller.isInitialized,
                onSendMessage: widget.controller.send,
                onCancel: widget.controller.cancel,
                voiceInput: _voice,
                inputHistory: widget.controller.inputHistory,
                onHistorySelected: widget.controller.send,
                inputBanner: _buildInputBanner(),
                hintText: 'Ask the digital panel assistant...',
                emptyStateText:
                    'Ask me about the data lines D0-D15, protocol decoding '
                    'or timing.\n'
                    'Examples: "Check the I2C traffic on D0/D1", "Measure the '
                    'BCLK-to-SDATA delay", "Why is the SPI data shifted?"',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
