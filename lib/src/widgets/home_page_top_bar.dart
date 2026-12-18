import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../app/app_config.dart';
import '../app/app_theme.dart';
import '../voice/voice_activity_indicator.dart';
import '../voice/voice_input_service.dart';
import 'animated_sync_icon.dart';
import 'osci_toolbar_button.dart';

/// Top bar of the home page with the main toolbar and window actions.
///
/// Purely presentational: all state and callbacks are supplied by the home
/// page.
class HomePageTopBar extends StatelessWidget {
  const HomePageTopBar({
    super.key,
    required this.voiceStatus,
    required this.activePanel,
    required this.hasScreenshot,
    required this.waveformAcquired,
    required this.digitalAcquired,
    required this.isAcquiringDigital,
    required this.digitalAnalogOnly,
    required this.digitalAvailable,
    required this.isOnline,
    required this.isAcquiring,
    required this.isAcquiringWaveform,
    required this.isMacroPlaying,
    required this.isMacroRecording,
    required this.isAiEnabled,
    required this.signalGenerator,
    required this.signalGeneratorDetected,
    required this.hasUnreadUpdate,
    required this.canSave,
    required this.canExportWaveform,
    required this.labNoteHasText,
    this.labNoteUnsaved = false,
    required this.loggerIcon,
    required this.onAcquireScreenshot,
    required this.onAcquireWaveform,
    required this.onAcquireDigital,
    required this.onTogglePanel,
    required this.onShowNews,
    required this.onOpenSettings,
    this.onOpenScpiConsole,
    required this.onOpenLabNotes,
    required this.onToggleLabNoteMicrophone,
    required this.onSave,
    required this.onShowExport,
  });

  /// Owner id of the lab-note dictation in the shared voice input service.
  static const String labNotesVoiceOwner = 'lab_notes';

  final ValueListenable<VoiceInputStatus> voiceStatus;
  final ActivePanel activePanel;
  final bool hasScreenshot;
  final bool waveformAcquired;
  final bool digitalAcquired;
  final bool isAcquiringDigital;
  final bool digitalAnalogOnly;
  final bool digitalAvailable;
  final bool isOnline;
  final bool isAcquiring;
  final bool isAcquiringWaveform;
  final bool isMacroPlaying;
  final bool isMacroRecording;
  final bool isAiEnabled;
  final String signalGenerator;
  final bool signalGeneratorDetected;
  final bool hasUnreadUpdate;
  final bool canSave;
  final bool canExportWaveform;

  /// Whether the active lab note has text; turns the note icon blue.
  final bool labNoteHasText;

  /// Whether the active lab note has content that is not saved to a file.
  final bool labNoteUnsaved;

  final Widget loggerIcon;
  final VoidCallback onAcquireScreenshot;
  final VoidCallback onAcquireWaveform;
  final VoidCallback onAcquireDigital;
  final ValueChanged<ActivePanel> onTogglePanel;
  final VoidCallback onShowNews;
  final VoidCallback onOpenSettings;

  /// Opens the expert SCPI console. Null hides the button.
  final VoidCallback? onOpenScpiConsole;

  /// Opens the lab-note editor.
  final VoidCallback onOpenLabNotes;

  /// Starts or stops the lab-note dictation.
  final VoidCallback onToggleLabNoteMicrophone;

