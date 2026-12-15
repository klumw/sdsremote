import 'package:flutter/foundation.dart';

import '../app/app_config.dart' show channelCountFromChs, channelCountForModel;
import '../core/logger.dart';
import '../devices/firmware_compatibility.dart';
import '../instrument/dart_vxi11.dart';

/// Physical connection path to the oscilloscope.
enum ScopeConnectionType {
  vxi11('vxi11'),
  usbtmc('usbtmc');

  const ScopeConnectionType(this.wireName);

  final String wireName;
}

/// Builds a transport for a connection. Overridable in tests.
typedef InstrumentFactory =
    Vxi11Instrument Function(String host, {String sourceLabel});

/// Identity reported by the connected instrument.
class DeviceIdentity {
  const DeviceIdentity({
    required this.manufacturer,
    required this.model,
    required this.displayName,
    this.serialNumber,
    this.firmwareVersion,
    this.firmwareCompatibility,
    required this.channelCount,
  });

  final String? manufacturer;
  final String model;
  final String displayName;
  final String? serialNumber;
  final String? firmwareVersion;
  final FirmwareCompatibility? firmwareCompatibility;
  final int channelCount;

  Map<String, dynamic> toJson() => {
    'manufacturer': manufacturer,
    'model': model,
    'serial_number': serialNumber,
    'firmware_version': firmwareVersion,
    'display_name': displayName,
    'channel_count': channelCount,
    'firmware_outdated': firmwareCompatibility?.isOutdated ?? false,
  };
}

/// Owns the connection and the single shared [Vxi11Instrument].
///
/// The UI and the MCP services both obtain the instrument from this object.
/// Opening a second link to the same SDS1000X-E is not allowed because the
/// firmware times out queries on a parallel VXI-11 link.
class DeviceService extends ChangeNotifier {
  DeviceService({
    String host = defaultHost,
    bool usbMode = false,
    InstrumentFactory? instrumentFactory,
  }) : _host = host,
       _usbMode = usbMode,
       _instrumentFactory =
           instrumentFactory ??
           ((String host, {String sourceLabel = ''}) =>
               Vxi11Instrument(host, sourceLabel: sourceLabel)) {
    Vxi11Instrument.isUsbMode = usbMode;
  }

  static const String defaultHost = '192.168.1.100';

  final InstrumentFactory _instrumentFactory;

  String _host;
  bool _usbMode;
  bool _isOnline = false;

  String? _deviceName;
  String? _deviceModel;
  String? _manufacturer;
  String? _serialNumber;
  String? _firmwareVersion;
  FirmwareCompatibility? _firmwareCompatibility;
  int _numChannels = 2;
  String? _lastError;

  Vxi11Instrument? _instrument;
  Future<Vxi11Instrument?>? _openInFlight;

  String get host => _host;
  set host(String value) {
    if (_host == value) return;
    _host = value;
    notifyListeners();
  }

  bool get usbMode => _usbMode;
  set usbMode(bool value) {
    Vxi11Instrument.isUsbMode = value;
    if (_usbMode == value) return;
    _usbMode = value;
    notifyListeners();
  }

  ScopeConnectionType get connectionType =>
      _usbMode ? ScopeConnectionType.usbtmc : ScopeConnectionType.vxi11;

  String get deviceIdentifier => _host;

  bool get isOnline => _isOnline;

  void setOnline(bool value) {
    if (_isOnline == value) return;
    _isOnline = value;
    notifyListeners();
  }

  String? get deviceName => _deviceName;
  set deviceName(String? value) {
    if (_deviceName == value) return;
    _deviceName = value;
    notifyListeners();
  }

  String? get deviceModel => _deviceModel;
  set deviceModel(String? value) {
    if (_deviceModel == value) return;
    _deviceModel = value;
    notifyListeners();
  }

  String? get serialNumber => _serialNumber;
  String? get firmwareVersion => _firmwareVersion;

  FirmwareCompatibility? get firmwareCompatibility => _firmwareCompatibility;
  set firmwareCompatibility(FirmwareCompatibility? value) {
    if (_firmwareCompatibility == value) return;
    _firmwareCompatibility = value;
    notifyListeners();
  }

  int get numChannels => _numChannels;
  set numChannels(int value) {
    if (_numChannels == value) return;
    _numChannels = value;
    notifyListeners();
  }

  /// Last connection error, for the status view. Cleared on success.
  String? get lastError => _lastError;

  /// Identity assembled from the current device fields, or null when the
  /// identity has never been read.
  DeviceIdentity? get identity {
    final model = _deviceModel;
    final name = _deviceName;
    if (model == null && name == null) return null;
    final effectiveModel = model ?? name!;
    return DeviceIdentity(
      manufacturer: _manufacturer,
      model: effectiveModel,
      displayName: name ?? effectiveModel,
      serialNumber: _serialNumber,
      firmwareVersion: _firmwareVersion,
      firmwareCompatibility: _firmwareCompatibility,
      channelCount: _numChannels,
    );
  }

