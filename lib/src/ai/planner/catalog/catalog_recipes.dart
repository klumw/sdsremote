/// The typed measurement catalog of the planner.
///
/// The recipes mirror the deterministic tools of [ScopeAnalystAgent],
/// [AudioAgent] and [DigitalAgent]. They are Dart constants so the planner
/// stays testable and can be externalized later.
library;

import '../models/input_form.dart';
import '../planner_config.dart';
import 'param_spec.dart';
import 'recipe.dart';

/// Physical setup shared by all standard recipes.
const String standardSetupId = 'standard_scope_setup';

/// Scope channels offered by the catalog.
const List<InputOption> scopeChannelOptions = <InputOption>[
  InputOption(value: 'ch1', label: 'CH1'),
  InputOption(value: 'ch2', label: 'CH2'),
  InputOption(value: 'ch3', label: 'CH3'),
  InputOption(value: 'ch4', label: 'CH4'),
];

// ---------------------------------------------------------------------------
// Shared parameters
// ---------------------------------------------------------------------------

const ParamSpec _channel = ParamSpec(
  key: PlannerKeys.channel,
  type: ParamType.singleChoice,
  source: ParamSource.userRequired,
  priority: 10,
  question: 'Which scope channel is the DUT connected to?',
  options: scopeChannelOptions,
);

const ParamSpec _sweepChannel = ParamSpec(
  key: PlannerKeys.channel,
  type: ParamType.singleChoice,
  source: ParamSource.userRequired,
  priority: 10,
  question: 'Which scope channel carries the DUT output?',
  help:
      'Connect the signal generator to the DUT input and measure the DUT '
      'output on this channel, for example CH2.',
  options: scopeChannelOptions,
);

const ParamSpec _channelB = ParamSpec(
  key: PlannerKeys.channelB,
  type: ParamType.singleChoice,
  source: ParamSource.userRequired,
  priority: 11,
  question: 'Which scope channel carries the second signal?',
  options: scopeChannelOptions,
);

const ParamSpec _aggressorChannel = ParamSpec(
  key: 'aggressorChannel',
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 13,
  question: 'Which channel carries the aggressor signal?',
  options: scopeChannelOptions,
  defaultValue: 'ch1',
);

const ParamSpec _victimChannel = ParamSpec(
  key: 'victimChannel',
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 14,
  question: 'Which channel carries the victim signal?',
  options: scopeChannelOptions,
  defaultValue: 'ch2',
);

const ParamSpec _inputChannel = ParamSpec(
  key: 'inputChannel',
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 13,
  question: 'Which channel carries the input signal?',
  options: scopeChannelOptions,
  defaultValue: 'ch1',
);

const ParamSpec _outputChannel = ParamSpec(
  key: 'outputChannel',
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 14,
  question: 'Which channel carries the output signal?',
  options: scopeChannelOptions,
  defaultValue: 'ch2',
);

const ParamSpec _generatorChannel = ParamSpec(
  key: PlannerKeys.generatorChannel,
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 20,
  question: 'Which signal-generator channel drives the DUT?',
  options: <InputOption>[
    InputOption(value: '1', label: 'Generator channel 1'),
    InputOption(value: '2', label: 'Generator channel 2'),
  ],
  defaultValue: '1',
);

/// Condition for parameters that are only needed when the generator is
/// configured for this measurement instead of keeping its current settings.
const ParamCondition _configureGenerator = ParamCondition(
  key: PlannerKeys.generatorSettingsMode,
  equals: 'configure',
);

const ParamSpec _generatorSettingsMode = ParamSpec(
  key: PlannerKeys.generatorSettingsMode,
  type: ParamType.singleChoice,
  source: ParamSource.userRequired,
  priority: 9,
  question:
      'Should the measurement keep the current signal-generator settings?',
  help:
      'Choose current to keep the waveform, amplitude and offset that are set '
      'on the generator; only the measurement frequency is changed. Choose '
      'configure to enter the generator waveform and amplitude. The first '
      'frequency of a series or the sweep start is the start frequency.',
  options: <InputOption>[
    InputOption(
      value: 'current',
      label: 'Use the current generator settings 1:1',
    ),
    InputOption(value: 'configure', label: 'Set new generator parameters'),
  ],
);

