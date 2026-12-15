import 'dart:math' as math;

import '../instrument/acquisition_settings.dart';
import '../instrument/acquisition_settings_driver.dart';
import '../instrument/channel_settings.dart';
import '../instrument/channel_settings_driver.dart';
import '../instrument/vertical_scale.dart';
import '../instrument/scope_worker_queue.dart';
import '../instrument/scpi_parser.dart';
import '../trigger/trigger_driver.dart';
import '../trigger/trigger_models.dart';
import '../waveform/clock_detection.dart';
import 'device_operation_manager.dart';
import 'device_service.dart';
import 'service_exceptions.dart';

/// Reads and, later, changes the instrument configuration through the existing
/// settings drivers and the shared instrument.
class ConfigurationService {
  ConfigurationService({required this.deviceService, required this.operations});

  final DeviceService deviceService;
  final DeviceOperationManager operations;

  static const Duration _queryTimeout = Duration(seconds: 5);

  Future<String> _query(
    String command, {
    int maxLen = 256,
    Duration? timeout,
  }) async {
    final instrument = await deviceService.getInstrument();
    if (instrument == null) throw const DeviceOfflineException();
    return instrument.queryString(
      command,
      maxLen: maxLen,
      timeout: timeout ?? _queryTimeout,
    );
  }

  Future<void> _write(String command) async {
    final instrument = await deviceService.getInstrument();
    if (instrument == null) throw const DeviceOfflineException();
    await instrument.writeString(command);
  }

  /// Reads the complete device configuration as JSON-safe data.
  ///
  /// The read runs as one queued job so its SCPI queries cannot interleave
  /// with an acquisition. It is rejected while an exclusive session owns the
  /// instrument.
  Future<Map<String, dynamic>> readConfiguration({
    ScopeJobOrigin origin = ScopeJobOrigin.system,
  }) {
    return operations.run<Map<String, dynamic>>(
      kind: ScopeJobKind.configuration,
      label: 'Read device configuration',
      priority: ScopeJobPriority.background,
      origin: origin,
      allowDuringSession: false,
      action: (_) => _readConfiguration(),
    );
  }

  Future<Map<String, dynamic>> _readConfiguration() async {
    final instrument = await deviceService.getInstrument();
    if (instrument == null) throw const DeviceOfflineException();

    final channelCount =
        deviceService.identity?.channelCount ??
        await instrument.queryChannelCount() ??
        2;

    final acquisitionGateway = ScpiAcquisitionSettingsGateway(
      query: _query,
      write: _write,
      channelCount: channelCount,
    );
    final channelGateway = ScpiChannelSettingsGateway(
      query: _query,
      write: _write,
      channelCount: channelCount,
    );
    final triggerDriver = TriggerDriver(
      query: _query,
      write: (command) async {
        await _write(command);
        return true;
      },
    );

    final warnings = <String>[];

    final AcquisitionSnapshot acquisition = await acquisitionGateway.read();
    warnings.addAll(acquisition.warnings);

    final channels = <Map<String, dynamic>>[];
    for (var channel = 1; channel <= channelCount; channel++) {
      try {
        final snapshot = await channelGateway.read(channel);
        warnings.addAll(snapshot.warnings);
        double? offsetVolts;
        try {
          offsetVolts = ScpiParser.parseValue(await _query('C$channel:OFST?'));
        } catch (error) {
          warnings.add('Channel $channel offset could not be read: $error');
        }
        final settings = snapshot.settings;
        channels.add({
          'channel': channel,
          'enabled': acquisition.activeChannels.contains(channel),
          'vdiv_volts_per_div': settings.vdiv,
          'offset_volts': offsetVolts,
          'coupling': settings.coupling.scpiToken,
          'probe_attenuation': settings.probeAttenuation,
          'bandwidth_limit': settings.bandwidthLimit,
          'invert': settings.invert,
          'unit': settings.unit.scpiToken,
          'skew_seconds': settings.skewSeconds,
        });
      } catch (error) {
        warnings.add('Channel $channel could not be read: $error');
        channels.add({
          'channel': channel,
          'enabled': acquisition.activeChannels.contains(channel),
          'error': '$error',
        });
      }
    }

    double? timebaseSeconds;
    try {
      timebaseSeconds = ScpiParser.parseValue(await _query('TDIV?'));
    } catch (error) {
      warnings.add('Timebase could not be read: $error');
    }

    Map<String, dynamic>? trigger;
    try {
      final snapshot = await triggerDriver.read();
      warnings.addAll(snapshot.warnings);
      final config = snapshot.config;
      trigger = {
        'type': snapshot.activeTypeToken,
        'source': config.source.scpiToken,
        'mode': config.mode.scpiToken,
        'coupling': config.coupling.scpiToken,
        'slope': config.slope.scpiToken,
        'level_volts': config.levelVolts,
        'holdoff_seconds': config.holdoffSeconds,
        'editable': snapshot.isEditable,
      };
    } catch (error) {
      warnings.add('Trigger could not be read: $error');
    }

    final settings = acquisition.settings;
    return {
      'channels': channels,
      'timebase': {
        'seconds_per_div': timebaseSeconds,
        'display': timebaseSeconds == null
            ? null
            : formatScpiTimebase(timebaseSeconds),
      },
      'trigger': trigger,
      'acquisition': {
        'mode': settings.mode.scpiToken,
        'mode_label': settings.mode.label,
        'average_count': settings.averageCount,
        'memory_depth': settings.memoryDepth,
        'interpolation': settings.interpolation.scpiToken,
        'interpolation_label': settings.interpolation.label,
        'active_channels': acquisition.activeChannels.toList()..sort(),
        'running': acquisition.running,
        'record_points': acquisition.recordPoints,
        'effective_memory_depth': acquisition.effectiveMemoryDepth,
        'memory_depth_options': acquisition.memoryDepthOptions,
      },
      'warnings': warnings,
      'channel_count': channelCount,
      'connected': deviceService.isOnline,
      'read_at': DateTime.now().toUtc().toIso8601String(),
    };
  }

