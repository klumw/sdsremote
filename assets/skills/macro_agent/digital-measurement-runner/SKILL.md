---
name: Macro digital measurement runner
description: Canonical scripts and result-array contract for headless digital measurement sequences composed by the Macro Agent for the Digital Agent.
---

Load this skill before composing a digital measurement macro for the Digital Agent. The runner executes the script in memory; it never reads or writes the Macro Editor. The example SCPI commands below are illustrative; verify exact patterns and parameters with device_command_reference for the active scope and generator profiles.

## PLAN ENVELOPE

The user message contains a MEASUREMENT PLAN JSON block. Use its values verbatim:

- `axisName`: `frequenciesHz` or `amplitudesVpp`.
- `axisValues` and `axisLiterals`: the exact values and decimal literals. The macro language has no exponent notation; copy the literals, never write `1e3`.
- `metricArrays`: one entry per metric with `metric`, `array`, `scpi`, `unit` and `label`.
- `resultArrays` and `optionalArrays`: append exactly one value per measured point to every required array.
- `channel`.
- `generator`: `mode` is `current` or `configure`; `waveform`, `amplitudeVpp`, `offsetV`, `channel`.
- `settleSeconds`; `fixedFrequencyHz` for an amplitude sweep.

## HOST BASELINE

Before the script, the runner injects the complete measurement baseline:

- the oscilloscope `connect(...)` line,
- `C<channel>:TRA ON`,
- `TRSE EDGE,SR,C<channel>,HT,OFF` for the trigger source,
- `TRMD AUTO` so the scope is running,
- `connect(SIG, usb)` and `OUTP<generator channel> ON`.

Never repeat any of these commands in the script: no scope connect, no `connect(SIG, usb)`, no `OUTP... ON`, no `TRMD` or `TRSE`. The script only configures the generator waveform, amplitude, offset and frequency/amplitude and takes the measurements.

## DIGITAL QUANTITIES

Every digital metric is a native PAVA measurement. Read it with `query()`; the evaluator strips the echo and the unit, and the host converts the numeric string. Append the query result directly:

| Metric | Array | PAVA parameter | Unit |
| --- | --- | --- | --- |
| pkpk | pkpkV | PKPK | V |
| top | topV | TOP | V |
| base | baseV | BASE | V |
| max | maxV | MAX | V |
| min | minV | MIN | V |
| rise | riseSeconds | RISE | s |
| fall | fallSeconds | FALL | s |
| freq | freqHz | FREQ | Hz |
| duty | dutyPercent | DUTY | % |

Append one element per point in the same order as the axis. A missing or shorter metric array makes the host mark the affected points invalid.

## FREQUENCY SWEEP

This example uses C1, generator channel 1, three points, and the metrics pkpk, top, rise and duty:

```none
# Keep the original generator settings for the restore.
origFreq = query(SIG, "SOUR1:FREQ?")

cmd(SIG, "SOUR1:FUNC SQU")
cmd(SIG, "SOUR1:VOLT 3.3V")
cmd(SIG, "SOUR1:VOLT:OFFS 1.65V")

frequenciesHz = [1000, 2000, 5000]
pkpkV = []
topV = []
riseSeconds = []
dutyPercent = []

for (i = 0; i < len(frequenciesHz); i = i + 1) {
  f = frequenciesHz[i]
  cmd(SIG, "SOUR1:FREQ " + f + "HZ")
  setTimebaseFor(f)
  wait(1)
  fitVerticalScale("C1")
  append(pkpkV, query("C1:PAVA? PKPK"))
  append(topV, query("C1:PAVA? TOP"))
  append(riseSeconds, query("C1:PAVA? RISE"))
  append(dutyPercent, query("C1:PAVA? DUTY"))
}

cmd(SIG, "SOUR1:FREQ " + origFreq + "HZ")
```

Rules:

- Set the generator waveform, amplitude and offset only in `configure` mode. In `current` mode leave them unchanged and change only the frequency.
- Call `setTimebaseFor(f)` and `fitVerticalScale("C1")` before the PAVA queries of each point.
- Use `wait(settleSeconds)` after each generator or timebase change.

## AMPLITUDE SWEEP

Fixed frequency, explicit amplitudes. Fit the vertical scale once at the highest amplitude so it stays constant across the sequence; state that limitation in the summary.

```none
origFreq = query(SIG, "SOUR1:FREQ?")
origVolt = query(SIG, "SOUR1:VOLT?")

cmd(SIG, "SOUR1:FUNC SQU")
cmd(SIG, "SOUR1:FREQ 1000HZ")
cmd(SIG, "SOUR1:VOLT 3.3V")
setTimebaseFor(1000)
wait(1)
fitVerticalScale("C1")

amplitudesVpp = [0.5, 1.0, 2.0, 3.3]
pkpkV = []
topV = []
riseSeconds = []

for (i = 0; i < len(amplitudesVpp); i = i + 1) {
  a = amplitudesVpp[i]
  cmd(SIG, "SOUR1:VOLT " + a + "V")
  wait(1)
  append(pkpkV, query("C1:PAVA? PKPK"))
  append(topV, query("C1:PAVA? TOP"))
  append(riseSeconds, query("C1:PAVA? RISE"))
}

cmd(SIG, "SOUR1:VOLT " + origVolt + "V")
cmd(SIG, "SOUR1:FREQ " + origFreq + "HZ")
```

## FORBIDDEN IN THIS MODE

- No `read_macro`, `write_macro`, `read_macro_variables` or `read_print_output`.
- No `loadProfile(...)`, device handles such as `scope = connect("IP")`, or `while` loops.
- No audio `measure(...)` metrics for digital quantities; use the PAVA `query()` calls above.
- No destructive SCPI: `*RST`, `*SAV`, `*REC`, `SAVE`, `RECALL`, `DEL`, `MASK`, `LOAD`, `PROF`, `SYST:`.

After a successful run, reply with a short summary of the point count and any warnings. Do not paste the arrays; the host returns them to the Digital Agent.
