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

Never repeat any of these commands in the script: no scope connect, no `connect(SIG, usb)`, no `OUTP... ON`, no `TRMD` or `TRSE`. The script only configures the generator waveform, amplitude, offset and frequency and takes the measurements.

## FREQUENCY SWEEP — GAIN AND THD

Use channel numbers from the plan. This example uses output C2, input C1 and generator channel 1:

```none
# Keep the original generator frequency for the restore.
origFreq = query(SIG, "SOUR1:FREQ?")

cmd(SIG, "SOUR1:FUNC SIN")
cmd(SIG, "SOUR1:VOLT 1V")
cmd(SIG, "SOUR1:OFFS 0V")

frequenciesHz = [100, 1200, 2300, 3400, 4500, 5600, 6700, 7800, 8900, 10000]
gainDb = []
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
  t = measure("C2", "THD", f)
  vi = measure("C1", "VRMS", f)
  vo = measure("C2", "VRMS", f)
  append(gainDb, g)
  append(thdPercent, t)
  append(vinRms, vi)
  append(voutRms, vo)
}

cmd(SIG, "SOUR1:FREQ " + origFreq + "HZ")
```

Rules:

- Set the generator waveform, amplitude and offset only in `configure` mode. In `current` mode leave them unchanged and change only the frequency.
- `measure(..., "GAIN", f, ...)` comes first. Then call the output-channel metrics consecutively. Any `cmd()`, `query()`, `setTimebaseFor()` or `fitVerticalScale()` between them discards the cached acquisition and forces a second capture.
- `VPP` returns Vpp; `VRMS` returns AC RMS (DC removed). The gain is AC-RMS gain in dB.
- For THD, THD+N, SINAD and SNR the timebase must show enough periods; `setTimebaseFor(f)` already targets 80 periods.
- Pass an explicit period count (`setTimebaseFor(f, 5)`) when a different number of periods should be visible on screen.
- The reference/input channel is mandatory for gain and must differ from the output channel.
- Restore the original generator frequency in a frequency sweep, and the original frequency and amplitude in an amplitude sweep, when the script changed them. The runner switches the output off in its cleanup path; do not add OUTP... OFF yourself.

## AMPLITUDE SWEEP

Fixed frequency, explicit amplitudes, and the same metric order:

```none
# Keep the original generator settings for the restore.
origFreq = query(SIG, "SOUR1:FREQ?")
origVolt = query(SIG, "SOUR1:VOLT?")

amplitudesVpp = [0.1, 0.2, 0.5, 1.0, 2.0]
gainDb = []
thdPercent = []

for (i = 0; i < len(amplitudesVpp); i = i + 1) {
  a = amplitudesVpp[i]
  cmd(SIG, "SOUR1:VOLT " + a + "V")
  setTimebaseFor(1000)
  wait(1)
  fitVerticalScale("C2")
  fitVerticalScale("C1")
  g = measure("C2", "GAIN", 1000, "C1")
  t = measure("C2", "THD", 1000)
  append(gainDb, g)
  append(thdPercent, t)
}

cmd(SIG, "SOUR1:VOLT " + origVolt + "V")
cmd(SIG, "SOUR1:FREQ " + origFreq + "HZ")
```

For an amplitude sweep keep the generator frequency fixed; the plan provides `fixedFrequencyHz`. Fit the channels at the highest amplitude once before the loop when the vertical scale must stay constant, and state the fixed-scale limitation in the final summary.

## RESULT ARRAYS

| Metric | Array |
| --- | --- |
| Frequency axis | frequenciesHz |
| Amplitude axis | amplitudesVpp |
| Gain dB | gainDb |
| THD percent | thdPercent |
| THD+N percent | thdPlusNoisePercent |
| SINAD dB | sinadDb |
| SNR dB | snrDb |
| Output Vpp | voutVpp |
| Output AC RMS | voutRms |
| Input Vpp | vinVpp |
| Input AC RMS | vinRms |
| Point state (optional) | valid |
| Point note (optional) | notes |

Append one element per point in the same order as the axis. A missing or shorter metric array makes the host mark the affected points invalid.

## FORBIDDEN IN THIS MODE

- No `read_macro`, `write_macro`, `read_macro_variables` or `read_print_output`.
- No `loadProfile(...)`, device handles such as `scope = connect("IP")`, or `while` loops.
- No destructive SCPI: `*RST`, `*SAV`, `*REC`, `SAVE`, `RECALL`, `DEL`, `MASK`, `LOAD`, `PROF`, `SYST:`.

After a successful run, reply with a short summary of the point count and any warnings. Do not paste the arrays; the host returns them to the Audio Agent.
