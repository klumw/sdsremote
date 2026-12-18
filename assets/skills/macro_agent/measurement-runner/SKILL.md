---
name: Macro measurement runner
description: Canonical scripts and result-array contract for headless measurement sequences composed by the Macro Agent for the Audio Agent.
---

Load this skill before composing a measurement macro for the Audio Agent. The runner executes the script in memory; it never reads or writes the Macro Editor. The example SCPI commands below are illustrative; verify exact patterns and parameters with device_command_reference for the active scope and generator profiles.

## PLAN ENVELOPE

The user message contains a MEASUREMENT PLAN JSON block. Use its values verbatim:

- `axisName`: `frequenciesHz` or `amplitudesVpp`.
- `axisValues` and `axisLiterals`: the exact values and decimal literals. The macro language has no exponent notation; copy the literals, never write `1e3`.
- `resultArrays` and `optionalArrays`: append exactly one value per measured point to every required array.
- `outputChannel`, `inputChannel`, `includeLevels`.
- `generator`: `mode` is `current` or `configure`; `waveform`, `amplitudeVpp`, `offsetV`, `channel`.
- `settleSeconds`.

## HOST BASELINE

Before the script, the runner injects the complete measurement baseline:

- the oscilloscope `connect(...)` line,
- `C<output>:TRA ON` and `C<input>:TRA ON`,
- `TRSE EDGE,SR,C<channel>,HT,OFF` for the trigger source,
- `TRMD AUTO` so the scope is running,
- `connect(SIG, usb)` and `OUTP<generator channel> ON` for a generator-driven plan.

The host also runs Auto Setup (ASET) when the plan requests it and snapshots the scope timebase/channel scales and the generator waveform, frequency, amplitude and offset before the script. It restores them and switches the generator output off in its cleanup path even when the script fails.

Never repeat any of these commands in the script: no scope connect, no `connect(SIG, usb)`, no `OUTP... ON`, no `TRMD` or `TRSE`. The script only configures the generator waveform, amplitude, offset and frequency and takes the measurements.

## FREQUENCY SWEEP — GAIN AND THD

Use channel numbers from the plan. This example uses output C2, input C1 and generator channel 1:

```none
cmd(SIG, "SOUR1:FUNC SIN")
cmd(SIG, "SOUR1:VOLT 1V")
cmd(SIG, "SOUR1:VOLT:OFFS 0V")

frequenciesHz = [100, 1200, 2300, 3400, 4500, 5600, 6700, 7800, 8900, 10000]
gainDb = []
phaseDeg = []
thdPercent = []
vinRms = []
voutRms = []

for (i = 0; i < len(frequenciesHz); i = i + 1) {
  f = frequenciesHz[i]
  cmd(SIG, "SOUR1:FREQ " + f + "HZ")
  setTimebaseFor(f)
  wait(1)
  fitVerticalScale("C2")
  fitVerticalScale("C1")
  g = measure("C2", "GAIN", f, "C1")
  p = measure("C2", "PHASE", f, "C1")
  t = measure("C2", "THD", f)
  vi = measure("C1", "VRMS", f)
  vo = measure("C2", "VRMS", f)
  append(gainDb, g)
  append(phaseDeg, p)
  append(thdPercent, t)
  append(vinRms, vi)
  append(voutRms, vo)
}
```

Rules:

- Set the generator waveform, amplitude and offset only in `configure` mode. In `current` mode leave them unchanged and change only the frequency.
- `measure(..., "GAIN", f, ...)`, `measure(..., "PHASE", f, ...)` and `measure(..., "DELAY", f, ...)` come first (call GAIN first when gain and phase/delay are both requested). Then call the output-channel metrics consecutively. Any `cmd()`, `query()`, `setTimebaseFor()` or `fitVerticalScale()` between them discards the cached acquisition and forces a second capture.
- `VPP` returns Vpp; `VRMS` returns AC RMS (DC removed). `CREST`, `FUNDAMENTAL` and `DC` return the crest factor, fundamental frequency and mean voltage. Input-channel values are read on the input channel after the reference measurement has cached both channels (for example `measure("C1", "THD", f)` and `measure("C1", "DC", f)`).
- Gain is AC-RMS gain in dB, `PHASE` is the output relative to the input in degrees (positive = lead) and `DELAY` is `-PHASE/(360*f)` in seconds.
- For THD, THD+N, SINAD and SNR the timebase must show enough periods; `setTimebaseFor(f)` already targets 80 periods.
- Pass an explicit period count (`setTimebaseFor(f, 5)`) when a different number of periods should be visible on screen.
- The reference/input channel is mandatory for GAIN, PHASE and DELAY and must differ from the output channel.
- The host runs ASET and restores the scope timebase/channel scales and the generator waveform, frequency, amplitude and offset in its cleanup path; do not add restore commands and do not write OUTP... OFF yourself.

