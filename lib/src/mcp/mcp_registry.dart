import 'dart:convert';

import 'package:mcp_dart/mcp_dart.dart';

import '../app/scope_runtime.dart';
import '../instrument/scope_worker_queue.dart';
import '../services/service_exceptions.dart';
import 'mcp_activity_log.dart';
import 'mcp_auth.dart';
import 'mcp_errors.dart';
import 'measurement_prompts.dart';

/// Builds an [McpServer] bound to one authenticated token's permissions.
///
/// Handlers only validate input, enforce scopes and translate service results
/// into MCP content. All device work stays in the application services.
class McpRegistry {
  McpRegistry({required this.runtime, required this.activityLog});

  final ScopeRuntime runtime;
  final McpActivityLog activityLog;

  static const String serverName = 'sdsremote';
  static const String serverVersion = '0.6.0';

  McpServer createServer({
    required McpAuthContext auth,
    required String clientLabel,
  }) {
    final server = McpServer(
      const Implementation(name: serverName, version: serverVersion),
    );
    _registerDeviceTools(server, auth, clientLabel);
    _registerConfigurationTools(server, auth, clientLabel);
    _registerAcquisitionTools(server, auth, clientLabel);
    _registerMeasurementTools(server, auth, clientLabel);
    _registerSpectrumTools(server, auth, clientLabel);
    _registerReferenceTools(server, auth, clientLabel);
    _registerDigitalTools(server, auth, clientLabel);
    _registerDeviceResources(server, auth, clientLabel);
    _registerAcquisitionResources(server, auth, clientLabel);
    _registerSpectrumResources(server, auth, clientLabel);
    _registerReferenceResources(server, auth, clientLabel);
    _registerDigitalResources(server, auth, clientLabel);
    _registerPrompts(server, auth, clientLabel);
    return server;
  }

