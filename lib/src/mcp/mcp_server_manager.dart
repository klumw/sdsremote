import 'dart:io';

import 'package:flutter/foundation.dart';

import '../app/scope_runtime.dart';
import 'mcp_activity_log.dart';
import 'mcp_auth.dart';
import 'mcp_network.dart';
import 'mcp_registry.dart';
import 'mcp_server_manager_status.dart';
import 'mcp_settings.dart';
import 'mcp_tls.dart';
import 'mcp_transport.dart';

export 'mcp_server_manager_status.dart';

/// Owns the MCP server lifecycle and its persisted configuration.
class McpServerManager extends ChangeNotifier {
  McpServerManager({
    required this.runtime,
    McpTokenStore? tokenStore,
    McpActivityLog? activityLog,
    Future<McpSettings> Function()? loadSettings,
    Future<void> Function(McpSettings settings)? saveSettings,
    Future<McpTlsIdentity> Function(String bindAddress)? tlsIdentityLoader,
  }) : tokens = tokenStore ?? McpTokenStore(),
       activityLog = activityLog ?? McpActivityLog(),
       _loadSettings = loadSettings ?? McpSettings.load,
       _saveSettings = saveSettings ?? ((settings) => settings.save()),
       _tlsIdentityLoader = tlsIdentityLoader;

  final ScopeRuntime runtime;
  final McpTokenStore tokens;
  final McpActivityLog activityLog;
  final Future<McpSettings> Function() _loadSettings;
  final Future<void> Function(McpSettings settings) _saveSettings;
  final Future<McpTlsIdentity> Function(String bindAddress)? _tlsIdentityLoader;

  McpSettings _settings = const McpSettings();
  McpServerStatus _status = McpServerStatus.stopped;
  String? _lastError;
  McpTransport? _transport;
  McpTlsIdentity? _tlsIdentity;
  Future<void> _transition = Future<void>.value();
  bool _initialized = false;

  McpSettings get settings => _settings;
  McpServerStatus get status => _status;
  String? get lastError => _lastError;
  bool get isRunning => _status == McpServerStatus.running;
  int get boundPort => _transport?.boundPort ?? _settings.port;

  /// Whether the running (or configured) endpoint uses TLS.
  bool get usesTls => _transport?.usesTls ?? _settings.usesTls;

  /// SHA-256 fingerprint of the active self-signed LAN certificate.
  String? get tlsFingerprint => _tlsIdentity?.fingerprintSha256;

  List<McpClientSessionInfo> get sessions =>
      _transport?.sessions ?? const <McpClientSessionInfo>[];

  String get endpointUrl {
    final scheme = usesTls ? 'https' : 'http';
    final host = _settings.bindAddress.contains(':')
        ? '[${_settings.bindAddress}]'
        : _settings.bindAddress;
    return '$scheme://$host:$boundPort${McpTransport.mcpPath}';
  }

  McpRegistry get _registry =>
      McpRegistry(runtime: runtime, activityLog: activityLog);

