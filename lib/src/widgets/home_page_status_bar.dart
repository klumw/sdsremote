import 'package:flutter/material.dart';

import '../app/app_theme.dart';
import '../instrument/scope_worker_queue.dart';

/// Bottom status bar of the home page.
///
/// Purely presentational; all values are supplied by the home page.
class HomePageStatusBar extends StatelessWidget {
  const HomePageStatusBar({
    super.key,
    required this.isUsb,
    required this.ipAddress,
    required this.isOnline,
    required this.signalGeneratorDetected,
    required this.signalGeneratorModel,
    this.tokenCount,
    this.promptTokens,
    this.cachedTokens,
    this.cacheWriteTokens,
    this.queueStatus,
    this.onCancelQueuedWork,
  });

  /// Whether the oscilloscope is connected over USB.
  final bool isUsb;

  /// Device IP address shown in network mode.
  final String ipAddress;

  /// Whether the oscilloscope is currently online.
  final bool isOnline;

  /// Whether a signal generator was detected.
  final bool signalGeneratorDetected;

  /// Model name of the detected signal generator.
  final String signalGeneratorModel;

  /// Total AI tokens used since the last chat-session clear.
  ///
  /// Only supplied when the app runs in debug mode; when null the counter is
  /// hidden.
  final int? tokenCount;

  /// Total prompt tokens used since the last chat-session clear.
  ///
  /// Used to calculate the cache hit rate; only supplied in debug mode.
  final int? promptTokens;

  /// Prompt tokens served from the provider prompt cache since the last
  /// chat-session clear.
  ///
  /// Only supplied in debug mode; when null the cache indicator is hidden.
  final int? cachedTokens;

  /// Prompt tokens written to the provider prompt cache since the last
  /// chat-session clear.
  ///
  /// Only supplied in debug mode.
  final int? cacheWriteTokens;

  /// State of the acquisition worker queue. When null or idle, no queue
  /// indicator is shown.
  final ScopeWorkerQueueStatus? queueStatus;

  /// Cancels acquisitions that are still waiting for the instrument.
  final VoidCallback? onCancelQueuedWork;

  /// Formats the prompt-cache counters for the status bar.
  String _cacheLabel(int cached, int? prompt, int? writes) {
    final buffer = StringBuffer('$cached');
    if (prompt != null && prompt > 0) {
      final percent = (cached * 100 / prompt).round();
      buffer.write(' ($percent %)');
    }
    if (writes != null && writes > 0) {
      buffer.write(' · write $writes');
    }
    return buffer.toString();
  }

  /// Short description of the queued work for the status bar.
  String _queueLabel(ScopeWorkerQueueStatus status) {
    final queued = status.pendingCount;
    if (status.waitingForSession && status.sessionLabel != null) {
      return queued > 1
          ? 'Waiting for ${status.sessionLabel} · $queued queued'
          : 'Waiting for ${status.sessionLabel}';
    }
    final active = status.activeLabel;
    if (active != null) {
      final fraction = status.progress?.fraction;
      final percent = fraction == null
          ? ''
          : ' · ${(fraction * 100).round()} %';
      final suffix = queued > 0 ? ' · $queued queued' : '';
      return '$active$percent$suffix';
    }
    if (status.sessionLabel != null) return '${status.sessionLabel} active';
    if (queued == 1) return '1 acquisition queued';
    return '$queued acquisitions queued';
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
      decoration: const BoxDecoration(
        color: AppColors.statusBar,
        border: Border(top: BorderSide(color: Colors.white12, width: 2)),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: Row(
              children: [
                if (!isUsb) ...[
                  const Icon(Icons.lan, color: Colors.white70, size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    "Device IP:",
                    style: TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    ipAddress,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                    ),
                  ),
                ] else ...[
                  const Icon(Icons.usb, color: Colors.white70, size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    "Device Mode: USB",
                    style: TextStyle(
                      color: Colors.white70,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
                if (signalGeneratorDetected) ...[
                  const SizedBox(width: 24),
                  const Icon(Icons.waves, color: Colors.white70, size: 20),
                  const SizedBox(width: 8),
                  const Text(
                    "Signal Generator:",
                    style: TextStyle(color: Colors.white70, fontSize: 16),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    signalGeneratorModel,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.1,
                    ),
                  ),
                ],
                if (queueStatus != null && !queueStatus!.isIdle) ...[
                  const SizedBox(width: 24),
                  Icon(
                    queueStatus!.waitingForSession
                        ? Icons.hourglass_top
                        : Icons.hourglass_bottom,
                    color: Colors.white70,
                    size: 20,
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: Text(
                        _queueLabel(queueStatus!),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white70,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                  if (queueStatus!.pendingCount > 0 &&
                      onCancelQueuedWork != null) ...[
                    const SizedBox(width: 4),
                    TextButton(
                      key: const ValueKey('cancel-queued-acquisitions'),
                      onPressed: onCancelQueuedWork,
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.amberAccent,
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: const Size(0, 28),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: const Text(
                        'Cancel queued',
                        style: TextStyle(fontSize: 13),
                      ),
                    ),
                  ],
                ],
              ],
            ),
          ),
          Row(
            children: [
              if (tokenCount != null) ...[
                const Icon(Icons.token, color: Colors.white70, size: 20),
                const SizedBox(width: 8),
                const Text(
                  "Tokens:",
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  '$tokenCount',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(width: 24),
              ],
              if (cachedTokens != null) ...[
                const Icon(Icons.cached, color: Colors.white70, size: 20),
                const SizedBox(width: 8),
                const Text(
                  "Cache:",
                  style: TextStyle(color: Colors.white70, fontSize: 16),
                ),
                const SizedBox(width: 8),
                Text(
                  _cacheLabel(cachedTokens!, promptTokens, cacheWriteTokens),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 16,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.1,
                  ),
                ),
                const SizedBox(width: 24),
              ],
              Text(
                isOnline ? "ONLINE" : "OFFLINE",
                style: TextStyle(
                  color: isOnline ? Colors.greenAccent : Colors.redAccent,
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.2,
                ),
              ),
              const SizedBox(width: 12),
              Icon(
                Icons.circle,
                color: isOnline ? Colors.greenAccent : Colors.redAccent,
                size: 14,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