const ParamSpec _configuredGeneratorWaveform = ParamSpec(
  key: PlannerKeys.generatorWaveform,
  type: ParamType.singleChoice,
  source: ParamSource.userRequired,
  priority: 21,
  question: 'Which generator waveform should be used?',
  options: <InputOption>[
    InputOption(value: 'sine', label: 'Sine'),
    InputOption(value: 'square', label: 'Square'),
    InputOption(value: 'triangle', label: 'Triangle'),
    InputOption(value: 'ramp', label: 'Ramp'),
    InputOption(value: 'pulse', label: 'Pulse'),
  ],
  activeWhen: _configureGenerator,
  dependsOn: <String>[PlannerKeys.generatorSettingsMode],
);

const ParamSpec _configuredAmplitudeVpp = ParamSpec(
  key: PlannerKeys.amplitudeVpp,
  type: ParamType.number,
  source: ParamSource.userRequired,
  priority: 22,
  question: 'Which generator amplitude should be used?',
  unit: 'Vpp',
  min: 0.001,
  max: 24,
  activeWhen: _configureGenerator,
  dependsOn: <String>[PlannerKeys.generatorSettingsMode],
);

const ParamSpec _configuredOffsetV = ParamSpec(
  key: PlannerKeys.offsetV,
  type: ParamType.number,
  source: ParamSource.defaulted,
  priority: 23,
  question: 'Which generator offset should be used?',
  unit: 'V',
  min: -12,
  max: 12,
  defaultValue: 0.0,
  activeWhen: _configureGenerator,
  dependsOn: <String>[PlannerKeys.generatorSettingsMode],
);

const ParamSpec _expectedCornerFrequencyHz = ParamSpec(
  key: PlannerKeys.expectedCornerFrequencyHz,
  type: ParamType.number,
  source: ParamSource.given,
  priority: 11,
  question: 'At which frequency do you expect the -3 dB point?',
  help:
      'If you know roughly where the cutoff is, the sweep range is chosen '
      'around it. For a range, enter its lower bound.',
  unit: 'Hz',
  min: 0.01,
  required: false,
);

const ParamSpec _startFrequencyHz = ParamSpec(
  key: PlannerKeys.startFrequencyHz,
  derive: Derivation.sweepStartFromCorner,
  dependsOn: <String>[PlannerKeys.expectedCornerFrequencyHz],
  type: ParamType.number,
  source: ParamSource.askedOrDerived,
  priority: 15,
  question: 'At which frequency should the sweep start?',
  help:
      'The sweep starts here. If you state an expected -3 dB corner, the '
      'planner derives the range around it instead of asking.',
  unit: 'Hz',
  min: 0.01,
  defaultValue: 20.0,
);

const ParamSpec _stopFrequencyHz = ParamSpec(
  key: PlannerKeys.stopFrequencyHz,
  derive: Derivation.sweepStopFromCorner,
  dependsOn: <String>[PlannerKeys.expectedCornerFrequencyHz],
  type: ParamType.number,
  source: ParamSource.askedOrDerived,
  priority: 16,
  question: 'At which frequency should the sweep stop?',
  help: 'The sweep stops here. It must be above the start frequency.',
  unit: 'Hz',
  min: 0.02,
  defaultValue: 20000.0,
);

const ParamSpec _pointCount = ParamSpec(
  key: PlannerKeys.pointCount,
  type: ParamType.number,
  source: ParamSource.defaulted,
  priority: 17,
  question: 'How many sweep points should be measured?',
  min: 2,
  max: 50,
  defaultValue: 10,
);

const ParamSpec _measureThd = ParamSpec(
  key: 'measureThd',
  type: ParamType.boolean,
  source: ParamSource.defaulted,
  priority: 18,
  question: 'Should THD be measured at every sweep point?',
  defaultValue: false,
);

const ParamSpec _sweepMeasurements = ParamSpec(
  key: 'sweepMeasurements',
  type: ParamType.multiChoice,
  source: ParamSource.defaulted,
  priority: 19,
  question: 'Which additional values should be measured at every point?',
  options: <InputOption>[
    InputOption(value: 'vinVpp', label: 'Input Vpp'),
    InputOption(value: 'vinVrms', label: 'Input RMS'),
    InputOption(value: 'vinDcV', label: 'Input DC offset'),
    InputOption(value: 'voutVpp', label: 'Output Vpp'),
    InputOption(value: 'voutVrms', label: 'Output RMS'),
    InputOption(value: 'voutDcV', label: 'Output DC offset'),
    InputOption(value: 'gainDb', label: 'Gain in dB'),
    InputOption(value: 'gainLinear', label: 'Gain (linear)'),
    InputOption(value: 'phaseDeg', label: 'Phase'),
    InputOption(value: 'delaySeconds', label: 'Delay'),
    InputOption(value: 'thdPercent', label: 'Output THD'),
    InputOption(value: 'vinThdPercent', label: 'Input THD'),
    InputOption(value: 'thdPlusNoisePercent', label: 'THD+N'),
    InputOption(value: 'snrDb', label: 'SNR'),
    InputOption(value: 'sinadDb', label: 'SINAD'),
    InputOption(value: 'crestFactor', label: 'Crest factor'),
    InputOption(value: 'fundamentalHz', label: 'Fundamental frequency'),
    InputOption(value: 'voutVppRmsRatio', label: 'Output Vpp/RMS ratio'),
  ],
  defaultValue: <String>[],
);