  void _registerDeviceTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'get_device_info',
      description:
          'Return manufacturer, model, serial number, firmware version and '
          'connection details of the configured oscilloscope. Works while the '
          'device is offline; unavailable identity fields are null.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: const {},
        required: const [],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_device_info',
        scope: McpScope.readOnly,
        action: () async => runtime.device.readInfo(),
      ),
    );

    server.registerTool(
      'get_device_status',
      description:
          'Return the connection status, active and pending device operations, '
          'exclusive operation sessions (for example macro playback) and '
          'recent errors. Works while the oscilloscope is offline.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: const {},
        required: const [],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_device_status',
        scope: McpScope.readOnly,
        action: () async => runtime.deviceStatusJson(),
      ),
    );

    server.registerTool(
      'get_configuration',
      description:
          'Read the current oscilloscope configuration: channels with '
          'vertical scale, offset and coupling, timebase, trigger and '
          'acquisition settings. Requires a connected oscilloscope.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: const {},
        required: const [],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_configuration',
        scope: McpScope.readOnly,
        action: () =>
            runtime.configuration.readConfiguration(origin: ScopeJobOrigin.mcp),
      ),
    );
  }

  void _registerConfigurationTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'set_channel',
      description:
          'Enable or disable one analog channel trace. The new state is read '
          'back from the instrument. Requires the device_control permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'channel': JsonSchema.string(
            description: 'Channel name: CH1, CH2, CH3 or CH4.',
          ),
          'enabled': JsonSchema.boolean(
            description: 'Whether the channel trace is enabled.',
          ),
        },
        required: const ['channel', 'enabled'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'set_channel',
        scope: McpScope.deviceControl,
        action: () => runtime.configuration.setChannelEnabled(
          channel: _stringArg(args, 'channel'),
          enabled: _boolArg(args, 'enabled'),
          origin: ScopeJobOrigin.mcp,
        ),
      ),
    );

    server.registerTool(
      'set_channel_scale',
      description:
          'Set the vertical scale (volts per division) of one analog channel. '
          'The value is validated against the channel limits and read back '
          'from the instrument. Requires the device_control permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'channel': JsonSchema.string(
            description: 'Channel name: CH1, CH2, CH3 or CH4.',
          ),
          'volts_per_div': JsonSchema.number(
            description: 'Vertical scale in volts per division.',
          ),
        },
        required: const ['channel', 'volts_per_div'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'set_channel_scale',
        scope: McpScope.deviceControl,
        action: () => runtime.configuration.setChannelScale(
          channel: _stringArg(args, 'channel'),
          voltsPerDiv: _numberArg(args, 'volts_per_div'),
          origin: ScopeJobOrigin.mcp,
        ),
      ),
    );

    server.registerTool(
      'set_channel_offset',
      description:
          'Set the vertical offset (volts) of one analog channel. The value is '
          'validated against the current vertical scale and read back. '
          'Requires the device_control permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'channel': JsonSchema.string(
            description: 'Channel name: CH1, CH2, CH3 or CH4.',
          ),
          'offset_volts': JsonSchema.number(
            description: 'Vertical offset in volts.',
          ),
        },
        required: const ['channel', 'offset_volts'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'set_channel_offset',
        scope: McpScope.deviceControl,
        action: () => runtime.configuration.setChannelOffset(
          channel: _stringArg(args, 'channel'),
          offsetVolts: _numberArg(args, 'offset_volts'),
          origin: ScopeJobOrigin.mcp,
        ),
      ),
    );

    server.registerTool(
      'set_timebase',
      description:
          'Set the horizontal timebase in seconds per division (1 ns/div to '
          '50 s/div). The value is read back from the instrument. Requires the '
          'device_control permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'seconds_per_div': JsonSchema.number(
            description: 'Timebase in seconds per division.',
          ),
        },
        required: const ['seconds_per_div'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'set_timebase',
        scope: McpScope.deviceControl,
        action: () => runtime.configuration.setTimebase(
          secondsPerDiv: _numberArg(args, 'seconds_per_div'),
          origin: ScopeJobOrigin.mcp,
        ),
      ),
    );

    server.registerTool(
      'set_trigger',
      description:
          'Configure the edge trigger. Omitted fields keep their current '
          'value. The trigger level is validated against the source channel '
          'and the result is read back. Requires the device_control permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'source': JsonSchema.string(
            description: 'Trigger source: CH1, CH2, CH3 or CH4.',
          ),
          'mode': JsonSchema.string(
            description: 'Trigger mode: auto, normal or single.',
          ),
          'slope': JsonSchema.string(
            description: 'Edge slope: rising or falling.',
          ),
          'coupling': JsonSchema.string(
            description: 'Coupling: dc, ac, lf_reject or hf_reject.',
          ),
          'level_volts': JsonSchema.number(
            description: 'Trigger level in volts.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'set_trigger',
        scope: McpScope.deviceControl,
        action: () => runtime.configuration.setTrigger(
          source: _optionalStringArg(args, 'source'),
          mode: _optionalStringArg(args, 'mode'),
          slope: _optionalStringArg(args, 'slope'),
          coupling: _optionalStringArg(args, 'coupling'),
          levelVolts: _optionalNumberArg(args, 'level_volts'),
          origin: ScopeJobOrigin.mcp,
        ),
      ),
    );
  }

  void _registerAcquisitionTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'acquire_waveform',
      description:
          'Capture a waveform from the oscilloscope and return an acquisition '
          'ID with metadata. Data is read separately in bounded chunks with '
          'get_waveform_data or resources. Requires the acquisition permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'channels': JsonSchema.array(
            items: JsonSchema.string(),
            minItems: 1,
            maxItems: 4,
            description:
                'Channels to capture, for example ["CH1", "CH2"]. '
                'Defaults to all enabled analog channels.',
          ),
          'sparse': JsonSchema.boolean(
            description:
                'True (default) transfers the chart-sized sparsed record; '
                'false transfers the full acquisition memory.',
          ),
          'full_memory': JsonSchema.boolean(
            description: 'Explicit full-memory request; overrides sparse.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'acquire_waveform',
        scope: McpScope.acquisition,
        action: () async {
          final channels = _channelsArg(args['channels']);
          final sparse = _optionalBoolArg(args, 'sparse') ?? true;
          final fullMemory = _optionalBoolArg(args, 'full_memory') ?? !sparse;
          final capture = await runtime.acquisition.acquire(
            channels: channels,
            fullMemory: fullMemory,
            origin: ScopeJobOrigin.mcp,
          );
          return capture.record.metadataJson();
        },
      ),
    );

    server.registerTool(
      'get_waveform_metadata',
      description:
          'Return metadata of a stored acquisition (or the latest one): '
          'timebase, sample rate, sparsing and per-channel record size.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_waveform_metadata',
        scope: McpScope.acquisition,
        action: () async => runtime.waveforms.metadata(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
        ),
      ),
    );

    server.registerTool(
      'get_waveform_data',
      description:
          'Read a bounded chunk of time/voltage samples of one channel. '
          'The maximum count is 4096; use next_start_index for pagination. '
          'Requires the acquisition permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channel': JsonSchema.string(
            description: 'Channel name, for example CH1.',
          ),
          'start_index': JsonSchema.integer(
            description: 'First sample index (0-based, default 0).',
          ),
          'count': JsonSchema.integer(
            description: 'Samples to read (1..4096, default 1000).',
          ),
          'stride': JsonSchema.integer(
            description: 'Return every stride-th sample (default 1).',
          ),
        },
        required: const ['channel'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_waveform_data',
        scope: McpScope.acquisition,
        action: () async => runtime.waveforms.waveformData(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channel: _stringArg(args, 'channel'),
          startIndex: _optionalIntArg(args, 'start_index') ?? 0,
          count: _optionalIntArg(args, 'count'),
          stride: _optionalIntArg(args, 'stride') ?? 1,
        ),
      ),
    );

    server.registerTool(
      'cancel_acquisition',
      description:
          'Request cancellation of a running acquisition by its acquisition '
          'ID. Returns whether a cancellation was requested.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID returned or started earlier.',
          ),
        },
        required: const ['acquisition_id'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'cancel_acquisition',
        scope: McpScope.acquisition,
        action: () async {
          final id = _stringArg(args, 'acquisition_id');
          final cancelled = runtime.acquisition.cancel(id);
          return {
            'acquisition_id': id,
            'cancel_requested': cancelled,
            'running': runtime.acquisition.isRunning(id),
          };
        },
      ),
    );

    server.registerTool(
      'get_latest_acquisition',
      description:
          'Return the metadata of the latest completed acquisition and its '
          'acquisition ID, or available=false when none exists.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: const {},
        required: const [],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_latest_acquisition',
        scope: McpScope.acquisition,
        action: () async => runtime.waveforms.latestMetadata(),
      ),
    );
  }

  void _registerMeasurementTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'get_measurements',
      description:
          'Return the computed time-domain measurements of a stored '
          'acquisition (or the latest one), optionally for one channel. '
          'Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channel': JsonSchema.string(
            description: 'Optional channel filter, for example CH1.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_measurements',
        scope: McpScope.analysis,
        action: () async => runtime.measurements.getMeasurements(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channel: _optionalStringArg(args, 'channel'),
        ),
      ),
    );

    for (final definition in _singleMeasurements) {
      server.registerTool(
        definition.toolName,
        description:
            'Return the ${definition.label} of one channel from a stored '
            'acquisition (or the latest one). Requires the analysis '
            'permission.',
        inputSchema: JsonSchema.object(
          additionalProperties: false,
          properties: {
            'acquisition_id': JsonSchema.string(
              description:
                  'Acquisition ID; defaults to the latest acquisition.',
            ),
            'channel': JsonSchema.string(
              description: 'Channel name, for example CH1 (default CH1).',
            ),
          },
        ),
        callback: (args, extra) => _runTool(
          auth: auth,
          clientLabel: clientLabel,
          name: definition.toolName,
          scope: McpScope.analysis,
          action: () async => runtime.measurements.singleMeasurement(
            acquisitionId: _optionalStringArg(args, 'acquisition_id'),
            channel: _optionalStringArg(args, 'channel'),
            measurement: definition.measurement,
          ),
        ),
      );
    }

    server.registerTool(
      'measure_cursors',
      description:
          'Compute X/Y cursor readouts (times, voltage values, delta and '
          'frequency) for a stored acquisition. Cursor positions are relative '
          'coordinates (0..1) in the waveform display; X cursors use timebase '
          'and trigger delay, Y cursors use the selected channel scale. '
          'Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channel': JsonSchema.string(
            description:
                'Channel whose vertical scale is used: CH1..CH4 (default CH1).',
          ),
          'cursors_x': JsonSchema.boolean(
            description: 'Compute the X cursor time readouts (default true).',
          ),
          'cursors_y': JsonSchema.boolean(
            description:
                'Compute the Y cursor voltage readouts (default true).',
          ),
          'cursor_x1': JsonSchema.number(
            description: 'First X cursor position 0..1 (default 0.25).',
          ),
          'cursor_x2': JsonSchema.number(
            description: 'Second X cursor position 0..1 (default 0.75).',
          ),
          'cursor_y1': JsonSchema.number(
            description: 'First Y cursor position 0..1 (default 0.25).',
          ),
          'cursor_y2': JsonSchema.number(
            description: 'Second Y cursor position 0..1 (default 0.75).',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'measure_cursors',
        scope: McpScope.analysis,
        action: () async => runtime.measurements.measureCursors(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channel: _optionalStringArg(args, 'channel'),
          cursorsX: _optionalBoolArg(args, 'cursors_x') ?? true,
          cursorsY: _optionalBoolArg(args, 'cursors_y') ?? true,
          cursorX1: _optionalNumberArg(args, 'cursor_x1') ?? 0.25,
          cursorX2: _optionalNumberArg(args, 'cursor_x2') ?? 0.75,
          cursorY1: _optionalNumberArg(args, 'cursor_y1') ?? 0.25,
          cursorY2: _optionalNumberArg(args, 'cursor_y2') ?? 0.75,
        ),
      ),
    );
  }

  void _registerSpectrumTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'analyze_spectrum',
      description:
          'Compute the FFT of a stored acquisition (or the latest one) and '
          'return trace summaries with peaks and distortion metrics. The full '
          'bin data is read with get_spectrum. Requires the analysis '
          'permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channels': JsonSchema.array(
            items: JsonSchema.string(),
            minItems: 1,
            maxItems: 4,
            description: 'Optional channel filter, for example ["CH1"].',
          ),
          'window': JsonSchema.string(
            description:
                'Window: rectangular, hann, hamming, blackmanHarris or '
                'flatTop (default hann).',
          ),
          'fft_size': JsonSchema.integer(
            description:
                'FFT size (power of two) or 0 for automatic (default 0).',
          ),
          'unit': JsonSchema.string(
            description:
                'Level unit: dbfs (default), dbv, dbm50, psdDbmPerHz or '
                'psdV2PerHz.',
          ),
          'remove_dc': JsonSchema.boolean(
            description: 'Subtract the mean before windowing (default true).',
          ),
          'welch': JsonSchema.boolean(
            description: 'Average overlapping segments (default false).',
          ),
          'peak_count': JsonSchema.integer(
            description: 'Number of automatic peaks (1..20, default 5).',
          ),
          'harmonic_count': JsonSchema.integer(
            description: 'Harmonics analysed for THD (1..50, default 10).',
          ),
          'averaging': JsonSchema.string(
            description: 'off (default), average, peakHold or minHold.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'analyze_spectrum',
        scope: McpScope.analysis,
        action: () async => runtime.spectrum.analyzeSummary(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channels: _channelsArg(args['channels']),
          window: _optionalStringArg(args, 'window'),
          fftSize: _optionalIntArg(args, 'fft_size') ?? 0,
          unit: _optionalStringArg(args, 'unit'),
          removeDc: _optionalBoolArg(args, 'remove_dc') ?? true,
          welch: _optionalBoolArg(args, 'welch') ?? false,
          peakCount: _optionalIntArg(args, 'peak_count') ?? 5,
          harmonicCount: _optionalIntArg(args, 'harmonic_count') ?? 10,
          averaging: _optionalStringArg(args, 'averaging'),
        ),
      ),
    );

    server.registerTool(
      'get_spectrum',
      description:
          'Read a bounded chunk of spectrum bins for one channel of an '
          'acquisition. Uses the last analysis for that acquisition or '
          'computes a default one. Maximum count is 4096. Requires the '
          'analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channel': JsonSchema.string(
            description: 'Channel name, for example CH1 (default CH1).',
          ),
          'start_bin': JsonSchema.integer(
            description: 'First bin index (default 0).',
          ),
          'count': JsonSchema.integer(
            description: 'Bins to read (1..4096, default 1000).',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_spectrum',
        scope: McpScope.analysis,
        action: () async => runtime.spectrum.getSpectrumData(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channel: _optionalStringArg(args, 'channel'),
          startBin: _optionalIntArg(args, 'start_bin') ?? 0,
          count: _optionalIntArg(args, 'count'),
        ),
      ),
    );

    server.registerTool(
      'get_spectrum_peaks',
      description:
          'Return the detected spectrum peaks of one or all channels of a '
          'stored acquisition. Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channel': JsonSchema.string(
            description: 'Optional channel filter, for example CH1.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_spectrum_peaks',
        scope: McpScope.analysis,
        action: () async => runtime.spectrum.getPeaks(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channel: _optionalStringArg(args, 'channel'),
        ),
      ),
    );
  }

  void _registerReferenceTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'set_reference_waveform',
      description:
          'Load the active reference waveform either from a stored '
          'acquisition channel (acquisition_id + channel) or from waveform '
          'CSV text (csv). The reference is kept in memory for comparison '
          'with live acquisitions. Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description:
                'Stored acquisition ID to use as reference; defaults to the '
                'latest acquisition when csv is omitted.',
          ),
          'channel': JsonSchema.string(
            description:
                'Reference channel: CH1..CH4 (default: first acquired '
                'channel, or first channel in the CSV).',
          ),
          'csv': JsonSchema.string(
            description:
                'Waveform CSV text with header Time (s),CH1 (V),CH2 (V) '
                '(optionally CH3/CH4) and optional # comment metadata.',
          ),
          'label': JsonSchema.string(
            description: 'Optional human-readable reference label.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'set_reference_waveform',
        scope: McpScope.analysis,
        action: () async {
          final csv = _optionalStringArg(args, 'csv');
          final acquisitionId = _optionalStringArg(args, 'acquisition_id');
          if (csv != null && acquisitionId != null) {
            throw const ServiceValidationException(
              'Use either acquisition_id or csv, not both.',
            );
          }
          final channel = _optionalStringArg(args, 'channel');
          final label = _optionalStringArg(args, 'label');
          if (csv != null) {
            return runtime.references.setFromCsv(
              csvContent: csv,
              channel: channel,
              label: label,
            );
          }
          return runtime.references.setFromAcquisition(
            acquisitionId: acquisitionId,
            channel: channel,
            label: label,
          );
        },
      ),
    );

    server.registerTool(
      'get_reference_metadata',
      description:
          'Return metadata of the loaded reference waveform (source, sample '
          'count, timing metadata, vertical settings and measurements). '
          'Reports available=false when no reference is loaded.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: const {},
        required: const [],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_reference_metadata',
        scope: McpScope.analysis,
        action: () async => runtime.references.latestMetadata(),
      ),
    );

    server.registerTool(
      'get_reference_data',
      description:
          'Read a bounded chunk of time/voltage samples of the loaded '
          'reference waveform. Maximum count is 4096; use next_start_index '
          'for pagination. Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'start_index': JsonSchema.integer(
            description: 'First sample index (0-based, default 0).',
          ),
          'count': JsonSchema.integer(
            description: 'Samples to read (1..4096, default 1000).',
          ),
          'stride': JsonSchema.integer(
            description: 'Return every stride-th sample (default 1).',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_reference_data',
        scope: McpScope.analysis,
        action: () async => runtime.references.waveformData(
          startIndex: _optionalIntArg(args, 'start_index') ?? 0,
          count: _optionalIntArg(args, 'count'),
          stride: _optionalIntArg(args, 'stride') ?? 1,
        ),
      ),
    );

    server.registerTool(
      'compare_with_reference',
      description:
          'Compare a stored acquisition channel with the loaded reference '
          'waveform and return deviation metrics, timing mismatches and '
          'optional mask-test results. Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'acquisition_id': JsonSchema.string(
            description: 'Acquisition ID; defaults to the latest acquisition.',
          ),
          'channel': JsonSchema.string(
            description: 'Channel to compare: CH1..CH4.',
          ),
          'offset_x_divisions': JsonSchema.number(
            description: 'Manual horizontal reference offset in divisions.',
          ),
          'offset_y_divisions': JsonSchema.number(
            description: 'Manual vertical reference offset in divisions.',
          ),
          'mask_enabled': JsonSchema.boolean(
            description: 'Evaluate the software mask test (default false).',
          ),
          'mask_use_percent': JsonSchema.boolean(
            description:
                'Mask tolerance is a percentage of reference Vpp (default '
                'true).',
          ),
          'mask_tolerance_value': JsonSchema.number(
            description: 'Mask tolerance value (percent or volts, default 5).',
          ),
          'mask_time_tolerance_seconds': JsonSchema.number(
            description:
                'Optional horizontal mask tolerance in seconds (default 0).',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'compare_with_reference',
        scope: McpScope.analysis,
        action: () async => runtime.references.compare(
          acquisitionId: _optionalStringArg(args, 'acquisition_id'),
          channel: _optionalStringArg(args, 'channel'),
          offsetXDivisions: _optionalNumberArg(args, 'offset_x_divisions') ?? 0,
          offsetYDivisions: _optionalNumberArg(args, 'offset_y_divisions') ?? 0,
          maskEnabled: _optionalBoolArg(args, 'mask_enabled') ?? false,
          maskUsePercent: _optionalBoolArg(args, 'mask_use_percent') ?? true,
          maskToleranceValue:
              _optionalNumberArg(args, 'mask_tolerance_value') ?? 5,
          maskTimeToleranceSeconds:
              _optionalNumberArg(args, 'mask_time_tolerance_seconds') ?? 0,
        ),
      ),
    );

    server.registerTool(
      'clear_reference_waveform',
      description:
          'Remove the loaded reference waveform. Returns whether a reference '
          'was cleared.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: const {},
        required: const [],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'clear_reference_waveform',
        scope: McpScope.analysis,
        action: () async => {'cleared': runtime.references.clear()},
      ),
    );
  }

  void _registerDigitalTools(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerTool(
      'acquire_digital',
      description:
          'Enable digital mode and the selected digital line traces, acquire '
          'the digital channels and return a digital acquisition ID with '
          'metadata. Requires the acquisition permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'channels': JsonSchema.array(
            items: JsonSchema.string(),
            minItems: 1,
            maxItems: 16,
            description:
                'Digital lines to acquire, for example ["D0", "D1"]. '
                'Defaults to all D0–D15.',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'acquire_digital',
        scope: McpScope.acquisition,
        action: () async => runtime.digital.acquire(
          channels: _digitalChannelsArg(args['channels']),
          origin: ScopeJobOrigin.mcp,
        ),
      ),
    );

    server.registerTool(
      'decode_protocol',
      description:
          'Decode a digital protocol for a stored digital acquisition (or the '
          'latest one). Without protocol, the protocol detectors choose the '
          'best candidate. With protocol and a channels map of role names to '
          'digital lines, the assignment is decoded explicitly. Requires the '
          'analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'digital_id': JsonSchema.string(
            description:
                'Digital acquisition ID; defaults to the latest digital '
                'acquisition.',
          ),
          'protocol': JsonSchema.string(
            description:
                'Protocol: i2c, spi, i2s, uart, can or canFd. Optional; '
                'omit for automatic detection.',
          ),
          'channels': JsonSchema.object(
            description:
                'Manual role assignment, for example {"scl": "D0", '
                '"sda": "D1"}. Role names follow the protocol roles.',
          ),
          'settings': JsonSchema.object(
            description:
                'Protocol-specific decoder settings as key/value pairs.',
          ),
          'max_items': JsonSchema.integer(
            description: 'Decoded items to return (1..500, default 100).',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'decode_protocol',
        scope: McpScope.analysis,
        action: () async => runtime.digital.decodeProtocol(
          digitalId: _optionalStringArg(args, 'digital_id'),
          protocol: _optionalStringArg(args, 'protocol'),
          channels: _optionalMapArg(args, 'channels'),
          settings: _optionalMapArg(args, 'settings'),
          maxItems: _optionalIntArg(args, 'max_items') ?? 100,
        ),
      ),
    );

    server.registerTool(
      'get_decoded_frames',
      description:
          'Read a bounded page of decoded protocol items for a digital '
          'acquisition. Uses the last decode for that acquisition or runs '
          'automatic detection. Maximum count is 1000. Requires the analysis '
          'permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'digital_id': JsonSchema.string(
            description:
                'Digital acquisition ID; defaults to the latest digital '
                'acquisition.',
          ),
          'start_index': JsonSchema.integer(
            description: 'First decoded item index (default 0).',
          ),
          'count': JsonSchema.integer(
            description: 'Items to return (1..1000, default 100).',
          ),
        },
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'get_decoded_frames',
        scope: McpScope.analysis,
        action: () async => runtime.digital.getDecodedFrames(
          digitalId: _optionalStringArg(args, 'digital_id'),
          startIndex: _optionalIntArg(args, 'start_index') ?? 0,
          count: _optionalIntArg(args, 'count'),
        ),
      ),
    );

    server.registerTool(
      'analyze_timing',
      description:
          'Analyze the timing of one digital line: edge counts, frequency, '
          'period, pulse widths and duty cycle of a stored digital '
          'acquisition. Requires the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'digital_id': JsonSchema.string(
            description:
                'Digital acquisition ID; defaults to the latest digital '
                'acquisition.',
          ),
          'channel': JsonSchema.string(
            description: 'Digital line, for example D0.',
          ),
          'edge': JsonSchema.string(
            description:
                'Edge polarity for period analysis: rising (default), '
                'falling or both.',
          ),
          'start_seconds': JsonSchema.number(
            description: 'Optional analysis window start in seconds.',
          ),
          'end_seconds': JsonSchema.number(
            description: 'Optional analysis window end in seconds.',
          ),
        },
        required: const ['channel'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'analyze_timing',
        scope: McpScope.analysis,
        action: () async => runtime.digital.analyzeTiming(
          digitalId: _optionalStringArg(args, 'digital_id'),
          channel: _stringArg(args, 'channel'),
          edge: _optionalStringArg(args, 'edge') ?? 'rising',
          startSeconds: _optionalNumberArg(args, 'start_seconds'),
          endSeconds: _optionalNumberArg(args, 'end_seconds'),
        ),
      ),
    );

    server.registerTool(
      'measure_edge_delay',
      description:
          'Measure the time delay between edges of two digital lines (for '
          'example a clock and a data line). Returns delay statistics and '
          'sample pairs, or one selected edge pair with edge_index. Requires '
          'the analysis permission.',
      inputSchema: JsonSchema.object(
        additionalProperties: false,
        properties: {
          'digital_id': JsonSchema.string(
            description:
                'Digital acquisition ID; defaults to the latest digital '
                'acquisition.',
          ),
          'channel_a': JsonSchema.string(
            description: 'Reference line, for example D0.',
          ),
          'channel_b': JsonSchema.string(
            description: 'Compared line, for example D1.',
          ),
          'edge_a': JsonSchema.string(
            description: 'Reference edge: rising (default) or falling.',
          ),
          'edge_b': JsonSchema.string(
            description: 'Compared edge: rising (default) or falling.',
          ),
          'start_seconds': JsonSchema.number(
            description: 'Optional analysis window start in seconds.',
          ),
          'end_seconds': JsonSchema.number(
            description: 'Optional analysis window end in seconds.',
          ),
          'max_edges': JsonSchema.integer(
            description: 'Reference edges to analyze (default 100).',
          ),
          'edge_index': JsonSchema.integer(
            description:
                'Optional zero-based reference edge index for a single pair.',
          ),
        },
        required: const ['channel_a', 'channel_b'],
      ),
      callback: (args, extra) => _runTool(
        auth: auth,
        clientLabel: clientLabel,
        name: 'measure_edge_delay',
        scope: McpScope.analysis,
        action: () async => runtime.digital.measureEdgeDelay(
          digitalId: _optionalStringArg(args, 'digital_id'),
          channelA: _stringArg(args, 'channel_a'),
          channelB: _stringArg(args, 'channel_b'),
          edgeA: _optionalStringArg(args, 'edge_a') ?? 'rising',
          edgeB: _optionalStringArg(args, 'edge_b') ?? 'rising',
          startSeconds: _optionalNumberArg(args, 'start_seconds'),
          endSeconds: _optionalNumberArg(args, 'end_seconds'),
          maxEdges: _optionalIntArg(args, 'max_edges') ?? 100,
          edgeIndex: _optionalIntArg(args, 'edge_index'),
        ),
      ),
    );
  }

  void _registerDeviceResources(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerResource(
      'device-status',
      'sds://device/status',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://device/status',
        uri: uri,
        scope: McpScope.readOnly,
        action: () async => runtime.deviceStatusJson(),
      ),
    );

    server.registerResource(
      'device-info',
      'sds://device/info',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://device/info',
        uri: uri,
        scope: McpScope.readOnly,
        action: () => runtime.device.readInfo(),
      ),
    );

    server.registerResource(
      'device-configuration',
      'sds://device/configuration',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://device/configuration',
        uri: uri,
        scope: McpScope.readOnly,
        action: () =>
            runtime.configuration.readConfiguration(origin: ScopeJobOrigin.mcp),
      ),
    );
  }

  void _registerAcquisitionResources(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerResource(
      'acquisition-latest',
      'sds://acquisitions/latest',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://acquisitions/latest',
        uri: uri,
        scope: McpScope.acquisition,
        action: () async =>
            runtime.waveforms.requireRecord(null).metadataJson(),
      ),
    );

    server.registerResourceTemplate(
      'acquisition-metadata',
      ResourceTemplateRegistration(
        'sds://acquisitions/{id}/metadata',
        listCallback: null,
      ),
      null,
      (uri, variables, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: uri.toString(),
        uri: uri,
        scope: McpScope.acquisition,
        action: () async => runtime.waveforms.metadata(
          acquisitionId: _pathAcquisitionId(uri, variables),
        ),
      ),
    );

    server.registerResourceTemplate(
      'acquisition-measurements',
      ResourceTemplateRegistration(
        'sds://acquisitions/{id}/measurements',
        listCallback: null,
      ),
      null,
      (uri, variables, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: uri.toString(),
        uri: uri,
        scope: McpScope.analysis,
        action: () async => runtime.measurements.getMeasurements(
          acquisitionId: _pathAcquisitionId(uri, variables),
        ),
      ),
    );

    server.registerResourceTemplate(
      'acquisition-waveform',
      ResourceTemplateRegistration(
        'sds://acquisitions/{id}/waveform/{channel}',
        listCallback: null,
      ),
      null,
      (uri, variables, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: uri.toString(),
        uri: uri,
        scope: McpScope.acquisition,
        action: () async {
          final query = uri.queryParameters;
          int? parse(String name) {
            final raw = query[name];
            if (raw == null) return null;
            final value = int.tryParse(raw);
            if (value == null) {
              throw ServiceValidationException(
                'Query parameter "$name" must be an integer.',
              );
            }
            return value;
          }

          return runtime.waveforms.waveformData(
            acquisitionId: _pathAcquisitionId(uri, variables),
            channel: _pathChannel(uri, variables),
            startIndex: parse('start') ?? 0,
            count: parse('count'),
            stride: parse('stride') ?? 1,
          );
        },
      ),
    );
  }

  void _registerSpectrumResources(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerResourceTemplate(
      'acquisition-spectrum',
      ResourceTemplateRegistration(
        'sds://acquisitions/{id}/spectrum',
        listCallback: null,
      ),
      null,
      (uri, variables, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: uri.toString(),
        uri: uri,
        scope: McpScope.analysis,
        action: () async => runtime.spectrum.resourceSummary(
          acquisitionId: _pathAcquisitionId(uri, variables),
        ),
      ),
    );
  }

  void _registerReferenceResources(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerResource(
      'reference-latest',
      'sds://reference/latest',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://reference/latest',
        uri: uri,
        scope: McpScope.analysis,
        action: () async => runtime.references.metadataJson(),
      ),
    );
  }

  void _registerDigitalResources(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    server.registerResource(
      'digital-latest-metadata',
      'sds://digital/latest/metadata',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://digital/latest/metadata',
        uri: uri,
        scope: McpScope.acquisition,
        action: () async => runtime.digital.requireRecord(null).metadataJson(),
      ),
    );

    server.registerResource(
      'digital-latest-decoded-frames',
      'sds://digital/latest/decoded-frames',
      null,
      (uri, extra) => _runResource(
        auth: auth,
        clientLabel: clientLabel,
        name: 'sds://digital/latest/decoded-frames',
        uri: uri,
        scope: McpScope.analysis,
        action: () => runtime.digital.latestDecodedFramesResource(),
      ),
    );
  }

  void _registerPrompts(
    McpServer server,
    McpAuthContext auth,
    String clientLabel,
  ) {
    for (final definition in measurementPrompts) {
      server.registerPrompt(
        definition.name,
        title: definition.title,
        description: definition.description,
        argsSchema: {
          for (final argument in definition.arguments)
            argument.name: PromptArgumentDefinition(
              description: argument.description,
              required: argument.required,
              type: String,
            ),
        },
        callback: (args, extra) => _runPrompt(
          auth: auth,
          clientLabel: clientLabel,
          name: definition.name,
          scope: definition.scope,
          action: () async {
            final parsed = _promptArguments(args, definition.arguments);
            return GetPromptResult(
              description: definition.description,
              messages: [
                PromptMessage(
                  role: PromptMessageRole.user,
                  content: TextContent(text: definition.build(parsed)),
                ),
              ],
            );
          },
        ),
      );
    }
  }

  Future<GetPromptResult> _runPrompt({
    required McpAuthContext auth,
    required String clientLabel,
    required String name,
    required McpScope scope,
    required Future<GetPromptResult> Function() action,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      auth.require(scope);
      final result = await action();
      activityLog.log(
        event: 'prompt',
        success: true,
        tokenId: auth.tokenId,
        name: '$name ($clientLabel)',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return result;
    } on Object catch (error) {
      final mcpError = McpException.from(error);
      activityLog.log(
        event: 'prompt',
        success: false,
        tokenId: auth.tokenId,
        name: '$name ($clientLabel)',
        durationMs: stopwatch.elapsedMilliseconds,
        errorCode: mcpError.code,
      );
      throw McpError(-32603, mcpError.message, mcpError.toJson());
    }
  }

  Map<String, String> _promptArguments(
    Map<String, dynamic>? args,
    List<McpPromptArgument> definitions,
  ) {
    final values = <String, String>{};
    for (final definition in definitions) {
      final raw = args?[definition.name];
      if (raw == null) {
        if (definition.required) {
          throw ServiceValidationException(
            'Prompt argument "${definition.name}" is required.',
          );
        }
        continue;
      }
      if (raw is! String) {
        throw ServiceValidationException(
          'Prompt argument "${definition.name}" must be a string.',
        );
      }
      final trimmed = raw.trim();
      if (trimmed.isEmpty) {
        if (definition.required) {
          throw ServiceValidationException(
            'Prompt argument "${definition.name}" must not be empty.',
          );
        }
        continue;
      }
      if (trimmed.length > 200 || trimmed.contains(RegExp(r'[\r\n\t]'))) {
        throw ServiceValidationException(
          'Prompt argument "${definition.name}" is too long or contains '
          'unsupported characters.',
        );
      }
      values[definition.name] = trimmed;
    }
    return values;
  }

  Future<CallToolResult> _runTool({
    required McpAuthContext auth,
    required String clientLabel,
    required String name,
    required McpScope scope,
    required Future<Map<String, dynamic>> Function() action,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      auth.require(scope);
      final result = await action();
      final text = jsonEncode(result);
      activityLog.log(
        event: 'tool',
        success: true,
        tokenId: auth.tokenId,
        name: '$name ($clientLabel)',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return CallToolResult(
        content: [TextContent(text: text)],
        structuredContent: result,
      );
    } on Object catch (error) {
      final mcpError = McpException.from(error);
      activityLog.log(
        event: 'tool',
        success: false,
        tokenId: auth.tokenId,
        name: '$name ($clientLabel)',
        durationMs: stopwatch.elapsedMilliseconds,
        errorCode: mcpError.code,
      );
      return CallToolResult(
        isError: true,
        content: [TextContent(text: jsonEncode(mcpError.toJson()))],
      );
    }
  }

  Future<ReadResourceResult> _runResource({
    required McpAuthContext auth,
    required String clientLabel,
    required String name,
    required Uri uri,
    required McpScope scope,
    required Future<Map<String, dynamic>> Function() action,
  }) async {
    final stopwatch = Stopwatch()..start();
    try {
      auth.require(scope);
      final result = await action();
      activityLog.log(
        event: 'resource',
        success: true,
        tokenId: auth.tokenId,
        name: '$name ($clientLabel)',
        durationMs: stopwatch.elapsedMilliseconds,
      );
      return ReadResourceResult(
        contents: [
          TextResourceContents(
            uri: uri.toString(),
            mimeType: 'application/json',
            text: jsonEncode(result),
          ),
        ],
      );
    } on Object catch (error) {
      final mcpError = McpException.from(error);
      activityLog.log(
        event: 'resource',
        success: false,
        tokenId: auth.tokenId,
        name: '$name ($clientLabel)',
        durationMs: stopwatch.elapsedMilliseconds,
        errorCode: mcpError.code,
      );
      throw McpError(-32603, mcpError.message, mcpError.toJson());
    }
  }
}

class _SingleMeasurement {
  const _SingleMeasurement({
    required this.toolName,
    required this.measurement,
    required this.label,
  });

  final String toolName;
  final String measurement;
  final String label;
}

const List<_SingleMeasurement> _singleMeasurements = [
  _SingleMeasurement(
    toolName: 'measure_frequency',
    measurement: 'frequency',
    label: 'frequency',
  ),
  _SingleMeasurement(
    toolName: 'measure_period',
    measurement: 'period',
    label: 'period',
  ),
  _SingleMeasurement(
    toolName: 'measure_vpp',
    measurement: 'vpp',
    label: 'peak-to-peak voltage',
  ),
  _SingleMeasurement(
    toolName: 'measure_rms',
    measurement: 'rms',
    label: 'RMS voltage',
  ),
  _SingleMeasurement(
    toolName: 'measure_mean',
    measurement: 'mean',
    label: 'mean voltage',
  ),
  _SingleMeasurement(
    toolName: 'measure_rise_time',
    measurement: 'rise_time',
    label: 'rise time',
  ),
  _SingleMeasurement(
    toolName: 'measure_fall_time',
    measurement: 'fall_time',
    label: 'fall time',
  ),
];

String _stringArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value is String) return value;
  throw ServiceValidationException('Argument "$name" must be a string.');
}

