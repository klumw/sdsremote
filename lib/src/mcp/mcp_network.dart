import 'dart:io';

/// One private network interface address offered for LAN access.
class McpLanInterface {
  const McpLanInterface({required this.name, required this.address});

  /// Operating-system interface name, for example `eth0`.
  final String name;

  /// Private IP address bound by the MCP server when selected.
  final String address;

  String get label => '$name · $address';
}

/// Address classification and interface discovery for the MCP server bind.
class McpNetworkAddresses {
  McpNetworkAddresses._();

  /// Returns true when [address] is loopback (`127.0.0.0/8` or `::1`).
  static bool isLoopback(String address) {
    final parsed = InternetAddress.tryParse(address.trim());
    return parsed?.isLoopback ?? false;
  }

  /// Returns true only for private unicast addresses that may be used for
  /// explicit LAN binding.
  ///
  /// Allowed: RFC 1918 IPv4 (`10/8`, `172.16/12`, `192.168/16`), IPv4
  /// link-local (`169.254/16`), IPv6 unique local (`fc00::/7`) and IPv6
  /// link-local (`fe80::/10`). Loopback, unspecified (`0.0.0.0`, `::`),
  /// multicast and public addresses are rejected.
  static bool isPrivate(String address) {
    final parsed = InternetAddress.tryParse(address.trim());
    if (parsed == null) return false;
    final bytes = parsed.rawAddress;
    if (parsed.type == InternetAddressType.IPv4) {
      if (bytes.length != 4) return false;
      final a = bytes[0];
      final b = bytes[1];
      if (a == 10) return true;
      if (a == 172 && b >= 16 && b <= 31) return true;
      if (a == 192 && b == 168) return true;
      if (a == 169 && b == 254) return true;
      return false;
    }
    if (parsed.type == InternetAddressType.IPv6) {
      if (bytes.length != 16) return false;
      // Unique local addresses fc00::/7.
      if ((bytes[0] & 0xFE) == 0xFC) return true;
      // Link-local addresses fe80::/10.
      if (bytes[0] == 0xFE && (bytes[1] & 0xC0) == 0x80) return true;
      return false;
    }
    return false;
  }

  /// Normalizes an IP literal or Host header value for comparisons.
  static String normalizeHost(String host) {
    var value = host.trim().toLowerCase();
    if (value.startsWith('[') && value.endsWith(']')) {
      value = value.substring(1, value.length - 1);
    }
    final zoneIndex = value.indexOf('%');
    if (zoneIndex >= 0) value = value.substring(0, zoneIndex);
    return value;
  }
}

/// Lists the private interface addresses available for explicit LAN binding.
///
/// Loopback interfaces, public addresses and duplicates are omitted. Pass
/// [listInterfaces] in tests to supply a deterministic list.
Future<List<McpLanInterface>> listPrivateLanInterfaces({
  Future<List<NetworkInterface>> Function()? listInterfaces,
}) async {
  List<NetworkInterface> interfaces;
  try {
    interfaces =
        await (listInterfaces ??
            () => NetworkInterface.list(
              type: InternetAddressType.any,
              includeLoopback: false,
            ))();
  } catch (_) {
    return const [];
  }
  final result = <McpLanInterface>[];
  final seen = <String>{};
  for (final interface in interfaces) {
    for (final address in interface.addresses) {
      final text = address.address;
      if (!McpNetworkAddresses.isPrivate(text)) continue;
      if (!seen.add(text)) continue;
      result.add(McpLanInterface(name: interface.name, address: text));
    }
  }
  result.sort((a, b) {
    final byName = a.name.compareTo(b.name);
    return byName != 0 ? byName : a.address.compareTo(b.address);
  });
  return result;
}
