import 'package:dartantic_ai/dartantic_ai.dart';

import 'history_window.dart';

/// Runs a user-facing dartantic [Agent] with buffered streaming output and a
/// bounded conversation history.
///
/// The agent may call sub-agents such as the InstrumentAgent or SearchAgent.
/// Text that the model emits before a tool call ("thinking aloud") is buffered
/// and discarded, so the user only sees the final answer.
class BufferedAgentChat {
  BufferedAgentChat({required this.agent, required String systemPrompt})
    : _history = <ChatMessage>[ChatMessage.system(systemPrompt)];

  /// Maximum number of conversation messages kept after the system prompt.
  static const int maxHistoryMessages = 20;

  /// The underlying dartantic agent.
  final Agent agent;

  /// Conversation history, starting with the system prompt.
  List<ChatMessage> _history;

  /// Sends [prompt] and returns the complete response.
  Future<String> send(String prompt) async {
    final chunks = <String>[];
    await for (final chunk in sendStream(prompt)) {
      chunks.add(chunk);
    }
    return chunks.join().trim();
  }

  /// Sends [prompt] and streams the final response chunks.
  ///
  /// See [BufferedAgentChat] for the buffering behavior. The history keeps the
  /// system prompt plus the last [maxHistoryMessages] messages.
  Stream<String> sendStream(String prompt) async* {
    // Buffer for text chunks that may be discarded if followed by tool calls.
    final textBuffer = <String>[];
    // Accumulator for the final output (used for history management).
    final allChunks = <String>[];
    // Complete message sequence of this turn (user, tool calls, results, answer).
    final collector = TurnMessageCollector();
    // Whether a tool call has been seen in the current response cycle.
    var hasSeenToolCall = false;
    // Whether the buffered final answer has already been flushed.
    var hasFlushedAfterTools = false;

    await for (final chunk in agent.sendStream(prompt, history: _history)) {
      collector.add(chunk);
      final hasToolCalls = chunk.messages.any((msg) => msg.hasToolCalls);

      if (hasToolCalls) {
        // The model decided to call a tool. Discard any buffered "thinking
        // aloud" text that was emitted before the call.
        textBuffer.clear();
        hasSeenToolCall = true;
        hasFlushedAfterTools = false;
      }

      final hasToolResults = chunk.messages.any((msg) => msg.hasToolResults);
      if (hasToolResults) {
        // Tool results are coming back; the next text is the final answer.
        hasFlushedAfterTools = false;
      }

      if (chunk.output.isNotEmpty) {
        if (!hasSeenToolCall || !hasFlushedAfterTools) {
          // Before any tool call, or after a tool result but before the final
          // answer starts, buffer the text so it can be discarded.
          textBuffer.add(chunk.output);
        } else {
          // The final answer after a tool cycle.
          allChunks.add(chunk.output);
          yield chunk.output;
        }
      }

      if (hasSeenToolCall &&
          !hasFlushedAfterTools &&
          chunk.output.isNotEmpty &&
          !hasToolCalls &&
          !hasToolResults) {
        // First text after the tool results: flush the buffered final answer.
        hasFlushedAfterTools = true;
        for (final buffered in textBuffer) {
          allChunks.add(buffered);
          yield buffered;
        }
        textBuffer.clear();
      }
    }

    // Flush remaining text when no tool call occurred or the stream ended
    // before a flush.
    if (textBuffer.isNotEmpty) {
      for (final buffered in textBuffer) {
        allChunks.add(buffered);
        yield buffered;
      }
      textBuffer.clear();
    }

    // Keep the complete turn in the history so tool results (for example
    // loaded skill instructions) stay available and the conversation prefix
    // remains cacheable for the next turn.
    final fullOutput = allChunks.join();
    if (fullOutput.isNotEmpty) {
      final collected = collector.messages;
      _history.addAll(
        collected.isNotEmpty
            ? collected
            : <ChatMessage>[
                ChatMessage.user(prompt),
                ChatMessage.model(fullOutput),
              ],
      );
      _history = trimHistoryWindow(_history, maxMessages: maxHistoryMessages);
    }
  }

  /// Clears the conversation history but keeps the system prompt.
  void clearHistory() {
    final leading = leadingSystemMessageCount(_history);
    if (_history.length > leading) {
      _history.removeRange(leading, _history.length);
    }
  }
}
