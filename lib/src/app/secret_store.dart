import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../core/logger.dart';
import 'app_config.dart';
import 'app_paths.dart';
import 'app_preferences.dart';

/// Backend that holds a secret.
///
/// The [id] is stored in the `secret_refs` schema in `preferences.json` so a
/// later start knows where to look for the value.
enum SecretBackend {
  /// Secret Service entry reached through libsecret's `secret-tool` helper.
  linuxSecretService('linux_secret_service'),

  /// Windows Credential Manager entry, protected per user by DPAPI.
  windowsCredentialManager('windows_credential_manager'),

  /// AES-256-GCM file whose key is derived from a device identifier.
  aesFallback('aes_fallback');

  const SecretBackend(this.id);

  /// Identifier used in the `secret_refs` schema.
  final String id;

  /// Returns the backend for [id], or null when [id] is unknown.
  static SecretBackend? fromId(Object? id) {
    for (final backend in values) {
      if (backend.id == id) return backend;
    }
    return null;
  }
}

/// Stores application secrets outside `preferences.json`.
///
/// On Linux the value goes to the Secret Service through libsecret's
/// `secret-tool` helper. On Windows it goes to the Windows Credential Manager,
/// which protects the entry with DPAPI for the current user. When neither
/// store is available the value is written to an AES-256-GCM file whose key is
/// derived from a device identifier, so the file cannot be moved to another
/// computer. The fallback protects against accidental copying and backups; it
/// is not a defense against code that runs on this computer.
///
/// `preferences.json` stores only a reference in the `secret_refs` schema:
///
/// ```json
/// {
///   "secret_refs": {
///     "schema": 1,
///     "ai_api_token": {"backend": "aes_fallback"}
///   }
/// }
/// ```
///
/// Applications upgraded from a version that stored the token as plaintext
/// keep working: [initialize] migrates `ai_api_token` to the best available
/// backend and removes the plaintext value.
class SecretStore {
  SecretStore._();

  static const String _service = 'sdsremote';
  static const String _credentialPrefix = 'sdsremote/';
  static const String _label = 'SDS Remote AI API token';
  static const String _fallbackDirectoryName = 'secrets';
  static const String _fallbackFileSuffix = '.enc';

  static final AppLogger _logger = AppLogger(
    agentName: 'SecretStore',
    toolName: 'storage',
  );

  static Future<void>? _initialization;

  /// Selects a backend and migrates a legacy plaintext token on first use.
  ///
  /// Call this once during application startup. The migration is idempotent
  /// and safe to call from every isolate; the result is cached for the
  /// lifetime of the isolate.
  static Future<void> initialize() => _initialization ??= _migrateLegacyToken();

  /// Returns the AI API token from secure storage.
  ///
  /// This is a read-only path: it falls back to the legacy plaintext
  /// preference while a migration has not completed, so an upgrade never
  /// leaves the AI configuration empty without writing from a reader.
  static Future<String?> readToken() async {
    final value = await _readSecret(aiApiTokenSecretId);
    if (value != null && value.isNotEmpty) return value;
    final legacy = await AppPreferences.getString(
      aiApiTokenLegacyPreferenceKey,
    );
    if (legacy != null && legacy.isNotEmpty) return legacy;
    return null;
  }

  /// Stores [token] in the best available backend.
  ///
  /// An empty token clears the stored value and its reference. Returns false
  /// only when no backend could persist the value; callers can then keep the
  /// legacy plaintext preference so the token is not lost.
  static Future<bool> writeToken(String token) =>
      _writeSecret(aiApiTokenSecretId, token);

