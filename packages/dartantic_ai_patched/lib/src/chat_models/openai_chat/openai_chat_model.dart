import 'package:dartantic_interface/dartantic_interface.dart';
import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';
import 'package:openai_dart/openai_dart.dart'
    hide ChatMessage, FinishReason, Tool;

import '../../deepseek_thinking_client.dart';
import '../../openrouter_cache_client.dart';
import '../../retry_http_client.dart';
import '../../usage_cache_tap_client.dart';
import 'openai_chat_options.dart';
import 'openai_message_mappers.dart';
import 'openai_message_mappers_helpers.dart';

/// Wrapper around [OpenAI Chat
/// API](https://platform.openai.com/docs/api-reference/chat).
class OpenAIChatModel extends ChatModel<OpenAIChatOptions> {
  /// Creates a [OpenAIChatModel] instance.
  OpenAIChatModel({
    required super.name,
    String? apiKey,
    List<Tool>? tools,
    super.temperature,
    OpenAIChatOptions? defaultOptions,
    String? organization,
    Uri? baseUrl,
    Map<String, String>? headers,
    http.Client? client,
  }) : _isTogetherAI =
           baseUrl?.toString().toLowerCase().contains('together.xyz') ?? false,
       _usageTap = CacheUsageTapClient(
         inner: _isDeepSeek(baseUrl)
             ? DeepSeekThinkingClient(inner: client ?? http.Client())
             : _isOpenRouter(baseUrl)
             ? OpenRouterCacheClient(inner: client ?? http.Client())
             : client ?? http.Client(),
       ),
       super(
         defaultOptions: defaultOptions ?? const OpenAIChatOptions(),
         tools: tools,
       ) {
    _client = OpenAIClient(
      config: OpenAIConfig(
        authProvider: apiKey != null ? ApiKeyProvider(apiKey) : null,
        organization: organization,
        baseUrl: baseUrl?.toString() ?? 'https://api.openai.com/v1',
        defaultHeaders: headers ?? const {},
        retryPolicy: const RetryPolicy(maxRetries: 0),
      ),
      httpClient: RetryHttpClient(inner: _usageTap),
    );
    // Validate that providers with known tool limitations don't use tools
    if (tools != null && tools.isNotEmpty) {
      if (_isTogetherAI) {
        throw ArgumentError(
          'Together AI does not support OpenAI-compatible tool calls. '
          'Their streaming API returns tools in a custom format with '
          '<|python_tag|> prefix instead of standard tool_calls.',
        );
      }
    }
  }

  /// Logger for OpenAI chat model operations.
  static final Logger _logger = Logger('dartantic.chat.models.openai');

  late final OpenAIClient _client;
  final CacheUsageTapClient _usageTap;
  final bool _isTogetherAI;

  /// Maps [usage] and adds the cache-write count observed by [_usageTap].
  LanguageModelUsage _mapUsage(Usage? usage) {
    final mapped = mapUsage(usage);
    final writeTokens = _usageTap.lastCacheWriteTokens;
    if (writeTokens == null) return mapped;
    return LanguageModelUsage(
      promptTokens: mapped.promptTokens,
      responseTokens: mapped.responseTokens,
      totalTokens: mapped.totalTokens,
      cachedPromptTokens: mapped.cachedPromptTokens,
      cacheWritePromptTokens: writeTokens,
    );
  }

  /// Whether [baseUrl] points at DeepSeek, whose V4 models enable thinking by
  /// default and need an explicit `thinking` object to disable it.
  static bool _isDeepSeek(Uri? baseUrl) =>
      baseUrl?.host.toLowerCase().contains('deepseek.com') ?? false;

  /// Whether [baseUrl] points at OpenRouter, which accepts a top-level
  /// `cache_control` field for Anthropic prompt caching.
  static bool _isOpenRouter(Uri? baseUrl) =>
      baseUrl?.host.toLowerCase().contains('openrouter.ai') ?? false;

  /// Optional agent name for logging context (e.g., "FrontendAgent",
  /// "ChatAgent", "QueryAgent"). Set by [Agent.sendStream] after creation.
  String? agentName;

