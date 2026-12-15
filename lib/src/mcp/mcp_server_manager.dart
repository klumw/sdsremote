import 'package:flutter/foundation.dart';

import '../app/scope_runtime.dart';
import 'mcp_activity_log.dart';
import 'mcp_auth.dart';
import 'mcp_registry.dart';
import 'mcp_server_manager_status.dart';
import 'mcp_settings.dart';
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
  }) : tokens = tokenStore ?? McpTokenStore(),
       activityLog = activityLog ?? McpActivityLog(),
       _loadSettings = loadSettings ?? McpSettings.load,
       _saveSettings = saveSettings ?? ((settings) => settings.save());

  final ScopeRuntime runtime;
  final McpTokenStore tokens;
  final McpActivityLog activityLog;
  final Future<McpSettings> Function() _loadSettings;
  final Future<void> Function(McpSettings settings) _saveSettings;

  McpSettings _settings = const McpSettings();
  McpServerStatus _status = McpServerStatus.stopped;
  String? _lastError;
  McpTransport? _transport;
  Future<void> _transition = Future<void>.value();
  bool _initialized = false;

  McpSettings get settings => _settings;
  McpServerStatus get status => _status;
  String? get lastError => _lastError;
  bool get isRunning => _status == McpServerStatus.running;
  int get boundPort => _transport?.boundPort ?? _settings.port;

  List<McpClientSessionInfo> get sessions =>
      _transport?.sessions ?? const <McpClientSessionInfo>[];

  String get endpointUrl =>
      'http://${_settings.bindAddress}:$boundPort${McpTransport.mcpPath}';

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
    if (!_isValidSettings(settings)) {
      _lastError = 'The port must be between 1024 and 65535.';
      _status = McpServerStatus.error;
      notifyListeners();
      return;
    }
    _settings = settings;
    await _saveSettings(settings);
    await _enqueue(() async {
      final bindChanged =
          previous.port != settings.port ||
          previous.bindAddress != settings.bindAddress;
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

  bool _isValidSettings(McpSettings settings) =>
      settings.port >= 1024 && settings.port <= 65535;

  Future<void> _enqueue(Future<void> Function() action) {
    final next = _transition.then((_) => action());
    _transition = next.catchError((_) {});
    return next;
  }

  Future<void> _start() async {
    if (_transport != null) return;
    if (!_isValidSettings(_settings)) {
      _status = McpServerStatus.error;
      _lastError = 'The port must be between 1024 and 65535.';
      notifyListeners();
      return;
    }
    if (_settings.bindAddress != McpSettings.loopbackAddress) {
      _status = McpServerStatus.error;
      _lastError =
          'Only the local address 127.0.0.1 is supported in this version.';
      notifyListeners();
      return;
    }
    final transport = McpTransport(
      bindAddress: _settings.bindAddress,
      port: _settings.port,
      tokens: tokens,
      registry: _registry,
      activityLog: activityLog,
    );
    try {
      await transport.start();
      _transport = transport;
      _status = McpServerStatus.running;
      _lastError = null;
    } catch (error) {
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
