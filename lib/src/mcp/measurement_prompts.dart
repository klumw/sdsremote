import 'mcp_auth.dart';

/// One optional or required argument of an MCP prompt template.
class McpPromptArgument {
  const McpPromptArgument({
    required this.name,
    required this.description,
    this.required = false,
  });

  final String name;
  final String description;
  final bool required;
}

/// Definition of one MCP prompt provided by SDS-Remote.
///
/// The prompt body is plain instruction text for an MCP client. It never
/// performs device work itself; the client follows the instructions with the
/// documented tools and resources, which enforce the same token scopes.
class McpPromptDefinition {
  const McpPromptDefinition({
    required this.name,
    required this.title,
    required this.description,
    required this.scope,
    required this.arguments,
    required this.build,
  });

  final String name;
  final String title;
  final String description;

  /// Permission required to read this prompt.
  final McpScope scope;

  final List<McpPromptArgument> arguments;

  /// Builds the user message for [arguments]. Values are already trimmed and
  /// validated by the registry.
  final String Function(Map<String, String> arguments) build;
}

String _channelOption(String? channel) {
  if (channel == null) return '';
  return ' Focus on channel $channel.';
}

String _acquisitionOption(String? acquisitionId) {
  if (acquisitionId == null) {
    return ' Use the latest acquisition, or call acquire_waveform first when '
        'no acquisition is available.';
  }
  return ' Use acquisition "$acquisitionId" (acquire a new waveform first if '
      'the ID is no longer available).';
}

String _protocolOption(String? protocol) {
  if (protocol == null) {
    return ' Let decode_protocol choose the best protocol candidate '
        'automatically.';
  }
  return ' Decode protocol "$protocol".';
}

String _buildInspectDevice(Map<String, String> arguments) {
  return 'Inspect the connected oscilloscope without changing any settings. '
      'Call get_device_info for identity and connection details, '
      'get_device_status for the online state, active operations and '
      'exclusive sessions, and get_configuration for channels, timebase, '
      'trigger and acquisition settings. Summarize the connection state, the '
      'instrument identity and any configuration warnings. If the device is '
      'offline, report which fields are unavailable instead of guessing.';
}

String _buildCaptureWaveform(Map<String, String> arguments) {
  final channels = arguments['channels'];
  final fullMemory = arguments['full_memory'];
  final channelText = channels == null
      ? 'Use the default enabled analog channels.'
      : 'Capture channels $channels.';
  final memoryText = fullMemory == 'true'
      ? 'Request full acquisition memory with full_memory=true and read the '
            'samples afterwards in bounded chunks.'
      : 'Use the default sparsed (chart-sized) transfer unless the user '
            'explicitly asks for full memory.';
  return 'Capture a waveform from the oscilloscope with acquire_waveform. '
      '$channelText $memoryText Report the returned acquisition ID, timebase, '
      'sample rate, sparsing and per-channel sample count. Read the waveform '
      'samples in chunks of at most 4096 points with get_waveform_data using '
      'next_start_index for pagination. Do not request unbounded sample '
      'arrays.';
}

String _buildMeasureWaveform(Map<String, String> arguments) {
  final channel = arguments['channel'];
  final acquisitionId = arguments['acquisition_id'];
  return 'Measure the waveform of the stored acquisition.${_channelOption(channel)}'
      '${_acquisitionOption(acquisitionId)} Call get_measurements for the full '
      'measurement set, or use the single measurement tools '
      '(measure_frequency, measure_period, measure_vpp, measure_rms, '
      'measure_mean, measure_rise_time, measure_fall_time) for individual '
      'values, and measure_cursors for cursor readouts. Report '
      'unavailable measurements explicitly as unavailable instead of zero, '
      'and include the units. If waveform data has not been acquired yet, '
      'call acquire_waveform first (requires the acquisition permission).';
}

String _buildAnalyzeSpectrum(Map<String, String> arguments) {
  final channel = arguments['channel'];
  final acquisitionId = arguments['acquisition_id'];
  final window = arguments['window'];
  final windowText = window == null
      ? ''
      : ' Use the "$window" window function.';
  return 'Analyze the frequency spectrum of the stored acquisition.'
      '${_channelOption(channel)}${_acquisitionOption(acquisitionId)}'
      '$windowText Call analyze_spectrum to compute the FFT and return trace '
      'summaries with peaks, THD, SNR, SINAD and noise floor. Use '
      'get_spectrum_peaks for peak details and get_spectrum in bounded bin '
      'chunks (at most 4096 bins) when bin values are needed. Interpret the '
      'fundamental frequency, its level and the distortion/noise metrics for '
      'the user.';
}