  @override
  Stream<ChatResult<ChatMessage>> sendStream(
    List<ChatMessage> messages, {
    OpenAIChatOptions? options,
    Schema? outputSchema,
  }) async* {
    final agentTag = agentName != null ? ' [$agentName]' : '';
    _logger.info(
      'Starting OpenAI chat stream with ${messages.length} messages '
      'for model: $name$agentTag',
    );
    for (var i = 0; i < messages.length; i++) {
      final msg = messages[i];
      final text = msg.text;
      final toolCallsInfo = msg.hasToolCalls
          ? ' toolCalls=[${msg.toolCalls.map((t) {
              final args = t.argumentsRaw;
              final truncatedArgs = args.length > 200 ? '${args.substring(0, 200)}...' : args;
              return '${t.toolName}($truncatedArgs)';
            }).join('; ')}]'
          : '';
      final toolResultsInfo = msg.hasToolResults
          ? ' toolResults=[${msg.toolResults.map((t) {
              final resultStr = t.result?.toString() ?? '';
              final truncatedResult = resultStr.length > 200 ? '${resultStr.substring(0, 200)}...' : resultStr;
              return '${t.toolName}=>$truncatedResult';
            }).join('; ')}]'
          : '';
      _logger.info(
        '[DEBUG OpenAI sendStream]$agentTag [$i] '
        'role=${msg.role} '
        'text="${text.length > 100 ? text.substring(0, 100) : text}"'
        '$toolCallsInfo$toolResultsInfo',
      );
    }

    final request = createChatCompletionRequest(
      messages,
      modelName: name,
      tools: tools,
      temperature: temperature,
      options: options,
      defaultOptions: defaultOptions,
      outputSchema: outputSchema,
      // Together AI has issues with strict grammar compilation for some schemas
      strictSchema: !_isTogetherAI,
    );

    final accumulatedToolCalls = <StreamingToolCall>[];
    final accumulatedTextBuffer = StringBuffer();
    var chunkCount = 0;
    var lastResult = ChatResult<ChatMessage>(
      output: ChatMessage(role: ChatMessageRole.model, parts: const []),
      finishReason: FinishReason.unspecified,
      metadata: const {},
      usage: null,
    );

    try {
      await for (final completion in _client.chat.completions.createStream(
        request,
      )) {
        chunkCount++;
        _logger.fine('Received OpenAI stream chunk $chunkCount');
        final delta = completion.choices?.firstOrNull?.delta;

        // Update usage if present (even if delta is null)
        if (completion.usage != null) {
          lastResult = ChatResult<ChatMessage>(
            output: lastResult.output,
            messages: lastResult.messages,
            finishReason: mapFinishReason(
              completion.choices?.firstOrNull?.finishReason,
            ),
            metadata: {
              'created': completion.created,
              'model': completion.model,
              'system_fingerprint': completion.systemFingerprint,
            },
            usage: _mapUsage(completion.usage),
            id: completion.id ?? lastResult.id,
          );
        }

        if (delta == null) continue;

        // Get the message with any text content (tool calls are only
        // accumulated)
        final message = messageFromOpenAIStreamDelta(
          delta,
          accumulatedToolCalls,
        );

        // Store the latest completion info for the final result
        lastResult = ChatResult<ChatMessage>(
          output: message,
          messages: [message],
          finishReason: mapFinishReason(
            completion.choices?.firstOrNull?.finishReason,
          ),
          metadata: {
            'created': completion.created,
            'model': completion.model,
            'system_fingerprint': completion.systemFingerprint,
          },
          usage: _mapUsage(completion.usage),
          id: completion.id,
        );

        // If there's text content, stream it immediately
        if (message.parts.isNotEmpty) {
          // Accumulate text for the final message
          for (final part in message.parts) {
            if (part is TextPart) {
              accumulatedTextBuffer.write(part.text);
            }
          }

          // Yield the text-only message for streaming
          yield lastResult;
        }
      }

      // After streaming completes, yield final result with usage
      if (accumulatedToolCalls.isNotEmpty) {
        // Yield final message with tools
        final completeMessage = createCompleteMessageWithTools(
          accumulatedToolCalls,
          accumulatedText: accumulatedTextBuffer.toString(),
        );

        yield ChatResult<ChatMessage>(
          id: lastResult.id,
          output: completeMessage,
          messages: [completeMessage],
          finishReason: lastResult.finishReason,
          metadata: lastResult.metadata,
          usage: lastResult.usage,
        );
      } else {
        // Yield final result with empty output to provide usage without
        // duplicating text
        final emptyMessage = ChatMessage(
          role: ChatMessageRole.model,
          parts: const [],
        );
        yield ChatResult<ChatMessage>(
          id: lastResult.id,
          output: emptyMessage,
          messages: const [],
          finishReason: lastResult.finishReason,
          metadata: lastResult.metadata,
          usage: lastResult.usage,
        );
      }

      _logger.info('OpenAI chat stream completed after $chunkCount chunks');
    } catch (e) {
      _logger.warning('OpenAI chat stream error: $e');
      rethrow;
    }
  }

  @override
  void dispose() => _client.close();
}
