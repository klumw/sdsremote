import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart' as crypto;

import '../app/app_paths.dart';
import 'mcp_network.dart';

/// Self-signed TLS identity used for the LAN MCP endpoint.
///
/// The key is a P-256 ECDSA key generated in pure Dart. The certificate is
/// self-signed and carries the bind address as an IP subject alternative name.
class McpTlsIdentity {
  const McpTlsIdentity({
    required this.certificatePem,
    required this.privateKeyPem,
    required this.sans,
    required this.fingerprintSha256,
    required this.notBefore,
    required this.notAfter,
  });

  final String certificatePem;
  final String privateKeyPem;
  final List<String> sans;
  final String fingerprintSha256;
  final DateTime notBefore;
  final DateTime notAfter;

  /// Builds the [SecurityContext] expected by [HttpServer.bindSecure].
  SecurityContext createSecurityContext() {
    return SecurityContext()
      ..useCertificateChainBytes(utf8.encode(certificatePem))
      ..usePrivateKeyBytes(utf8.encode(privateKeyPem));
  }

  Map<String, dynamic> toJson() => {
    'certificate_pem': certificatePem,
    'private_key_pem': privateKeyPem,
    'sans': sans,
    'fingerprint_sha256': fingerprintSha256,
    'not_before': notBefore.toUtc().toIso8601String(),
    'not_after': notAfter.toUtc().toIso8601String(),
  };

  static McpTlsIdentity? tryFromJson(Map<String, dynamic> json) {
    try {
      final certificate = json['certificate_pem'];
      final privateKey = json['private_key_pem'];
      final sans = json['sans'];
      final fingerprint = json['fingerprint_sha256'];
      final notBefore = json['not_before'];
      final notAfter = json['not_after'];
      if (certificate is! String ||
          privateKey is! String ||
          sans is! List ||
          fingerprint is! String ||
          notBefore is! String ||
          notAfter is! String) {
        return null;
      }
      return McpTlsIdentity(
        certificatePem: certificate,
        privateKeyPem: privateKey,
        sans: sans.whereType<String>().toList(growable: false),
        fingerprintSha256: fingerprint,
        notBefore: DateTime.parse(notBefore).toUtc(),
        notAfter: DateTime.parse(notAfter).toUtc(),
      );
    } catch (_) {
      return null;
    }
  }

  /// Loads the persisted identity when it covers [bindAddress] and is still
  /// valid; otherwise generates and persists a new self-signed identity.
  static Future<McpTlsIdentity> loadOrCreate({
    required String bindAddress,
    Directory? directory,
  }) async {
    final normalized = McpNetworkAddresses.normalizeHost(bindAddress);
    final requiredSan = _sanFor(bindAddress);
    final dir =
        directory ??
        Directory(
          '${AppPaths.defaultSaveDirectory.path}${Platform.pathSeparator}mcp',
        );
    final file = File('${dir.path}${Platform.pathSeparator}tls_identity.json');

    try {
      if (await file.exists()) {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) {
          final existing = tryFromJson(Map<String, dynamic>.from(decoded));
          if (existing != null &&
              existing.sans.contains(requiredSan) &&
              existing.sans.contains('IP:$normalized') &&
              existing.notAfter.isAfter(
                DateTime.now().toUtc().add(const Duration(days: 1)),
              )) {
            return existing;
          }
        }
      }
    } catch (_) {
      // A corrupt or unreadable file is replaced by a fresh identity.
    }

    final sans = <String>{
      'DNS:localhost',
      'IP:127.0.0.1',
      'IP:$normalized',
      requiredSan,
    }.where((value) => value.isNotEmpty).toList(growable: false)..sort();
    final identity = _generateIdentity(sans);
    try {
      await dir.create(recursive: true);
      await file.writeAsString(jsonEncode(identity.toJson()));
    } catch (_) {
      // An unwritable data directory still allows the server to start with an
      // ephemeral certificate; clients can read the fingerprint in the UI.
    }
    return identity;
  }

  static String _sanFor(String address) {
    final parsed = InternetAddress.tryParse(address.trim());
    return parsed != null ? 'IP:${address.trim()}' : 'DNS:${address.trim()}';
  }
}

// ---------------------------------------------------------------------------
// Self-signed certificate generation (P-256 ECDSA, pure Dart)
// ---------------------------------------------------------------------------