String _buildDebugDigitalProtocol(Map<String, String> arguments) {
  final protocol = arguments['protocol'];
  final channels = arguments['channels'];
  final digitalId = arguments['digital_id'];
  final idText = digitalId == null
      ? ' Use the latest digital acquisition, or call acquire_digital first '
            'when none is available (requires the acquisition permission).'
      : ' Use digital acquisition "$digitalId".';
  final channelText = channels == null
      ? ''
      : ' Use the channel assignment $channels.';
  return 'Debug the digital bus capture.${_protocolOption(protocol)}'
      '$idText$channelText Call decode_protocol to get the decoded frames and '
      'warnings, then page through longer results with get_decoded_frames. '
      'Use analyze_timing for edge count, frequency, period, pulse width and '
      'duty cycle, and measure_edge_delay for timing between two lines. '
      'Summarize the decoded protocol, data values and timing observations.';
}

/// All MCP prompts registered by the server.
final List<McpPromptDefinition> measurementPrompts = [
  McpPromptDefinition(
    name: 'inspect_device',
    title: 'Inspect the oscilloscope',
    description:
        'Guide an MCP client through reading device identity, status and '
        'configuration without changing settings.',
    scope: McpScope.readOnly,
    arguments: const [],
    build: _buildInspectDevice,
  ),
  McpPromptDefinition(
    name: 'capture_waveform',
    title: 'Capture a waveform',
    description:
        'Guide an MCP client through capturing a waveform and reading it in '
        'bounded chunks.',
    scope: McpScope.acquisition,
    arguments: const [
      McpPromptArgument(
        name: 'channels',
        description: 'Optional channel list, for example "CH1, CH2".',
      ),
      McpPromptArgument(
        name: 'full_memory',
        description: 'Set to "true" to request full acquisition memory.',
      ),
    ],
    build: _buildCaptureWaveform,
  ),
  McpPromptDefinition(
    name: 'measure_waveform',
    title: 'Measure a waveform',
    description:
        'Guide an MCP client through reporting time-domain measurements of a '
        'stored acquisition.',
    scope: McpScope.analysis,
    arguments: const [
      McpPromptArgument(
        name: 'channel',
        description: 'Optional channel name, for example CH1.',
      ),
      McpPromptArgument(
        name: 'acquisition_id',
        description: 'Optional acquisition ID (acq_...).',
      ),
    ],
    build: _buildMeasureWaveform,
  ),
  McpPromptDefinition(
    name: 'analyze_spectrum',
    title: 'Analyze the spectrum',
    description:
        'Guide an MCP client through an FFT analysis with peaks and '
        'distortion metrics.',
    scope: McpScope.analysis,
    arguments: const [
      McpPromptArgument(
        name: 'channel',
        description: 'Optional channel name, for example CH1.',
      ),
      McpPromptArgument(
        name: 'acquisition_id',
        description: 'Optional acquisition ID (acq_...).',
      ),
      McpPromptArgument(
        name: 'window',
        description:
            'Optional window name: rectangular, hann, hamming, '
            'blackmanHarris or flatTop.',
      ),
    ],
    build: _buildAnalyzeSpectrum,
  ),
  McpPromptDefinition(
    name: 'debug_digital_protocol',
    title: 'Debug a digital protocol',
    description:
        'Guide an MCP client through decoding a digital bus and analyzing its '
        'timing.',
    scope: McpScope.analysis,
    arguments: const [
      McpPromptArgument(
        name: 'protocol',
        description:
            'Optional protocol: i2c, spi, i2s, uart, can or canFd. Omit for '
            'automatic detection.',
      ),
      McpPromptArgument(
        name: 'channels',
        description: 'Optional role-to-line map such as "scl=D0, sda=D1".',
      ),
      McpPromptArgument(
        name: 'digital_id',
        description: 'Optional digital acquisition ID (dig_...).',
      ),
    ],
    build: _buildDebugDigitalProtocol,
  ),
];
