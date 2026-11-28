import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:flutter/foundation.dart';

/// App-wide counter of provider-reported AI token usage.
///
/// dartantic reports the usage of every model call through
/// [Agent.usageListener]. The app installs that listener when it starts in
/// debug mode (`--debug`) and displays [totalTokens] in the status bar.
///
/// The counter is process-wide because assistant panels and delegated
/// sub-agents share the same Flutter engine. Clearing a chat session resets
/// it through [reset].
class TokenUsageTracker {
  TokenUsageTracker._();

  /// Shared instance used by the app.
  static final TokenUsageTracker instance = TokenUsageTracker._();

  /// Total tokens reported by all model calls since the last [reset].
  final ValueNotifier<int> totalTokens = ValueNotifier<int>(0);

  /// Adds the usage reported for one model call.
  ///
  /// Providers may omit [LanguageModelUsage.totalTokens]; in that case the
  /// prompt and response counts are summed. Usage without any token count is
  /// ignored.
  void addUsage(LanguageModelUsage usage) {
    final tokens =
        usage.totalTokens ??
        (usage.promptTokens ?? 0) + (usage.responseTokens ?? 0);
    if (tokens > 0) totalTokens.value += tokens;
  }

  /// Resets the counter to zero.
  void reset() {
    totalTokens.value = 0;
  }
}
