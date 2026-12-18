---
name: Audio macro sequences
description: When and how the Audio Agent delegates an explicit multi-point measurement sequence to the Macro Agent, including plan parameters and result handling.
---

Load this skill before a request that asks for measurements at every point of a frequency or amplitude list or range.

## WHEN TO USE macro_agent

- Use it for an explicit frequency or amplitude list (or a start/stop range with a point count) when at least one non-level metric is requested or more than one distinct metric must be measured at every point (for example gain and THD, gain and phase, or a THD-only list), or when the sequence should be repeatable as a macro.
- It supports gain, phase, delay, thd, input_thd, thd_n, sinad, snr, level_vpp, level_rms, crest_factor, fundamental, output_dc and input_dc and returns host-side sweep analysis.
- Do NOT use it for a level-only frequency list (Vpp or Vrms); use measure_frequency_series instead.
- Do NOT use it for a single-value measurement. Keep the deterministic audio tools for those.
- Prefer analyze_frequency_sweep for a standard continuous frequency response or Bode response and measure_amplitude_sweep for a standard fixed-frequency amplitude sweep; an explicit sequence with phase, delay or additional metrics can also use macro_agent, and it returns the same gain/phase/group-delay/amplitude analysis.
- Never call macro_agent together with measure_frequency_series, analyze_frequency_sweep, measure_amplitude_sweep or measure_frequency_response for the same sequence.
- For read-only single-acquisition analysis, `macro_agent` with `mode: audio_analysis` runs one or more of the deterministic audio tools listed in its `analyses` argument on one fresh acquisition snapshot. It changes no scope or generator setting, needs no autonomous permission, and returns each structured tool result in `analyses`.

## BUILD THE PLAN

- Compute the COMPLETE explicit value list yourself and pass it as `frequenciesHz` or `amplitudesVpp`, or pass `startFrequencyHz`/`stopFrequencyHz` (or `startAmplitudeVpp`/`stopAmplitudeVpp`) with `pointCount` and `spacing`. Use 1 to 50 explicit values or a 2 to 50 point range; include both endpoints.
- Default spacing is LINEAR. Use logarithmic spacing only when the user asks for it. "N steps" means N points, not N intervals.
- `metrics`: one or more of gain, phase, delay, thd, input_thd, thd_n, sinad, snr, level_vpp, level_rms, crest_factor, fundamental, output_dc, input_dc. Gain and THD (or gain and phase) are common pairs.
- `outputChannel` is the channel that carries the DUT output; all output metrics are measured there. `inputChannel` is the channel that carries the DUT input. Gain, phase, delay, input_thd and input_dc require both and they must differ.
- `includeLevels: true` also records vinVpp, vinRms, voutVpp, voutRms, vinDcV and voutDcV per point.
- `generator` is required. Use `mode: current` only when the user says to keep the current waveform, amplitude and offset. Use `mode: configure` with waveform and amplitudeVpp when the user names them. Offset defaults to 0.
- `settleSeconds` defaults to 1; use 0.2 to 10.

## MISSING INPUT

Do not guess. If gain, phase, delay, input_thd or input_dc is requested and the user did not name the input channel, or if the user did not name the generator waveform/amplitude/offset and did not say to keep the current settings, call submit_audio_analysis with `needsInput` and one specific question. Do not call macro_agent first.

## RESULT

The tool returns `points`, one row per planned point. Each row carries `frequencyHz` (or `amplitudeVpp`), the requested metric values, derived `gainDb`/`gainRatio`/`gainLinear`, `delaySeconds` and `voutVppRmsRatio`, `valid` and an optional `note`. The host attaches the same rows as `sweepPoints` and adds `analysis` with the gain, phase, groupDelay, amplitude and levels summaries. The host restores the scope and generator state after the run.

- Submit aggregate values (for example mean gain, minimum gain, worst THD) and the point count; use the host-attached analysis values where useful.
- Do not add one measurement entry per point; the host attaches the complete point list.
- Report missing metrics and warnings from the tool result.
- If the result is partial, report how many points were measured and mark the rest as not measured.

## PERMISSION

The macro path changes the scope and the generator. It requires AUTONOMOUS_PERMISSION granted. Without it, return a requestedAction with type `sweep` and the exact proposed sequence, and stop.