  final VoidCallback onSave;
  final VoidCallback onShowExport;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
      decoration: const BoxDecoration(
        color: AppColors.panelBackground,
        border: Border(bottom: BorderSide(color: AppColors.border, width: 1.5)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: _buildToolbarButtons(),
              ),
            ),
          ),
          ValueListenableBuilder<VoiceInputStatus>(
            valueListenable: voiceStatus,
            builder: (context, status, _) {
              final color = status.isTranscribing || status.isResponding
                  ? Colors.greenAccent
                  : Colors.cyanAccent;
              return VoiceActivityIndicator(
                active: status.isActive,
                color: color,
              );
            },
          ),
          const SizedBox(width: 16),
          // Lab Notes sits directly left of Help: one frame with the editor
          // icon and the dictation icon.
          _LabNotesToolbarButton(
            hasText: labNoteHasText,
            isUnsaved: labNoteUnsaved,
            voiceStatus: voiceStatus,
            enabled: !isMacroPlaying,
            onOpenNotes: onOpenLabNotes,
            onToggleMicrophone: onToggleLabNoteMicrophone,
          ),
          const SizedBox(width: 16),
          OsciToolbarButton(
            label: "Help",
            icon: const Icon(Icons.help_outline, size: 25),
            active: activePanel == ActivePanel.help,
            onPressed: isMacroPlaying
                ? null
                : () => onTogglePanel(ActivePanel.help),
            alwaysEnabled: !isMacroPlaying,
          ),
          const SizedBox(width: 16),
          Stack(
            children: [
              IconButton(
                icon: const Icon(Icons.campaign, size: 25),
                color: isMacroPlaying ? Colors.white24 : Colors.white70,
                tooltip: 'News',
                onPressed: isMacroPlaying ? null : onShowNews,
              ),
              if (hasUnreadUpdate)
                Positioned(
                  right: 8,
                  top: 8,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Colors.red,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
          if (onOpenScpiConsole != null)
            IconButton(
              key: const ValueKey('open-scpi-console'),
              icon: const Icon(Icons.terminal, size: 25),
              color: (isMacroPlaying || !isOnline)
                  ? Colors.white24
                  : Colors.white70,
              tooltip: 'SCPI Console (expert mode)',
              onPressed: (isMacroPlaying || !isOnline)
                  ? null
                  : onOpenScpiConsole,
            ),
          IconButton(
            icon: const Icon(Icons.save_alt, size: 25),
            color: isMacroPlaying
                ? Colors.white24
                : canSave
                ? Colors.white70
                : Colors.white24,
            tooltip: 'Save',
            onPressed: (isMacroPlaying || !canSave) ? null : onSave,
          ),
          IconButton(
            icon: const Icon(Icons.settings, size: 25),
            color: isMacroPlaying ? Colors.white24 : Colors.white70,
            tooltip: 'Settings',
            onPressed: isMacroPlaying ? null : onOpenSettings,
          ),
          if (canExportWaveform)
            IconButton(
              icon: const Icon(Icons.ios_share, size: 25),
              color: isMacroPlaying ? Colors.white24 : Colors.white70,
              tooltip: 'Export Data',
              onPressed: isMacroPlaying ? null : onShowExport,
            ),
        ],
      ),
    );
  }

  Widget _buildToolbarButtons() {
    return Row(
      children: [
        // Control Panel
        OsciToolbarButton(
          label: isAcquiring ? "Acquiring..." : "Control",
          active:
              activePanel == ActivePanel.none &&
              !waveformAcquired &&
              !digitalAcquired &&
              hasScreenshot,
          icon: isAcquiring
              ? const AnimatedSyncIcon(size: 25, color: Colors.white)
              : const Icon(Icons.tune, size: 25),
          onPressed:
              (isAcquiring ||
                  isAcquiringWaveform ||
                  isAcquiringDigital ||
                  !isOnline ||
                  isMacroPlaying)
              ? null
              : onAcquireScreenshot,
        ),
        const SizedBox(width: 16),
        // Acquire Waveform
        OsciToolbarButton(
          label: isAcquiringWaveform ? "Acquiring..." : "Waveform",
          active:
              activePanel == ActivePanel.none &&
              waveformAcquired &&
              !digitalAcquired,
          icon: isAcquiringWaveform
              ? const AnimatedSyncIcon(size: 25, color: Colors.white)
              : const Icon(Icons.show_chart, size: 25),
          onPressed:
              (isAcquiringWaveform ||
                  isAcquiringDigital ||
                  !isOnline ||
                  isMacroPlaying)
              ? null
              : onAcquireWaveform,
        ),
        const SizedBox(width: 16),
        // Acquire Digital (MSO) channels
        OsciToolbarButton(
          label: isAcquiringDigital ? "Acquiring..." : "Digital",
          active: activePanel == ActivePanel.none && digitalAcquired,
          icon: isAcquiringDigital
              ? const AnimatedSyncIcon(size: 25, color: Colors.white)
              : const Icon(Icons.stairs, size: 25),
          tooltip: digitalAvailable
              ? (digitalAnalogOnly
                    ? 'Digital panel (analog channels only)'
                    : 'Digital channels (D0-D15)')
              : 'Digital mode is not available on this instrument',
          onPressed:
              (digitalAvailable &&
                  !isAcquiringDigital &&
                  !isAcquiring &&
                  !isAcquiringWaveform &&
                  isOnline &&
                  !isMacroPlaying)
              ? onAcquireDigital
              : null,
        ),
        const SizedBox(width: 16),
        // Profiles
        OsciToolbarButton(
          label: "Profiles",
          icon: const Icon(Icons.save, size: 25),
          active: activePanel == ActivePanel.profiles,
          onPressed: (isOnline && !isMacroPlaying)
              ? () => onTogglePanel(ActivePanel.profiles)
              : null,
        ),
        const SizedBox(width: 16),
        // Data Logger
        OsciToolbarButton(
          label: "Logger",
          icon: loggerIcon,
          active: activePanel == ActivePanel.dataLogger,
          onPressed: (isOnline && !isMacroPlaying)
              ? () => onTogglePanel(ActivePanel.dataLogger)
              : null,
        ),
        if (signalGenerator == 'jds6600' || signalGenerator == 'fy6900') ...[
          const SizedBox(width: 16),
          OsciToolbarButton(
            label: 'Bode',
            icon: const Icon(Icons.analytics_outlined, size: 25),
            active: activePanel == ActivePanel.bode,
            onPressed:
                (isOnline &&
                    signalGeneratorDetected &&
                    !isMacroPlaying &&
                    !isAcquiring &&
                    !isAcquiringWaveform &&
                    !isAcquiringDigital)
                ? () => onTogglePanel(ActivePanel.bode)
                : null,
          ),
        ],
        const SizedBox(width: 16),
        // Macro Recorder
        OsciToolbarButton(
          label: isMacroPlaying
              ? "Playback"
              : (isMacroRecording ? "Recording..." : "Macro"),
          active: activePanel == ActivePanel.macroRecorder,
          icon: isMacroPlaying
              ? const Icon(
                  Icons.play_circle,
                  size: 25,
                  color: Colors.greenAccent,
                )
              : (isMacroRecording
                    ? const Icon(
                        Icons.fiber_manual_record,
                        size: 25,
                        color: Colors.red,
                      )
                    : const Icon(Icons.movie, size: 25)),
          // Always available so a macro can be reviewed and edited while the
          // oscilloscope is offline; the panel disables the device-dependent
          // actions itself.
          onPressed: () => onTogglePanel(ActivePanel.macroRecorder),
        ),
        const SizedBox(width: 16),
        // AI Chat — icon only; its label lives in the tooltip.
        OsciToolbarButton(
          tooltip: 'AI Chat',
          icon: const Icon(Icons.auto_awesome, size: 25),
          active: activePanel == ActivePanel.chat,
          onPressed: (isAiEnabled && !isMacroPlaying)
              ? () => onTogglePanel(ActivePanel.chat)
              : null,
        ),
      ],
    );
  }
}