  /// The cached instrument, shared by every application service.
  Vxi11Instrument? get instrument => _instrument;

  /// Returns the shared instrument, opening it on first use.
  Future<Vxi11Instrument?> getInstrument() async {
    final existing = _instrument;
    if (existing != null) return existing;
    final inFlight = _openInFlight;
    if (inFlight != null) return inFlight;

    final future = _openInstrument();
    _openInFlight = future;
    try {
      return await future;
    } finally {
      _openInFlight = null;
    }
  }

  Future<Vxi11Instrument?> _openInstrument() async {
    try {
      Vxi11Instrument.isUsbMode = _usbMode;
      final instrument = _instrumentFactory(
        _host,
        sourceLabel: 'DeviceService',
      );
      await instrument.open(timeoutSeconds: 5.0);
      _instrument = instrument;
      _lastError = null;
      setOnline(true);
      return instrument;
    } catch (error) {
      final transport = _usbMode ? 'USB (USBTMC)' : 'VXI-11';
      AppLogger().error('Failed to open $transport connection: $error');
      _lastError = 'Could not open $transport connection: $error';
      setOnline(false);
      return null;
    }
  }

  Future<void> closeInstrument() async {
    final instrument = _instrument;
    if (instrument == null) return;
    _instrument = null;
    try {
      await instrument.close().timeout(const Duration(seconds: 1));
    } catch (error) {
      AppLogger().error('Error closing instrument: $error');
    }
  }

  /// Queries `*IDN?` and `CHS?` on the shared instrument and updates the
  /// identity fields. Returns null when the instrument is not available.
  Future<DeviceIdentity?> refreshIdentity() async {
    final instrument = await getInstrument();
    if (instrument == null) return null;

    final idn = (await instrument.queryString('*IDN?')).trim();
    final parts = idn.split(',');
    final manufacturer = parts.isNotEmpty && parts[0].trim().isNotEmpty
        ? parts[0].trim()
        : null;
    final model = parts.length >= 2 ? parts[1].trim() : idn;
    final name = parts.length >= 2
        ? '${parts[0].trim()} ${parts[1].trim()}'
        : idn;
    final serial = parts.length >= 3 && parts[2].trim().isNotEmpty
        ? parts[2].trim()
        : null;
    final firmware = parts.length >= 4 && parts[3].trim().isNotEmpty
        ? parts[3].trim()
        : null;
    final compatibility = checkFirmwareCompatibility(
      model: model,
      firmwareVersion: firmware,
    );

    int? chsChannels;
    try {
      chsChannels = channelCountFromChs(await instrument.queryString('CHS?'));
    } catch (error) {
      AppLogger().warning('CHS? query failed, using model number: $error');
    }

    _manufacturer = manufacturer;
    _serialNumber = serial;
    _firmwareVersion = firmware;
    _deviceName = name;
    _deviceModel = model;
    _firmwareCompatibility = compatibility;
    _numChannels = chsChannels ?? channelCountForModel(model);
    notifyListeners();
    return identity;
  }

  /// Applies an identity obtained elsewhere (tests or the UI ping path) and
  /// notifies listeners once.
  void applyIdentity(DeviceIdentity identity) {
    _manufacturer = identity.manufacturer;
    _serialNumber = identity.serialNumber;
    _firmwareVersion = identity.firmwareVersion;
    _deviceName = identity.displayName;
    _deviceModel = identity.model;
    _firmwareCompatibility = identity.firmwareCompatibility;
    _numChannels = identity.channelCount;
    notifyListeners();
  }

  /// Marks the connection lost and forgets the cached identity.
  void markOffline({bool clearIdentity = false}) {
    _isOnline = false;
    _instrument = null;
    if (clearIdentity) {
      _manufacturer = null;
      _serialNumber = null;
      _firmwareVersion = null;
      _deviceName = null;
      _deviceModel = null;
      _firmwareCompatibility = null;
      _numChannels = 2;
    }
    notifyListeners();
  }

  /// Device information for MCP and status views. Works while offline.
  Map<String, dynamic> infoJson() {
    final deviceIdentity = identity;
    return {
      'manufacturer': deviceIdentity?.manufacturer,
      'model': deviceIdentity?.model,
      'serial_number': deviceIdentity?.serialNumber,
      'firmware_version': deviceIdentity?.firmwareVersion,
      'connection_type': connectionType.wireName,
      'device_identifier': deviceIdentifier,
      'online': _isOnline,
      'identity_known': deviceIdentity != null,
    };
  }

  /// Returns device information and loads the identity from the instrument
  /// when it has not been read yet. Failures keep the device information
  /// usable while offline.
  Future<Map<String, dynamic>> readInfo() async {
    if (identity == null) {
      try {
        await refreshIdentity();
      } catch (error) {
        _lastError = 'Could not read the device identity: $error';
      }
    }
    return infoJson();
  }

  /// Records the latest error for status queries.
  void recordError(String message) {
    _lastError = message;
    notifyListeners();
  }
}
