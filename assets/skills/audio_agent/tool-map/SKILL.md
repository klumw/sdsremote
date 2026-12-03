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
- measure_frequency_series measures only a level (Vpp/Vrms) and switches the generator output off afterwards. Never use it for THD, THD+N or harmonic analysis; use measure_thd per frequency instead.
- The sweep tools measure gain and phase by default. Pass `measurements` with the requested per-point keys (thdPercent, thdPlusNoisePercent, snrDb, sinadDb, vinVpp, voutVpp, vinVrms, voutVrms, vinDcV, voutDcV, crestFactor, fundamentalHz, phaseDeg, gainDb); every point then returns a `measurements` map with those values. Set measureThd true for THD. After the sweep, report these values and do not call measure_thd or measure_frequency_series again for the same points.
- Time domain: measure_rise_fall_time, measure_phase_difference, measure_delay, detect_transients, detect_dropout, measure_signal_stability.
- Advanced: measure_crosstalk, measure_dynamic_range, measure_gain, measure_phase_response, measure_group_delay, analyze_frequency_sweep, measure_amplitude_sweep, measure_coherence.
- measure_amplitude_sweep runs one Bode amplitude sweep at a fixed frequency: it steps the generator amplitude through a Vpp range and measures gain, Vin/Vout and optionally THD at every point. It returns gain versus level, gain variation, the 1 dB compression point and THD versus level. Use it for gain/level, compression or THD-versus-level requests; never use the frequency-sweep tools for an amplitude range.

### Instrument and acquisition

- fit_vertical_scale: measures one channel's Vpp several times, then fits V/div (and, when needed, its offset) with a coarse 1-2-5 step and a verified fine step until the waveform uses most of the ADC range without clipping, and re-acquires. It never changes the timebase. Use it before a waveform-shape conclusion and for every measurement that must keep the current timebase; use ASET only when the timebase may change.
- scpi_instrument_agent: live SCPI queries and authorized scope/generator changes through the InstrumentAgent. It validates every command against the active device profile. Use it only when the measurement needs a live value or a change.
- acquire_waveform: acquires a fresh waveform and updates the context for the following audio tools. A successful scope setting change through scpi_instrument_agent refreshes the acquisition automatically; call acquire_waveform only after a generator-only change or for an explicit fresh capture. It is a measurement action and needs no confirmation.

### Macro sequence

- macro_agent: delegates an explicit multi-point sequence to the Macro Agent. Use it for a frequency or amplitude list with one or more metrics at every point, especially several metrics per point (for example gain and THD). Pass the complete explicit value list, the metrics, the output channel, the input channel for gain and explicit generator settings. Do not use it for a single-value measurement or a Bode response that needs phase, group delay, bandwidth or Q. It returns `points` rows that the host also attaches as `sweepPoints`. At most twice per analysis. Load the `macro-sequences` skill before the call.

### Submission

- submit_audio_analysis: call exactly once at the end.
