import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:usbtmc_dart/usbtmc_dart.dart';
import '../core/async_mutex.dart';
import '../core/logger.dart';
import 'scpi_parser.dart';
import 'scpi_traffic.dart';
import 'scpi_transaction_lock.dart';

/// Invoked when the shared USB connection has been invalidated because a
/// transfer failed fatally or the device disappeared.
typedef UsbConnectionLostCallback = void Function();

/// Reports the progress of a binary data-block read.
///
/// [receivedBytes] counts the IEEE 488.2 payload bytes read so far, without
/// the `#<n><len>` header. [totalBytes] is the payload length announced by
/// that header, or `null` while the header has not been parsed yet.
typedef ScpiReadProgressCallback =
    void Function(int receivedBytes, int? totalBytes);

/// Thrown when a binary read is cancelled by the caller.
///
/// The underlying transfer has been terminated before this exception is
/// raised, so the link is ready for the next SCPI command.
class ScpiTransferCancelled implements Exception {
  const ScpiTransferCancelled();

  @override
  String toString() => 'SCPI transfer cancelled';
}

/// XDR encoding/decoding helper.
/// All integers are big-endian 4-byte values.
/// Opaque data is length-prefixed and padded to 4-byte boundaries.
class XdrBuffer {
  final BytesBuilder? _builder;
  final Uint8List _bytes;
  int _offset = 0;

  /// Creates an XdrBuffer for encoding.
  XdrBuffer() : _builder = BytesBuilder(), _bytes = Uint8List(0);

  /// Creates an XdrBuffer for decoding from [bytes].
  XdrBuffer.fromBytes(Uint8List bytes) : _builder = null, _bytes = bytes;

  // ── Encoding ──────────────────────────────────────────────────────────────

  /// Encodes [value] as a 4-byte big-endian unsigned integer.
  void writeUint32(int value) {
    final buf = Uint8List(4);
    ByteData.view(buf.buffer).setUint32(0, value, Endian.big);
    _builder!.add(buf);
  }

  /// Encodes [value] as a 4-byte big-endian signed integer.
  void writeInt32(int value) {
    final buf = Uint8List(4);
    ByteData.view(buf.buffer).setInt32(0, value, Endian.big);
    _builder!.add(buf);
  }

  /// Encodes [value] as uint32 0 (false) or 1 (true).
  void writeBool(bool value) {
    writeUint32(value ? 1 : 0);
  }

  /// Encodes [bytes] as XDR opaque: 4-byte length prefix, then the bytes,
  /// then zero-padding to the next 4-byte boundary.
  void writeOpaque(Uint8List bytes) {
    writeUint32(bytes.length);
    _builder!.add(bytes);
    final pad = (4 - bytes.length % 4) % 4;
    if (pad > 0) {
      _builder.add(Uint8List(pad));
    }
  }

  /// UTF-8 encodes [s] then calls [writeOpaque].
  void writeString(String s) {
    writeOpaque(Uint8List.fromList(utf8.encode(s)));
  }

  /// Returns the accumulated encoded bytes.
  Uint8List toBytes() => _builder!.toBytes();

  // ── Decoding ──────────────────────────────────────────────────────────────

  /// Returns true if there are unread bytes remaining.
  bool get hasMore => _offset < _bytes.length;

  /// Reads a 4-byte big-endian unsigned integer.
  int readUint32() {
    _checkRemaining(4);
    final bd = ByteData.view(_bytes.buffer, _bytes.offsetInBytes + _offset, 4);
    _offset += 4;
    return bd.getUint32(0, Endian.big);
  }

  /// Reads a 4-byte big-endian signed integer.
  int readInt32() {
    _checkRemaining(4);
    final bd = ByteData.view(_bytes.buffer, _bytes.offsetInBytes + _offset, 4);
    _offset += 4;
    return bd.getInt32(0, Endian.big);
  }

  /// Reads a uint32 and returns false for 0, true for non-zero.
  bool readBool() => readUint32() != 0;

  /// Reads a length-prefixed opaque byte array (with padding consumed).
  Uint8List readOpaque() {
    final len = readUint32();
    _checkRemaining(len);
    final data = Uint8List.fromList(_bytes.sublist(_offset, _offset + len));
    _offset += len;
    final pad = (4 - len % 4) % 4;
    _checkRemaining(pad);
    _offset += pad;
    return data;
  }

  /// Reads an XDR opaque string and decodes it as UTF-8.
  String readString() => utf8.decode(readOpaque());

  void _checkRemaining(int needed) {
    if (_offset + needed > _bytes.length) {
      throw StateError(
        'XDR decode error: expected $needed bytes at offset $_offset, '
        'but only ${_bytes.length - _offset} remaining',
      );
    }
  }
}

/// ONC-RPC client over TCP with Record Marking framing (RFC 1057).
///
/// Record Marking send: prepend a 4-byte big-endian header where
/// bit 31 = 1 (last fragment) and bits 30–0 = payload length.
///
/// Record Marking receive: read 4-byte header, extract length from bits 30–0,
/// read that many bytes. Repeat if bit 31 is 0 (more fragments).
/// Concatenate all fragments.
class RpcClient {
  final Socket _socket;

  /// Serialises RPC calls on one socket: `Socket.flush()` binds the IOSink,
  /// so overlapping writes throw `Bad state: StreamSink is bound to a stream`.
  final AsyncMutex _callLock = AsyncMutex();

  // Buffer for incoming bytes from the socket stream.
  final List<int> _buffer = [];
  late final StreamIterator<Uint8List> _streamIter;

  RpcClient(Socket socket) : _socket = socket {
    _streamIter = StreamIterator<Uint8List>(_socket);
  }

  /// Closes the underlying socket.
  ///
  /// Uses [Socket.destroy] (abortive close / RST) instead of [Socket.close]
  /// (graceful close / FIN) to avoid blocking on Windows when the remote end
  /// does not respond promptly. See also:
  /// https://api.dart.dev/stable/dart-io/Socket-class.html
  Future<void> close() async {
    await _streamIter.cancel();
    _socket.destroy();
  }

  /// Sends [payload] with a Record Marking header.
  Future<void> _send(Uint8List payload) async {
    // Bit 31 = 1 (last fragment), bits 30–0 = length.
    final headerValue = 0x80000000 | payload.length;
    final header = Uint8List(4);
    ByteData.view(header.buffer).setUint32(0, headerValue, Endian.big);
    _socket.add(header);
    _socket.add(payload);
    await _socket.flush();
  }

  /// Reads exactly [n] bytes from the socket stream, buffering as needed.
  Future<Uint8List> _readExact(int n) async {
    try {
      while (_buffer.length < n) {
        if (!await _streamIter.moveNext()) {
          throw StateError(
            'Socket closed unexpectedly by the instrument while waiting for $n bytes. '
            'This often happens if the instrument is busy or the connection was reset.',
          );
        }
        _buffer.addAll(_streamIter.current);
      }
      final result = Uint8List.fromList(_buffer.sublist(0, n));
      _buffer.removeRange(0, n);
      return result;
    } on SocketException catch (e) {
      throw StateError(
        'Network error while reading from socket: ${e.message} (OS Error: ${e.osError})',
      );
    }
  }

  /// Reads a complete Record Marking message, concatenating all fragments.
  Future<Uint8List> _receive() async {
    final fragments = <int>[];
    while (true) {
      final headerBytes = await _readExact(4);
      final headerValue = ByteData.view(
        headerBytes.buffer,
      ).getUint32(0, Endian.big);
      final isLastFragment = (headerValue & 0x80000000) != 0;
      final length = headerValue & 0x7FFFFFFF;
      final fragment = await _readExact(length);
      fragments.addAll(fragment);
      if (isLastFragment) break;
    }
    return Uint8List.fromList(fragments);
  }

