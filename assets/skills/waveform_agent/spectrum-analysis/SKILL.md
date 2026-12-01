---
name: Spectrum and harmonic analysis
description: Prepares an acquisition for FFT and harmonic measurements and interprets spectral results; load for spectrum, THD, harmonic, spectral-peak or interference requests.
allowed-tools:
  - scope_analysis_agent
---

# Spectrum and harmonic analysis

Use this skill for FFT, spectrum, harmonic, THD, SINAD, spectral-peak or
interference requests.

1. Delegate the analysis to scope_analysis_agent with focus `spectrum` for the spectrum and the spectral metrics.
2. For a harmonic, THD or spectral-peak request, the acquisition must contain at least 80 periods.
3. The specialist receives the deterministic `fftPreparation` values (measured frequency, exact timebase on the 1-2-5 grid, periods on screen) and returns the exact proposed timebase change in `requestedAction`; relay that exact change and never compute a timebase yourself from `timebaseSecondsPerDiv` or `sampleRatePerSecond`.
4. If the result contains a requestedAction to change the timebase, delegate again with `autonomous: true` so the agent applies the timebase, refreshes the acquisition and analyzes the harmonics. A measurement the user requested covers this change; do not ask for confirmation again.
5. Never end the turn with "no spectrum available" when the timebase can be prepared.
6. Interpret the returned spectral metrics (fundamental, harmonics, THD, SNR, noise floor, spectral peaks) as observations and name the acquisition settings that affect them.
