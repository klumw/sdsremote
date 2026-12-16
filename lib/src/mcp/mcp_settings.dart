import '../app/app_preferences.dart';

/// Persisted MCP server configuration.
class McpSettings {
  const McpSettings({
    this.enabled = false,
    this.port = defaultPort,
    this.bindAddress = loopbackAddress,
    this.lanAccess = false,
    this.rateLimitPerMinute = defaultRateLimitPerMinute,
  });

  static const int defaultPort = 47820;
  static const int defaultRateLimitPerMinute = 120;
  static const int minRateLimitPerMinute = 1;
  static const int maxRateLimitPerMinute = 10000;
  static const String loopbackAddress = '127.0.0.1';

  /// Whether the server starts automatically with the application.
  final bool enabled;

  /// TCP port for the Streamable HTTP endpoint.
  final int port;

  /// Explicit interface address the server binds to.
  final String bindAddress;

  /// Whether binding to a non-loopback interface is permitted.
  final bool lanAccess;

  /// Per-token request limit per minute.
  final int rateLimitPerMinute;

  /// Whether the server binds to a non-loopback interface address.
  bool get isLan => bindAddress != loopbackAddress;

  /// LAN access always uses TLS; loopback uses plain HTTP.
  bool get usesTls => isLan;

  McpSettings copyWith({
    bool? enabled,
    int? port,
    String? bindAddress,
    bool? lanAccess,
    int? rateLimitPerMinute,
  }) {
    return McpSettings(
      enabled: enabled ?? this.enabled,
      port: port ?? this.port,
      bindAddress: bindAddress ?? this.bindAddress,
      lanAccess: lanAccess ?? this.lanAccess,
      rateLimitPerMinute: rateLimitPerMinute ?? this.rateLimitPerMinute,
    );
  }

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'port': port,
    'bind_address': bindAddress,
    'lan_access': lanAccess,
    'rate_limit_per_minute': rateLimitPerMinute,
  };

  static const String _enabledKey = 'mcp_enabled';
  static const String _portKey = 'mcp_port';
  static const String _bindAddressKey = 'mcp_bind_address';
  static const String _lanAccessKey = 'mcp_lan_access';
  static const String _rateLimitKey = 'mcp_rate_limit_per_minute';

  static Future<McpSettings> load() async {
    final enabled = await AppPreferences.getBool(_enabledKey) ?? false;
    final port = await AppPreferences.getInt(_portKey) ?? defaultPort;
    final bindAddress =
        await AppPreferences.getString(_bindAddressKey) ?? loopbackAddress;
    final lanAccess = await AppPreferences.getBool(_lanAccessKey) ?? false;
    final rateLimitPerMinute =
        await AppPreferences.getInt(_rateLimitKey) ?? defaultRateLimitPerMinute;
    return McpSettings(
      enabled: enabled,
      port: port >= 1024 && port <= 65535 ? port : defaultPort,
      bindAddress: bindAddress,
      lanAccess: lanAccess,
      rateLimitPerMinute:
          rateLimitPerMinute >= minRateLimitPerMinute &&
              rateLimitPerMinute <= maxRateLimitPerMinute
          ? rateLimitPerMinute
          : defaultRateLimitPerMinute,
    );
  }

  Future<void> save() => AppPreferences.setAll({
    _enabledKey: enabled,
    _portKey: port,
    _bindAddressKey: bindAddress,
    _lanAccessKey: lanAccess,
    _rateLimitKey: rateLimitPerMinute,
  });
}