final BigInt _p256p = BigInt.parse(
  'ffffffff00000001000000000000000000000000ffffffffffffffffffffffff',
  radix: 16,
);
final BigInt _p256n = BigInt.parse(
  'ffffffff00000000ffffffffffffffffbce6faada7179e84f3b9cac2fc632551',
  radix: 16,
);
final BigInt _p256Gx = BigInt.parse(
  '6b17d1f2e12c4247f8bce6e563a440f277037d812deb33a0f4a13945d898c296',
  radix: 16,
);
final BigInt _p256Gy = BigInt.parse(
  '4fe342e2fe1a7f9b8ee7eb4a7c0f9e162bce33576b315ececbb6406837bf51f5',
  radix: 16,
);

class _JacPoint {
  const _JacPoint(this.x, this.y, this.z);

  final BigInt x;
  final BigInt y;
  final BigInt z;
}

_JacPoint _infinityPoint() => _JacPoint(BigInt.zero, BigInt.zero, BigInt.zero);

_JacPoint _double(_JacPoint p) {
  if (p.z == BigInt.zero || p.y == BigInt.zero) return _infinityPoint();
  final pMod = _p256p;
  final y2 = (p.y * p.y) % pMod;
  final s = (BigInt.from(4) * p.x * y2) % pMod;
  final z2 = (p.z * p.z) % pMod;
  final xMinusZ2 = (p.x - z2) % pMod;
  final xPlusZ2 = (p.x + z2) % pMod;
  final m = (BigInt.from(3) * xMinusZ2 * xPlusZ2) % pMod;
  final x3 = (m * m - BigInt.from(2) * s) % pMod;
  final y4 = (y2 * y2) % pMod;
  final y3 = (m * (s - x3) - BigInt.from(8) * y4) % pMod;
  final z3 = (BigInt.from(2) * p.y * p.z) % pMod;
  return _JacPoint(x3, y3, z3);
}

_JacPoint _add(_JacPoint p, _JacPoint q) {
  if (p.z == BigInt.zero) return q;
  if (q.z == BigInt.zero) return p;
  final pMod = _p256p;
  final z1z1 = (p.z * p.z) % pMod;
  final z2z2 = (q.z * q.z) % pMod;
  final u1 = (p.x * z2z2) % pMod;
  final u2 = (q.x * z1z1) % pMod;
  final s1 = (p.y * q.z * z2z2) % pMod;
  final s2 = (q.y * p.z * z1z1) % pMod;
  if (u1 == u2) {
    if (s1 != s2) return _infinityPoint();
    return _double(p);
  }
  final h = (u2 - u1) % pMod;
  final r = (s2 - s1) % pMod;
  final h2 = (h * h) % pMod;
  final h3 = (h2 * h) % pMod;
  final u1h2 = (u1 * h2) % pMod;
  final x3 = (r * r - h3 - BigInt.from(2) * u1h2) % pMod;
  final y3 = (r * (u1h2 - x3) - s1 * h3) % pMod;
  final z3 = (p.z * q.z * h) % pMod;
  return _JacPoint(x3, y3, z3);
}

_JacPoint _scalarMul(BigInt k, _JacPoint point) {
  var result = _infinityPoint();
  var addend = point;
  var scalar = k % _p256n;
  while (scalar > BigInt.zero) {
    if (scalar.isOdd) result = _add(result, addend);
    addend = _double(addend);
    scalar = scalar >> 1;
  }
  return result;
}

({BigInt x, BigInt y}) _toAffine(_JacPoint point) {
  if (point.z == BigInt.zero) {
    throw StateError('Point at infinity cannot be converted to affine.');
  }
  final zInv = point.z.modInverse(_p256p);
  final zInv2 = (zInv * zInv) % _p256p;
  final zInv3 = (zInv2 * zInv) % _p256p;
  return (x: (point.x * zInv2) % _p256p, y: (point.y * zInv3) % _p256p);
}

final _JacPoint _generator = _JacPoint(_p256Gx, _p256Gy, BigInt.one);

BigInt _randomScalar(Random random) {
  while (true) {
    final bytes = List<int>.generate(32, (_) => random.nextInt(256));
    final value = BigInt.parse(
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
      radix: 16,
    );
    if (value > BigInt.zero && value < _p256n) return value;
  }
}

