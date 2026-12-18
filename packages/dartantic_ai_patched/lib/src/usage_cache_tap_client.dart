import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// Observes OpenAI-compatible responses and captures prompt-cache write token
/// counts that `openai_dart` does not deserialize.
///
/// OpenAI and EdenAI report cache writes as
/// `usage.prompt_tokens_details.cache_write_tokens`. `openai_dart`'s
/// `PromptTokensDetails` only parses `cached_tokens` and `audio_tokens`, so the
/// wrapper watches the response stream (SSE or JSON), stores the most recent
/// value in [lastCacheWriteTokens], and forwards every response unchanged.
class CacheUsageTapClient extends http.BaseClient {
  /// Creates a client that wraps [inner].
  CacheUsageTapClient({required this.inner});

  /// The client that performs the HTTP request.
  final http.Client inner;

  static final Logger _logger = Logger('dartantic.usage.tap');

  /// Cache write prompt tokens reported by the most recent response, if any.
  int? lastCacheWriteTokens;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    lastCacheWriteTokens = null;
    final response = await inner.send(request);
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';

    if (contentType.contains('text/event-stream')) {
      final transformed = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map((line) {
            _captureSseLine(line);
            return line;
          })
          .map((line) => '$line\n')
          .transform(utf8.encoder);
      return http.StreamedResponse(
        transformed,
        response.statusCode,
        headers: response.headers,
        reasonPhrase: response.reasonPhrase,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
      );
    }

    if (contentType.contains('application/json')) {
      final body = await response.stream.toBytes();
      _captureJsonBody(body);
      return http.StreamedResponse(
        Stream<List<int>>.value(body),
        response.statusCode,
        headers: response.headers,
        contentLength: body.length,
        reasonPhrase: response.reasonPhrase,
        isRedirect: response.isRedirect,
        persistentConnection: response.persistentConnection,
      );
    }

    return response;
  }

  @override
  void close() => inner.close();

  void _captureSseLine(String line) {
    if (!line.startsWith('data:')) return;
    final payload = line.substring(5).trim();
    if (payload.isEmpty || payload == '[DONE]') return;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic>) _capturePayload(decoded);
    } on FormatException {
      _logger.fine('Ignoring non-JSON SSE line');
    }
  }

  void _captureJsonBody(List<int> bytes) {
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) _capturePayload(decoded);
    } on FormatException {
      _logger.fine('Ignoring non-JSON response body');
    }
  }

  void _capturePayload(Map<String, dynamic> payload) {
    final usage = payload['usage'];
    if (usage is! Map<String, dynamic>) return;
    final promptDetails = usage['prompt_tokens_details'];
    if (promptDetails is Map<String, dynamic>) {
      final writeTokens = promptDetails['cache_write_tokens'];
      if (writeTokens is int) {
        lastCacheWriteTokens = writeTokens;
        return;
      }
    }
    final inputDetails = usage['input_tokens_details'];
    if (inputDetails is Map<String, dynamic>) {
      final writeTokens = inputDetails['cache_write_tokens'];
      if (writeTokens is int) lastCacheWriteTokens = writeTokens;
    }
  }
}