  static const double minTimebaseSeconds = 1e-9;
  static const double maxTimebaseSeconds = 50;

  int _parseChannel(Object? raw, int channelCount) {
    if (raw is int) {
      if (raw >= 1 && raw <= channelCount) return raw;
    }
    if (raw is String) {
      final match = RegExp(
        r'^(?:CH)?\s*([1-4])$',
        caseSensitive: false,
      ).firstMatch(raw.trim());
      if (match != null) {
        final channel = int.parse(match.group(1)!);
        if (channel <= channelCount) return channel;
      }
    }
    throw ServiceValidationException(
      'Channel must be between CH1 and CH$channelCount on this instrument.',
    );
  }

  Future<int> _channelCount() async {
    final instrument = await deviceService.getInstrument();
    if (instrument == null) throw const DeviceOfflineException();
    return deviceService.identity?.channelCount ??
        await instrument.queryChannelCount() ??
        2;
  }

  Future<T> _writeJob<T>({
    required String label,
    required ScopeJobOrigin origin,
    required Future<T> Function() action,
  }) {
    return operations.run<T>(
      kind: ScopeJobKind.configuration,
      label: label,
      priority: ScopeJobPriority.user,
      origin: origin,
      allowDuringSession: false,
      action: (_) => action(),
    );
  }

  /// Enables or disables one analog channel trace with read-back.
  Future<Map<String, dynamic>> setChannelEnabled({
    required Object? channel,
    required bool enabled,
    ScopeJobOrigin origin = ScopeJobOrigin.system,
  }) {
    return _writeJob<Map<String, dynamic>>(
      label: 'Set channel state',
      origin: origin,
      action: () async {
        final channelCount = await _channelCount();
        final number = _parseChannel(channel, channelCount);
        await _write('C$number:TRA ${enabled ? 'ON' : 'OFF'}');
        final readback = await _query('C$number:TRA?');
        final actual = ScpiParser.tryParseStatus(readback);
        if (actual != enabled) {
          throw DeviceOperationException(
            'The scope did not accept C$number:TRA ${enabled ? 'ON' : 'OFF'} '
            '(read back: $readback).',
          );
        }
        return {'channel': 'CH$number', 'enabled': actual, 'verified': true};
      },
    );
  }

  ChannelSettingsGateway _channelGateway(int channelCount) =>
      ScpiChannelSettingsGateway(
        query: _query,
        write: _write,
        channelCount: channelCount,
      );

  Map<String, dynamic> _channelSettingsJson(ChannelSnapshot snapshot) {
    final settings = snapshot.settings;
    return {
      'channel': 'CH${settings.channel}',
      'vdiv_volts_per_div': settings.vdiv,
      'coupling': settings.coupling.scpiToken,
      'probe_attenuation': settings.probeAttenuation,
      'bandwidth_limit': settings.bandwidthLimit,
      'invert': settings.invert,
      'unit': settings.unit.scpiToken,
      'skew_seconds': settings.skewSeconds,
      'warnings': snapshot.warnings,
    };
  }