String? _optionalStringArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value == null) return null;
  if (value is String) return value;
  throw ServiceValidationException('Argument "$name" must be a string.');
}

bool _boolArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value is bool) return value;
  throw ServiceValidationException('Argument "$name" must be a boolean.');
}

bool? _optionalBoolArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value == null) return null;
  if (value is bool) return value;
  throw ServiceValidationException('Argument "$name" must be a boolean.');
}

double _numberArg(Map<String, dynamic> args, String name) {
  final value = _optionalNumberArg(args, name);
  if (value == null) {
    throw ServiceValidationException('Argument "$name" is required.');
  }
  return value;
}

double? _optionalNumberArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value == null) return null;
  if (value is num) return value.toDouble();
  throw ServiceValidationException('Argument "$name" must be a number.');
}

int? _optionalIntArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value == null) return null;
  if (value is int) return value;
  if (value is num && value == value.truncateToDouble()) return value.toInt();
  throw ServiceValidationException('Argument "$name" must be an integer.');
}

List<int>? _digitalChannelsArg(Object? raw) {
  if (raw == null) return null;
  if (raw is! List) {
    throw const ServiceValidationException(
      'Argument "channels" must be an array of digital line names.',
    );
  }
  final channels = <int>[];
  for (final item in raw) {
    if (item is! String) {
      throw const ServiceValidationException(
        'Each channel must be a string such as "D0".',
      );
    }
    final match = RegExp(
      r'^D\s*(\d{1,2})$',
      caseSensitive: false,
    ).firstMatch(item.trim());
    if (match == null) {
      throw ServiceValidationException('Unknown digital channel "$item".');
    }
    final channel = int.parse(match.group(1)!);
    if (channel < 0 || channel > 15) {
      throw ServiceValidationException('Unknown digital channel "$item".');
    }
    channels.add(channel);
  }
  return channels;
}

