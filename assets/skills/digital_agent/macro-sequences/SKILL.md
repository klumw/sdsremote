---
name: Digital macro sequences
description: When and how to delegate an explicit multi-point digital sequence to macro_agent; load before calling it.
allowed-tools:
  - macro_agent
  - measure_digital_frequency_series
---

## WHEN TO USE macro_agent

- An explicit frequency or amplitude list with one or more digital metrics at every point.
- An amplitude sequence; the host-managed frequency series only supports frequencies.
- Several metrics per point (levels plus timing) that would otherwise need many dedicated tool calls.
- A sequence that should be repeatable as a macro.

Do not use it for a single-value measurement, a continuous sweep, or a frequency list that only needs the standard level and timing set: measure_digital_frequency_series is the cheaper host-managed path. Never call both for the same sequence.

## ARGUMENTS

- `mode`: `frequency_sweep` or `amplitude_sweep`.
- `frequenciesHz` or `amplitudesVpp`: the COMPLETE explicit list, 2 to 50 values, strictly ascending. Compute it yourself from the request: linear spacing by default, logarithmic only when the user asks, include both endpoints. Never let the macro choose the spacing.
- `amplitudeSweepFrequencyHz`: the fixed generator frequency of an amplitude sweep.
- `metrics`: any of `pkpk`, `top`, `base`, `max`, `min`, `rise`, `fall`, `freq`, `duty`.
- `channel`: the requested scope channel.
- `generator`: `mode` is `current` or `configure`; `configure` requires `waveform` and `amplitudeVpp`; `channel` is `ch1` or `ch2`.
- `settleSeconds`: 0.2 to 10, default 1.

Do not guess the channel or the generator settings. If the user did not name them and did not say to keep the current settings, submit needsInput with one specific question instead of calling macro_agent.

## RESULTS

- `points`: one row per planned point with `frequencyHz` or `amplitudeVpp`, a `measurements` map, `valid` and `note`.
- `summary`, `missingMetrics` and `warnings`.
- The host attaches the rows as `sweepPoints`. Submit aggregate values only and rely on those rows; never re-measure a point the sequence already returned.
- At most twice per analysis. This path needs autonomous permission; without it return a requestedAction.
