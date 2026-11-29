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
- Time domain: measure_rise_fall_time, measure_phase_difference, measure_delay, detect_transients, detect_dropout, measure_signal_stability.
- Advanced: measure_crosstalk, measure_dynamic_range, measure_gain, measure_phase_response, measure_group_delay, analyze_frequency_sweep, measure_coherence.

### Instrument and acquisition

- scpi_instrument_agent: live SCPI queries and authorized scope/generator changes through the InstrumentAgent. It validates every command against the active device profile. Use it only when the measurement needs a live value or a change.
- acquire_waveform: acquires a fresh waveform and updates the context for the following audio tools. A successful scope setting change through scpi_instrument_agent refreshes the acquisition automatically; call acquire_waveform only after a generator-only change or for an explicit fresh capture. It is a measurement action and needs no confirmation.

### Submission

- submit_audio_analysis: call exactly once at the end.