/// Editor and dictation actions of the lab note in a shared top-bar frame.
///
/// The note icon opens the Markdown editor, turns blue while the note has
/// text and carries an orange dot while the content is unsaved. The
/// microphone icon collects dictated text; the collected text is inserted
/// into the note after the microphone is switched off.
class _LabNotesToolbarButton extends StatelessWidget {
  const _LabNotesToolbarButton({
    required this.hasText,
    required this.isUnsaved,
    required this.voiceStatus,
    required this.enabled,
    required this.onOpenNotes,
    required this.onToggleMicrophone,
  });

  final bool hasText;
  final bool isUnsaved;
  final ValueListenable<VoiceInputStatus> voiceStatus;
  final bool enabled;
  final VoidCallback onOpenNotes;
  final VoidCallback onToggleMicrophone;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<VoiceInputStatus>(
      valueListenable: voiceStatus,
      builder: (context, status, _) {
        final listening = status.isActiveFor(HomePageTopBar.labNotesVoiceOwner);
        final busy = listening && (status.isPreparing || status.isTranscribing);
        // Stopping while whisper.cpp is working would cut the utterance.
        final micEnabled = enabled && !busy;
        final noteColor = !enabled
            ? Colors.white24
            : hasText
            ? Colors.blueAccent
            : Colors.white;
        final micColor = !enabled
            ? Colors.white24
            : listening && status.isTranscribing
            ? Colors.greenAccent
            : listening
            ? Colors.cyanAccent
            : Colors.white;
        final noteTooltip = isUnsaved
            ? 'Open the active lab note (unsaved changes).'
            : hasText
            ? 'Open the active lab note.'
            : 'Open Lab Notes.';
        final micTooltip = !listening
            ? 'Dictate into the active lab note.'
            : busy
            ? status.message
            : 'Stop the dictation and add the text to the lab note.';

        return Container(
          decoration: BoxDecoration(
            color: const Color(
              0xFF172A45,
            ).withValues(alpha: enabled ? 1.0 : 0.3),
            borderRadius: BorderRadius.circular(8),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.4),
                      offset: const Offset(1, 1),
                      blurRadius: 2,
                    ),
                  ]
                : [],
            border: Border.all(
              color: const Color(
                0xFF475569,
              ).withValues(alpha: enabled ? 1.0 : 0.3),
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _iconAction(
                key: const ValueKey('top-bar-lab-note'),
                tooltip: noteTooltip,
                onTap: enabled ? onOpenNotes : null,
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(Icons.note_alt_outlined, size: 25, color: noteColor),
                    if (isUnsaved)
                      Positioned(
                        right: 0,
                        top: 0,
                        child: Container(
                          key: const ValueKey('top-bar-lab-note-unsaved'),
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: Colors.orangeAccent,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: const Color(0xFF172A45),
                              width: 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              Container(
                width: 1,
                height: 24,
                color: const Color(
                  0xFF475569,
                ).withValues(alpha: enabled ? 0.7 : 0.3),
              ),
              _iconAction(
                key: const ValueKey('top-bar-lab-note-mic'),
                tooltip: micTooltip,
                onTap: micEnabled ? onToggleMicrophone : null,
                icon: busy
                    ? SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          value: status.isPreparing
                              ? status.downloadProgress
                              : null,
                          color: micColor,
                        ),
                      )
                    : Icon(
                        listening ? Icons.mic : Icons.mic_off,
                        size: 25,
                        color: micColor,
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _iconAction({
    required Key key,
    required String tooltip,
    required VoidCallback? onTap,
    required Widget icon,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: key,
          onTap: onTap,
          borderRadius: BorderRadius.circular(8),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: icon,
          ),
        ),
      ),
    );
  }
}