  /// Moves the plaintext `ai_api_token` value from `preferences.json` to the
  /// secure store.
  static Future<void> _migrateLegacyToken() async {
    try {
      final legacy = await AppPreferences.getString(
        aiApiTokenLegacyPreferenceKey,
      );
      if (legacy == null) return;
      if (legacy.isEmpty) {
        await AppPreferences.remove(aiApiTokenLegacyPreferenceKey);
        return;
      }
      final stored = await _writeSecret(aiApiTokenSecretId, legacy);
      if (!stored) {
        await _logger.warning(
          'Could not migrate the AI API token to secure storage; keeping the '
          'legacy plaintext value.',
        );
        return;
      }
      await _logger.log('Migrated the AI API token to secure storage.');
    } catch (error) {
      await _logger.error('AI API token migration failed: $error');
    }
  }

  /// Writes [value] and reports whether a backend persisted it.
  ///
  /// An empty value clears the secret and counts as a successful write.
  static Future<bool> _writeSecret(String id, String value) async {
    try {
      final trimmed = value.trim();
      if (trimmed.isEmpty) {
        await _deleteSecret(id);
        return true;
      }
      final backend = await _persistSecret(id, trimmed);
      if (backend == null) {
        await _logger.warning('No secure backend could store secret "$id".');
        return false;
      }
      await _writeReference(id, backend);
      await _deleteOtherBackends(id, keep: backend);
      if (id == aiApiTokenSecretId) {
        await AppPreferences.remove(aiApiTokenLegacyPreferenceKey);
      }
      return true;
    } catch (error) {
      await _logger.error('Storing secret "$id" failed: $error');
      return false;
    }
  }

  /// Tries the platform credential store first and the AES fallback second.
  static Future<SecretBackend?> _persistSecret(String id, String value) async {
    for (final backend in _keychainBackends()) {
      if (await _writeToBackend(backend, id, value)) return backend;
    }
    if (await _writeToBackend(SecretBackend.aesFallback, id, value)) {
      return SecretBackend.aesFallback;
    }
    return null;
  }