const ParamSpec _amplitudeSweepFrequencyHz = ParamSpec(
  key: PlannerKeys.frequencyHz,
  type: ParamType.number,
  source: ParamSource.userRequired,
  priority: 12,
  question: 'At which fixed frequency should the amplitude sweep run?',
  unit: 'Hz',
  min: 0.01,
);

const ParamSpec _startAmplitudeVpp = ParamSpec(
  key: PlannerKeys.startAmplitudeVpp,
  type: ParamType.number,
  source: ParamSource.userRequired,
  priority: 15,
  question: 'At which generator amplitude should the sweep start?',
  help: 'The sweep steps the generator amplitude upward from this value.',
  unit: 'Vpp',
  min: 0.1,
  max: 24,
);

const ParamSpec _stopAmplitudeVpp = ParamSpec(
  key: PlannerKeys.stopAmplitudeVpp,
  type: ParamType.number,
  source: ParamSource.userRequired,
  priority: 16,
  question: 'At which generator amplitude should the sweep stop?',
  help: 'Must be above the start amplitude.',
  unit: 'Vpp',
  min: 0.1,
  max: 24,
);

const ParamSpec _amplitudeSweepWaveform = ParamSpec(
  key: PlannerKeys.generatorWaveform,
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 21,
  question: 'Which generator waveform should be used?',
  options: <InputOption>[
    InputOption(value: 'sine', label: 'Sine'),
    InputOption(value: 'square', label: 'Square'),
    InputOption(value: 'triangle', label: 'Triangle'),
    InputOption(value: 'ramp', label: 'Ramp'),
    InputOption(value: 'pulse', label: 'Pulse'),
  ],
  defaultValue: 'sine',
);

const ParamSpec _amplitudeSweepOffsetV = ParamSpec(
  key: PlannerKeys.offsetV,
  type: ParamType.number,
  source: ParamSource.defaulted,
  priority: 23,
  question: 'Which generator offset should be used?',
  unit: 'V',
  min: -12,
  max: 12,
  defaultValue: 0.0,
);

const ParamSpec _amplitudesVpp = ParamSpec(
  key: PlannerKeys.amplitudesVpp,
  type: ParamType.numberList,
  source: ParamSource.userRequired,
  priority: 16,
  question: 'At which generator amplitudes should THD be measured?',
  help:
      'Enter one or more amplitudes separated by commas, for example '
      '"0.1, 0.2, 0.3". Each value is measured in its own step.',
  unit: 'Vpp',
  min: 0.001,
  max: 24,
);

const ParamSpec _fixedAmplitudeVpp = ParamSpec(
  key: PlannerKeys.amplitudeVpp,
  type: ParamType.number,
  source: ParamSource.userRequired,
  priority: 14,
  question: 'Which generator amplitude should be used?',
  unit: 'Vpp',
  min: 0.001,
  max: 24,
);

const ParamSpec _frequenciesHz = ParamSpec(
  key: PlannerKeys.frequenciesHz,
  type: ParamType.numberList,
  source: ParamSource.userRequired,
  priority: 16,
  question: 'At which frequencies should the level be measured?',
  help:
      'Enter one or more frequencies separated by commas, for example '
      '"1000, 10000, 20000" or "1k, 10k, 20k" (at most 50 values).',
  unit: 'Hz',
  min: 0.001,
  max: 100e6,
  maxItems: 50,
);

const ParamSpec _seriesQuantity = ParamSpec(
  key: PlannerKeys.seriesQuantity,
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 18,
  question: 'Which level quantity should be measured?',
  options: <InputOption>[
    InputOption(value: 'vpp', label: 'Vpp'),
    InputOption(value: 'vrms', label: 'Vrms'),
  ],
  defaultValue: 'vpp',
);

const ParamSpec _generatorFrequencyHz = ParamSpec(
  key: PlannerKeys.frequencyHz,
  type: ParamType.number,
  source: ParamSource.given,
  priority: 12,
  question: 'At which frequency should the generator run?',
  unit: 'Hz',
  min: 0.01,
);

