import 'package:dartantic_ai/dartantic_ai.dart';
import 'package:flutter/foundation.dart';

/// App-wide counter of provider-reported AI token usage.
///
/// dartantic reports the usage of every model call through
/// [Agent.usageListener]. The app installs that listener when it starts in
/// debug mode (`--debug`) and displays [totalTokens] and the prompt-cache
/// counters in the status bar.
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

  /// Prompt tokens reported by all model calls since the last [reset].
  ///
  /// Includes tokens served from a provider prompt cache and tokens written
  /// to it.
  final ValueNotifier<int> promptTokens = ValueNotifier<int>(0);

  /// Prompt tokens served from a provider prompt cache since the last
  /// [reset].
  final ValueNotifier<int> cachedPromptTokens = ValueNotifier<int>(0);

  /// Prompt tokens written to a provider prompt cache since the last [reset].
  final ValueNotifier<int> cacheWritePromptTokens = ValueNotifier<int>(0);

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
    final prompt = usage.promptTokens;
    if (prompt != null && prompt > 0) promptTokens.value += prompt;
    final cached = usage.cachedPromptTokens;
    if (cached != null && cached > 0) cachedPromptTokens.value += cached;
    final written = usage.cacheWritePromptTokens;
    if (written != null && written > 0) cacheWritePromptTokens.value += written;
  }

  /// Resets the counters to zero.
  void reset() {
    totalTokens.value = 0;
    promptTokens.value = 0;
    cachedPromptTokens.value = 0;
    cacheWritePromptTokens.value = 0;
  }
}