  /// Sends an RPC CALL and returns the reply payload as an [XdrBuffer].
  ///
  /// Encodes the RPC CALL message, sends it with Record Marking framing,
  /// receives the reply, validates xid/MSG_ACCEPTED/SUCCESS, and returns
  /// the remaining bytes as an [XdrBuffer] for the caller to decode.
  ///
  /// Throws a [StateError] on xid mismatch, MSG_DENIED, or non-SUCCESS reply.
  Future<XdrBuffer> call({
    required int program,
    required int version,
    required int procedure,
    required Uint8List params,
    required int xid,
  }) {
    return _callLock.protect(
      () => _call(
        program: program,
        version: version,
        procedure: procedure,
        params: params,
        xid: xid,
      ),
    );
  }

  Future<XdrBuffer> _call({
    required int program,
    required int version,
    required int procedure,
    required Uint8List params,
    required int xid,
  }) async {
    // Build RPC CALL message.
    final req = XdrBuffer();
    req.writeUint32(xid); // xid
    req.writeUint32(0); // msg_type = CALL(0)
    req.writeUint32(2); // rpcvers = 2
    req.writeUint32(program); // prog
    req.writeUint32(version); // vers
    req.writeUint32(procedure); // proc
    req.writeUint32(0); // credentials flavor = AUTH_NULL(0)
    req.writeUint32(0); // credentials body length = 0
    req.writeUint32(0); // verifier flavor = AUTH_NULL(0)
    req.writeUint32(0); // verifier body length = 0
    _builder(req, params);

    await _send(req.toBytes());

    // Receive and parse RPC REPLY.
    final replyBytes = await _receive();
    final reply = XdrBuffer.fromBytes(replyBytes);

    final replyXid = reply.readUint32();
    if (replyXid != xid) {
      throw StateError('RPC xid mismatch: expected $xid, got $replyXid');
    }

    final msgType = reply.readUint32(); // 1 = REPLY
    if (msgType != 1) {
      throw StateError('RPC reply has unexpected msg_type: $msgType');
    }

    final replyStat = reply.readUint32(); // 0 = MSG_ACCEPTED, 1 = MSG_DENIED
    if (replyStat != 0) {
      throw StateError('RPC call was denied (reply_stat=$replyStat)');
    }

    // Consume verifier (flavor + length).
    reply.readUint32(); // verifier flavor
    reply.readUint32(); // verifier body length

    final acceptStat = reply.readUint32(); // 0 = SUCCESS
    if (acceptStat != 0) {
      throw StateError('RPC call failed with accept_stat=$acceptStat');
    }

    // Return remaining bytes as XdrBuffer for the caller to decode.
    final remaining = Uint8List.fromList(replyBytes.sublist(reply._offset));
    return XdrBuffer.fromBytes(remaining);
  }

  /// Appends raw [bytes] to [buf] without any length prefix.
  static void _builder(XdrBuffer buf, Uint8List bytes) {
    buf._builder!.add(bytes);
  }
}

/// Maps VXI-11 error codes to human-readable descriptions.
/// Exposed for testing.
class Vxi11ErrorMessages {
  static String forCode(int code) {
    switch (code) {
      case 0:
        return 'No error';
      case 4:
        return 'Invalid link identifier';
      case 11:
        return 'Device locked by another link';
      case 15:
        return 'I/O timeout';
      case 17:
        return 'I/O error';
      case 23:
        return 'Abort';
      default:
        return 'Unknown error $code';
    }
  }
}

/// Parses Windows PnP device IDs for a supported Siglent USB oscilloscope.
///
/// Handles device-level IDs (`USB\VID_F4EC&PID_EE38\serial`) as well as
/// composite/interface IDs (`...&MI_00\...`). The serial number is not needed
/// by the USBTMC library, which opens the device by VID and PID, so the
/// returned VISA address omits it.
String? parseWindowsSiglentUsbAddress(String output) {
  final regex = RegExp(
    r'VID_([0-9A-Fa-f]{4})&PID_([0-9A-Fa-f]{4})',
    caseSensitive: false,
  );
  const knownVids = {'f4ec', 'f4ed'};
  for (final match in regex.allMatches(output)) {
    final vid = match.group(1)!.toLowerCase();
    if (knownVids.contains(vid)) {
      final pid = match.group(2)!.toLowerCase();
      return 'USB0::0x$vid::0x$pid::INSTR';
    }
  }
  return null;
}

/// High-level VXI-11 instrument client.
///
/// Usage:
/// ```dart
/// final instr = Vxi11Instrument('192.168.1.100');
/// instr.open();
/// instr.writeString('*IDN?');
/// print(instr.readString());
/// instr.close();
/// ```
class Vxi11Instrument {
  static bool isUsbMode = false;

  /// Called after [invalidateUsbConnection] has closed the shared USB
  /// connection. The UI uses this to drop its cached instrument and mark the
  /// device offline, so a replug can reconnect without an app restart.
  static UsbConnectionLostCallback? onUsbConnectionLost;

  /// Tracks an in-flight invalidation so concurrent opens wait for the old
  /// handle to be closed instead of racing with it.
  static Future<void>? _usbInvalidationInFlight;

  /// Shared USB connection — only ONE UsbtmcContext/Device is opened per
  /// process. All Vxi11Instrument instances in USB mode share this connection,
  /// preventing LIBUSB_ERROR_BUSY from concurrent open attempts.
  static UsbtmcContext? _sharedUsbContext;
  static UsbtmcDevice? _sharedUsbDevice;
  static int _usbRefCount = 0;

  /// Whether a shared USB device or context is currently held.
  static bool get hasSharedUsbConnection =>
      _sharedUsbDevice != null || _sharedUsbContext != null;

  /// Whether [error] means the USB connection can no longer be used.
  ///
  /// IO_ERROR, NO_DEVICE, and PIPE leave the libusb handle dead; TIMEOUT and
  /// other errors are treated as transient.
  static bool isFatalUsbError(Object error) =>
      error is UsbTransferException && error.isConnectionLost;

  /// Closes and forgets the shared USB connection after a fatal transfer
  /// error or when the device has disappeared.
  ///
  /// Safe to call repeatedly and when no connection is open. The
  /// [onUsbConnectionLost] callback is invoked once per call so the UI can
  /// drop its cached instrument and reconnect after a replug.
  static Future<void> invalidateUsbConnection() {
    return _usbInvalidationInFlight ??= _invalidateUsbConnection().whenComplete(
      () {
        _usbInvalidationInFlight = null;
      },
    );
  }

  static Future<void> _invalidateUsbConnection() async {
    final device = _sharedUsbDevice;
    final context = _sharedUsbContext;
    _sharedUsbDevice = null;
    _sharedUsbContext = null;
    _usbRefCount = 0;

    if (device != null) {
      try {
        await device.close();
      } catch (_) {}
    }
    if (context != null) {
      try {
        await context.close();
      } catch (_) {}
    }

    AppLogger().warning(
      'USB: shared connection invalidated '
      '(device=${device != null}, context=${context != null})',
    );
    try {
      onUsbConnectionLost?.call();
    } catch (e) {
      // Never let a UI callback failure mask the original transfer error.
      AppLogger().error('USB: connection-lost callback failed: $e');
    }
  }

  /// Per-instance flag: true if this instance contributed to the shared
  /// USB connection (incremented refcount in open).
  bool _ownsUsbShare = false;

  final String _host;
  final String _deviceName;
  final String _sourceLabel;
  int _timeoutMs = 10000;
  RpcClient? _rpc;
  int? _linkId;

  /// TCP port of the VXI-11 core channel, learned from the portmapper.
  int? _servicePort;

  /// Port of the VXI-11 async channel that carries `device_abort`, returned
  /// by `create_link`. Zero means the instrument does not offer a separate
  /// abort channel.
  int? _abortPort;
  String _lastError = '';
  int _xidCounter = 1;

  /// Serialises complete SCPI transactions with every other instrument that
  /// drives the same oscilloscope (see [ScpiTransactionLock]).
  AsyncMutex get _opLock =>
      ScpiTransactionLock.forConnection(usb: isUsbMode, host: _host);