  /// Reads [id] from the referenced backend, then from the remaining backends.
  static Future<String?> _readSecret(String id) async {
    final preferred = await _preferredBackend(id);
    final backends = <SecretBackend>[
      ?preferred,
      ..._keychainBackends(),
      SecretBackend.aesFallback,
    ];
    for (final backend in backends) {
      if (!_supports(backend)) continue;
      final value = await _readFromBackend(backend, id);
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  /// Removes [id] from every backend and drops its reference.
  static Future<void> _deleteSecret(String id) async {
    for (final backend in SecretBackend.values) {
      await _deleteFromBackend(backend, id);
    }
    await _removeReference(id);
    if (id == aiApiTokenSecretId) {
      await AppPreferences.remove(aiApiTokenLegacyPreferenceKey);
    }
  }

  /// Removes stale copies from backends other than [keep].
  static Future<void> _deleteOtherBackends(
    String id, {
    required SecretBackend keep,
  }) async {
    for (final backend in SecretBackend.values) {
      if (backend == keep) continue;
      await _deleteFromBackend(backend, id);
    }
  }

  static List<SecretBackend> _keychainBackends() {
    if (Platform.isLinux) return const [SecretBackend.linuxSecretService];
    if (Platform.isWindows) {
      return const [SecretBackend.windowsCredentialManager];
    }
    return const [];
  }

  static bool _supports(SecretBackend backend) => switch (backend) {
    SecretBackend.linuxSecretService => Platform.isLinux,
    SecretBackend.windowsCredentialManager => Platform.isWindows,
    SecretBackend.aesFallback => true,
  };

  static Future<bool> _writeToBackend(
    SecretBackend backend,
    String id,
    String value,
  ) => switch (backend) {
    SecretBackend.linuxSecretService => _linuxSecretStore(id, value),
    SecretBackend.windowsCredentialManager => _windowsCredentialStore(
      id,
      value,
    ),
    SecretBackend.aesFallback => _writeFallback(id, value),
  };

  static Future<String?> _readFromBackend(SecretBackend backend, String id) =>
      switch (backend) {
        SecretBackend.linuxSecretService => _linuxSecretLookup(id),
        SecretBackend.windowsCredentialManager => _windowsCredentialRead(id),
        SecretBackend.aesFallback => _readFallback(id),
      };

  static Future<void> _deleteFromBackend(
    SecretBackend backend,
    String id,
  ) async {
    if (!_supports(backend)) return;
    switch (backend) {
      case SecretBackend.linuxSecretService:
        await _linuxSecretDelete(id);
      case SecretBackend.windowsCredentialManager:
        _windowsCredentialDelete(id);
      case SecretBackend.aesFallback:
        await _deleteFallback(id);
    }
  }

  // ---------------------------------------------------------------------------
  // Reference schema
  // ---------------------------------------------------------------------------

  static Future<SecretBackend?> _preferredBackend(String id) async {
    final references = await _loadReferences();
    final entry = references[id];
    if (entry is Map) return SecretBackend.fromId(entry['backend']);
    return null;
  }

  static Future<Map<String, dynamic>> _loadReferences() async {
    final raw = await AppPreferences.getValue(secretReferencesPreferenceKey);
    if (raw is Map) {
      return raw.map((key, value) => MapEntry(key.toString(), value));
    }
    return <String, dynamic>{};
  }

  static Future<void> _writeReference(String id, SecretBackend backend) async {
    final references = await _loadReferences();
    references['schema'] = secretReferencesSchemaVersion;
    references[id] = <String, dynamic>{'backend': backend.id};
    await AppPreferences.setValue(secretReferencesPreferenceKey, references);
  }

  static Future<void> _removeReference(String id) async {
    final references = await _loadReferences();
    if (!references.containsKey(id)) return;
    references.remove(id);
    if (references.keys.every((key) => key == 'schema')) {
      await AppPreferences.remove(secretReferencesPreferenceKey);
    } else {
      await AppPreferences.setValue(secretReferencesPreferenceKey, references);
    }
  }

  // ---------------------------------------------------------------------------
  // Linux Secret Service (libsecret command-line helper)
  // ---------------------------------------------------------------------------

  static Future<bool> _linuxSecretStore(String id, String value) async {
    if (!Platform.isLinux) return false;
    try {
      final process = await Process.start('secret-tool', [
        'store',
        '--label=$_label',
        'service',
        _service,
        'key',
        id,
      ]);
      final stdoutDone = process.stdout.drain<void>();
      final stderrDone = process.stderr.drain<void>();
      process.stdin.write(value);
      await process.stdin.close();
      final exitCode = await process.exitCode;
      await Future.wait([stdoutDone, stderrDone]);
      if (exitCode != 0) return false;
      return await _linuxSecretLookup(id) == value;
    } catch (_) {
      // secret-tool is not installed or no Secret Service is running.
      return false;
    }
  }

  static Future<String?> _linuxSecretLookup(String id) async {
    if (!Platform.isLinux) return null;
    try {
      final result = await Process.run('secret-tool', [
        'lookup',
        'service',
        _service,
        'key',
        id,
      ]);
      if (result.exitCode != 0) return null;
      final output = result.stdout as String;
      if (output.isEmpty) return null;
      return _stripTrailingNewline(output);
    } catch (_) {
      return null;
    }
  }

  static Future<void> _linuxSecretDelete(String id) async {
    if (!Platform.isLinux) return;
    try {
      await Process.run('secret-tool', [
        'clear',
        'service',
        _service,
        'key',
        id,
      ]);
    } catch (_) {
      // Nothing to delete when the helper is unavailable.
    }
  }

  static String _stripTrailingNewline(String value) {
    if (value.endsWith('\r\n')) return value.substring(0, value.length - 2);
    if (value.endsWith('\n')) return value.substring(0, value.length - 1);
    return value;
  }

  // ---------------------------------------------------------------------------
  // Windows Credential Manager (DPAPI-protected, per user)
  // ---------------------------------------------------------------------------

  static String _credentialTarget(String id) => '$_credentialPrefix$id';

  static Future<bool> _windowsCredentialStore(String id, String value) async {
    if (!Platform.isWindows) return false;
    try {
      final target = _credentialTarget(id).toNativeUtf16();
      final userName = (Platform.environment['USERNAME'] ?? _service)
          .toNativeUtf16();
      final comment = _label.toNativeUtf16();
      final bytes = utf8.encode(value);
      final blob = calloc<Uint8>(bytes.length);
      blob.asTypedList(bytes.length).setAll(0, bytes);
      final credential = calloc<CREDENTIAL>();
      credential.ref
        ..Flags = 0
        ..Type = CRED_TYPE_GENERIC
        ..TargetName = target
        ..Comment = comment
        ..CredentialBlobSize = bytes.length
        ..CredentialBlob = blob
        ..Persist = CRED_PERSIST_LOCAL_MACHINE
        ..AttributeCount = 0
        ..Attributes = nullptr
        ..TargetAlias = nullptr
        ..UserName = userName;
      try {
        final written = CredWrite(credential, 0);
        if (written == 0) return false;
      } finally {
        calloc.free(credential);
        calloc.free(blob);
        calloc.free(target);
        calloc.free(userName);
        calloc.free(comment);
      }
      return await _windowsCredentialRead(id) == value;
    } catch (error) {
      await _logger.warning('Windows Credential Manager write failed: $error');
      return false;
    }
  }

  static Future<String?> _windowsCredentialRead(String id) async {
    if (!Platform.isWindows) return null;
    try {
      final target = _credentialTarget(id).toNativeUtf16();
      final result = calloc<Pointer<CREDENTIAL>>();
      try {
        final read = CredRead(target, CRED_TYPE_GENERIC, 0, result);
        if (read == 0 || result.value == nullptr) return null;
        final credential = result.value;
        try {
          final size = credential.ref.CredentialBlobSize;
          if (size == 0) return null;
          return utf8.decode(credential.ref.CredentialBlob.asTypedList(size));
        } finally {
          CredFree(credential.cast());
        }
      } finally {
        calloc.free(result);
        calloc.free(target);
      }
    } catch (error) {
      await _logger.warning('Windows Credential Manager read failed: $error');
      return null;
    }
  }

  static void _windowsCredentialDelete(String id) {
    if (!Platform.isWindows) return;
    try {
      final target = _credentialTarget(id).toNativeUtf16();
      try {
        CredDelete(target, CRED_TYPE_GENERIC, 0);
      } finally {
        calloc.free(target);
      }
    } catch (_) {
      // Nothing to delete when the API is unavailable.
    }
  }

  // ---------------------------------------------------------------------------
  // AES fallback
  // ---------------------------------------------------------------------------

  static Future<File> _fallbackFile(
    String id, {
    bool createDirectory = false,
  }) async {
    final preferences = await AppPaths.getOrCreatePreferencesDir();
    final directory = Directory(
      '${preferences.path}${Platform.pathSeparator}$_fallbackDirectoryName',
    );
    if (createDirectory) {
      await directory.create(recursive: true);
    }
    return File(
      '${directory.path}${Platform.pathSeparator}$id$_fallbackFileSuffix',
    );
  }

  static Future<bool> _writeFallback(String id, String value) async {
    try {
      final file = await _fallbackFile(id, createDirectory: true);
      final cipher = AesFallbackCipher(deviceId: await _deviceId());
      await file.writeAsString(await cipher.encrypt(value), flush: true);
      await _restrictFilePermissions(file);
      return true;
    } catch (error) {
      await _logger.warning('AES fallback write failed: $error');
      return false;
    }
  }

  static Future<String?> _readFallback(String id) async {
    try {
      final file = await _fallbackFile(id);
      if (!await file.exists()) return null;
      final cipher = AesFallbackCipher(deviceId: await _deviceId());
      return await cipher.decrypt(await file.readAsString());
    } catch (error) {
      await _logger.warning('AES fallback read failed: $error');
      return null;
    }
  }

  static Future<void> _deleteFallback(String id) async {
    try {
      final file = await _fallbackFile(id);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Nothing to delete.
    }
  }

  static Future<void> _restrictFilePermissions(File file) async {
    if (!Platform.isLinux) return;
    try {
      await Process.run('chmod', ['600', file.path]);
    } catch (_) {
      // Best effort; the file lives in the user's application directory.
    }
  }

  /// Returns a stable identifier for this computer.
  ///
  /// Linux uses the systemd machine id; Windows uses the computer name
  /// because DPAPI already binds the Credential Manager entry to the user and
  /// the machine.
  static Future<String> _deviceId() async {
    if (Platform.isLinux) {
      for (final path in const [
        '/etc/machine-id',
        '/var/lib/dbus/machine-id',
      ]) {
        try {
          final file = File(path);
          if (!await file.exists()) continue;
          final value = (await file.readAsString()).trim();
          if (value.isNotEmpty) return value;
        } catch (_) {
          // Try the next source.
        }
      }
    }
    if (Platform.isWindows) {
      final computerName = Platform.environment['COMPUTERNAME']?.trim();
      if (computerName != null && computerName.isNotEmpty) return computerName;
    }
    try {
      final hostName = Platform.localHostname.trim();
      if (hostName.isNotEmpty) return hostName;
    } catch (_) {
      // Fall through to the generic identifier.
    }
    return 'unknown-device';
  }
}

/// AES-256-GCM cipher for the device-bound fallback file.
///
/// The key is derived from [deviceId] with SHA-256. This prevents the file from
/// being decrypted on another computer; it does not protect against code that
/// runs on this computer, because that code can derive the same key.
class AesFallbackCipher {
  AesFallbackCipher({required this.deviceId});

  final String deviceId;

  /// Version of the encrypted file payload.
  static const int schema = 1;

  /// Algorithm name recorded in the payload.
  static const String algorithmName = 'AES-256-GCM';

  static const String _keyDomain = 'sdsremote|secret-store|v1|';
  static const int _nonceLength = 12;

  Future<SecretKey> _derivedKey() async {
    final digest = await Sha256().hash(utf8.encode('$_keyDomain$deviceId'));
    return SecretKey(digest.bytes);
  }

  /// Encrypts [plaintext] and returns the JSON payload for the fallback file.
  Future<String> encrypt(String plaintext) async {
    final algorithm = AesGcm.with256bits(nonceLength: _nonceLength);
    final secretKey = await _derivedKey();
    final nonce = algorithm.newNonce();
    final box = await algorithm.encrypt(
      utf8.encode(plaintext),
      secretKey: secretKey,
      nonce: nonce,
    );
    return jsonEncode(<String, dynamic>{
      'schema': schema,
      'algorithm': algorithmName,
      'nonce': base64Encode(box.nonce),
      'ciphertext': base64Encode(box.cipherText),
      'mac': base64Encode(box.mac.bytes),
    });
  }

  /// Decrypts a payload produced by [encrypt], or returns null when the
  /// payload is malformed, tampered with, or bound to another device.
  Future<String?> decrypt(String payload) async {
    try {
      final decoded = jsonDecode(payload);
      if (decoded is! Map<String, dynamic> ||
          decoded['schema'] != schema ||
          decoded['algorithm'] != algorithmName) {
        return null;
      }
      final nonce = base64Decode(decoded['nonce'] as String);
      final cipherText = base64Decode(decoded['ciphertext'] as String);
      final mac = base64Decode(decoded['mac'] as String);
      final algorithm = AesGcm.with256bits(nonceLength: _nonceLength);
      final clearText = await algorithm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: Mac(mac)),
        secretKey: await _derivedKey(),
      );
      return utf8.decode(clearText);
    } catch (_) {
      return null;
    }
  }
}
