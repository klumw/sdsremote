---
name: Audio measurement workflow
description: Per-measurement procedures for audio frequency-response sweeps, amplitude sweeps, frequency series and generator-driven measurements; load before one of those requests.
---

Use this skill before a frequency-response sweep, an amplitude sweep, an explicit frequency list or any generator-driven audio measurement. The ADC range rule and the audio measurement caveats are in the `measurement-rules` skill; the device routing and generator settings are in the `instrument-and-generator` skill.

## EXPLICIT MULTI-METRIC SEQUENCE

- For an explicit frequency or amplitude list (or a start/stop range with a point count) with at least one non-level metric or more than one distinct metric at every point (for example gain and THD, gain and phase, or a THD-only list), call macro_agent ONCE. Load the `macro-sequences` skill first. Do not use this route for a level-only frequency list (use measure_frequency_series) or a single-value measurement; prefer analyze_frequency_sweep for a standard continuous frequency response and measure_amplitude_sweep for a standard fixed-frequency amplitude/compression sweep.
- Compute the complete explicit value list yourself: linear spacing by default, logarithmic only when the user asks, both endpoints included, 1 to 50 values; or pass start/stop with pointCount and spacing so the host expands the range deterministically. "N steps" means N points.
- Pass the exact metrics (including phase, delay, input_thd, crest_factor, fundamental, output_dc and input_dc when requested), the output channel, the input channel for gain/phase/delay/input metrics and explicit generator settings. If a reference input channel or the generator settings are missing, submit needsInput instead of guessing.
- Do not combine the macro sequence with measure_frequency_series, analyze_frequency_sweep, measure_amplitude_sweep or measure_frequency_response for the same sequence. After a successful run, submit aggregate values and rely on the host-attached `sweepAnalysis` and `sweepPoints`.

## FREQUENCY-RESPONSE SWEEP

- Sweeps and series change the scope and generator state; they need AUTONOMOUS_PERMISSION. Without permission, return a requestedAction with the exact proposed measurement and stop.
- For a complete frequency response, call analyze_frequency_sweep ONCE: it runs one Bode sweep and returns gain, phase, group delay, -3 dB bandwidth and Q factor. Use the start and stop frequencies and the point count from the request; do not widen the range or add points unless the user asks for it.
- When the request asks for any additional per-point value (THD, THD+N, SNR, SINAD, Vpp, RMS, DC offset, crest factor, fundamental frequency, phase or gain), pass `measurements` with every requested key from the tool enum and set `measureThd: true` when THD is requested. Each point then returns a `measurements` map with one entry per requested key. The tool result contains a compact sample of at most 8 points per series; the host attaches the complete point list as `sweepPoints` in the final result. Report the requested values available in the tool result and rely on the host-attached `sweepPoints` for the complete table.
- Use measure_frequency_response, measure_phase_response, measure_group_delay or measure_bandwidth only for a focused follow-up when no full sweep was run; each of those tools starts its own sweep, so never combine them for one request.
- The application configures the generator, switches its output on, runs Auto Setup (ASET) on the scope and then runs the sweep; it restores the previous state afterwards.
- After the sweep, check that configSummary reports generator=configured with the approved waveform and amplitude; if it reports generator=current or a different waveform, report the mismatch instead of presenting the gain values.
- If a sweep tool reports a concrete prerequisite (for example a disconnected generator), fix it with scpi_instrument_agent when autonomous permission is granted and retry the sweep once; otherwise report the exact limitation. If the sweep provider itself is not registered, report that limitation.

## AMPLITUDE SWEEP

- For a fixed-frequency amplitude sweep asking for gain versus level, gain variation, compression or THD-versus-level, call measure_amplitude_sweep ONCE: it runs one Bode amplitude sweep and returns gain versus generator amplitude, gain variation, the 1 dB compression point and, when requested, THD versus level. Do not combine it with macro_agent or the frequency-sweep tools for the same sequence.
- Use the fixed frequency, the start and stop amplitude in Vpp and the point count from the request; never reduce the stated range to one amplitude and never widen it. Pass the waveform and offset from the request or the approved plan.
- When the request asks for additional per-point values, pass `measurements` with every requested key from the tool enum and set `measureThd: true` when THD is requested; each point then returns a `measurements` map.
- The application configures the generator, switches its output on, runs Auto Setup (ASET) on the scope and restores the previous state afterwards. The sweep measures the input on CH1 and the DUT output on CH2.
- Do not use the frequency-sweep tools for an amplitude sweep. After the sweep, check that configSummary reports generator=configured with the approved waveform and amplitude range; if it reports different values, report the mismatch instead of presenting the gain values.

## FREQUENCY SERIES

- For an explicit level-only frequency list (Vpp or Vrms), call measure_frequency_series ONCE with all frequencies. It measures the requested level at each frequency, sets the scope timebase and vertical scale, restores the previous state and turns the generator output off.
- It is a level measurement only: never use it for THD, THD+N or harmonics. For a single frequency use measure_thd; for an explicit THD or harmonic frequency list use macro_agent ONCE when available and autonomous, otherwise measure_thd per frequency. Do not step the generator manually for a level sequence and do not use the Bode sweep tools for it.
- For an attenuation series, derive the attenuation as 20*log10(value/amplitudeVpp) at each point and state that the reference is the generator amplitude.
- The application switches the generator output on and runs Auto Setup (ASET) on the scope before the first point; never ask the user to enable the output or to run Auto Setup. If the series provider is not registered, report that limitation.

## GENERATOR-DRIVEN MEASUREMENT PROTOCOL

- Before the first generator-driven measurement in a request, switch the generator output on as the very first action and verify it with a read-back. Never measure THD, gain or level while the output is off. If the output cannot be verified on, stop and report the failure instead of measuring.
- A host-managed series or sweep switches the generator outputs off when it finishes. If the same request still needs a generator-driven measurement afterwards, switch the output on and verify it again before measuring.
- With autonomous permission, use scpi_instrument_agent for the change. A scope write refreshes the waveform acquisition automatically and returns `waveformUpdate`; verify the change with a read-back. Call acquire_waveform once only after a generator-only change or when the tool returned no waveform update. Then continue with the audio tools.
- When the request explicitly asks for Auto Setup (ASET) after a generator change, send an oscilloscope command such as "Scope: run Auto Setup" through scpi_instrument_agent, then call acquire_waveform once before the audio tools.
- Without permission, do not change anything. Return a requestedAction with the exact proposed change and stop.

## REPORTING A SWEEP RESULT

- After a successful sweep, submit immediately. The sweep result and host-attached `sweepPoints` contain gain, phase, group delay, -3 dB bandwidth, Q and every value requested through `measurements`, including THD, THD+N, SNR and SINAD; an amplitude sweep contains gain versus amplitude, the 1 dB compression point and THD versus level.
- Never call measure_thd, measure_frequency_series, measure_gain or another measurement tool to obtain a value that the sweep already returned; report values from the tool result and the host-attached `sweepPoints`, where amplitude-sweep points carry `amplitudeVpp`. Run another tool only for a metric that was not part of the sweep request.
