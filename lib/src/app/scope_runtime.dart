import 'package:flutter/foundation.dart';

import '../instrument/scope_worker_queue.dart';
import '../services/acquisition_service.dart';
import '../services/acquisition_store.dart';
import '../services/configuration_service.dart';
import '../services/device_operation_manager.dart';
import '../services/device_service.dart';
import '../services/digital_service.dart';
import '../services/measurement_service.dart';
import '../services/reference_waveform_service.dart';
import '../services/spectrum_service.dart';
import '../services/waveform_service.dart';
import 'app_preferences.dart';

/// Headless application runtime shared by the UI and the MCP server.
///
/// It owns the single instrument connection, the instrument work queue and
/// the application services. It is created in the main engine before
/// `runApp`, so the services do not depend on any screen being built.
class ScopeRuntime extends ChangeNotifier {
  ScopeRuntime({
    DeviceService? deviceService,
    DeviceOperationManager? operationManager,
  }) : device = deviceService ?? DeviceService(),
       operations = operationManager ?? DeviceOperationManager() {
    configuration = ConfigurationService(
      deviceService: device,
      operations: operations,
    );
    acquisitions = AcquisitionStore();
    acquisition = AcquisitionService(
      device: device,
      operations: operations,
      store: acquisitions,
    );
    waveforms = WaveformService(store: acquisitions);
    measurements = MeasurementService(
      store: acquisitions,
      waveforms: waveforms,
    );
    spectrum = SpectrumService(store: acquisitions, waveforms: waveforms);
    references = ReferenceWaveformService(waveforms: waveforms);
    digital = DigitalService(device: device, operations: operations);
    device.addListener(_notify);
    operations.addListener(_notify);
  }

  final DeviceService device;
  final DeviceOperationManager operations;
  late final ConfigurationService configuration;
  late final AcquisitionStore acquisitions;
  late final AcquisitionService acquisition;
  late final WaveformService waveforms;
  late final MeasurementService measurements;
  late final SpectrumService spectrum;
  late final ReferenceWaveformService references;
  late final DigitalService digital;

  bool _initialized = false;

  /// Loads the persisted connection configuration. Safe to call once.
  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    try {
      final host = await AppPreferences.getString('osci_ip');
      final usbMode = await AppPreferences.getBool('osci_is_usb');
      if (host != null && host.isNotEmpty) device.host = host;
      if (usbMode != null) device.usbMode = usbMode;
    } catch (error) {
      // A preferences failure must not prevent the runtime from starting.
      debugPrint('ScopeRuntime: could not load connection settings: $error');
    }
  }

  void _notify() => notifyListeners();

  /// Snapshot for `get_device_status`. Never throws and works offline.
  Map<String, dynamic> deviceStatusJson() {
    final status = operations.status;
    final sessionKind = status.sessionKind;
    final progress = status.progress;
    return {
      'online': device.isOnline,
      'connection': {
        'type': device.connectionType.wireName,
        'identifier': device.deviceIdentifier,
        'identity_known': device.identity != null,
      },
      'operation': {
        'active': status.activeKind != null,
        'kind': status.activeKind?.name,
        'label': status.activeLabel,
        'pending_count': status.pendingCount,
        'progress_fraction': progress?.fraction,
        'progress_message': progress?.message,
      },
      'session': sessionKind == null
          ? null
          : {'kind': sessionKind.name, 'label': status.sessionLabel},
      'active_acquisition_id': acquisition.activeAcquisitionId,
      'macro_playback_active': sessionKind == ScopeSessionKind.macroPlayback,
      'macro_debug_active': sessionKind == ScopeSessionKind.macroDebug,
      'errors': [if (device.lastError != null) device.lastError!],
    };
  }

  @override
  void dispose() {
    device.removeListener(_notify);
    operations.removeListener(_notify);
    operations.dispose();
    device.dispose();
    super.dispose();
  }
}
