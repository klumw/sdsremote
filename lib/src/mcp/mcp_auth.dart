import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';

import '../app/app_preferences.dart';
import 'mcp_errors.dart';

/// Permission granted to an MCP token.
enum McpScope {
  readOnly('read_only'),
  deviceControl('device_control'),
  acquisition('acquisition'),
  analysis('analysis');

  const McpScope(this.wireName);

  final String wireName;

  static McpScope? fromWireName(String name) {
    for (final scope in values) {
      if (scope.wireName == name) return scope;
    }
    return null;
  }
}

/// Stored token metadata and verifier. The plaintext token is not persisted.
class McpTokenRecord {
  const McpTokenRecord({
    required this.id,
    required this.label,
    required this.salt,
    required this.hash,
    required this.scopes,
    required this.createdAt,
  });

  final String id;
  final String label;
  final String salt;
  final String hash;
  final Set<McpScope> scopes;
  final DateTime createdAt;

  String get displayPrefix => 'sdsmcp_$id';

  Map<String, dynamic> toJson() => {
    'id': id,
    'label': label,
    'salt': salt,
    'hash': hash,
    'scopes': scopes.map((scope) => scope.wireName).toList(),
    'created_at': createdAt.toUtc().toIso8601String(),
  };

  static McpTokenRecord fromJson(Map<String, dynamic> json) {
    final scopes = <McpScope>{};
    final rawScopes = json['scopes'];
    if (rawScopes is List) {
      for (final raw in rawScopes) {
        if (raw is String) {
          final scope = McpScope.fromWireName(raw);
          if (scope != null) scopes.add(scope);
        }
      }
    }
    return McpTokenRecord(
      id: json['id'] as String,
      label: json['label'] as String? ?? '',
      salt: json['salt'] as String,
      hash: json['hash'] as String,
      scopes: scopes,
      createdAt:
          DateTime.tryParse(json['created_at'] as String? ?? '')?.toUtc() ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}

/// Result of creating a token: the record plus the one-time plaintext token.
class CreatedMcpToken {
  const CreatedMcpToken({required this.token, required this.record});

  final String token;
  final McpTokenRecord record;
}

/// Authenticated caller context derived from a valid bearer token.
class McpAuthContext {
  const McpAuthContext({required this.tokenId, required this.scopes});

  final String tokenId;
  final Set<McpScope> scopes;

  /// Any valid token may read device state; mutations require a specific
  /// scope. Tokens cannot be created without at least one scope.
  bool get canRead => scopes.isNotEmpty;

  bool has(McpScope scope) => scopes.contains(scope);

  void require(McpScope scope) {
    if (scope == McpScope.readOnly) {
      if (!canRead) {
        throw const McpException(
          McpErrorCode.permissionDenied,
          'The token has no permissions.',
        );
      }
      return;
    }
    if (!scopes.contains(scope)) {
      throw McpException(
        McpErrorCode.permissionDenied,
        'The token is missing the "${scope.wireName}" permission.',
      );
    }
  }
}

/// Application-issued MCP bearer tokens with scoped permissions.
///
/// Tokens use the form `sdsmcp_<16 hex id>_<43 char base64url secret>`.
/// Only a salted SHA-256 verifier is stored, so the preferences file alone
/// cannot be used to authenticate.
class McpTokenStore extends ChangeNotifier {
  McpTokenStore({
    Future<String?> Function()? readRaw,
    Future<void> Function(String value)? writeRaw,
  }) : _readRaw = readRaw ?? (() => AppPreferences.getString(storageKey)),
       _writeRaw =
           writeRaw ?? ((value) => AppPreferences.setString(storageKey, value));

  static const String storageKey = 'mcp_tokens';
  static const String tokenPrefix = 'sdsmcp_';
  static const int _idHexLength = 16;

  final Future<String?> Function() _readRaw;
  final Future<void> Function(String value) _writeRaw;
  final Random _random = Random.secure();
  final List<McpTokenRecord> _records = [];
  bool _loaded = false;

  List<McpTokenRecord> get records => List.unmodifiable(_records);

  Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final raw = await _readRaw();
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is! List) return;
      for (final item in decoded) {
        if (item is Map) {
          try {
            _records.add(McpTokenRecord.fromJson(item.cast<String, dynamic>()));
          } catch (_) {
            // Skip malformed entries instead of failing startup.
          }
        }
      }
      notifyListeners();
    } catch (_) {
      // A corrupt token list behaves like an empty list.
    }
  }

  Future<void> _persist() =>
      _writeRaw(jsonEncode(_records.map((record) => record.toJson()).toList()));

  Future<CreatedMcpToken> create({
    required String label,
    required Set<McpScope> scopes,
  }) async {
    if (scopes.isEmpty) {
      throw const McpException(
        McpErrorCode.invalidArgument,
        'Select at least one permission for the token.',
      );
    }
    final id = _randomHex(_idHexLength ~/ 2);
    final secretBytes = List<int>.generate(32, (_) => _random.nextInt(256));
    final secret = base64UrlEncode(secretBytes).replaceAll('=', '');
    final saltBytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final salt = base64UrlEncode(saltBytes);
    final record = McpTokenRecord(
      id: id,
      label: label.trim(),
      salt: salt,
      hash: _hash(salt: salt, secret: secret),
      scopes: Set.unmodifiable(scopes),
      createdAt: DateTime.now().toUtc(),
    );
    _records.add(record);
    await _persist();
    notifyListeners();
    return CreatedMcpToken(
      token: '$tokenPrefix${record.id}_$secret',
      record: record,
    );
  }

  Future<void> revoke(String id) async {
    final before = _records.length;
    _records.removeWhere((record) => record.id == id);
    if (_records.length == before) return;
    await _persist();
    notifyListeners();
  }

  /// Validates an `Authorization` header. Returns null when missing/invalid.
  McpAuthContext? authenticateHeader(String? header) {
    if (header == null) return null;
    final trimmed = header.trim();
    final match = RegExp(
      r'^Bearer\s+(.+)$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (match == null) return null;
    return authenticateToken(match.group(1)!.trim());
  }

  /// Validates a raw token string.
  McpAuthContext? authenticateToken(String token) {
    if (!token.startsWith(tokenPrefix)) return null;
    final rest = token.substring(tokenPrefix.length);
    if (rest.length <= _idHexLength + 1) return null;
    final id = rest.substring(0, _idHexLength);
    if (rest[_idHexLength] != '_') return null;
    final secret = rest.substring(_idHexLength + 1);
    if (secret.isEmpty) return null;
    final record = _records.where((entry) => entry.id == id).firstOrNull;
    if (record == null) return null;
    final expected = base64Url.decode(base64Url.normalize(record.hash));
    final actual = base64Url.decode(
      base64Url.normalize(_hash(salt: record.salt, secret: secret)),
    );
    if (!_constantTimeEquals(expected, actual)) return null;
    return McpAuthContext(tokenId: record.id, scopes: record.scopes);
  }

  String _hash({required String salt, required String secret}) {
    final bytes = <int>[...utf8.encode(salt), ...utf8.encode(secret)];
    return base64UrlEncode(sha256.convert(bytes).bytes);
  }

  String _randomHex(int byteCount) {
    final buffer = StringBuffer();
    for (var i = 0; i < byteCount; i++) {
      buffer.write(_random.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    var diff = a.length ^ b.length;
    final length = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
