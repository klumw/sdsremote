import '../app/app_preferences.dart';

/// Persisted MCP server configuration.
class McpSettings {
  const McpSettings({
    this.enabled = false,
    this.port = defaultPort,
    this.bindAddress = loopbackAddress,
    this.lanAccess = false,
  });

  static const int defaultPort = 47820;
  static const String loopbackAddress = '127.0.0.1';

  /// Whether the server starts automatically with the application.
  final bool enabled;

  /// TCP port for the Streamable HTTP endpoint.
  final int port;

  /// Explicit interface address the server binds to.
  final String bindAddress;

  /// Whether binding to a non-loopback interface is permitted.
  final bool lanAccess;

  McpSettings copyWith({
    bool? enabled,
    int? port,
    String? bindAddress,
    bool? lanAccess,
  }) {
    return McpSettings(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      bindAddress: bindAddress ?? this.bindAddress,
      lanAccess: lanAccess ?? this.lanAccess,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'port': port,
    'bind_address': bindAddress,
    'lan_access': lanAccess,
  };

  static const String _enabledKey = 'mcp_enabled';
  static const String _portKey = 'mcp_port';
  static const String _bindAddressKey = 'mcp_bind_address';
  static const String _lanAccessKey = 'mcp_lan_access';

  static Future<McpSettings> load() async {
    final enabled = await AppPreferences.getBool(_enabledKey) ?? false;
    final port = await AppPreferences.getInt(_portKey) ?? defaultPort;
    final bindAddress =
        await AppPreferences.getString(_bindAddressKey) ?? loopbackAddress;
    final lanAccess = await AppPreferences.getBool(_lanAccessKey) ?? false;
    return McpSettings(
      enabled: enabled,
      port: port >= 1024 && port <= 65535 ? port : defaultPort,
      bindAddress: bindAddress,
      lanAccess: lanAccess,
    );
  }

  Future<void> save() => AppPreferences.setAll({
    _enabledKey: enabled,
    _portKey: port,
    _bindAddressKey: bindAddress,
    _lanAccessKey: lanAccess,
  });
}
