import 'package:dartantic_ai/dartantic_ai.dart';

/// Returns the number of leading system messages in [history].
int leadingSystemMessageCount(List<ChatMessage> history) {
  var count = 0;
  while (count < history.length &&
      history[count].role == ChatMessageRole.system) {
    count++;
  }
  return count;
}

/// Trims the conversation part of [history] with hysteresis.
///
/// The leading system messages are always kept. Trimming only happens once the
/// conversation exceeds [maxMessages] + [batch]; it then drops down to the
/// newest [maxMessages] messages. Keeping the oldest messages stable for
/// several turns lets providers reuse the cached prompt prefix between turns
/// instead of invalidating it on every message.
List<ChatMessage> trimHistoryWindow(
  List<ChatMessage> history, {
  required int maxMessages,
  int batch = 10,
}) {
  final leading = leadingSystemMessageCount(history);
  final conversationCount = history.length - leading;
  if (conversationCount <= maxMessages + batch) return history;
  return <ChatMessage>[
    ...history.take(leading),
    ...history.sublist(history.length - maxMessages),
  ];
}

/// Collects the messages of one agent turn as reported by dartantic.
///
/// The stream results carry the user message, assistant tool-call messages,
/// tool result messages and the final assistant answer. Keeping them in the
/// history lets the model reuse earlier tool results (for example loaded skill
/// instructions) and keeps the conversation prefix stable for prompt caching.
class TurnMessageCollector {
  final List<ChatMessage> _messages = <ChatMessage>[];

  /// The collected messages in conversation order.
  List<ChatMessage> get messages => List<ChatMessage>.unmodifiable(_messages);

  /// Records the messages of one stream result.
  void add(ChatResult<String> chunk) {
    for (final message in chunk.messages) {
      if (message.parts.isEmpty) continue;
      _messages.add(message);
    }
  }
}