Map<String, dynamic>? _optionalMapArg(Map<String, dynamic> args, String name) {
  final value = args[name];
  if (value == null) return null;
  if (value is Map) {
    return Map<String, dynamic>.from(
      value.map((key, item) => MapEntry(key.toString(), item)),
    );
  }
  throw ServiceValidationException('Argument "$name" must be an object.');
}

List<int>? _channelsArg(Object? raw) {
  if (raw == null) return null;
  if (raw is! List) {
    throw const ServiceValidationException(
      'Argument "channels" must be an array of channel names.',
    );
  }
  final channels = <int>[];
  for (final item in raw) {
    if (item is! String) {
      throw const ServiceValidationException(
        'Each channel must be a string such as "CH1".',
      );
    }
    final match = RegExp(
      r'^CH\s*([1-4])$',
      caseSensitive: false,
    ).firstMatch(item.trim());
    if (match == null) {
      throw ServiceValidationException('Unknown channel "$item".');
    }
    channels.add(int.parse(match.group(1)!));
  }
  return channels;
}

String _pathAcquisitionId(Uri uri, Map<String, Object?> variables) {
  final segments = uri.pathSegments.where((segment) => segment.isNotEmpty);
  if (segments.isNotEmpty) return segments.first;
  return _templateVariable(variables, 'id');
}

String _pathChannel(Uri uri, Map<String, Object?> variables) {
  final segments = uri.pathSegments
      .where((segment) => segment.isNotEmpty)
      .toList();
  if (segments.length >= 3) {
    return segments[2].split('?').first;
  }
  return _templateVariable(variables, 'channel').split('?').first;
}

String _templateVariable(Map<String, Object?> variables, String name) {
  final value = variables[name];
  if (value is String && value.isNotEmpty) return value;
  if (value is List && value.isNotEmpty && value.first is String) {
    return value.first as String;
  }
  throw ServiceValidationException('Missing resource variable "$name".');
}