List<int> _bigIntBytes(BigInt value, int length) {
  final out = List<int>.filled(length, 0);
  var v = value;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (v & BigInt.from(0xff)).toInt();
    v = v >> 8;
  }
  if (v != BigInt.zero) {
    throw StateError('Value does not fit in $length bytes.');
  }
  return out;
}

/// Signs [message] with SHA-256 and ECDSA P-256. Returns a DER signature.
List<int> _sign(
  List<int> message, {
  required BigInt privateKey,
  required Random random,
}) {
  final digest = crypto.sha256.convert(message).bytes;
  final z = BigInt.parse(
    digest.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );
  while (true) {
    final k = _randomScalar(random);
    final rPoint = _toAffine(_scalarMul(k, _generator));
    final r = rPoint.x % _p256n;
    if (r == BigInt.zero) continue;
    final kInv = k.modInverse(_p256n);
    final s = (kInv * (z + r * privateKey)) % _p256n;
    if (s == BigInt.zero) continue;
    return _derSequence([_derBigInt(r), _derBigInt(s)]);
  }
}

McpTlsIdentity _generateIdentity(List<String> sans) {
  final random = Random.secure();
  final privateKey = _randomScalar(random);
  final publicPoint = _toAffine(_scalarMul(privateKey, _generator));
  final publicKeyBytes = [
    0x04,
    ..._bigIntBytes(publicPoint.x, 32),
    ..._bigIntBytes(publicPoint.y, 32),
  ];

  // id-ecPublicKey (1.2.840.10045.2.1), prime256v1 (1.2.840.10045.3.1.7),
  // ecdsa-with-SHA256 (1.2.840.10045.4.3.2).
  final ecPublicKeyOid = _derOid([0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01]);
  final prime256v1Oid = _derOid([
    0x2a,
    0x86,
    0x48,
    0xce,
    0x3d,
    0x03,
    0x01,
    0x07,
  ]);
  final ecdsaSha256Oid = _derOid([
    0x2a,
    0x86,
    0x48,
    0xce,
    0x3d,
    0x04,
    0x03,
    0x02,
  ]);
  final signatureAlgorithm = _derSequence([ecdsaSha256Oid]);
  final spki = _derSequence([
    _derSequence([ecPublicKeyOid, prime256v1Oid]),
    _derBitString(publicKeyBytes),
  ]);

  final commonNameOid = _derOid([0x55, 0x04, 0x03]);
  final name = _derSequence([
    _derSet([
      _derSequence([commonNameOid, _derUtf8String('sdsremote')]),
    ]),
  ]);

  final now = DateTime.now().toUtc();
  final notBefore = now.subtract(const Duration(days: 1));
  final notAfter = now.add(const Duration(days: 3650));
  final validity = _derSequence([_derTime(notBefore), _derTime(notAfter)]);

  final serialBytes = List<int>.generate(16, (_) => random.nextInt(256));
  serialBytes[0] &= 0x7f;
  if (serialBytes.every((b) => b == 0)) serialBytes[15] = 1;
  final serial = BigInt.parse(
    serialBytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join(),
    radix: 16,
  );

  final extensions = _derSequence([
    _derExtension(
      [0x55, 0x1d, 0x13], // basicConstraints
      critical: true,
      value: _derSequence([]),
    ),
    _derExtension(
      [0x55, 0x1d, 0x0f], // keyUsage: digitalSignature
      critical: true,
      value: _derBitStringWithUnusedBits(7, [0x80]),
    ),
    _derExtension(
      [0x55, 0x1d, 0x25], // extendedKeyUsage: serverAuth
      value: _derSequence([
        _derOid([0x2b, 0x06, 0x01, 0x05, 0x05, 0x07, 0x03, 0x01]),
      ]),
    ),
    _derExtension(
      [0x55, 0x1d, 0x11], // subjectAltName
      value: _derSequence([for (final san in sans) _derGeneralName(san)]),
    ),
  ]);

  final tbs = _derSequence([
    _der(0xa0, _derBigInt(BigInt.from(2))),
    _derBigInt(serial),
    signatureAlgorithm,
    name,
    validity,
    name,
    spki,
    _der(0xa3, extensions),
  ]);
  final signature = _sign(tbs, privateKey: privateKey, random: random);
  final certificate = _derSequence([
    tbs,
    signatureAlgorithm,
    _derBitString(signature),
  ]);

  final certificatePem =
      '-----BEGIN CERTIFICATE-----\n${base64.encode(certificate)}\n'
      '-----END CERTIFICATE-----\n';

  // PKCS#8 wrapping of SEC1 ECPrivateKey with the named curve and public key.
  final ecPrivateKey = _derSequence([
    _derBigInt(BigInt.one),
    _derOctetString(_bigIntBytes(privateKey, 32)),
    _der(0xa0, prime256v1Oid),
    _der(0xa1, _derBitString(publicKeyBytes)),
  ]);
  final pkcs8 = _derSequence([
    _derBigInt(BigInt.zero),
    _derSequence([ecPublicKeyOid, prime256v1Oid]),
    _derOctetString(ecPrivateKey),
  ]);
  final privateKeyPem =
      '-----BEGIN PRIVATE KEY-----\n${base64.encode(pkcs8)}\n'
      '-----END PRIVATE KEY-----\n';

  final fingerprint = crypto.sha256
      .convert(certificate)
      .bytes
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join(':');

  return McpTlsIdentity(
    certificatePem: certificatePem,
    privateKeyPem: privateKeyPem,
    sans: List.unmodifiable(sans),
    fingerprintSha256: fingerprint,
    notBefore: notBefore,
    notAfter: notAfter,
  );
}

