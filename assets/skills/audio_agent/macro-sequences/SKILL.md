---
name: Audio macro sequences
description: When and how the Audio Agent delegates an explicit multi-point measurement sequence to the Macro Agent, including plan parameters and result handling.
---

Load this skill before a request that asks for measurements at every point of a frequency or amplitude list or range.

## WHEN TO USE macro_agent

- Use it for an explicit frequency or amplitude list (or a range with a point count) when at least one non-level metric is requested or more than one distinct metric must be measured at every point (for example gain and THD, or a THD-only list), or when the sequence should be repeatable as a macro.
- Do NOT use it for a level-only frequency list (Vpp or Vrms); use measure_frequency_series instead.
- Do NOT use it for a single-value measurement. Keep the deterministic audio tools for those.
- Do NOT use it for a continuous frequency response or Bode response that needs phase, group delay, -3 dB bandwidth or Q; those stay with analyze_frequency_sweep.
- Do NOT use it for a fixed-frequency amplitude sweep asking for compression, gain variation or THD-versus-level; use measure_amplitude_sweep instead.
- Never call macro_agent together with measure_frequency_series, analyze_frequency_sweep, measure_amplitude_sweep or measure_frequency_response for the same sequence.

## BUILD THE PLAN

- Compute the COMPLETE explicit value list yourself and pass it as `frequenciesHz` or `amplitudesVpp`. Include both endpoints. Use 2 to 50 points.
- Default spacing is LINEAR. Use logarithmic spacing only when the user asks for it. "N steps" means N points, not N intervals.
- `metrics`: one or more of gain, thd, thd_n, sinad, snr, level_vpp, level_rms. Gain and THD are the common pair.
- `outputChannel` is the channel that carries the DUT output; all output metrics are measured there. `inputChannel` is the channel that carries the DUT input. Gain requires both and they must differ.
- `includeLevels: true` also records vinVpp, vinRms, voutVpp and voutRms per point.
- `generator` is required. Use `mode: current` only when the user says to keep the current waveform, amplitude and offset. Use `mode: configure` with waveform and amplitudeVpp when the user names them. Offset defaults to 0.
- `settleSeconds` defaults to 1; use 0.2 to 10.

## MISSING INPUT

Do not guess. If gain is requested and the user did not name the input channel, or if the user did not name the generator waveform/amplitude/offset and did not say to keep the current settings, call submit_audio_analysis with `needsInput` and one specific question. Do not call macro_agent first.

## RESULT

The tool returns `points`, one row per planned point. Each row carries `frequencyHz` (or `amplitudeVpp`), the requested metric values, `gainDb` plus `gainRatio` for gain, `valid` and an optional `note`. The host attaches the same rows as `sweepPoints`.

- Submit aggregate values (for example mean gain, minimum gain, worst THD) and the point count.
- Do not add one measurement entry per point; the host attaches the complete point list.
- Report missing metrics and warnings from the tool result.
- If the result is partial, report how many points were measured and mark the rest as not measured.

## PERMISSION

The macro path changes the scope and the generator. It requires AUTONOMOUS_PERMISSION granted. Without it, return a requestedAction with type `sweep` and the exact proposed sequence, and stop.
