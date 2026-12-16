import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data' show BytesBuilder;

import 'package:mcp_dart/mcp_dart.dart';

import 'mcp_activity_log.dart';
import 'mcp_auth.dart';
import 'mcp_network.dart';
import 'mcp_rate_limiter.dart';
import 'mcp_registry.dart';
import 'mcp_settings.dart';

/// Read-only view of one connected MCP client session.
class McpClientSessionInfo {
  const McpClientSessionInfo({
    required this.id,
    required this.tokenId,
    required this.clientLabel,
    required this.connectedAt,
    required this.lastActivityAt,
    this.remoteAddress,
  });

  final String id;
  final String tokenId;
  final String clientLabel;
  final DateTime connectedAt;
  final DateTime lastActivityAt;
  final String? remoteAddress;
}

class _McpSession {
  _McpSession({
    required this.id,
    required this.tokenId,
    required this.clientLabel,
    required this.transport,
    required this.connectedAt,
    required this.remoteAddress,
  }) : lastActivityAt = connectedAt;

  final String id;
  final String tokenId;
  final String clientLabel;
  final StreamableHTTPServerTransport transport;
  final DateTime connectedAt;
  final String? remoteAddress;
  DateTime lastActivityAt;
}

/// Streamable HTTP transport for the MCP server.
///
/// The transport owns HTTP routing, Host/Origin validation, authentication
/// and the session table. Protocol handling and message validation are
/// delegated to mcp_dart's [StreamableHTTPServerTransport]. Each session or
/// stateless request gets its own [McpServer] bound to the authenticated
/// token's scopes.
class McpTransport {
  McpTransport({
    required this.bindAddress,
    required this.port,
    required this.tokens,
    required this.registry,
    required this.activityLog,
    this.securityContext,
    McpRateLimiter? rateLimiter,
    int maxRequestsPerMinute = McpSettings.defaultRateLimitPerMinute,
    DateTime Function()? now,
    this.maxBodyBytes = 4 * 1024 * 1024,
  }) : rateLimiter =
           rateLimiter ??
           McpRateLimiter(maxRequests: maxRequestsPerMinute, now: now);

  static const String mcpPath = '/mcp';

  final String bindAddress;
  final int port;
  final McpTokenStore tokens;
  final McpRegistry registry;
  final McpActivityLog activityLog;
  final SecurityContext? securityContext;
  final McpRateLimiter rateLimiter;
  final int maxBodyBytes;

  /// Whether the transport serves HTTPS.
  bool get usesTls => securityContext != null;

  final Random _random = Random.secure();
  final Map<String, _McpSession> _sessions = {};
  final Set<StreamableHTTPServerTransport> _statelessTransports = {};

  HttpServer? _server;

  bool get isRunning => _server != null;

  int get boundPort => _server?.port ?? port;

  List<McpClientSessionInfo> get sessions => _sessions.values
      .map(
        (session) => McpClientSessionInfo(
          id: session.id,
          tokenId: session.tokenId,
          clientLabel: session.clientLabel,
          connectedAt: session.connectedAt,
          lastActivityAt: session.lastActivityAt,
          remoteAddress: session.remoteAddress,
        ),
      )
      .toList(growable: false);

  Set<String> get _allowedHostNames {
    if (bindAddress == McpSettings.loopbackAddress) {
      return const {'127.0.0.1', 'localhost', '::1'};
    }
    return {McpNetworkAddresses.normalizeHost(bindAddress)};
  }

  Future<void> start() async {
    if (_server != null) throw StateError('The MCP server is already running.');
    final server = securityContext == null
        ? await HttpServer.bind(bindAddress, port)
        : await HttpServer.bindSecure(bindAddress, port, securityContext!);
    _server = server;
    server.listen((request) {
      unawaited(_handleRequest(request));
    });
    final scheme = usesTls ? 'https' : 'http';
    activityLog.log(
      event: 'server',
      success: true,
      name: 'listening on $scheme://$bindAddress:${server.port}$mcpPath',
    );
  }

  Future<void> stop() async {
    if (_server == null && _sessions.isEmpty) return;
    final server = _server;
    _server = null;
    try {
      await server?.close(force: true);
    } catch (_) {
      // The listener may already be closed.
    }
    for (final transport in _statelessTransports.toList()) {
      try {
        await transport.close();
      } catch (_) {}
    }
    _statelessTransports.clear();
    for (final session in _sessions.values.toList()) {
      try {
        await session.transport.close();
      } catch (_) {}
    }
    _sessions.clear();
    activityLog.log(event: 'server', success: true, name: 'stopped');
  }

  /// Closes all sessions that belong to a revoked token.
  Future<void> disconnectToken(String tokenId) async {
    final matching = _sessions.values
        .where((session) => session.tokenId == tokenId)
        .toList();
    for (final session in matching) {
      _sessions.remove(session.id);
      try {
        await session.transport.close();
      } catch (_) {}
    }
  }