const ParamSpec _gainFrequencyHz = ParamSpec(
  key: PlannerKeys.frequencyHz,
  type: ParamType.number,
  source: ParamSource.userRequired,
  priority: 12,
  question: 'At which frequency should the gain be measured?',
  unit: 'Hz',
  min: 0.01,
);

const ParamSpec _nominalFrequencyHz = ParamSpec(
  key: 'nominalFrequencyHz',
  type: ParamType.number,
  source: ParamSource.readable,
  priority: 15,
  question: 'What is the nominal clock frequency?',
  unit: 'Hz',
  min: 0.01,
  reading: ReadingSpec(
    tool: 'read_waveform_summary',
    outputField: 'channels.{channel}.frequencyHz',
  ),
);

const ParamSpec _logicFamily = ParamSpec(
  key: PlannerKeys.logicFamily,
  type: ParamType.singleChoice,
  source: ParamSource.userRequired,
  priority: 12,
  question: 'Which logic family does the DUT use?',
  options: <InputOption>[
    InputOption(value: 'ttl_5v', label: 'TTL 5 V'),
    InputOption(
      value: 'ttl_compatible_cmos_5v',
      label: 'TTL-compatible CMOS 5 V',
    ),
    InputOption(value: 'cmos_5v', label: 'CMOS 5 V'),
    InputOption(value: 'lvttl_3v3', label: 'LVTTL / CMOS 3.3 V'),
    InputOption(value: 'cmos_2v5', label: 'CMOS 2.5 V'),
    InputOption(value: 'cmos_1v8', label: 'CMOS 1.8 V'),
  ],
);

const ParamSpec _edge = ParamSpec(
  key: 'edge',
  type: ParamType.singleChoice,
  source: ParamSource.defaulted,
  priority: 16,
  question: 'Which edge should be measured?',
  options: <InputOption>[
    InputOption(value: 'rising', label: 'Rising'),
    InputOption(value: 'falling', label: 'Falling'),
  ],
  defaultValue: 'rising',
);

// ---------------------------------------------------------------------------
// Safety parameters
// ---------------------------------------------------------------------------

/// Safety questions shared by every request, in policy order.
const List<ParamSpec> standardSafetyParameters = <ParamSpec>[
  ParamSpec(
    key: PlannerKeys.maxVoltageV,
    type: ParamType.number,
    source: ParamSource.userRequired,
    priority: 0,
    question: 'What is the expected maximum voltage at the probe tip?',
    help:
        'Enter the highest voltage that can occur, including transients. '
        'Leave the value unknown only if you cannot estimate it.',
    unit: 'V',
    min: 0,
    max: 1000,
  ),
  ParamSpec(
    key: PlannerKeys.coupling,
    type: ParamType.singleChoice,
    source: ParamSource.userRequired,
    priority: 1,
    question: 'What is the input coupling?',
    options: <InputOption>[
      InputOption(value: 'dc', label: 'DC'),
      InputOption(value: 'ac', label: 'AC'),
    ],
  ),
  ParamSpec(
    key: PlannerKeys.mainsReferenced,
    type: ParamType.boolean,
    source: ParamSource.userRequired,
    priority: 2,
    question: 'Is the DUT referenced to mains potential?',
  ),
  ParamSpec(
    key: PlannerKeys.probeAttenuation,
    type: ParamType.singleChoice,
    source: ParamSource.userRequired,
    priority: 3,
    question: 'What probe attenuation is used?',
    options: <InputOption>[
      InputOption(value: '1x', label: '1x'),
      InputOption(value: '10x', label: '10x'),
      InputOption(value: '100x', label: '100x'),
    ],
    requiredWhen: SafetyCondition.voltageAboveWarning,
  ),
  ParamSpec(
    key: PlannerKeys.differentialOrIsolated,
    type: ParamType.boolean,
    source: ParamSource.userRequired,
    priority: 4,
    question: 'Is the measurement setup differential or isolated?',
    requiredWhen: SafetyCondition.mainsReferenced,
  ),
  ParamSpec(
    key: PlannerKeys.floatingDut,
    type: ParamType.boolean,
    source: ParamSource.userRequired,
    priority: 5,
    question: 'Is the DUT floating?',
    requiredWhen: SafetyCondition.voltageAboveWarning,
  ),
];

// ---------------------------------------------------------------------------
// Recipes
// ---------------------------------------------------------------------------

const List<String> _probeSetup = <String>[
  'Connect the probe to the DUT and to the requested scope channel.',
];

const List<String> _generatorSetup = <String>[
  'Connect the signal-generator output to the DUT input and the measurement '
      'channels to the oscilloscope.',
];

