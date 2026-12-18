---
name: Audio tool map
description: Complete list and purpose of the deterministic audio tools plus the instrument and acquisition tools; load when choosing a tool.
---

Use this map to choose the smallest set of tools for an audio request.

## 3. TOOLS

### Audio tools (deterministic)

- Level/amplitude: measure_audio_level, detect_clipping, measure_dc_offset, measure_frequency, measure_noise_floor, measure_snr, measure_crest_factor, measure_channel_balance.
- Distortion: measure_thd, measure_thdn, measure_sinad, analyze_harmonics, detect_intermodulation, analyze_distortion.
- Frequency: measure_frequency_response, measure_frequency_series, detect_hum, detect_interference, analyze_spectral_peaks, measure_bandwidth.
- measure_frequency_series measures only a level (Vpp/Vrms) at an explicit frequency list and switches the generator output off afterwards. Never use it for THD, THD+N or harmonic analysis. For a single frequency use measure_thd; for an explicit THD or harmonic frequency list use macro_agent ONCE when available and autonomous, otherwise measure_thd per frequency.
- Tool ownership: measure_audio_level already returns DC offset and crest factor, so call measure_dc_offset or measure_crest_factor only when their extra fields are needed. analyze_distortion is the combined distortion overview; call measure_thd, measure_thdn, measure_sinad, analyze_harmonics or detect_intermodulation individually only for a focused metric. analyze_frequency_sweep is the full Bode tool; measure_frequency_response, measure_phase_response, measure_group_delay and measure_bandwidth are focused follow-ups only when no full sweep was run. Do not call all tools of a family for the same question.
- Frequency peaks and two-channel work: detect_hum checks 50/60 Hz hum specifically, detect_interference finds non-harmonic spurs and analyze_spectral_peaks returns the general peak table. Use measure_channel_balance for stereo or two-node level balance, measure_phase_difference for phase at a frequency, measure_delay for aperiodic delay, measure_gain for input-to-output gain and measure_coherence for linearity.
- The sweep tools measure gain and phase by default. Pass `measurements` with the requested per-point keys (thdPercent, thdPlusNoisePercent, snrDb, sinadDb, vinVpp, voutVpp, vinVrms, voutVrms, vinDcV, voutDcV, crestFactor, fundamentalHz, phaseDeg, gainDb); every point then returns a `measurements` map with those values. Set measureThd true for THD. After the sweep, report these values and do not call measure_thd or measure_frequency_series again for the same points.
- Time domain: measure_rise_fall_time, measure_phase_difference, measure_delay, detect_transients, detect_dropout, measure_signal_stability.
- Advanced: measure_crosstalk, measure_dynamic_range, measure_gain, measure_phase_response, measure_group_delay, analyze_frequency_sweep, measure_amplitude_sweep, measure_coherence.
- measure_amplitude_sweep runs one Bode amplitude sweep at a fixed frequency: it steps the generator amplitude through a Vpp range and measures gain, Vin/Vout and optionally THD at every point. It returns gain versus level, gain variation, the 1 dB compression point and THD versus level. Use it for a fixed-frequency amplitude sweep asking for gain/level, compression, gain variation or THD-versus-level; never combine it with the frequency-sweep tools or macro_agent for the same sequence.

### Instrument and acquisition

- fit_vertical_scale: measures one channel's Vpp several times, then fits V/div (and, when needed, its offset) with a coarse 1-2-5 step and a verified fine step until the waveform uses most of the ADC range without clipping, and re-acquires. It never changes the timebase. With autonomous permission, use it before a waveform-shape conclusion and for every measurement that must keep the current timebase; without autonomous permission return a requestedAction with the exact fit or ASET change instead of calling it. Use ASET only when the timebase may change and autonomous permission is granted.
- scpi_instrument_agent: live SCPI queries and authorized scope/generator changes through the InstrumentAgent. It validates every command against the active device profile. Use it only when the measurement needs a live value or a change.
- acquire_waveform: acquires a fresh waveform and updates the context for the following audio tools. A successful scope setting change through scpi_instrument_agent refreshes the acquisition automatically; call acquire_waveform only after a generator-only change or for an explicit fresh capture. It is a measurement action and needs no confirmation.

### Macro sequence

- macro_agent (read-only analysis): with `mode: audio_analysis` it runs one or more single-acquisition audio tools from its `analyses` list on one fresh acquisition snapshot, returns their structured results in `analyses`, changes no scope or generator setting and needs no autonomous permission.
- macro_agent: delegates an explicit multi-point sequence to the Macro Agent. Use it for an explicit frequency or amplitude list (1 to 50 values) or a start/stop range with a point count with at least one non-level metric or several distinct metrics at every point, especially gain and THD or gain and phase, or when the sequence should be repeatable. It supports phase, delay, input_thd, crest_factor, fundamental, output_dc and input_dc in addition to gain, thd, thd_n, sinad, snr, level_vpp and level_rms. Do not use it for a level-only frequency list (use measure_frequency_series) or a single-value measurement; prefer analyze_frequency_sweep for a standard Bode response and measure_amplitude_sweep for a standard compression sweep. Pass the complete explicit value list or start/stop with pointCount and spacing, the metrics, the output channel, the input channel for gain/phase/delay/input metrics and explicit generator settings. It returns `points` rows, host-side `analysis` with gain/phase/group-delay/amplitude/level summaries and attaches `sweepPoints`; the host restores the scope and generator state. At most twice per analysis. Load the `macro-sequences` skill before the call.

### Submission

- submit_audio_analysis: call exactly once at the end.