  Future<void> _handleRequest(HttpRequest request) async {
    try {
      await _handleRequestInner(request);
    } catch (error) {
      activityLog.log(
        event: 'http',
        success: false,
        name: '${request.method} ${request.uri.path}',
        errorCode: 'internal_error',
      );
      try {
        await _writeJsonRpcError(
          request.response,
          HttpStatus.internalServerError,
          'Internal server error',
        );
      } catch (_) {
        // Response already committed by the transport.
      }
    }
  }

  Future<void> _handleRequestInner(HttpRequest request) async {
    if (request.uri.path != mcpPath) {
      request.response
        ..statusCode = HttpStatus.notFound
        ..write('Not Found');
      await request.response.close();
      return;
    }

    if (!_isHostAllowed(request) || _hasDisallowedOrigin(request)) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.forbidden,
        'Forbidden host or origin',
      );
      return;
    }

    final auth = tokens.authenticateHeader(
      request.headers.value(HttpHeaders.authorizationHeader),
    );
    if (auth == null) {
      activityLog.log(
        event: 'auth',
        success: false,
        name: request.connectionInfo?.remoteAddress.address ?? 'unknown',
        errorCode: 'unauthorized',
      );
      request.response
        ..statusCode = HttpStatus.unauthorized
        ..headers.set(HttpHeaders.wwwAuthenticateHeader, 'Bearer')
        ..write('Unauthorized');
      await request.response.close();
      return;
    }

    final limit = rateLimiter.check(auth.tokenId);
    if (!limit.allowed) {
      activityLog.log(
        event: 'http',
        success: false,
        tokenId: auth.tokenId,
        name: '${request.method} ${request.uri.path}',
        errorCode: 'rate_limited',
      );
      request.response
        ..statusCode = HttpStatus.tooManyRequests
        ..headers.set(
          HttpHeaders.retryAfterHeader,
          '${limit.retryAfterSeconds}',
        );
      await _writeJsonRpcError(
        request.response,
        HttpStatus.tooManyRequests,
        'Too many requests',
        code: -32000,
      );
      return;
    }

    if (request.method == 'POST') {
      await _handlePost(request, auth);
    } else if (request.method == 'GET' || request.method == 'DELETE') {
      await _handleSessionRequest(request, auth);
    } else {
      request.response
        ..statusCode = HttpStatus.methodNotAllowed
        ..headers.set(HttpHeaders.allowHeader, 'POST, GET, DELETE')
        ..write('Method Not Allowed');
      await request.response.close();
    }
  }

  bool _isHostAllowed(HttpRequest request) {
    final hostHeader = request.headers.value(HttpHeaders.hostHeader);
    if (hostHeader == null || hostHeader.trim().isEmpty) return false;
    final parsed = Uri.tryParse('http://${hostHeader.trim()}');
    if (parsed == null || parsed.host.isEmpty) return false;
    final normalizedHost = McpNetworkAddresses.normalizeHost(parsed.host);
    if (!_allowedHostNames.contains(normalizedHost)) return false;
    if (parsed.hasPort && parsed.port != boundPort) return false;
    return true;
  }

  bool _hasDisallowedOrigin(HttpRequest request) {
    final origin = request.headers.value('origin');
    // Native MCP clients do not send an Origin header. Browser pages are
    // rejected outright so a web page cannot reach the local server.
    return origin != null && origin.trim().isNotEmpty;
  }

  Future<void> _handlePost(HttpRequest request, McpAuthContext auth) async {
    final bodyBytes = await _readBody(request);
    if (bodyBytes == null) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.requestEntityTooLarge,
        'Request body too large',
      );
      return;
    }
    dynamic body;
    try {
      body = jsonDecode(utf8.decode(bodyBytes));
    } catch (_) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.badRequest,
        'Parse error',
      );
      return;
    }
    if (body is! Map && body is! List) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.badRequest,
        'Invalid Request',
      );
      return;
    }

    final clientLabel = _clientLabelFromBody(body);
    if (_isStateless(request, body)) {
      await _handleStateless(request, body, auth, clientLabel);
      return;
    }

    final sessionId = request.headers.value('mcp-session-id');
    if (sessionId != null) {
      final session = _sessions[sessionId];
      if (session == null) {
        await _writeJsonRpcError(
          request.response,
          HttpStatus.notFound,
          'Session not found',
        );
        return;
      }
      if (session.tokenId != auth.tokenId) {
        await _writeJsonRpcError(
          request.response,
          HttpStatus.forbidden,
          'The session belongs to a different token',
        );
        return;
      }
      session.lastActivityAt = DateTime.now();
      await session.transport.handleRequest(request, body);
      return;
    }

    if (_isInitialize(body)) {
      await _createSessionAndHandle(request, body, auth, clientLabel);
      return;
    }

    await _writeJsonRpcError(
      request.response,
      HttpStatus.badRequest,
      'No valid session ID provided or not an initialization request',
    );
  }

  Future<void> _createSessionAndHandle(
    HttpRequest request,
    dynamic body,
    McpAuthContext auth,
    String clientLabel,
  ) async {
    final remoteAddress = request.connectionInfo?.remoteAddress.address;
    late StreamableHTTPServerTransport transport;
    transport = _newTransport(
      sessionIdGenerator: _newSessionId,
      onSessionInitialized: (sessionId) {
        _sessions[sessionId] = _McpSession(
          id: sessionId,
          tokenId: auth.tokenId,
          clientLabel: clientLabel,
          transport: transport,
          connectedAt: DateTime.now(),
          remoteAddress: remoteAddress,
        );
        activityLog.log(
          event: 'session',
          success: true,
          tokenId: auth.tokenId,
          name: 'connected $clientLabel from ${remoteAddress ?? 'unknown'}',
        );
      },
    );

    final server = registry.createServer(auth: auth, clientLabel: clientLabel);
    await server.connect(transport);
    final previousOnClose = server.server.onclose;
    server.server.onclose = () {
      try {
        previousOnClose?.call();
      } finally {
        final sessionId = transport.sessionId;
        if (sessionId != null) {
          _sessions.remove(sessionId);
          activityLog.log(
            event: 'session',
            success: true,
            tokenId: auth.tokenId,
            name: 'closed $clientLabel',
          );
        }
      }
    };

    await transport.handleRequest(request, body);
  }

  Future<void> _handleStateless(
    HttpRequest request,
    dynamic body,
    McpAuthContext auth,
    String clientLabel,
  ) async {
    final transport = _newTransport(sessionIdGenerator: () => null);
    _statelessTransports.add(transport);
    try {
      final server = registry.createServer(
        auth: auth,
        clientLabel: clientLabel,
      );
      await server.connect(transport);
      await transport.handleRequest(request, body);
    } finally {
      _statelessTransports.remove(transport);
    }
  }

  Future<void> _handleSessionRequest(
    HttpRequest request,
    McpAuthContext auth,
  ) async {
    final headerVersion = request.headers.value('mcp-protocol-version')?.trim();
    if (headerVersion != null && isStatelessProtocolVersion(headerVersion)) {
      await _handleStateless(request, null, auth, 'stateless-client');
      return;
    }

    final sessionId = request.headers.value('mcp-session-id');
    if (sessionId == null) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.badRequest,
        'Missing session ID',
      );
      return;
    }
    final session = _sessions[sessionId];
    if (session == null) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.notFound,
        'Session not found',
      );
      return;
    }
    if (session.tokenId != auth.tokenId) {
      await _writeJsonRpcError(
        request.response,
        HttpStatus.forbidden,
        'The session belongs to a different token',
      );
      return;
    }
    session.lastActivityAt = DateTime.now();
    await session.transport.handleRequest(request);
  }

  StreamableHTTPServerTransport _newTransport({
    required String? Function() sessionIdGenerator,
    void Function(String sessionId)? onSessionInitialized,
  }) {
    final transport = StreamableHTTPServerTransport(
      options: StreamableHTTPServerTransportOptions(
        sessionIdGenerator: sessionIdGenerator,
        onsessioninitialized: onSessionInitialized,
        enableDnsRebindingProtection: true,
        allowedHosts: _allowedHostNames,
        allowedOrigins: const <String>{},
        strictProtocolVersionHeaderValidation: true,
        rejectBatchJsonRpcPayloads: true,
      ),
    );
    return transport;
  }

  bool _isStateless(HttpRequest request, dynamic body) {
    final header = request.headers.value('mcp-protocol-version')?.trim();
    if (header != null &&
        header.isNotEmpty &&
        isStatelessProtocolVersion(header)) {
      return true;
    }
    if (body is Map) {
      final params = body['params'];
      if (params is Map) {
        final meta = params['_meta'];
        if (meta is Map && meta['protocolVersion'] is String) {
          return isStatelessProtocolVersion(meta['protocolVersion'] as String);
        }
      }
      final meta = body['_meta'];
      if (meta is Map && meta['protocolVersion'] is String) {
        return isStatelessProtocolVersion(meta['protocolVersion'] as String);
      }
    }
    return false;
  }

  bool _isInitialize(dynamic body) {
    return body is Map && body['method'] == 'initialize';
  }

  String _clientLabelFromBody(dynamic body) {
    if (body is Map) {
      final params = body['params'];
      if (params is Map) {
        final info = params['clientInfo'];
        if (info is Map) {
          final name = info['name'];
          final version = info['version'];
          if (name is String && name.isNotEmpty) {
            return version is String && version.isNotEmpty
                ? '$name $version'
                : name;
          }
        }
      }
    }
    return 'mcp-client';
  }

  Future<List<int>?> _readBody(HttpRequest request) async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request) {
      if (builder.length + chunk.length > maxBodyBytes) return null;
      builder.add(chunk);
    }
    return builder.takeBytes();
  }

  String _newSessionId() {
    final buffer = StringBuffer();
    for (var i = 0; i < 16; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  Future<void> _writeJsonRpcError(
    HttpResponse response,
    int status,
    String message, {
    int code = -32600,
  }) async {
    response
      ..statusCode = status
      ..headers.contentType = ContentType.json
      ..write(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': null,
          'error': {'code': code, 'message': message},
        }),
      );
    await response.close();
  }
}