  Vxi11Instrument(String host, {String name = 'inst0', String sourceLabel = ''})
    : _host = host,
      _deviceName = name,
      _sourceLabel = sourceLabel;

  /// The host address this instrument connects to.
  String get host => _host;

  /// The device name used when creating the VXI-11 link.
  String get deviceName => _deviceName;

  /// Returns the most recent error message.
  String lastError() => _lastError;

  /// Analog channel count reported by `CHS?`, cached per instance.
  int? _channelCount;

  /// In-flight `CHS?` query, shared by concurrent callers.
  Future<int?>? _channelCountInFlight;

  /// Number of analog channels of the connected instrument.
  ///
  /// The count decides the `SANU?` query form: two-channel firmware
  /// (SDS1202X-E) answers `SANU? C1` only, four-channel firmware answers the
  /// parameter-free query and rejects a channel argument. Queried once per
  /// instance; returns null when the instrument does not report a usable
  /// count.
  Future<int?> queryChannelCount() {
    final cached = _channelCount;
    if (cached != null) return Future<int?>.value(cached);
    return _channelCountInFlight ??= _queryChannelCount().whenComplete(() {
      _channelCountInFlight = null;
    });
  }

  Future<int?> _queryChannelCount() async {
    try {
      final count = ScpiParser.parseChannelCount(await queryString('CHS?'));
      if (count != null) _channelCount = count;
      return count;
    } catch (e) {
      AppLogger().warning('CHS? query failed: $e');
      return null;
    }
  }

  /// Runs a USB operation and invalidates the shared connection when the
  /// failure means the device is gone or the pipe is broken.
  ///
  /// The original error is always rethrown so callers can report it. The
  /// invalidation itself is awaited, which guarantees that no later open()
  /// can reuse the dead handle.
  Future<T> _runUsb<T>(Future<T> Function() operation) async {
    try {
      return await operation();
    } catch (e) {
      if (isFatalUsbError(e)) {
        _lastError = e.toString();
        await invalidateUsbConnection();
      }
      rethrow;
    }
  }

  /// Opens the shared USB connection; called by [open] under [_opLock].
  Future<int> _openUsb(String src) async {
    AppLogger().log('USB: ${src}Opening connection via USBTMC...');

    // A fatal transfer error may still be tearing down the old handle.
    // Wait for that to finish so we never claim or write on a handle that
    // is being closed.
    final pendingInvalidation = _usbInvalidationInFlight;
    if (pendingInvalidation != null) {
      await pendingInvalidation;
    }

    // Use a shared singleton USB connection: only one UsbtmcContext/Device
    // per process.  Subsequent open() calls reuse the existing connection,
    // preventing LIBUSB_ERROR_BUSY from concurrent open attempts.
    if (_sharedUsbDevice != null) {
      _usbRefCount++;
      _ownsUsbShare = true;
      AppLogger().log(
        'USB: Reusing shared USB connection (refcount=$_usbRefCount)',
      );
      return 0;
    }

    UsbtmcContext? context;
    try {
      final visaAddress = await detectLiveVisaAddress();
      if (visaAddress == null) {
        throw StateError(
          'No active USBTMC device detected. Please check physical connection.',
        );
      }
      AppLogger().log('USB: Auto-detected device: $visaAddress');

      context = UsbtmcContext();
      await context.init();
      _sharedUsbContext = context;

      final device = await context.newDevice(visaAddress);
      _sharedUsbDevice = device;
      _usbRefCount = 1;
      _ownsUsbShare = true;
      return 0;
    } catch (e) {
      AppLogger().error('USB: Failed to connect via USBTMC: $e');
      // Tear down only what THIS attempt built up.
      //
      // The previous version closed whatever context happened to be in
      // _sharedUsbContext — which, when two opens raced, was the *other*
      // caller's live connection. Closing it called libusb_exit() on a
      // context that still had a claimed device handle, leaving the app
      // waiting on a connection that would never produce a result.
      if (context != null) {
        if (identical(_sharedUsbContext, context)) _sharedUsbContext = null;
        try {
          await context.close();
        } catch (_) {}
      }
      rethrow;
    }
  }

  /// Opens the USB or VXI-11 connection and creates a VXI-11 link.
  Future<int> open({double timeoutSeconds = 10.0}) async {
    _timeoutMs = (timeoutSeconds * 1000).round();
    final src = _sourceLabel.isNotEmpty ? '[$_sourceLabel] ' : '';

    if (isUsbMode) {
      // Serialise the open with every other transaction on the shared USB
      // device: two concurrent opens would both see no shared device and
      // race on claiming the interface (LIBUSB_ERROR_BUSY).
      return _opLock.protect(() => _openUsb(src));
    }

    AppLogger().log('VXI-11: ${src}Opening connection to $_host');

    // Step 1: Connect to portmapper on port 111.
    Socket pmSocket;
    try {
      pmSocket = await Socket.connect(
        _host,
        111,
        timeout: Duration(milliseconds: _timeoutMs),
      );
    } catch (e) {
      AppLogger().log(
        'VXI-11: Failed to connect to portmapper (port 111) on $_host: $e',
      );
      rethrow;
    }
    final pmRpc = RpcClient(pmSocket);

    // Step 2: Encode GETPORT params: prog=0x0607af, vers=1, prot=6 (TCP), port=0.
    final getportParams = XdrBuffer();
    getportParams.writeUint32(0x0607af); // prog
    getportParams.writeUint32(1); // vers
    getportParams.writeUint32(6); // prot = TCP
    getportParams.writeUint32(0); // port = 0

    // Step 3: Call GETPORT (procedure 3) on portmapper program 100000, version 2.
    XdrBuffer reply;
    try {
      reply = await pmRpc.call(
        program: 100000,
        version: 2,
        procedure: 3,
        params: getportParams.toBytes(),
        xid: _xidCounter++,
      );
    } catch (e) {
      AppLogger().error('VXI-11: GETPORT RPC call failed: $e');
      await pmRpc.close();
      rethrow;
    }

    // Step 4: Decode port from reply.
    final port = reply.readUint32();
    AppLogger().log('VXI-11: Portmapper returned VXI-11 port: $port');

    // Step 5: Close portmapper socket.
    await pmRpc.close();

    // Step 6: Throw if port is 0 (service not available).
    if (port == 0) {
      AppLogger().log(
        'VXI-11: Service not available on $_host (port 0 returned)',
      );
      throw StateError('VXI-11 service not available on $_host');
    }

    // Step 7: Connect TCP socket to host:port (VXI-11 service).
    Socket vxiSocket;
    try {
      vxiSocket = await Socket.connect(
        _host,
        port,
        timeout: Duration(milliseconds: _timeoutMs),
      );
    } catch (e) {
      AppLogger().log(
        'VXI-11: Failed to connect to VXI-11 service on $_host:$port: $e',
      );
      rethrow;
    }
    _rpc = RpcClient(vxiSocket);

    // Step 8: Encode CREATE_LINK params:
    //   client_id(i32) | lock_device(bool=false) | lock_timeout_ms(u32=0) | device_name(string)
    final createLinkParams = XdrBuffer();
    createLinkParams.writeInt32(0); // client_id = 0
    createLinkParams.writeBool(false); // lock_device = false
    createLinkParams.writeUint32(0); // lock_timeout_ms = 0
    createLinkParams.writeString(_deviceName); // device_name

    // Step 9: Call CREATE_LINK (procedure 10) on program 0x0607af, version 1.
    final createLinkReply = await _rpc!.call(
      program: 0x0607af,
      version: 1,
      procedure: 10,
      params: createLinkParams.toBytes(),
      xid: _xidCounter++,
    );

    // Step 10: Decode CREATE_LINK result:
    //   error(i32) | link_id(i32) | abort_port(u32) | max_recv_size(u32)
    final error = createLinkReply.readInt32();
    final linkId = createLinkReply.readInt32();
    final abortPort = createLinkReply.readUint32();
    createLinkReply.readUint32(); // max_recv_size (unused)

    // Step 11: Throw if error != 0.
    if (error != 0) {
      _lastError = 'VXI-11 error $error: ${_vxi11ErrorMessage(error)}';
      throw StateError(_lastError);
    }

    // Step 12: Store link_id and the ports used by the abort path.
    _linkId = linkId;
    _servicePort = port;
    _abortPort = abortPort == 0 ? null : abortPort;

    return 0;
  }

