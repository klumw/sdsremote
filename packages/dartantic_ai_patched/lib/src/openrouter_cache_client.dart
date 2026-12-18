import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:logging/logging.dart';

/// HTTP client wrapper that enables Anthropic prompt caching on OpenRouter.
///
/// OpenRouter supports automatic prompt caching for Anthropic models by
/// placing a top-level `cache_control` object in the chat completions
/// request. `openai_dart` has no field for that parameter, so this wrapper
/// adds it for Claude models before forwarding the request to [inner].
///
/// Requests for other models or hosts are forwarded untouched.
class OpenRouterCacheClient extends http.BaseClient {
  /// Creates a client that wraps [inner].
  OpenRouterCacheClient({required this.inner});

  /// The client that performs the HTTP request.
  final http.Client inner;

  static final Logger _logger = Logger('dartantic.openrouter.cache');

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (request is http.Request &&
        request.url.host.toLowerCase().contains('openrouter.ai')) {
      _enableCacheControl(request);
    }
    return inner.send(request);
  }

  @override
  void close() => inner.close();

  void _enableCacheControl(http.Request request) {
    if (request.bodyBytes.isEmpty) return;

    final Object? decoded;
    try {
      decoded = jsonDecode(utf8.decode(request.bodyBytes));
    } on FormatException {
      return;
    }
    if (decoded is! Map<String, dynamic>) return;
    if (decoded.containsKey('cache_control')) return;

    final model = decoded['model'];
    if (model is! String) return;
    final normalized = model.toLowerCase();
    if (!normalized.contains('claude') &&
        !normalized.startsWith('anthropic/')) {
      return;
    }

    decoded['cache_control'] = <String, dynamic>{'type': 'ephemeral'};
    request.body = jsonEncode(decoded);
    // The body length changed; let the HTTP client recompute the header.
    request.headers.remove('content-length');
    _logger.fine('Enabled prompt caching for OpenRouter model $model');
  }
}