  /// Loads persisted settings and tokens and starts the server when enabled.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await tokens.load();
    } catch (_) {
      // Token loading failures behave like an empty token list.
    }
    try {
      _settings = await _loadSettings();
    } catch (_) {
      _settings = const McpSettings();
    }
    notifyListeners();
    if (_settings.enabled) {
      await _enqueue(() => _start());
    }
  }

  /// Persists [settings] and applies them to the running server.
  Future<void> updateSettings(McpSettings settings) async {
    final previous = _settings;
    final validationError = _validationError(settings);
    if (validationError != null) {
      _lastError = validationError;
      if (_transport == null) _status = McpServerStatus.error;
      notifyListeners();
      return;
    }
    _settings = settings;
    await _saveSettings(settings);
    await _enqueue(() async {
      final bindChanged =
          previous.port != settings.port ||
          previous.bindAddress != settings.bindAddress ||
          previous.rateLimitPerMinute != settings.rateLimitPerMinute;
      if (!settings.enabled) {
        if (_transport != null) await _stop();
        return;
      }
      if (_transport != null && !bindChanged) return;
      if (_transport != null) await _stop();
      await _start();
    });
    notifyListeners();
  }

  Future<void> start() => _enqueue(() async {
    await _start();
    notifyListeners();
  });

  Future<void> stop() => _enqueue(() async {
    await _stop();
    notifyListeners();
  });

  String? _validationError(McpSettings settings) {
    if (settings.port < 1024 || settings.port > 65535) {
      return 'The port must be between 1024 and 65535.';
    }
    if (settings.rateLimitPerMinute < McpSettings.minRateLimitPerMinute ||
        settings.rateLimitPerMinute > McpSettings.maxRateLimitPerMinute) {
      return 'The rate limit must be between '
          '${McpSettings.minRateLimitPerMinute} and '
          '${McpSettings.maxRateLimitPerMinute} requests per minute.';
    }
    if (settings.bindAddress == McpSettings.loopbackAddress) return null;
    if (!settings.lanAccess) {
      return 'Enable LAN access before binding to ${settings.bindAddress}.';
    }
    if (!McpNetworkAddresses.isPrivate(settings.bindAddress)) {
      return 'Only the local address 127.0.0.1 or a private network interface '
          'address can be bound.';
    }
    return null;
  }

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _transition.then((_) => action());
    _transition = next.catchError((_) {});
    return next;
  }

  Future<void> _start() async {
    if (_transport != null) return;
    final validationError = _validationError(_settings);
    if (validationError != null) {
      _status = McpServerStatus.error;
      _lastError = validationError;
      notifyListeners();
      return;
    }
    SecurityContext? securityContext;
    McpTlsIdentity? identity;
    if (_settings.usesTls) {
      try {
        final loader =
            _tlsIdentityLoader ??
            (address) => McpTlsIdentity.loadOrCreate(bindAddress: address);
        identity = await loader(_settings.bindAddress);
        securityContext = identity.createSecurityContext();
      } catch (error) {
        _status = McpServerStatus.error;
        _lastError = 'Could not create the TLS certificate: $error';
        activityLog.log(
          event: 'server',
          success: false,
          name: 'tls failed',
          errorCode: 'tls_failed',
        );
        notifyListeners();
        return;
      }
    }
    final transport = McpTransport(
      bindAddress: _settings.bindAddress,
      port: _settings.port,
      tokens: tokens,
      registry: _registry,
      activityLog: activityLog,
      securityContext: securityContext,
      maxRequestsPerMinute: _settings.rateLimitPerMinute,
    );
    try {
      await transport.start();
      _transport = transport;
      _tlsIdentity = identity;
      _status = McpServerStatus.running;
      _lastError = null;
    } catch (error) {
      _tlsIdentity = null;
      _status = McpServerStatus.error;
      _lastError = 'Could not start the MCP server: $error';
      activityLog.log(
        event: 'server',
        success: false,
        name: 'start failed',
        errorCode: 'start_failed',
      );
    }
    notifyListeners();
  }

  Future<void> _stop() async {
    final transport = _transport;
    _transport = null;
    _tlsIdentity = null;
    if (transport != null) {
      try {
        await transport.stop();
      } catch (_) {
        // The listener may already be gone; the server is stopped anyway.
      }
    }
    _status = McpServerStatus.stopped;
    notifyListeners();
  }

  Future<CreatedMcpToken> createToken({
    required String label,
    required Set<McpScope> scopes,
  }) => tokens.create(label: label, scopes: scopes);

  Future<void> revokeToken(String id) async {
    await tokens.revoke(id);
    await _transport?.disconnectToken(id);
    notifyListeners();
  }

  @override
  void dispose() {
    unawaitedStop();
    super.dispose();
  }

  void unawaitedStop() {
    final transport = _transport;
    _transport = null;
    if (transport != null) {
      transport.stop();
    }
  }
}