  /// Maps a VXI-11 error code to a human-readable description.
  String _vxi11ErrorMessage(int code) => Vxi11ErrorMessages.forCode(code);

  /// Sends a SCPI/VXI-11 command string to the instrument.
  Future<void> writeString(String cmd, {Duration? timeout}) =>
      _opLock.protect(() => _writeString(cmd, timeout: timeout));

  /// Writes a waveform transfer setup (`WFSU`) and discards the firmware's
  /// spurious `-108 "Parameter not allowed"`.
  ///
  /// The SDS1104X-E applies the command and confirms it via `WFSU?`, but every
  /// `WFSU` write queues -108 regardless of the parameters (verified for
  /// SP/NP/FP variants and in every acquisition mode). Left in the queue,
  /// those entries eventually overflow it (-350 "Queue overflow") and surface
  /// in dialogs that drain the error queue. Other errors are logged instead of
  /// being silently discarded.
  Future<void> writeWaveformTransferSetup(String cmd) async {
    await writeString(cmd);
    for (var attempt = 0; attempt < 4; attempt++) {
      String raw;
      try {
        raw = (await queryString('SYST:ERR?')).trim();
      } catch (_) {
        return;
      }
      if (raw.startsWith('0,') || raw.toLowerCase().contains('no error')) {
        return;
      }
      if (!raw.startsWith('-108')) {
        AppLogger().warning('VXI-11: waveform transfer setup reported $raw');
      }
    }
  }

  Future<void> _writeString(String cmd, {Duration? timeout}) async {
    final stopwatch = Stopwatch()..start();
    try {
      await _writeStringInner(cmd, timeout: timeout);
      ScpiTrafficRecorder.instance.recordSent(cmd, duration: stopwatch.elapsed);
    } catch (error) {
      ScpiTrafficRecorder.instance.recordError('$cmd failed: $error');
      rethrow;
    }
  }

  Future<void> _writeStringInner(String cmd, {Duration? timeout}) async {
    if (isUsbMode) {
      if (_sharedUsbDevice == null) {
        _lastError = 'USB connection not open';
        throw StateError(_lastError);
      }
      await _runUsb(
        () => _sharedUsbDevice!.command(
          cmd,
          timeout: timeout ?? Duration(milliseconds: _timeoutMs),
        ),
      );
      return;
    }

    if (_linkId == null) {
      _lastError = 'Connection not open';
      throw StateError(_lastError);
    }

    final cmdBytes = Uint8List.fromList(utf8.encode(cmd));

    // Encode DEVICE_WRITE params:
    // link_id(i32) | timeout_ms(u32) | lock_timeout_ms(u32=0) | flags(i32=8) | data(opaque)
    final params = XdrBuffer();
    params.writeInt32(_linkId!); // link_id
    params.writeUint32(timeout?.inMilliseconds ?? _timeoutMs); // timeout_ms
    params.writeUint32(0); // lock_timeout_ms = 0
    params.writeInt32(8); // flags = 8 (OP_FLAG_END)
    params.writeOpaque(cmdBytes); // data

    // Call DEVICE_WRITE (procedure 11) on program 0x0607af, version 1.
    final reply = await _rpc!.call(
      program: 0x0607af,
      version: 1,
      procedure: 11,
      params: params.toBytes(),
      xid: _xidCounter++,
    );

    // Decode result: error(i32) | size(u32)
    final error = reply.readInt32();
    final size = reply.readUint32();

    if (error != 0) {
      _lastError = 'VXI-11 error $error: ${_vxi11ErrorMessage(error)}';
      throw StateError(_lastError);
    }

    if (size != cmdBytes.length) {
      _lastError =
          'DEVICE_WRITE size mismatch: expected ${cmdBytes.length}, got $size';
      throw StateError(_lastError);
    }
  }

  /// Sends profile data (e.g. XML configuration) to the instrument.
  ///
  /// In USB mode the upload path depends on the platform. On Linux the
  /// payload is split into 64-byte Bulk-OUT transfers via
  /// [UsbtmcDevice.profileWriteChunked], because the device locks up on
  /// anything larger. On Windows it is sent in a single USB bulk transfer
  /// via [UsbtmcDevice.profileWrite], which WinUSB splits into 64-byte URBs
  /// itself.
  ///
  /// VXI-11 (TCP) mode delegates to [writeString], which sends the data via the
  /// standard DEVICE_WRITE RPC.
  Future<void> writeProfileData(String data, {Duration? timeout}) =>
      _opLock.protect(() => _writeProfileData(data, timeout: timeout));

  Future<void> _writeProfileData(String data, {Duration? timeout}) async {
    if (isUsbMode) {
      if (_sharedUsbDevice == null) {
        _lastError = 'USB connection not open';
        throw StateError(_lastError);
      }
      // Send the profile data as-is, without any modifications.
      final payload = Uint8List.fromList(utf8.encode(data));
      final effectiveTimeout = timeout ?? Duration(milliseconds: _timeoutMs);

      // Linux rejects a single profile-sized bulk transfer: the device's
      // Bulk-OUT endpoint accepts only one 64-byte packet per transfer, so
      // the profile is sent as 64-byte transfers there.
      await _runUsb(
        () => Platform.isLinux
            ? _sharedUsbDevice!.profileWriteChunked(
                payload,
                timeout: effectiveTimeout,
              )
            : _sharedUsbDevice!.profileWrite(
                payload,
                timeout: effectiveTimeout,
              ),
      );
      return;
    }

    // VXI-11 fallback: standard writeString
    await _writeString(data, timeout: timeout);
  }

  /// Reads a string response from the instrument.
  Future<String> readString({int maxLen = 256}) =>
      _opLock.protect(() => _readString(maxLen: maxLen));

  /// Writes [cmd] and reads its response as one atomic transaction.
  ///
  /// Use this for query commands so that no other operation on the shared
  /// instrument can interleave between the write and the read.
  Future<String> queryString(
    String cmd, {
    int maxLen = 256,
    Duration? timeout,
    Duration? readTimeout,
  }) => _opLock.protect(() async {
    await _writeString(cmd, timeout: timeout);
    return _readString(maxLen: maxLen, readTimeout: readTimeout);
  });