List<int> _der(int tag, List<int> content) {
  final length = content.length;
  final out = <int>[tag];
  if (length < 0x80) {
    out.add(length);
  } else if (length < 0x100) {
    out.add(0x81);
    out.add(length);
  } else if (length < 0x10000) {
    out.add(0x82);
    out.add(length >> 8);
    out.add(length & 0xff);
  } else {
    out.add(0x83);
    out.add(length >> 16);
    out.add((length >> 8) & 0xff);
    out.add(length & 0xff);
  }
  out.addAll(content);
  return out;
}

List<int> _derSequence(List<List<int>> items) =>
    _der(0x30, items.expand((item) => item).toList());

List<int> _derSet(List<List<int>> items) =>
    _der(0x31, items.expand((item) => item).toList());

List<int> _derOid(List<int> bytes) => _der(0x06, bytes);

List<int> _derOctetString(List<int> bytes) => _der(0x04, bytes);

List<int> _derUtf8String(String value) => _der(0x0c, utf8.encode(value));

List<int> _derBigInt(BigInt value) {
  if (value.isNegative) {
    throw ArgumentError.value(value, 'value', 'must not be negative');
  }
  if (value == BigInt.zero) return _der(0x02, [0]);
  final bytes = <int>[];
  var v = value;
  while (v > BigInt.zero) {
    bytes.insert(0, (v & BigInt.from(0xff)).toInt());
    v = v >> 8;
  }
  if (bytes.first & 0x80 != 0) bytes.insert(0, 0);
  return _der(0x02, bytes);
}

List<int> _derBitString(List<int> bytes) => _der(0x03, [0, ...bytes]);

List<int> _derBitStringWithUnusedBits(int unusedBits, List<int> bytes) =>
    _der(0x03, [unusedBits, ...bytes]);

List<int> _derExtension(
  List<int> oid, {
  required List<int> value,
  bool critical = false,
}) => _derSequence([
  _derOid(oid),
  if (critical) _der(0x01, [0xff]),
  _derOctetString(value),
]);

List<int> _derGeneralName(String san) {
  if (san.startsWith('DNS:')) {
    return _der(0x82, ascii.encode(san.substring(4)));
  }
  if (san.startsWith('IP:')) {
    final raw = san.substring(3);
    final address = InternetAddress.tryParse(raw);
    if (address != null) return _der(0x87, address.rawAddress);
    return _der(0x82, ascii.encode(raw));
  }
  return _der(0x82, ascii.encode(san));
}

List<int> _derTime(DateTime value) {
  final utc = value.toUtc();
  String two(int number) => number.toString().padLeft(2, '0');
  if (utc.year >= 1950 && utc.year <= 2049) {
    final text =
        '${two(utc.year % 100)}${two(utc.month)}${two(utc.day)}'
        '${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
    return _der(0x17, ascii.encode(text));
  }
  final text =
      '${utc.year.toString().padLeft(4, '0')}${two(utc.month)}'
      '${two(utc.day)}${two(utc.hour)}${two(utc.minute)}'
      '${two(utc.second)}Z';
  return _der(0x18, ascii.encode(text));
}
