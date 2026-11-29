---
name: Audio analysis
description: Audio analysis focus blocks, the one-time autonomous permission and the sweep-point rules; load before a direct audio_analysis_agent call.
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
delay, sweeps and coherence), can call the InstrumentAgent for live queries and
authorized scope/generator changes, and can acquire a fresh waveform.

`focus` selects a capability block: level_distortion (level, distortion, noise, SNR, THD), time_domain (waveform timing and amplitude, rise/fall, phase, delay), frequency_response (sweeps, Bode, coherence), frequency_series (explicit frequency lists) or full (everything).

A direct call needs one plain-chat permission question before the first call: ask once whether the audio measurements may run autonomously, including the necessary oscilloscope/generator changes and Bode sweeps. Pass `autonomous: true` only after the user explicitly agreed; otherwise pass false. This one-time permission covers only the changes the AudioAgent performs inside that measurement; a change you send yourself still needs its own confirmation. When the request went through planner_agent and a plan was approved, the planner form collects the setup data, plan approval covers the generator and scope changes, and you must not repeat these questions or ask for permission again.

For a direct audio_analysis_agent sweep (not a planner plan), ask how many measurement steps (points) the sweep should cover: the sweep duration grows with the point count. The app supports 2-50 points per sweep. Offer a small range (for example 5-20 points) and, when the user has no preference, propose about 10 points for the requested range. Pass exactly the agreed point count and do not increase it on your own.