  /// Waits until an uploaded profile has been applied.
  ///
  /// Over VXI-11 the instrument answers `*OPC?` once the setup is applied; the
  /// read is retried while the instrument reports an I/O timeout (error 15).
  ///
  /// Over USB the SDS1000X-E resets its USB interface while applying a setup:
  /// the current handle dies, the device leaves the bus and re-enumerates
  /// after roughly 20 s. The connection is therefore invalidated and the
  /// device's return is awaited; the UI reconnects on its next ping. Windows
  /// is unaffected and normally answers `*OPC?` directly.
  Future<void> awaitProfileApplied({
    Duration readTimeout = const Duration(seconds: 45),
    Duration timeout = const Duration(seconds: 120),
  }) async {
    if (!isUsbMode) {
      await queryStringRetryOnBusy(
        '*OPC?',
        timeout: const Duration(seconds: 15),
        readTimeout: readTimeout,
      );
      return;
    }

    try {
      await queryString(
        '*OPC?',
        timeout: const Duration(seconds: 15),
        readTimeout: readTimeout,
      );
      return;
    } catch (e) {
      if (!isUsbMode) rethrow;
      AppLogger().log(
        'USB: instrument stopped answering after the profile upload ($e); '
        'waiting for its USB interface to come back',
      );
    }

    // The device resets its USB interface while applying the setup. Drop the
    // dead handle and wait until it has re-enumerated.
    await invalidateUsbConnection();

    final deadline = DateTime.now().add(timeout);
    var wasGone = false;
    while (DateTime.now().isBefore(deadline)) {
      final address = await detectLiveVisaAddress();
      if (address == null) {
        wasGone = true;
      } else if (wasGone) {
        AppLogger().log('USB: instrument back at $address');
        return;
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    throw StateError(
      'The oscilloscope did not return after applying the profile',
    );
  }

  /// Writes [cmd] and reads its response, retrying the read when the
  /// instrument reports a VXI-11 I/O timeout (error 15) because it is still
  /// busy — for example while it applies a profile uploaded with
  /// [writeProfileData].
  ///
  /// USB read timeouts are deliberately not retried here: every Bulk-IN
  /// request uses a new bTag, so a late response to the timed-out request
  /// carries the old bTag and fails with "bTag mismatch". Callers in USB mode
  /// instead use one long [readTimeout] that covers the whole apply window.
  Future<String> queryStringRetryOnBusy(
    String cmd, {
    int maxLen = 256,
    Duration? timeout,
    Duration? readTimeout,
    int maxAttempts = 6,
    Duration retryDelay = const Duration(seconds: 2),
  }) => _opLock.protect(() async {
    await _writeString(cmd, timeout: timeout);
    for (var attempt = 1; ; attempt++) {
      try {
        return await _readString(maxLen: maxLen, readTimeout: readTimeout);
      } on StateError {
        final busy = _lastError.contains('VXI-11 error 15');
        if (!busy || attempt >= maxAttempts) rethrow;
        AppLogger().warning(
          'VXI-11: DEVICE_READ timed out while the instrument is busy '
          '(attempt $attempt/$maxAttempts); retrying the read',
        );
        await Future<void>.delayed(retryDelay);
      }
    }
  });

  Future<String> _readString({int maxLen = 256, Duration? readTimeout}) async {
    try {
      final response = await _readStringInner(
        maxLen: maxLen,
        readTimeout: readTimeout,
      );
      ScpiTrafficRecorder.instance.recordReceived(response);
      return response;
    } catch (error) {
      ScpiTrafficRecorder.instance.recordError('Read failed: $error');
      rethrow;
    }
  }

  Future<String> _readStringInner({
    int maxLen = 256,
    Duration? readTimeout,
  }) async {
    final readTimeoutMs = readTimeout?.inMilliseconds ?? _timeoutMs;
    if (isUsbMode) {
      if (_sharedUsbDevice == null) {
        _lastError = 'USB connection not open';
        throw StateError(_lastError);
      }
      try {
        final bytes = await _runUsb(
          () => _sharedUsbDevice!.doRead(
            maxLen,
            useTermChar: true,
            timeout: Duration(milliseconds: readTimeoutMs),
          ),
        );
        return utf8.decode(bytes).trim();
      } catch (e) {
        _lastError = e.toString();
        rethrow;
      }
    }

    if (_linkId == null) {
      _lastError = 'Connection not open';
      throw StateError(_lastError);
    }

    // Encode DEVICE_READ params:
    // link_id(i32) | request_size(u32) | timeout_ms(u32) | lock_timeout_ms(u32=0) | flags(i32=0) | term_char(i32=0)
    final params = XdrBuffer();
    params.writeInt32(_linkId!); // link_id
    params.writeUint32(maxLen); // request_size
    params.writeUint32(readTimeoutMs); // timeout_ms
    params.writeUint32(0); // lock_timeout_ms = 0
    params.writeInt32(0); // flags = 0
    params.writeInt32(0); // term_char = 0

    // Call DEVICE_READ (procedure 12) on program 0x0607af, version 1.
    final reply = await _rpc!.call(
      program: 0x0607af,
      version: 1,
      procedure: 12,
      params: params.toBytes(),
      xid: _xidCounter++,
    );

    // Decode result: error(i32) | reason(i32) | data(opaque)
    final error = reply.readInt32();
    reply.readInt32(); // reason (unused)
    final data = reply.readOpaque();

    if (error != 0) {
      _lastError = 'VXI-11 error $error: ${_vxi11ErrorMessage(error)}';
      throw StateError(_lastError);
    }

    return utf8.decode(data).trim();
  }

  /// Reads an IEEE 488.2 definite-length binary data block.
  Future<Uint8List> readDataBlock({
    ScpiReadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) => _opLock.protect(
    () => _readDataBlock(onProgress: onProgress, isCancelled: isCancelled),
  );

  /// Writes [cmd] and reads the following binary data block atomically.
  ///
  /// [onProgress] reports the payload bytes read so far. [isCancelled] is
  /// polled between read chunks; when it returns true the transfer is
  /// terminated (VXI-11: device abort plus drain, USB: not interruptible) and
  /// [ScpiTransferCancelled] is thrown. Over USB a mid-message abort would
  /// corrupt the firmware's USBTMC state, so a cancel request is only honoured
  /// before a transfer starts; the caller can cancel between channels.
  Future<Uint8List> queryDataBlock(
    String cmd, {
    Duration? timeout,
    ScpiReadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) => _opLock.protect(() async {
    try {
      await _writeString(cmd, timeout: timeout);
      final data = await _readDataBlock(
        onProgress: onProgress,
        isCancelled: isCancelled,
      );
      ScpiTrafficRecorder.instance.recordBinaryReceived(data.length);
      return data;
    } catch (error) {
      ScpiTrafficRecorder.instance.recordError('$cmd failed: $error');
      rethrow;
    }
  });

  Future<Uint8List> _readDataBlock({
    ScpiReadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    if (isUsbMode) {
      if (_sharedUsbDevice == null) {
        _lastError = 'USB connection not open';
        throw StateError(_lastError);
      }
      if (isCancelled?.call() == true) {
        throw const ScpiTransferCancelled();
      }
      // Never abort a large USB read early: cancelling a bulk-IN transfer
      // mid-message leaves the firmware's USBTMC state corrupted (it then
      // answers with MsgID 0 until the instrument is power-cycled).
      final bytes = await _runUsb(
        () => _sharedUsbDevice!.doRead(
          16 * 1024 * 1024,
          useTermChar: false,
          timeout: const Duration(seconds: 30),
          onProgress: onProgress,
        ),
      );
      return stripIeeeHeader(bytes);
    }

    if (_linkId == null) {
      _lastError = 'Connection not open';
      throw StateError(_lastError);
    }
    return stripIeeeHeader(
      await _readRaw(onProgress: onProgress, isCancelled: isCancelled),
    );
  }

  /// Sends SCDP and reads the raw BMP image bytes.
  Future<Uint8List> getScreenshot() => _opLock.protect(_getScreenshot);

  Future<Uint8List> _getScreenshot() async {
    if (isUsbMode) {
      await _writeString('SCDP');
      if (_sharedUsbDevice == null) {
        _lastError = 'USB connection not open';
        throw StateError(_lastError);
      }
      return await _runUsb(
        () => _sharedUsbDevice!.doRead(
          16 * 1024 * 1024,
          useTermChar: false,
          timeout: const Duration(seconds: 30),
        ),
      );
    }
    await _writeString('SCDP');
    return _readRaw();
  }

  /// Sends a command and reads the entire response until END is signalled.
  /// Useful for large responses like XML settings.
  Future<Uint8List> readRawResponse(String cmd, {Duration? timeout}) =>
      _opLock.protect(() => _readRawResponse(cmd, timeout: timeout));

  Future<Uint8List> _readRawResponse(String cmd, {Duration? timeout}) async {
    if (isUsbMode) {
      await _writeString(cmd, timeout: timeout);
      if (_sharedUsbDevice == null) {
        _lastError = 'USB connection not open';
        throw StateError(_lastError);
      }
      return await _runUsb(
        () => _sharedUsbDevice!.doRead(
          16 * 1024 * 1024,
          useTermChar: false,
          timeout: timeout ?? Duration(milliseconds: _timeoutMs),
        ),
      );
    }
    await _writeString(cmd, timeout: timeout);
    return _readRaw();
  }

  /// Reads all available DEVICE_READ data until the instrument signals END.
  ///
  /// Without progress or cancellation callbacks the read requests 16 MB per
  /// round trip, which is fastest for screenshots and profiles. When the
  /// caller wants progress (deep-memory waveform transfers), the chunks are
  /// smaller so `onProgress` fires regularly and a cancel request is noticed
  /// within one chunk instead of after the complete block.
  Future<Uint8List> _readRaw({
    ScpiReadProgressCallback? onProgress,
    bool Function()? isCancelled,
  }) async {
    const int maxChunkSize = 16 * 1024 * 1024;
    const int progressChunkSize = 256 * 1024;
    final int chunkSize = onProgress == null && isCancelled == null
        ? maxChunkSize
        : progressChunkSize;
    final raw = <int>[];
    int? payloadTotal;
    int headerLength = 0;

    while (true) {
      if (isCancelled?.call() == true) {
        await _terminatePendingTransfer();
        throw const ScpiTransferCancelled();
      }

      final params = XdrBuffer();
      params.writeInt32(_linkId!);
      params.writeUint32(chunkSize);
      params.writeUint32(_timeoutMs);
      params.writeUint32(0);
      params.writeInt32(0);
      params.writeInt32(0);

      final reply = await _rpc!.call(
        program: 0x0607af,
        version: 1,
        procedure: 12,
        params: params.toBytes(),
        xid: _xidCounter++,
      );

      final error = reply.readInt32();
      final reason = reply.readInt32();
      final data = reply.readOpaque();

      if (error != 0) {
        _lastError = 'VXI-11 error $error: ${_vxi11ErrorMessage(error)}';
        throw StateError(_lastError);
      }

      raw.addAll(data);

      // The first chunk carries the IEEE 488.2 header. Once it is complete,
      // its length tells us how many payload bytes to expect, which lets the
      // waveform path show a real percentage instead of a byte counter.
      if (payloadTotal == null && raw.length > 2) {
        final header = _parseIeeeHeaderLength(raw);
        if (header != null) {
          headerLength = header.$1;
          payloadTotal = header.$2;
        }
      }
      if (onProgress != null) {
        final received = payloadTotal != null
            ? (raw.length - headerLength).clamp(0, payloadTotal)
            : raw.length;
        onProgress(received, payloadTotal);
      }

      if ((reason & 0x04) != 0 || data.isEmpty) break;
    }
    return Uint8List.fromList(raw);
  }

  /// Returns the header length and payload length of an IEEE 488.2
  /// definite-length block (`#<n><len><payload>`), or `null` when the bytes
  /// do not start with a complete header.
  ///
  /// The same scan as [stripIeeeHeader] is used: some firmware prefixes the
  /// block with an SCPI command echo, so the '#' is searched for instead of
  /// assuming it at offset 0.
  (int headerLength, int payloadLength)? _parseIeeeHeaderLength(List<int> raw) {
    var i = 0;
    while (i < raw.length && raw[i] != 0x23) {
      i++;
    }
    if (i >= raw.length) return null;
    final hashOffset = i;
    i++;
    if (i >= raw.length) return null;
    final nDigitsChar = raw[i];
    if (nDigitsChar < 0x31 || nDigitsChar > 0x39) return null;
    final nDigits = nDigitsChar - 0x30;
    i++;
    if (i + nDigits > raw.length) return null;
    final lengthStr = String.fromCharCodes(raw.sublist(i, i + nDigits));
    final payloadLength = int.tryParse(lengthStr);
    if (payloadLength == null) return null;
    return (i + nDigits - hashOffset, payloadLength);
  }

  /// Terminates a waveform block that was only partially read and leaves the
  /// link ready for the next command.
  ///
  /// A plain stop would leave the remaining bytes queued in the instrument;
  /// the next query would then read waveform data instead of its own answer.
  /// `device_abort` on the async channel is tried first, but the SDS1000X-E
  /// firmware keeps the queued waveform in its output buffer even after
  /// `device_abort` and `device_clear`. Dropping the link and creating a new
  /// one is the only reliable way to discard that data, so the link is
  /// recreated here. The drain is a fallback for instruments where the
  /// reconnect fails.
  Future<void> _terminatePendingTransfer() async {
    final linkId = _linkId;
    if (linkId == null) return;
    await _deviceAbort(linkId);
    if (await _reconnect()) return;
    AppLogger().warning(
      'VXI-11: link reconnect after a cancelled transfer failed; '
      'draining the pending data instead',
    );
    await _deviceClear(linkId);
    await _drainPendingData();
  }

  /// Destroys and recreates the VXI-11 link, discarding queued output.
  ///
  /// The scope's VXI-11 service can be briefly busy after the client drops a
  /// running transfer, so the open is retried a few times.
  Future<bool> _reconnect() async {
    final timeoutSeconds = (_timeoutMs / 1000.0).clamp(2.0, 30.0);
    try {
      await close();
    } catch (e) {
      AppLogger().warning('VXI-11: closing the cancelled link failed: $e');
    }
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        await open(timeoutSeconds: timeoutSeconds);
        AppLogger().log(
          'VXI-11: link recreated after a cancelled transfer '
          '(attempt $attempt)',
        );
        return true;
      } catch (e) {
        AppLogger().warning(
          'VXI-11: reconnect attempt $attempt after a cancelled transfer '
          'failed: $e',
        );
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
    return false;
  }

  /// Sends a VXI-11 device_clear so the instrument drops queued output.
  Future<void> _deviceClear(int linkId) async {
    if (_rpc == null) return;
    try {
      final params = XdrBuffer()..writeInt32(linkId);
      final reply = await _rpc!.call(
        program: 0x0607af,
        version: 1,
        procedure: 15, // device_clear
        params: params.toBytes(),
        xid: _xidCounter++,
      );
      final error = reply.readInt32();
      if (error != 0) {
        AppLogger().warning(
          'VXI-11: device_clear returned error $error while cancelling',
        );
      }
    } catch (e) {
      AppLogger().warning('VXI-11: device_clear failed: $e');
    }
  }

  Future<void> _deviceAbort(int linkId) async {
    final port = _abortPort ?? _servicePort;
    if (port == null) return;
    Socket? socket;
    RpcClient? rpc;
    try {
      socket = await Socket.connect(
        _host,
        port,
        timeout: const Duration(seconds: 3),
      );
      rpc = RpcClient(socket);
      final params = XdrBuffer()..writeInt32(linkId);
      final reply = await rpc.call(
        program: 0x0607b0, // DEVICE_ASYNC
        version: 1,
        procedure: 1, // device_abort
        params: params.toBytes(),
        xid: _xidCounter++,
      );
      final error = reply.readInt32();
      if (error != 0) {
        AppLogger().warning(
          'VXI-11: device_abort returned error $error; draining instead',
        );
      }
    } catch (e) {
      AppLogger().warning('VXI-11: device_abort failed: $e');
    } finally {
      try {
        await rpc?.close();
      } catch (_) {}
      socket?.destroy();
    }
  }

  /// Reads and discards queued data until the instrument signals END.
  ///
  /// Bounded so an unresponsive instrument cannot block the cancel path. The
  /// reads use a short timeout; a timeout means nothing is left to drain.
  Future<void> _drainPendingData() async {
    if (_rpc == null || _linkId == null) return;
    for (var attempt = 0; attempt < 512; attempt++) {
      try {
        final params = XdrBuffer();
        params.writeInt32(_linkId!);
        params.writeUint32(256 * 1024);
        params.writeUint32(1000); // 1 s per drain read
        params.writeUint32(0);
        params.writeInt32(0);
        params.writeInt32(0);
        final reply = await _rpc!.call(
          program: 0x0607af,
          version: 1,
          procedure: 12,
          params: params.toBytes(),
          xid: _xidCounter++,
        );
        final error = reply.readInt32();
        final reason = reply.readInt32();
        final data = reply.readOpaque();
        if (error != 0 || (reason & 0x04) != 0 || data.isEmpty) return;
      } catch (_) {
        return;
      }
    }
  }

  /// Strips the IEEE 488.2 `#<n><len>` header if present and returns payload.
  Uint8List stripIeeeHeader(Uint8List raw) {
    // Find '#'
    int i = 0;
    while (i < raw.length && raw[i] != 0x23) {
      i++;
    }

    if (i >= raw.length) return raw; // no header — return as-is

    i++; // skip '#'
    if (i >= raw.length) return raw;

    final nDigitsChar = raw[i];
    if (nDigitsChar < 0x31 || nDigitsChar > 0x39) {
      // '#' not followed by a digit — probably a BMP with '#' in the data
      // Return from the start (before the '#' we found)
      return raw;
    }
    final nDigits = nDigitsChar - 0x30;
    i++;

    if (i + nDigits > raw.length) return raw;
    final lengthStr = String.fromCharCodes(raw.sublist(i, i + nDigits));
    final blockLength = int.tryParse(lengthStr);
    if (blockLength == null) return raw;
    i += nDigits;

    final available = raw.length - i;
    final take = blockLength < available ? blockLength : available;
    return Uint8List.sublistView(raw, i, i + take);
  }

  /// Performs a diagnostic check of the socket and VXI-11 functionality.
  /// Returns a list of diagnostic messages.
  Future<List<String>> testConnection({double timeoutSeconds = 5.0}) async {
    if (isUsbMode) {
      final results = <String>[];
      results.add('Starting USBTMC diagnostic...');

      results.add('Step 1: Detecting connected USBTMC devices...');
      final visaAddress = await detectLiveVisaAddress();
      if (visaAddress == null) {
        results.add(
          'FAILURE: No active USBTMC device found. Please check connection and USB permissions.',
        );
        return results;
      }
      results.add('SUCCESS: USBTMC live device detected: $visaAddress');

      results.add('Step 2: Initializing USB context...');
      final context = UsbtmcContext();
      try {
        await context.init();
        results.add('SUCCESS: USB context initialized.');
      } catch (e) {
        results.add('FAILURE: USB context initialization failed: $e');
        return results;
      }

      results.add('Step 3: Opening USBTMC device...');
      UsbtmcDevice? device;
      try {
        device = await context.newDevice(visaAddress);
        results.add('SUCCESS: USBTMC device opened.');
      } catch (e) {
        results.add('FAILURE: Opening USBTMC device failed: $e');
        try {
          await context.close();
        } catch (_) {}
        return results;
      }

      results.add('Step 4: Querying *IDN?...');
      try {
        final idn = await device.query('*IDN?', timeout: Duration(seconds: 3));
        results.add('SUCCESS: Device identified as: $idn');
      } catch (e) {
        results.add('FAILURE: SCPI *IDN? query failed: $e');
        try {
          await device.close();
        } catch (_) {}
        try {
          await context.close();
        } catch (_) {}
        return results;
      }

      results.add('Step 5: Testing screenshot (SCDP)...');
      try {
        await device.command('SCDP');
        final data = await device.doRead(
          16 * 1024 * 1024,
          useTermChar: false,
          timeout: Duration(seconds: 5),
        );
        results.add('SUCCESS: Screenshot received (${data.length} bytes)');
      } catch (e) {
        results.add('FAILURE: Screenshot failed: $e');
      } finally {
        try {
          await device.close();
        } catch (_) {}
        try {
          await context.close();
        } catch (_) {}
      }

      results.add('Diagnostic complete.');
      return results;
    }

    final results = <String>[];
    final timeout = Duration(milliseconds: (timeoutSeconds * 1000).round());

    results.add('Starting diagnostic for $_host...');

    // 1. Portmapper check
    results.add('Step 1: Connecting to Portmapper (port 111)...');
    Socket? pmSocket;
    try {
      pmSocket = await Socket.connect(_host, 111, timeout: timeout);
      results.add('SUCCESS: Portmapper reachable.');

      final pmRpc = RpcClient(pmSocket);
      final getportParams = XdrBuffer();
      getportParams.writeUint32(0x0607af); // prog
      getportParams.writeUint32(1); // vers
      getportParams.writeUint32(6); // prot = TCP
      getportParams.writeUint32(0); // port = 0

      results.add('Step 2: Requesting VXI-11 port via RPC...');
      final reply = await pmRpc
          .call(
            program: 100000,
            version: 2,
            procedure: 3,
            params: getportParams.toBytes(),
            xid: _xidCounter++,
          )
          .timeout(timeout);

      final port = reply.readUint32();
      await pmRpc.close();
      pmSocket = null;

      if (port == 0) {
        results.add(
          'FAILURE: Portmapper returned port 0. VXI-11 service might not be running.',
        );
        return results;
      }
      results.add('SUCCESS: VXI-11 service found on port $port.');

      // 2. VXI-11 Service check
      results.add('Step 3: Connecting to VXI-11 service (port $port)...');
      Socket? vxiSocket;
      try {
        vxiSocket = await Socket.connect(_host, port, timeout: timeout);
        results.add('SUCCESS: VXI-11 service reachable.');

        final vxiRpc = RpcClient(vxiSocket);
        final createLinkParams = XdrBuffer();
        createLinkParams.writeInt32(0);
        createLinkParams.writeBool(false);
        createLinkParams.writeUint32(0);
        createLinkParams.writeString(_deviceName);

        results.add('Step 4: Creating VXI-11 link...');
        final createLinkReply = await vxiRpc
            .call(
              program: 0x0607af,
              version: 1,
              procedure: 10,
              params: createLinkParams.toBytes(),
              xid: _xidCounter++,
            )
            .timeout(timeout);

        final error = createLinkReply.readInt32();
        if (error != 0) {
          results.add(
            'FAILURE: CREATE_LINK failed with error $error: ${_vxi11ErrorMessage(error)}',
          );
        } else {
          results.add('SUCCESS: VXI-11 link established.');

          // Try a simple *IDN?
          results.add('Step 5: Testing basic SCPI (*IDN?)...');
          final linkId = createLinkReply.readInt32();

          // DEVICE_WRITE
          final writeParams = XdrBuffer();
          writeParams.writeInt32(linkId);
          writeParams.writeUint32(timeout.inMilliseconds);
          writeParams.writeUint32(0);
          writeParams.writeInt32(8);
          writeParams.writeOpaque(Uint8List.fromList(utf8.encode('*IDN?')));

          await vxiRpc
              .call(
                program: 0x0607af,
                version: 1,
                procedure: 11,
                params: writeParams.toBytes(),
                xid: _xidCounter++,
              )
              .timeout(timeout);

          // DEVICE_READ
          final readParams = XdrBuffer();
          readParams.writeInt32(linkId);
          readParams.writeUint32(256);
          readParams.writeUint32(timeout.inMilliseconds);
          readParams.writeUint32(0);
          readParams.writeInt32(0);
          readParams.writeInt32(0);

          final readReply = await vxiRpc
              .call(
                program: 0x0607af,
                version: 1,
                procedure: 12,
                params: readParams.toBytes(),
                xid: _xidCounter++,
              )
              .timeout(timeout);

          final readError = readReply.readInt32();
          if (readError != 0) {
            results.add('FAILURE: SCPI read failed with error $readError.');
          } else {
            readReply.readInt32(); // reason
            final idn = utf8.decode(readReply.readOpaque()).trim();
            results.add('SUCCESS: Device identified as: $idn');
          }

          // DESTROY_LINK
          final destroyParams = XdrBuffer();
          destroyParams.writeInt32(linkId);
          await vxiRpc
              .call(
                program: 0x0607af,
                version: 1,
                procedure: 23,
                params: destroyParams.toBytes(),
                xid: _xidCounter++,
              )
              .timeout(timeout);
        }
        await vxiRpc.close();
        vxiSocket = null;
      } catch (e) {
        results.add('FAILURE: VXI-11 service check failed: $e');
        vxiSocket?.destroy();
      }
    } catch (e) {
      results.add('FAILURE: Portmapper check failed: $e');
      pmSocket?.destroy();
    }

    results.add('Diagnostic complete.');
    return results;
  }

  /// Destroys the VXI-11 link and closes the socket.
  ///
  /// In USB mode, the shared connection uses reference counting.
  /// The underlying USB device is only closed when all users have called close().
  ///
  /// If not connected, this is a no-op.
  Future<void> close() async {
    if (_ownsUsbShare) {
      _ownsUsbShare = false;
      // The shared connection may already have been invalidated by a fatal
      // transfer error, which resets the counter to 0. Never let it go
      // negative or close a connection that no longer exists.
      if (_usbRefCount > 0) {
        _usbRefCount--;
      }
      if (_usbRefCount == 0) {
        if (_sharedUsbDevice != null) {
          try {
            await _sharedUsbDevice!.close();
          } catch (_) {}
          _sharedUsbDevice = null;
        }
        if (_sharedUsbContext != null) {
          try {
            await _sharedUsbContext!.close();
          } catch (_) {}
          _sharedUsbContext = null;
        }
      }
    }

    if (_linkId != null) {
      // Encode DESTROY_LINK params: link_id(i32)
      final params = XdrBuffer();
      params.writeInt32(_linkId!);

      try {
        // Call DESTROY_LINK (procedure 23) on program 0x0607af, version 1.
        // Use a short timeout because _receive() → _readExact() has no
        // read timeout and can block indefinitely (e.g. when the instrument
        // is unreachable during application shutdown).
        final reply = await _rpc!
            .call(
              program: 0x0607af,
              version: 1,
              procedure: 23,
              params: params.toBytes(),
              xid: _xidCounter++,
            )
            .timeout(const Duration(milliseconds: 500));
        // Decode error (ignore it).
        reply.readInt32();
      } catch (_) {
        // Ignore errors during close (including timeout).
      }

      _linkId = null;
    }

    _servicePort = null;
    _abortPort = null;

    if (_rpc != null) {
      await _rpc!.close();
      _rpc = null;
    }
  }

  /// Alias for [close]; destroys the link and releases resources.
  Future<void> destroy() => close();

  /// Helper to automatically detect a connected USBTMC device on Linux and Windows.
  static Future<String?> detectLiveVisaAddress() async {
    if (Platform.isLinux) {
      try {
        final dir = Directory('/sys/class/usbmisc');
        if (dir.existsSync()) {
          for (final entity in dir.listSync()) {
            final name = entity.path.split('/').last;
            if (name.startsWith('usbtmc')) {
              final deviceDir = Directory('${entity.path}/device');
              if (deviceDir.existsSync()) {
                final resolvedPath = deviceDir.resolveSymbolicLinksSync();
                var usbDir = Directory(resolvedPath);

                if (!File('${usbDir.path}/idVendor').existsSync()) {
                  usbDir = usbDir.parent;
                }

                final vendorFile = File('${usbDir.path}/idVendor');
                final productFile = File('${usbDir.path}/idProduct');
                final serialFile = File('${usbDir.path}/serial');

                if (vendorFile.existsSync() && productFile.existsSync()) {
                  final vendor = vendorFile.readAsStringSync().trim();
                  final product = productFile.readAsStringSync().trim();
                  final serial = serialFile.existsSync()
                      ? serialFile.readAsStringSync().trim()
                      : '';

                  final boardIndexMatch = RegExp(r'\d+').firstMatch(name);
                  final board = boardIndexMatch != null
                      ? boardIndexMatch.group(0)
                      : '0';

                  final address = serial.isNotEmpty
                      ? 'USB$board::0x$vendor::0x$product::$serial::INSTR'
                      : 'USB$board::0x$vendor::0x$product::INSTR';
                  return address;
                }
              }
            }
          }
        }

        // Fallback scan: search /sys/bus/usb/devices/ directly in case the kernel driver is currently detached
        final devicesDir = Directory('/sys/bus/usb/devices');
        if (devicesDir.existsSync()) {
          for (final entity in devicesDir.listSync(followLinks: true)) {
            final path = entity.path;
            final name = path.split('/').last;
            // Only look at interface directories (which contain a colon, e.g., "1-4:1.0")
            if (name.contains(':')) {
              final classFile = File('$path/bInterfaceClass');
              final subClassFile = File('$path/bInterfaceSubClass');
              final protocolFile = File('$path/bInterfaceProtocol');

              if (classFile.existsSync() &&
                  subClassFile.existsSync() &&
                  protocolFile.existsSync()) {
                final cls = classFile.readAsStringSync().trim();
                final subcls = subClassFile.readAsStringSync().trim();
                final proto = protocolFile.readAsStringSync().trim();

                // USBTMC: Class 0xfe (254/fe), SubClass 3, Protocol 1 (or 0)
                if ((cls == 'fe' || cls == '254') &&
                    (subcls == '03' || subcls == '3') &&
                    (proto == '01' || proto == '1')) {
                  // Found a USBTMC interface! Get the parent device directory
                  final devName = name.split(':').first;
                  final usbDir = Directory('/sys/bus/usb/devices/$devName');
                  final vendorFile = File('${usbDir.path}/idVendor');
                  final productFile = File('${usbDir.path}/idProduct');
                  final serialFile = File('${usbDir.path}/serial');

                  if (vendorFile.existsSync() && productFile.existsSync()) {
                    final vendor = vendorFile.readAsStringSync().trim();
                    final product = productFile.readAsStringSync().trim();
                    final serial = serialFile.existsSync()
                        ? serialFile.readAsStringSync().trim()
                        : '';

                    // Try to find if there is an associated usbtmc board index under the interface's usbmisc directory
                    String board = '0';
                    final usbmiscDir = Directory('$path/usbmisc');
                    if (usbmiscDir.existsSync()) {
                      for (final sub in usbmiscDir.listSync()) {
                        final subName = sub.path.split('/').last;
                        if (subName.startsWith('usbtmc')) {
                          final boardIndexMatch = RegExp(
                            r'\d+',
                          ).firstMatch(subName);
                          if (boardIndexMatch != null) {
                            board = boardIndexMatch.group(0)!;
                            break;
                          }
                        }
                      }
                    }

                    final address = serial.isNotEmpty
                        ? 'USB$board::0x$vendor::0x$product::$serial::INSTR'
                        : 'USB$board::0x$vendor::0x$product::INSTR';
                    return address;
                  }
                }
              }
            }
          }
        }
      } catch (e) {
        AppLogger().error('USBTMC Linux live device detection failed: $e');
      }
    } else if (Platform.isWindows) {
      try {
        // PowerShell first: wmic was removed in Windows 11 24H2. List the
        // present PnP ids and let Dart filter for the supported VIDs.
        var output = '';
        try {
          final psResult = await Process.run('powershell', [
            '-NoProfile',
            '-NonInteractive',
            '-Command',
            r"Get-CimInstance Win32_PnPEntity | Where-Object { $_.Status -eq 'OK' } | Select-Object -ExpandProperty PNPDeviceID",
          ]);
          if (psResult.exitCode == 0) {
            output = psResult.stdout as String;
          }
        } catch (e) {
          AppLogger().warning(
            'USBTMC Windows: PowerShell device query failed: $e',
          );
        }

        if (!output.contains('VID_')) {
          // Older Windows installations still provide wmic.
          try {
            final wmicResult = await Process.run('wmic', [
              'path',
              'Win32_PnPEntity',
              'where',
              "Status='OK'",
              'get',
              'PNPDeviceID',
            ]);
            if (wmicResult.exitCode == 0) {
              output = wmicResult.stdout as String;
            }
          } catch (e) {
            AppLogger().warning('USBTMC Windows: wmic device query failed: $e');
          }
        }

        final address = parseWindowsSiglentUsbAddress(output);
        if (address != null) return address;

        AppLogger().warning(
          'USBTMC Windows: no Siglent USB device found '
          '(expected VID f4ec or f4ed).',
        );
      } catch (e) {
        AppLogger().error('USBTMC Windows live device detection failed: $e');
      }
    }
    return null;
  }
}
