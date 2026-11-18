/// AI assistant panel for the arbitrary-waveform dialog.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../ai/arbitrary_waveform_chat_controller.dart';
import '../app/app_theme.dart';
import '../signal_generator/arbitrary_waveform.dart';
import 'arbitrary_waveform_preview.dart';
import 'osci_chat_window.dart';
import 'waveform_drawing_pad.dart';

class ArbitraryWaveformChatPanel extends StatefulWidget {
  const ArbitraryWaveformChatPanel({
    super.key,
    required this.controller,
    required this.onLoadDesign,
    required this.onApplyDesign,
    required this.onClose,
    required this.onReloadSettings,
  });

  final ArbitraryWaveformChatController controller;
  final ValueChanged<ArbDesignRequest> onLoadDesign;
  final Future<bool> Function(ArbDesignRequest request) onApplyDesign;
  final VoidCallback onClose;
  final VoidCallback onReloadSettings;

  @override
  State<ArbitraryWaveformChatPanel> createState() =>
      _ArbitraryWaveformChatPanelState();
}

class _ArbitraryWaveformChatPanelState
    extends State<ArbitraryWaveformChatPanel> {
  final TextEditingController _input = TextEditingController();
  bool _showDrawingPad = false;

  ArbitraryWaveformChatController get _chat => widget.controller;

  void _sendMessage(String text) {
    if (_showDrawingPad) {
      setState(() => _showDrawingPad = false);
    }
    _chat.send(text);
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: const Color(0xFF0A192F),
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(10),
      ),
      clipBehavior: Clip.antiAlias,
      child: ListenableBuilder(
        listenable: _chat,
        builder: (context, _) {
          return Column(
            children: [
              _buildHeader(),
              if (!_chat.isAvailable) _buildConfigurationBanner(),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(6, 2, 6, 6),
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ChatWindow(
                          chatMessages: _chat.messages,
                          isChatting: _chat.isChatting,
                          isInitialized: _chat.isAvailable,
                          onSendMessage: _sendMessage,
                          onCancel: _chat.cancel,
                          inputHistory: _chat.inputHistory,
                          onHistorySelected: _sendMessage,
                          autofocus: true,
                          inputController: _input,
                          useSelectionArea: false,
                          messageFooterBuilder: _buildDesignCards,
                          hintText: 'Describe the waveform you need...',
                          emptyStateText:
                              'Design an arbitrary waveform\n\n'
                              'Generate a sine with 1 kHz, 3 Vpp and 20 % third '
                              'harmonic, offset 0 V.\n\n'
                              'Design a 2 kHz asymmetric triangle with 5 % second '
                              'harmonic.\n\n'
                              'Show me a formula for a pulse with 10 % duty cycle.',
                        ),
                      ),
                      if (_showDrawingPad)
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          bottom: 68,
                          child: _buildDrawingPad(),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildHeader() {
    final drawingActive = _showDrawingPad || _chat.hasDrawing;
    final smoothActive = _chat.smoothDrawing;
    return Container(
      color: const Color(0xFF10233D),
      padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
      child: Row(
        children: [
          const Icon(Icons.auto_awesome, color: Colors.cyanAccent, size: 18),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'WAVEFORM ASSISTANT',
              key: Key('arb-assistant-title'),
              style: TextStyle(
                color: Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.8,
              ),
            ),
          ),
          Text(
            _chat.statusLabel,
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
          TextButton.icon(
            key: const Key('arb-smooth-button'),
            onPressed: () => _chat.setSmoothDrawing(!smoothActive),
            icon: Icon(
              Icons.auto_fix_high,
              size: 18,
              color: smoothActive ? Colors.cyanAccent : Colors.white70,
            ),
            label: Text(
              'SMOOTH DRAWING',
              style: TextStyle(
                color: smoothActive ? Colors.cyanAccent : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: smoothActive
                  ? Colors.cyanAccent
                  : Colors.white70,
            ),
          ),
          TextButton.icon(
            key: const Key('arb-draw-button'),
            onPressed: () => setState(() => _showDrawingPad = !_showDrawingPad),
            icon: Icon(
              Icons.gesture,
              size: 18,
              color: drawingActive ? Colors.cyanAccent : Colors.white70,
            ),
            label: Text(
              'DRAW',
              style: TextStyle(
                color: drawingActive ? Colors.cyanAccent : Colors.white70,
                fontSize: 11,
                fontWeight: FontWeight.bold,
              ),
            ),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: drawingActive
                  ? Colors.cyanAccent
                  : Colors.white70,
            ),
          ),
          IconButton(
            tooltip: 'Clear conversation',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_sweep, size: 18),
            color: Colors.white70,
            onPressed: _chat.clearSession,
          ),
          IconButton(
            tooltip: 'Close assistant',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close, size: 18),
            color: Colors.white70,
            onPressed: widget.onClose,
          ),
        ],
      ),
    );
  }

  Widget _buildDrawingPad() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = math.min(constraints.maxWidth, constraints.maxHeight);
        return Center(
          child: SizedBox.square(
            dimension: side,
            child: Stack(
              fit: StackFit.expand,
              children: [
                WaveformDrawingPad(
                  key: ValueKey('arb-drawing-${_chat.drawingRevision}'),
                  dimension: side,
                  initialSamples: _chat.drawingSamples,
                  onChanged: _chat.setDrawing,
                ),
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  child: _buildDrawingHeader(),
                ),
                Positioned(
                  bottom: 0,
                  left: 0,
                  right: 0,
                  child: Container(
                    color: Colors.black54,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 3,
                    ),
                    child: const Text(
                      'Vpp, frequency, offset and phase: use the message line '
                      'below.',
                      style: TextStyle(color: Colors.white54, fontSize: 9),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDrawingHeader() {
    final hasDrawing = _chat.hasDrawing;
    return Container(
      color: Colors.black54,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerLeft,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.gesture, size: 15, color: Colors.cyanAccent),
            const SizedBox(width: 4),
            const Text(
              'DRAW ONE PERIOD',
              style: TextStyle(
                color: Colors.white70,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.6,
              ),
              maxLines: 1,
            ),
            const SizedBox(width: 8),
            Text(
              hasDrawing
                  ? '${_chat.drawingSamples!.length} points'
                  : 'No drawing',
              style: const TextStyle(color: Colors.white38, fontSize: 9),
            ),
            const SizedBox(width: 4),
            TextButton.icon(
              key: const Key('arb-draw-clear-button'),
              onPressed: hasDrawing ? _chat.clearDrawing : null,
              icon: const Icon(Icons.clear, size: 13),
              label: const Text('CLEAR'),
              style: TextButton.styleFrom(
                foregroundColor: Colors.orangeAccent,
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 26),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.symmetric(horizontal: 4),
              ),
            ),
            IconButton(
              key: const Key('arb-draw-close-button'),
              tooltip: 'Close drawing pad',
              visualDensity: VisualDensity.compact,
              constraints: const BoxConstraints(minWidth: 26, minHeight: 26),
              padding: EdgeInsets.zero,
              icon: const Icon(Icons.close, size: 15),
              color: Colors.white70,
              onPressed: () => setState(() => _showDrawingPad = false),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildConfigurationBanner() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: Colors.orangeAccent.withValues(alpha: 0.12),
      child: Row(
        children: [
          const Icon(Icons.info_outline, color: Colors.orangeAccent, size: 16),
          const SizedBox(width: 8),
          const Expanded(
            child: Text(
              'AI is not configured. Set provider, token and model in '
              'SDS-Remote Settings.',
              style: TextStyle(color: Colors.orangeAccent, fontSize: 11),
            ),
          ),
          TextButton(
            onPressed: widget.onReloadSettings,
            child: const Text('Reload'),
          ),
        ],
      ),
    );
  }

  Widget? _buildDesignCards(BuildContext context, int index) {
    final results = _chat.resultsFor(index);
    if (results.isEmpty) return null;
    // The card must not move while the answer above it is still growing. Keep
    // it hidden until the current answer has finished streaming.
    final lastAiIndex = _chat.messages.lastIndexWhere(
      (message) => message['role'] != 'user',
    );
    if (_chat.isChatting && index == lastAiIndex) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final result in results)
          RepaintBoundary(
            child: _DesignCard(
              result: result,
              onLoad: () => widget.onLoadDesign(result.request),
              onApply: () => widget.onApplyDesign(result.request),
            ),
          ),
      ],
    );
  }
}

class _DesignCard extends StatefulWidget {
  const _DesignCard({
    required this.result,
    required this.onLoad,
    required this.onApply,
  });

  final ArbDesignChatResult result;
  final VoidCallback onLoad;
  final Future<bool> Function() onApply;

  @override
  State<_DesignCard> createState() => _DesignCardState();
}

class _DesignCardState extends State<_DesignCard> {
  bool _applying = false;
  bool _applied = false;

  @override
  Widget build(BuildContext context) {
    final result = widget.result;
    final request = result.request;
    final stats = result.stats;
    final applied = result.applied || _applied;
    final previewSamples = request.isDrawn
        ? (request.smoothDrawing
              ? smoothArbDrawing(request.drawnSamples!)
              : request.drawnSamples!)
        : null;
    return Container(
      key: const Key('arb-design-card'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFF10233D),
        border: Border.all(
          color: applied ? Colors.greenAccent : AppColors.border,
        ),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                applied ? Icons.check_circle : Icons.show_chart,
                size: 16,
                color: applied ? Colors.greenAccent : Colors.cyanAccent,
              ),
              const SizedBox(width: 6),
              const Expanded(
                child: Text(
                  'WAVEFORM DESIGN',
                  style: TextStyle(
                    color: Colors.white70,
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 0.8,
                  ),
                ),
              ),
              if (applied)
                const Text(
                  'APPLIED',
                  style: TextStyle(
                    color: Colors.greenAccent,
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                  ),
                ),
            ],
          ),
          if (result.summary.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              result.summary,
              style: const TextStyle(color: Colors.white70, fontSize: 11),
            ),
          ],
          const SizedBox(height: 6),
          if (request.isDrawn) ...[
            Center(
              child: Container(
                width: 180,
                height: 180,
                decoration: BoxDecoration(
                  border: Border.all(color: AppColors.border),
                  borderRadius: BorderRadius.circular(6),
                ),
                clipBehavior: Clip.antiAlias,
                child: RepaintBoundary(
                  child: ArbWaveformPreview(
                    samples: previewSamples!,
                    height: 180,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              request.smoothDrawing
                  ? 'Smoothed hand-drawn waveform (one period)'
                  : 'Hand-drawn waveform (one period)',
              style: const TextStyle(color: Colors.white54, fontSize: 11),
            ),
          ] else
            RepaintBoundary(
              child: Text(
                request.formula,
                style: const TextStyle(
                  color: Colors.cyanAccent,
                  fontSize: 12,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          const SizedBox(height: 6),
          Text(
            'CH${request.channel} · slot ${request.slot} · '
            '${_formatHz(request.frequencyHz)} · '
            '${_formatNumber(request.amplitudeVpp)} Vpp · '
            '${_formatNumber(request.offsetV)} V offset',
            style: const TextStyle(color: Colors.white54, fontSize: 11),
          ),
          if (stats.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              'Peak ${_stat(stats, 'peak', 3)} · '
              'RMS ${_stat(stats, 'rms', 3)} · '
              'Crest ${_stat(stats, 'crestFactor', 2)} · '
              'Fundamental ${_stat(stats, 'fundamentalVpp', 2)} Vpp · '
              'THD ${_stat(stats, 'thdPercent', 1)} %',
              style: const TextStyle(color: Colors.white38, fontSize: 10),
            ),
          ],
          if (result.warnings.isNotEmpty) ...[
            const SizedBox(height: 6),
            for (final warning in result.warnings)
              Text(
                '• $warning',
                style: const TextStyle(
                  color: Colors.orangeAccent,
                  fontSize: 10,
                ),
              ),
          ],
          if (result.message != null) ...[
            const SizedBox(height: 4),
            Text(
              result.message!,
              style: const TextStyle(color: Colors.white54, fontSize: 10),
            ),
          ],
          const SizedBox(height: 8),
          RepaintBoundary(
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (!request.isDrawn)
                  OutlinedButton.icon(
                    onPressed: widget.onLoad,
                    icon: const Icon(Icons.edit, size: 15),
                    label: const Text('LOAD INTO FORMULA'),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.cyanAccent,
                      side: const BorderSide(color: Colors.cyanAccent),
                      visualDensity: VisualDensity.compact,
                      animationDuration: Duration.zero,
                    ),
                  ),
                ElevatedButton.icon(
                  onPressed: _applying || applied
                      ? null
                      : () async {
                          setState(() => _applying = true);
                          final success = await widget.onApply();
                          if (mounted) {
                            setState(() {
                              _applying = false;
                              _applied = success;
                            });
                          }
                        },
                  icon: _applying
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.upload, size: 15),
                  label: Text(_applying ? 'UPLOADING…' : 'UPLOAD & APPLY'),
                  style:
                      ElevatedButton.styleFrom(
                        backgroundColor: Colors.cyan.shade800,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.compact,
                        animationDuration: Duration.zero,
                      ).copyWith(
                        // A static elevation avoids pointer-driven shadow
                        // animations, which jitter inside the chat list on the
                        // Linux Impeller renderer.
                        elevation: const WidgetStatePropertyAll<double>(0),
                        shadowColor: const WidgetStatePropertyAll<Color?>(
                          Colors.transparent,
                        ),
                      ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _formatNumber(double value) {
    final text = value.toStringAsFixed(6);
    if (!text.contains('.')) return text;
    return text.replaceAll(RegExp(r'0+$'), '').replaceAll(RegExp(r'\.$'), '');
  }

  static String _formatHz(double hz) {
    if (hz >= 1e6) return '${_formatNumber(hz / 1e6)} MHz';
    if (hz >= 1e3) return '${_formatNumber(hz / 1e3)} kHz';
    return '${_formatNumber(hz)} Hz';
  }

  static String _stat(Map<String, dynamic> stats, String key, int digits) {
    final value = stats[key];
    if (value is num) return value.toStringAsFixed(digits);
    return '—';
  }
}
