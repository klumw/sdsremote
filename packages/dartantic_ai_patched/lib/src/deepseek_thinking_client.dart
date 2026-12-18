import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// HTTP client wrapper that disables DeepSeek's thinking mode.
///
/// DeepSeek V4 models enable thinking by default and accept a top-level
/// `thinking` object in the OpenAI-compatible `/chat/completions` request
/// body. `openai_dart` has no field for that parameter, so this wrapper adds
/// it to every DeepSeek request before forwarding the request to [inner].
///
/// The wrapper only touches JSON object bodies and preserves an explicitly
/// configured `thinking` value.
class DeepSeekThinkingClient extends http.BaseClient {
  /// Creates a client that wraps [inner].
  DeepSeekThinkingClient({required this.inner});

  /// The client that performs the HTTP request.
  final http.Client inner;

  static final Logger _logger = Logger('dartantic.deepseek.thinking');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.Request &&
        request.url.host.toLowerCase().contains('deepseek.com')) {
      _disableThinking(request);
      final response = await inner.send(request);
      return _normalizeCacheUsage(response);
    }
    return inner.send(request);
  }

  @override
  void close() => inner.close();

  /// Rewrites DeepSeek's `prompt_cache_hit_tokens` usage field into the
  /// OpenAI-compatible `prompt_tokens_details.cached_tokens` field when the
  /// latter is missing, so the usage mapper can report cache hits.
  Future<http.StreamedResponse> _normalizeCacheUsage(
    http.StreamedResponse response,
  ) async {
    final contentType = response.headers['content-type']?.toLowerCase() ?? '';
    if (contentType.contains('text/event-stream')) {
      final transformed = response.stream
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .map(_rewriteSseLine)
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
    if (!contentType.contains('application/json')) return response;

    final body = await response.stream.toBytes();
    Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(body));
    } on FormatException {
      decoded = null;
    }
    if (decoded is! Map<String, dynamic> || !_injectCachedTokens(decoded)) {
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
    final encoded = utf8.encode(jsonEncode(decoded));
    final headers = Map<String, String>.from(response.headers)
      ..['content-length'] = '${encoded.length}';
    return http.StreamedResponse(
      Stream<List<int>>.value(encoded),
      response.statusCode,
      headers: headers,
      contentLength: encoded.length,
      reasonPhrase: response.reasonPhrase,
      isRedirect: response.isRedirect,
      persistentConnection: response.persistentConnection,
    );
  }

  static String _rewriteSseLine(String line) {
    if (!line.startsWith('data:')) return line;
    final payload = line.substring(5).trim();
    if (payload.isEmpty || payload == '[DONE]') return line;
    try {
      final decoded = jsonDecode(payload);
      if (decoded is Map<String, dynamic> && _injectCachedTokens(decoded)) {
        return 'data: ${jsonEncode(decoded)}';
      }
    } on FormatException {
      // Leave malformed or non-JSON lines untouched.
    }
    return line;
  }

  /// Adds `cached_tokens` from DeepSeek's `prompt_cache_hit_tokens` when the
  /// OpenAI-compatible details object does not already carry it.
  static bool _injectCachedTokens(Map<String, dynamic> payload) {
    final usage = payload['usage'];
    if (usage is! Map<String, dynamic>) return false;
    final hitTokens = usage['prompt_cache_hit_tokens'];
    if (hitTokens is! int) return false;
    final details = usage['prompt_tokens_details'];
    if (details is Map<String, dynamic>) {
      if (details['cached_tokens'] != null) return false;
      details['cached_tokens'] = hitTokens;
      return true;
    }
    usage['prompt_tokens_details'] = <String, dynamic>{
      'cached_tokens': hitTokens,
    };
    return true;
  }

  void _disableThinking(http.Request request) {
    if (request.bodyBytes.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(request.bodyBytes));
    } on FormatException {
      return;
    }

    if (decoded is! Map<String, dynamic>) return;
    if (decoded.containsKey('thinking')) return;

    decoded['thinking'] = <String, dynamic>{'type': 'disabled'};
    request.body = jsonEncode(decoded);
    // The body length changed; let the HTTP client recompute the header.
    request.headers.remove('content-length');
    _logger.fine('Disabled DeepSeek thinking for ${request.url.path}');
  }
}