## AMPLITUDE SWEEP

Fixed frequency, explicit amplitudes, and the same metric order:

```none
amplitudesVpp = [0.1, 0.2, 0.5, 1.0, 2.0]
gainDb = []
phaseDeg = []
thdPercent = []

for (i = 0; i < len(amplitudesVpp); i = i + 1) {
  a = amplitudesVpp[i]
  cmd(SIG, "SOUR1:VOLT " + a + "V")
  setTimebaseFor(1000)
  wait(1)
  fitVerticalScale("C2")
  fitVerticalScale("C1")
  g = measure("C2", "GAIN", 1000, "C1")
  p = measure("C2", "PHASE", 1000, "C1")
  t = measure("C2", "THD", 1000)
  append(gainDb, g)
  append(phaseDeg, p)
  append(thdPercent, t)
}
```

For an amplitude sweep keep the generator frequency fixed; the plan provides `fixedFrequencyHz`. Fit the channels at the highest amplitude once before the loop when the vertical scale must stay constant, and state the fixed-scale limitation in the final summary.

## RESULT ARRAYS

| Metric | Array | measure() call |
| --- | --- | --- |
| Frequency axis | frequenciesHz | — |
| Amplitude axis | amplitudesVpp | — |
| Gain dB | gainDb | measure(output, "GAIN", f, input) |
| Phase degrees | phaseDeg | measure(output, "PHASE", f, input) |
| Phase delay seconds | delaySeconds | measure(output, "DELAY", f, input) |
| THD percent | thdPercent | measure(output, "THD", f) |
| Input THD percent | vinThdPercent | measure(input, "THD", f) |
| THD+N percent | thdPlusNoisePercent | measure(output, "THD+N", f) |
| SINAD dB | sinadDb | measure(output, "SINAD", f) |
| SNR dB | snrDb | measure(output, "SNR", f) |
| Output Vpp | voutVpp | measure(output, "VPP", f) |
| Output AC RMS | voutRms | measure(output, "VRMS", f) |
| Input Vpp | vinVpp | measure(input, "VPP", f) |
| Input AC RMS | vinRms | measure(input, "VRMS", f) |
| Output crest factor | crestFactor | measure(output, "CREST", f) |
| Fundamental frequency | fundamentalHz | measure(output, "FUNDAMENTAL", f) |
| Output DC voltage | voutDcV | measure(output, "DC", f) |
| Input DC voltage | vinDcV | measure(input, "DC", f) |
| Point state (optional) | valid | — |
| Point note (optional) | notes | — |

Append one element per point in the same order as the axis. Append the optional level arrays (`vinVpp`, `vinRms`, `voutVpp`, `voutRms`, `vinDcV`, `voutDcV`) when `includeLevels` is true or the plan asks for them. The host derives `gainLinear`, `gainRatio`, `delaySeconds` (from phase when not requested) and `voutVppRmsRatio` from the measured arrays. A missing or shorter metric array makes the host mark the affected points invalid.

## AUDIO ANALYSIS MODE

For a plan with `mode: "audio_analysis"` the envelope contains `analyses`: a list of `{"tool": "...", "arguments": {...}}` entries. Compose one statement per entry:

```none
analyze("measure_thd", "channel", "C1", "harmonicCount", 10)
analyze("analyze_distortion", "channel", "C1")
```

Rules:

- Copy the tool name and every argument verbatim from the plan. String values become quoted literals, numbers and booleans stay bare (`"channel", "C1"`, `"harmonicCount", 10`, `"enable", true`).
- All analyze calls share one fresh acquisition snapshot. Do not add analyses that are not in the plan.
- The audio_analysis run is read-only: do not use `cmd()`, `query()`, `connect()`, `fitVerticalScale()` or `setTimebaseFor()`. The host prelude only connects the oscilloscope.
- The host returns the structured result of every analyze call; the Macro Agent only needs to confirm the executed count.

## FORBIDDEN IN THIS MODE

- No `read_macro`, `write_macro`, `read_macro_variables` or `read_print_output`.
- No `loadProfile(...)`, device handles such as `scope = connect("IP")`, or `while` loops.
- No destructive SCPI: `*RST`, `*SAV`, `*REC`, `SAVE`, `RECALL`, `DEL`, `MASK`, `LOAD`, `PROF`, `SYST:`.

After a successful run, reply with a short summary of the point count and any warnings. Do not paste the arrays; the host returns them to the Audio Agent.
