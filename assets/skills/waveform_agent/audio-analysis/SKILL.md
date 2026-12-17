---
name: Audio analysis
description: Audio analysis focus blocks, the autonomous measurement rule and the sweep-point rules; load before a direct audio_analysis_agent call.
allowed-tools:
  - audio_analysis_agent
---

# Audio analysis

Delegates an audio measurement or analysis request to the AudioAgent sub-agent.
The AudioAgent has all deterministic audio tools (level, clipping, DC offset,
frequency, noise floor, SNR, crest factor, channel balance, THD, THD+N, SINAD,
harmonics, intermodulation, distortion, hum, interference, spectral peaks,
bandwidth, rise/fall time, phase, delay, transients, dropout, stability,
crosstalk, dynamic range, gain, frequency response, phase response, group
delay, frequency and amplitude sweeps and coherence), can call the InstrumentAgent for live queries and
authorized scope/generator changes, and can acquire a fresh waveform.

Use this specialist for audio-specific metrics and generator-driven audio sweeps. General analog scope readouts belong to `scope_analysis_agent`; digital logic-level and timing checks belong to `digital_analysis_agent`. Do not duplicate their measurements.

`focus` selects a capability block: level_distortion (level, distortion, noise, SNR, THD), time_domain (waveform timing and amplitude, rise/fall, phase, delay), frequency_response (sweeps, Bode, coherence), frequency_series (explicit frequency lists), macro_sequence (explicit multi-metric sequence; direct-call exception below) or full (everything).

A direct call for a measurement the user requested passes `autonomous: true`; do not ask a separate measurement or autonomous-permission question. The measurement request authorizes the scope and generator changes the AudioAgent performs inside that measurement. The generator consent panel still applies before generator writes. When the request went through planner_agent, the planner form collects the setup data and plan approval covers the planned steps; after approval, run all measurements without asking again. An explicit multi-metric sequence (two or more metrics at every point of a stated frequency or amplitude list or range) is called directly with focus `macro_sequence` and `autonomous: true`; do not call planner_agent for it.

For a direct audio_analysis_agent sweep (not a planner plan), use the point count the user stated. When none is stated, use 10 points; do not ask for the point count. The app supports 2-50 points per sweep and the sweep duration grows with the point count. Do not increase the point count on your own.