/// The standard recipe set of the planner.
const List<Recipe> standardRecipes = <Recipe>[
  // ---------------------------------------------------------------- simple
  Recipe(
    id: 'scope.vpp',
    type: RecipeType.simpleReading,
    title: 'Peak-to-peak voltage',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure Vpp on {channel} from the current acquisition and return the '
        'value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Peak-to-peak voltage in volts',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.vrms',
    type: RecipeType.simpleReading,
    title: 'RMS voltage',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the RMS voltage on {channel} from the current acquisition and '
        'return the value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'RMS voltage in volts',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.dc_mean',
    type: RecipeType.simpleReading,
    title: 'DC mean voltage',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the mean (DC) voltage on {channel} from the current '
        'acquisition and return the value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Mean voltage in volts',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.frequency',
    type: RecipeType.simpleReading,
    title: 'Frequency',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the frequency on {channel} from the current acquisition and '
        'return the value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Frequency in hertz',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.period',
    type: RecipeType.simpleReading,
    title: 'Period',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the period on {channel} from the current acquisition and '
        'return the value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Period in seconds',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.min',
    type: RecipeType.simpleReading,
    title: 'Minimum voltage',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the minimum voltage on {channel} from the current acquisition '
        'and return the value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Minimum voltage in volts',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.max',
    type: RecipeType.simpleReading,
    title: 'Maximum voltage',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the maximum voltage on {channel} from the current acquisition '
        'and return the value with its unit.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Maximum voltage in volts',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'scope.duty_cycle',
    type: RecipeType.simpleReading,
    title: 'Duty cycle',
    focus: 'measurement',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 1,
    requestTemplate:
        'Measure the duty cycle on {channel} from the current acquisition and '
        'return the value in percent.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Duty cycle in percent',
    setupId: standardSetupId,
  ),

  // ----------------------------------------------------------------- audio
  Recipe(
    id: 'audio.level',
    type: RecipeType.audio,
    title: 'Audio level',
    focus: 'level_distortion',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 3,
    requestTemplate:
        'Measure the audio level on {channel}: RMS, peak, crest factor and '
        'dBFS.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Audio level values with units',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.thdn_sinad',
    type: RecipeType.audio,
    title: 'THD+N and SINAD',
    focus: 'level_distortion',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 4,
    requestTemplate:
        'Measure THD+N and SINAD on {channel}, including the fundamental and '
        'the noise floor.',
    manualInstructions: _probeSetup,
    expectedOutput: 'THD+N and SINAD values with units',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.snr',
    type: RecipeType.audio,
    title: 'Signal-to-noise ratio',
    focus: 'level_distortion',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 3,
    requestTemplate:
        'Measure the signal-to-noise ratio on {channel}, including the '
        'fundamental and noise levels.',
    manualInstructions: _probeSetup,
    expectedOutput: 'SNR in decibels',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.frequency_response',
    type: RecipeType.audio,
    title: 'Frequency response and -3 dB cutoff',
    aliases: <String>[
      'bode',
      'frequency response',
      'gain/phase curve',
      '-3 db',
      'cutoff',
      'corner frequency',
      'bandwidth',
      'tiefpass',
    ],
    focus: 'frequency_response',
    needsGenerator: true,
    hostManagesGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _generatorSettingsMode,
      _sweepChannel,
      _expectedCornerFrequencyHz,
      _startFrequencyHz,
      _stopFrequencyHz,
      _pointCount,
      _measureThd,
      _sweepMeasurements,
      _configuredGeneratorWaveform,
      _configuredAmplitudeVpp,
    ],
    estimatedToolCalls: 6,
    requestTemplate:
        'Use generator settings mode {generatorSettingsMode}. Run a complete '
        'frequency response sweep with analyze_frequency_sweep on {channel} '
        'from {startFrequencyHz} to {stopFrequencyHz} with {pointCount} '
        'points using waveform {generatorWaveform} and amplitude '
        '{amplitudeVpp}. When measureThd is {measureThd}, also measure THD at '
        'every point and report it. Also measure and return these additional '
        'values at every point: {sweepMeasurements}.',
    manualInstructions: <String>[
      'Connect the generator output to the DUT input and the DUT output to the '
          'requested scope channel.',
    ],
    expectedOutput:
        'Gain and phase versus frequency, including the -3 dB '
        'crossings',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.amplitude_sweep',
    type: RecipeType.audio,
    title: 'Amplitude sweep: gain and THD versus level',
    aliases: <String>[
      'amplitude sweep',
      'level sweep',
      'gain vs level',
      'gain versus level',
      'compression',
      '1 db compression',
      'thd vs level',
      'amplitudensweep',
      'pegel',
    ],
    focus: 'frequency_response',
    needsGenerator: true,
    hostManagesGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _amplitudeSweepFrequencyHz,
      _startAmplitudeVpp,
      _stopAmplitudeVpp,
      _pointCount,
      _measureThd,
      _sweepMeasurements,
      _amplitudeSweepWaveform,
      _amplitudeSweepOffsetV,
    ],
    estimatedToolCalls: 4,
    requestTemplate:
        'Run one amplitude sweep at the fixed frequency {frequencyHz} with '
        'waveform {generatorWaveform} and offset {offsetV}, stepping the '
        'generator amplitude from {startAmplitudeVpp} to {stopAmplitudeVpp} '
        'with {pointCount} points. When measureThd is {measureThd}, also '
        'measure THD at every point and report it. Also measure and return '
        'these additional values at every point: {sweepMeasurements}.',
    manualInstructions: <String>[
      'Connect the generator output to the DUT input. Connect the generator '
          'signal to CH1 (input) and the DUT output to CH2 on the '
          'oscilloscope.',
    ],
    expectedOutput:
        'Gain and THD versus generator amplitude, including the gain '
        'variation and the 1 dB compression point',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.thd_amplitude_series',
    type: RecipeType.audio,
    title: 'THD at multiple generator amplitudes',
    aliases: <String>[
      'thd at amplitudes',
      'thd vs level',
      'thd versus level',
      'distortion at amplitudes',
      'thd amplitude series',
      'klirr bei pegeln',
      'verzerrung bei pegeln',
    ],
    focus: 'level_distortion',
    needsGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _channel,
      _gainFrequencyHz,
      _amplitudesVpp,
      _generatorChannel,
      _amplitudeSweepWaveform,
      _amplitudeSweepOffsetV,
    ],
    sequenceKey: PlannerKeys.amplitudesVpp,
    expectedMetrics: <String>['thdPercent'],
    estimatedToolCalls: 3,
    requestTemplate:
        'Measure THD on {channel} at {frequencyHz} with a generator amplitude '
        'of {amplitudesVpp} Vpp, using waveform {generatorWaveform}, offset '
        '{offsetV} and generator channel {generatorChannel}. Set the '
        'generator amplitude and fit the acquisition to the ADC range: call '
        'fit_vertical_scale when the timebase must stay unchanged; ASET is '
        'allowed when the timebase may change. Acquire a fresh waveform and '
        'measure THD. Report the result as a measurement named thdPercent in '
        'percent for this amplitude. Measure THD with measure_thd; do not use '
        'the level frequency series. If the channel does not use most of the '
        'ADC range or is overdriven, fit the vertical scale (or run ASET when '
        'the timebase may change) so the signal fills the ADC range without '
        'clipping, then acquire again before measuring. Never infer the '
        'waveform shape from an unfitted capture.',
    manualInstructions: <String>[
      'Connect the generator output to the DUT input and the DUT output to the '
          'requested scope channel.',
    ],
    expectedOutput: 'THD in percent at one generator amplitude',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.thd_frequency_series',
    type: RecipeType.audio,
    title: 'THD at multiple generator frequencies',
    aliases: <String>[
      'thd at frequencies',
      'thd frequency series',
      'distortion at frequencies',
      'klirr bei frequenzen',
      'verzerrung bei frequenzen',
      'oberwellen',
      'harmonische',
      'harmonics at frequencies',
    ],
    focus: 'level_distortion',
    needsGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _channel,
      _frequenciesHz,
      _fixedAmplitudeVpp,
      _generatorChannel,
      _amplitudeSweepWaveform,
      _amplitudeSweepOffsetV,
    ],
    sequenceKey: PlannerKeys.frequenciesHz,
    expectedMetrics: <String>['thdPercent'],
    estimatedToolCalls: 3,
    requestTemplate:
        'Measure THD on {channel} at a generator frequency of {frequenciesHz} '
        'Hz with amplitude {amplitudeVpp} Vpp, waveform {generatorWaveform}, '
        'offset {offsetV} and generator channel {generatorChannel}. Set the '
        'generator frequency and amplitude and fit the acquisition to the ADC '
        'range: call fit_vertical_scale when the timebase must stay unchanged; '
        'ASET is allowed when the timebase may change. Acquire a fresh '
        'waveform and measure THD. Report the result as a measurement named '
        'thdPercent in percent for this frequency. Measure THD with '
        'measure_thd; do not use the level frequency series. If the channel '
        'does not use most of the ADC range or is overdriven, fit the vertical '
        'scale (or run ASET when the timebase may change) so the signal fills '
        'the ADC range without clipping, then acquire again before measuring. '
        'Never infer the waveform shape from an unfitted capture.',
    manualInstructions: <String>[
      'Connect the generator output to the DUT input and the DUT output to the '
          'requested scope channel.',
    ],
    expectedOutput: 'THD in percent at one generator frequency',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.frequency_series',
    type: RecipeType.audio,
    title: 'Level at multiple frequencies',
    aliases: <String>[
      'multiple frequencies',
      'several frequencies',
      'frequency series',
      'multi frequency',
      'level at frequencies',
      'level sweep',
    ],
    focus: 'frequency_series',
    needsGenerator: true,
    hostManagesGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _generatorSettingsMode,
      _sweepChannel,
      _frequenciesHz,
      _seriesQuantity,
      _generatorChannel,
      _configuredGeneratorWaveform,
      _configuredAmplitudeVpp,
    ],
    estimatedToolCalls: 4,
    requestTemplate:
        'Use generator settings mode {generatorSettingsMode}. Measure the '
        'level in {seriesQuantity} on {channel} at the frequencies '
        '{frequenciesHz}, using waveform {generatorWaveform} and amplitude '
        '{amplitudeVpp} from generator channel {generatorChannel}.',
    manualInstructions: <String>[
      'Connect the generator output to the DUT input and the DUT output to the '
          'requested scope channel.',
    ],
    expectedOutput: 'The measured level at each requested frequency',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.attenuation_series',
    type: RecipeType.audio,
    title: 'Attenuation at multiple frequencies',
    aliases: <String>[
      'attenuation',
      'damping',
      'dämpfung',
      'daempfung',
      'insertion loss',
      'gain at frequencies',
      'attenuation at frequencies',
      'level ratio at frequencies',
    ],
    focus: 'frequency_series',
    needsGenerator: true,
    hostManagesGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _generatorSettingsMode,
      _sweepChannel,
      _frequenciesHz,
      _generatorChannel,
      _configuredGeneratorWaveform,
      _configuredAmplitudeVpp,
    ],
    estimatedToolCalls: 4,
    requestTemplate:
        'Use generator settings mode {generatorSettingsMode}. Measure the '
        'level in Vpp on {channel} at the frequencies {frequenciesHz} with '
        'waveform {generatorWaveform} and amplitude {amplitudeVpp} from '
        'generator channel {generatorChannel}. Derive the attenuation in dB '
        'relative to the generator amplitude at each frequency and report the '
        'values with their unit.',
    manualInstructions: <String>[
      'Connect the generator output to the DUT input and the DUT output to the '
          'requested scope channel.',
    ],
    expectedOutput:
        'The measured output level and the attenuation in dB at each '
        'requested frequency',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.crosstalk',
    type: RecipeType.audio,
    title: 'Crosstalk',
    focus: 'frequency_response',
    needsGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _generatorSettingsMode,
      _aggressorChannel,
      _victimChannel,
      _generatorFrequencyHz,
      _generatorChannel,
      _configuredGeneratorWaveform,
      _configuredAmplitudeVpp,
      _configuredOffsetV,
    ],
    estimatedToolCalls: 4,
    requestTemplate:
        'Use generator settings mode {generatorSettingsMode}. After the '
        'generator is configured, fit the acquisition to the ADC range: call '
        'fit_vertical_scale when the timebase must stay unchanged; ASET is '
        'allowed when the timebase may change. Acquire a fresh waveform. '
        'Measure crosstalk from aggressor channel {aggressorChannel} into '
        'victim channel {victimChannel} at {frequencyHz} with waveform '
        '{generatorWaveform}, amplitude {amplitudeVpp} and offset {offsetV} on '
        'generator channel {generatorChannel}. Never infer the waveform shape '
        'from an unfitted capture.',
    manualInstructions: _generatorSetup,
    expectedOutput: 'Crosstalk in dBc and percent',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'audio.gain',
    type: RecipeType.audio,
    title: 'Gain',
    focus: 'time_domain',
    needsGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _generatorSettingsMode,
      _inputChannel,
      _outputChannel,
      _gainFrequencyHz,
      _generatorChannel,
      _configuredGeneratorWaveform,
      _configuredAmplitudeVpp,
      _configuredOffsetV,
    ],
    estimatedToolCalls: 4,
    requestTemplate:
        'Use generator settings mode {generatorSettingsMode}. After the '
        'generator is configured, fit the acquisition to the ADC range: call '
        'fit_vertical_scale when the timebase must stay unchanged; ASET is '
        'allowed when the timebase may change. Acquire a fresh waveform. If '
        'either channel does not use most of the ADC range or is overdriven, '
        'fit that channel (or run ASET when the timebase may change) so the '
        'signal fills the ADC range without clipping, then acquire again. '
        'Measure the gain from input channel {inputChannel} to output channel '
        '{outputChannel} at {frequencyHz} with waveform {generatorWaveform}, '
        'amplitude {amplitudeVpp} and offset {offsetV} on generator channel '
        '{generatorChannel}. Never infer a waveform shape from an unfitted '
        'capture.',
    manualInstructions: _generatorSetup,
    expectedOutput: 'Gain in decibels and as a ratio',
    setupId: standardSetupId,
  ),

  // --------------------------------------------------------------- digital
  Recipe(
    id: 'digital.frequency_series',
    type: RecipeType.digital,
    title: 'Input suitability at multiple frequencies',
    aliases: <String>[
      'input suitability',
      'logic levels at frequencies',
      'cmos input',
      'cmos signal',
      'multiple frequencies',
      'frequency series',
      'signal quality at frequencies',
      'eingangssignal',
      'eignung',
    ],
    focus: 'signal_integrity',
    needsGenerator: true,
    hostManagesGenerator: true,
    needsLiveScope: true,
    parameters: <ParamSpec>[
      _generatorSettingsMode,
      _channel,
      _frequenciesHz,
      _logicFamily,
      _generatorChannel,
      _configuredGeneratorWaveform,
      _configuredAmplitudeVpp,
      _configuredOffsetV,
    ],
    estimatedToolCalls: 3,
    requestTemplate:
        'Use generator settings mode {generatorSettingsMode}. Step the signal '
        'generator through the frequencies {frequenciesHz} using waveform '
        '{generatorWaveform}, amplitude {amplitudeVpp} and offset {offsetV} on '
        'generator channel {generatorChannel}, and measure the logic levels, '
        'rise and fall times, frequency and duty cycle on {channel}. Compare '
        'the measured levels with the {logicFamily} input thresholds at every '
        'frequency.',
    manualInstructions: <String>[
      'Configure the signal generator with the digital signal to check '
          '(waveform, amplitude and offset) and connect its output to '
          '{channel}. The series keeps these generator settings and only '
          'changes the frequency.',
    ],
    expectedOutput:
        'Per-frequency high and low levels, edge times and an input-suitability '
        'verdict for the selected logic family',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'digital.rise_fall',
    type: RecipeType.digital,
    title: 'Rise and fall time',
    focus: 'timing',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 2,
    requestTemplate:
        'Measure the rise and fall times on {channel}, including the edge '
        'slopes.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Rise and fall times in seconds',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'digital.pulse_width',
    type: RecipeType.digital,
    title: 'Pulse width',
    focus: 'timing',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 2,
    requestTemplate:
        'Measure the high and low pulse widths, period and duty cycle on '
        '{channel}.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Pulse width, period and duty cycle',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'digital.jitter',
    type: RecipeType.digital,
    title: 'Jitter',
    focus: 'timing',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel, _nominalFrequencyHz],
    estimatedToolCalls: 3,
    requestTemplate:
        'Measure the jitter and clock stability on {channel} at the nominal '
        'frequency {nominalFrequencyHz}.',
    manualInstructions: _probeSetup,
    expectedOutput: 'RMS, peak-to-peak and cycle-to-cycle jitter',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'digital.setup_hold',
    type: RecipeType.digital,
    title: 'Setup and hold time',
    focus: 'timing',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel, _channelB, _logicFamily, _edge],
    estimatedToolCalls: 3,
    requestTemplate:
        'Measure the setup and hold time between clock channel {channel} and '
        'data channel {channelB} for the {logicFamily} logic family using the '
        '{edge} clock edge.',
    manualInstructions: <String>[
      'Connect the clock signal to {channel} and the data signal to {channelB}.',
    ],
    expectedOutput: 'Setup and hold times in seconds',
    setupId: standardSetupId,
  ),
  Recipe(
    id: 'digital.overshoot_undershoot',
    type: RecipeType.digital,
    title: 'Overshoot and undershoot',
    focus: 'signal_integrity',
    needsGenerator: false,
    needsLiveScope: true,
    parameters: <ParamSpec>[_channel],
    estimatedToolCalls: 2,
    requestTemplate:
        'Measure overshoot and undershoot on {channel} in volts and percent '
        'of the top-base amplitude.',
    manualInstructions: _probeSetup,
    expectedOutput: 'Overshoot and undershoot in volts and percent',
    setupId: standardSetupId,
  ),
];