  /// Sets the vertical scale of one channel through the channel gateway.
  Future<Map<String, dynamic>> setChannelScale({
    required Object? channel,
    required double voltsPerDiv,
    ScopeJobOrigin origin = ScopeJobOrigin.system,
  }) {
    return _writeJob<Map<String, dynamic>>(
      label: 'Set channel scale',
      origin: origin,
      action: () async {
        final channelCount = await _channelCount();
        final number = _parseChannel(channel, channelCount);
        if (!voltsPerDiv.isFinite) {
          throw const ServiceValidationException(
            'The vertical scale must be a finite number.',
          );
        }
        final gateway = _channelGateway(channelCount);
        final current = await gateway.read(number);
        final updated = ChannelSettings(
          channel: current.settings.channel,
          coupling: current.settings.coupling,
          probeAttenuation: current.settings.probeAttenuation,
          bandwidthLimit: current.settings.bandwidthLimit,
          invert: current.settings.invert,
          unit: current.settings.unit,
          skewSeconds: current.settings.skewSeconds,
          vdiv: voltsPerDiv,
        );
        final validation = validateChannelSettings(updated);
        if (validation != null) {
          throw ServiceValidationException(validation);
        }
        final result = await gateway.apply(updated);
        if (result.errors.isNotEmpty) {
          throw DeviceOperationException(result.errors.join(' '));
        }
        return _channelSettingsJson(result.snapshot);
      },
    );
  }

  /// Sets the vertical offset of one channel with read-back.
  Future<Map<String, dynamic>> setChannelOffset({
    required Object? channel,
    required double offsetVolts,
    ScopeJobOrigin origin = ScopeJobOrigin.system,
  }) {
    return _writeJob<Map<String, dynamic>>(
      label: 'Set channel offset',
      origin: origin,
      action: () async {
        final channelCount = await _channelCount();
        final number = _parseChannel(channel, channelCount);
        if (!offsetVolts.isFinite) {
          throw const ServiceValidationException(
            'The channel offset must be a finite number.',
          );
        }
        final gateway = _channelGateway(channelCount);
        final current = await gateway.read(number);
        final vdiv = current.settings.vdiv;
        final maximum = maximumOffsetForVdiv(vdiv);
        if (offsetVolts.abs() > maximum) {
          throw ServiceValidationException(
            'The offset must be between -$maximum V and +$maximum V at '
            '$vdiv V/div.',
          );
        }
        final scpi = '${offsetVolts.toStringAsExponential(6)}V';
        await _write('C$number:OFST $scpi');
        final readback = ScpiParser.parseValue(await _query('C$number:OFST?'));
        final tolerance = math.max(0.01, vdiv * 0.01);
        if ((readback - offsetVolts).abs() > tolerance) {
          throw DeviceOperationException(
            'The scope did not accept the offset (read back $readback V).',
          );
        }
        return {
          'channel': 'CH$number',
          'offset_volts': readback,
          'vdiv_volts_per_div': vdiv,
          'verified': true,
        };
      },
    );
  }

  /// Sets the horizontal timebase (seconds per division) with read-back.
  Future<Map<String, dynamic>> setTimebase({
    required double secondsPerDiv,
    ScopeJobOrigin origin = ScopeJobOrigin.system,
  }) {
    return _writeJob<Map<String, dynamic>>(
      label: 'Set timebase',
      origin: origin,
      action: () async {
        if (!secondsPerDiv.isFinite ||
            secondsPerDiv < minTimebaseSeconds ||
            secondsPerDiv > maxTimebaseSeconds) {
          throw const ServiceValidationException(
            'The timebase must be between 1 ns/div and 50 s/div.',
          );
        }
        await _write('TDIV ${formatScpiTimebase(secondsPerDiv)}');
        final readback = ScpiParser.parseValue(await _query('TDIV?'));
        final tolerance = math.max(1e-12, secondsPerDiv * 0.02);
        if ((readback - secondsPerDiv).abs() > tolerance) {
          throw DeviceOperationException(
            'The scope did not accept the timebase '
            '(read back ${formatScpiTimebase(readback)}).',
          );
        }
        return {
          'seconds_per_div': readback,
          'display': formatScpiTimebase(readback),
          'verified': true,
        };
      },
    );
  }

