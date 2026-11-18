/// Line-oriented transport seam for signal generators.
///
/// Both the JDS6600 register protocol and the FY6900 command protocol use the
/// same transaction contract. This file deliberately imports neither Flutter
/// nor libserialport so unit tests can use a fake transport without loading
/// the native library.
library;

import 'models.dart';

/// Narrow transport interface.
abstract class Jds6600Transport {
  Future<void> open();

  Future<void> close();

  bool get isOpen;

  /// Sends one command and waits for [count] matching response lines.
  ///
  /// [accept] may discard stale lines (for example a late reply from a
  /// previous transaction) until a matching line arrives or the timeout
  /// expires. [writeTimeout] bounds the initial serial write; large uploads
  /// need more than the default 250 ms.
  Future<List<String>> transactMany(
    String command, {
    required int count,
    Duration timeout = const Duration(milliseconds: 1000),
    Duration writeTimeout = const Duration(milliseconds: 250),
    bool Function(String line)? accept,
  });

  /// Convenience wrapper for single-line transactions.
  Future<String> transact(
    String command, {
    Duration timeout = const Duration(milliseconds: 1000),
    Duration writeTimeout = const Duration(milliseconds: 250),
    bool Function(String line)? accept,
  }) async {
    final lines = await transactMany(
      command,
      count: 1,
      timeout: timeout,
      writeTimeout: writeTimeout,
      accept: accept,
    );
    return lines.single;
  }

  /// Writes raw bytes without expecting a line reply.
  ///
  /// Used by the FY6900 binary arbitrary-waveform upload. Transports that do
  /// not support raw transfer keep the default implementation.
  Future<void> writeRaw(
    List<int> bytes, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    throw const Jds6600ProtocolException(
      'Raw transfer is not supported by this transport',
    );
  }

  /// Reads raw bytes through [marker] inclusive.
  ///
  /// The FY6900 acknowledges a waveform upload with `HN`, which is not
  /// newline-terminated, so the line-oriented transaction API cannot see it.
  Future<List<int>> readRawUntil(
    List<int> marker, {
    Duration timeout = const Duration(seconds: 2),
  }) async {
    throw const Jds6600ProtocolException(
      'Raw transfer is not supported by this transport',
    );
  }

  /// Discards pending raw and line input.
  Future<void> purgeRawInput() async {}
}
