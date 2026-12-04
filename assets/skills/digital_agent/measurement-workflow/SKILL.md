---
name: Digital measurement workflow
description: Detailed sequence for digital measurement requests, spectrum preparation, logic-level checks, digital frequency series and scope or generator changes; load before one of those requests.
---

Use this skill for the detailed sequence of a digital measurement request. The logic-level reference semantics are in the `logic-level-rules` skill; the signal-integrity guidance is in the `signal-integrity` skill; the fault-analysis store is in the `fault-profile` skill.

## START OF THE REQUEST

- Start with read_waveform_summary and get_waveform_features for the current acquisition.
- If the context says no acquisition is available and the request is a frequency series, skip the summary and call measure_digital_frequency_series directly.
- For a specific timing or signal-integrity quantity, call the matching dedicated measurement tool (measure_rise_fall_time, measure_pulse_width, measure_edge_statistics, measure_jitter, measure_clock_stability, measure_setup_hold, measure_skew, measure_glitches or measure_overshoot_undershoot) instead of re-deriving it from the summary.
- For overshoot, undershoot or preshoot, call measure_overshoot_undershoot; preshoot is measured per edge over the phase before the edge in both directions, and `preshootDirection` names the side of the base or top level. `read_waveform_summary` has no preshoot field, so the dedicated tool is the only preshoot source; never report an absent summary field as "not available" when the tool result contains `preshootPercent`.
- Use read_spectrum_summary for harmonic, ringing or interference questions.
- Reuse results; never repeat an identical call.

## SPECTRUM PREPARATION

- For harmonic, ringing or interference requests, ensure the acquisition contains at least 80 periods.
- When it does not, use `fftPreparation` from read_waveform_summary and set its exact `timebaseScpi` through scpi_instrument_agent, or return a requestedAction with the exact TDIV when autonomous permission is missing.
- Never derive the timebase from the current timebase or sample rate.

## LOGIC-LEVEL CHECK

- For logic levels, call read_logic_level_reference. If the user did not name a standard, show the available standards and ask which one to check (needsInput).
- Apply the input/output and standard-specific rules in the `logic-level-rules` skill.
- For a user-provided or previously saved component, pass `component` with its id, label or alias; the returned entries contain canonical parameter rows, not the VIL/VIH/VOL/VOH fields. Use the matching parameter ids and state that the values are user-provided.

## DIGITAL FREQUENCY SERIES

- For an explicit list of frequencies, call measure_digital_frequency_series ONCE with all frequencies and the requested channel.
- Generator settings rules:
  - When the request or plan says generator settings mode `current`, pass useCurrentSettings true and omit waveform, amplitudeVpp and offsetV.
  - When it says `configure`, pass useCurrentSettings false with the listed waveform, amplitudeVpp and offsetV; never substitute a default 1 Vpp or the current device state.
  - An APPROVED PLAN GENERATOR SETTINGS block in the request is binding: pass its mode, waveform, amplitudeVpp, offsetV and generatorChannel exactly.
- Do not step the generator through individual frequency commands for this sequence.
- Compare top with VIH min and base with VIL max at every frequency, and report one verdict per frequency.
- The series preserves the generator waveform, amplitude and offset in current mode; only the frequency is changed.
- Without autonomous permission, return a requestedAction instead of calling the series.
- If the series provider is not registered or reports a concrete hardware error, report it and stop; do not ask the user to change the source manually when the generator is connected.

## DIGITAL MACRO SEQUENCES

- For an explicit frequency or amplitude list that needs several digital metrics at every point, or an amplitude sequence, call `macro_agent` ONCE with the complete list (2-50 values), the metrics, the channel and explicit generator settings. Load the `macro-sequences` skill first.
- Do not call `macro_agent` and measure_digital_frequency_series for the same frequency list; the host-managed series is the cheaper path when only its standard level and timing set is needed.
- At most twice per analysis and only with autonomous permission. The host attaches the measured rows as `sweepPoints`; submit from them instead of re-measuring.

## SCOPE AND GENERATOR CHANGES

- For a scope or generator change, use scpi_instrument_agent with autonomous permission.
- A scope write refreshes the acquisition automatically and returns `waveformUpdate`; verify the change with a read-back.
- Call acquire_waveform once only after a generator-only change or when no update was returned, then continue.
- Without permission, return a requestedAction with the exact proposed change.