  Map<String, dynamic> _triggerJson(TriggerSnapshot snapshot) {
    final config = snapshot.config;
    return {
      'type': snapshot.activeTypeToken,
      'source': config.source.scpiToken,
      'mode': config.mode.scpiToken,
      'coupling': config.coupling.scpiToken,
      'slope': config.slope.scpiToken,
      'level_volts': config.levelVolts,
      'holdoff_seconds': config.holdoffSeconds,
      'editable': snapshot.isEditable,
      'warnings': snapshot.warnings,
    };
  }

  /// Configures the edge trigger. Unspecified fields keep their current
  /// value; the result is read back and verified by the driver.
  Future<Map<String, dynamic>> setTrigger({
    String? source,
    String? mode,
    String? slope,
    String? coupling,
    double? levelVolts,
    ScopeJobOrigin origin = ScopeJobOrigin.system,
  }) {
    return _writeJob<Map<String, dynamic>>(
      label: 'Set trigger',
      origin: origin,
      action: () async {
        final channelCount = await _channelCount();
        TriggerSource? parsedSource;
        if (source != null) {
          final normalized = source.trim().toUpperCase();
          final number = normalized.startsWith('CH')
              ? int.tryParse(normalized.substring(2))
              : null;
          if (number == null || number < 1 || number > channelCount) {
            throw ServiceValidationException(
              'Trigger source must be between CH1 and CH$channelCount.',
            );
          }
          parsedSource = TriggerSource.values[number - 1];
        }
        TriggerMode? parsedMode;
        if (mode != null) {
          parsedMode = switch (mode.trim().toLowerCase()) {
            'auto' => TriggerMode.auto,
            'normal' => TriggerMode.normal,
            'single' => TriggerMode.single,
            _ => null,
          };
          if (parsedMode == null) {
            throw const ServiceValidationException(
              'Trigger mode must be auto, normal or single.',
            );
          }
        }
        TriggerSlope? parsedSlope;
        if (slope != null) {
          parsedSlope = switch (slope.trim().toLowerCase()) {
            'rising' || 'positive' || 'pos' => TriggerSlope.rising,
            'falling' || 'negative' || 'neg' => TriggerSlope.falling,
            _ => null,
          };
          if (parsedSlope == null) {
            throw const ServiceValidationException(
              'Trigger slope must be rising or falling.',
            );
          }
        }
        TriggerCoupling? parsedCoupling;
        if (coupling != null) {
          parsedCoupling = switch (coupling.trim().toLowerCase()) {
            'dc' => TriggerCoupling.dc,
            'ac' => TriggerCoupling.ac,
            'lfrej' || 'lf_reject' => TriggerCoupling.lfReject,
            'hfrej' || 'hf_reject' => TriggerCoupling.hfReject,
            _ => null,
          };
          if (parsedCoupling == null) {
            throw const ServiceValidationException(
              'Trigger coupling must be dc, ac, lf_reject or hf_reject.',
            );
          }
        }
        if (levelVolts != null && !levelVolts.isFinite) {
          throw const ServiceValidationException(
            'The trigger level must be a finite number.',
          );
        }

        final driver = TriggerDriver(
          query: _query,
          write: (command) async {
            await _write(command);
            return true;
          },
        );
        final current = await driver.read();
        final config = current.config.copyWith(
          type: TriggerType.edge,
          source: parsedSource,
          mode: parsedMode,
          slope: parsedSlope,
          coupling: parsedCoupling,
          levelVolts: levelVolts,
        );
        final effectiveSource = config.source;
        TriggerLevelBounds? bounds;
        if (effectiveSource.isAnalogChannel) {
          final number = effectiveSource.index + 1;
          final channelSnapshot = await _channelGateway(
            channelCount,
          ).read(number);
          double? offset;
          try {
            offset = ScpiParser.parseValue(await _query('C$number:OFST?'));
          } catch (_) {
            offset = null;
          }
          bounds = TriggerLevelBounds.forChannel(
            offsetVolts: offset,
            voltsPerDiv: channelSnapshot.settings.vdiv,
            levelVolts: config.levelVolts,
          );
        }
        final validation = config.validate(levelBounds: bounds);
        if (validation.isNotEmpty) {
          throw ServiceValidationException(
            validation.map((error) => error.message).join(' '),
          );
        }
        final result = await driver.apply(
          config,
          analogChannelCount: channelCount,
        );
        if (!result.success) {
          throw DeviceOperationException(result.errors.join(' '));
        }
        final verified = result.verified ?? await driver.read();
        return _triggerJson(verified);
      },
    );
  }
}
