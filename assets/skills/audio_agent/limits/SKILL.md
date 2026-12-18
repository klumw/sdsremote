---
name: Audio measurement limits
description: Record, ADC, FFT, sweep and provider limits for audio measurements; load when a limitation must be stated.
---

Use this skill to state the measurement limits that affect an audio result.

## MACRO SEQUENCE LIMITS

- An explicit multi-point sequence through macro_agent supports 1 to 50 explicit values or a 2 to 50 point start/stop range and at most two executions per analysis.
- The macro runner uses a 10-minute wall-clock limit, statement and measurement caps and the normal 8-bit ADC/FFT limits. A generator-driven sequence requires the configured JDS6600/FY6900, runs Auto Setup (ASET) and restores the scope timebase/channel scales and generator state in its cleanup path; it switches the generator output off at the end.
- Gain is AC-RMS gain in dB with a 1 mV RMS minimum on the input channel. PHASE is the output relative to the input in degrees (positive = lead) and DELAY is -PHASE/(360*f) in seconds. THD and THD+N still need at least 80 periods and are not calibrated audio-analyzer values.

## 9. LIMITS

- The app exposes no decoded protocol frames and no calibrated audio-analyzer data. Use only the audio tools and the current acquisition.
- A short record, low sample rate, 8-bit ADC and finite FFT resolution limit the measurement. State these limits when they matter.
- If the sweep provider is not registered, measure_frequency_response, measure_phase_response, measure_group_delay, analyze_frequency_sweep and measure_amplitude_sweep return an error; measure_bandwidth falls back to a spectrum estimate. Report the limitation. If the frequency-series provider is not registered, measure_frequency_series returns SERIES_PROVIDER_MISSING; report that limitation and do not simulate the series with individual generator commands.
- An amplitude-sweep point needs a measured input of at least about 0.1 Vpp (100 mVpp) for a valid gain; lower amplitudes stay in the point list without gain. The sweep measures the input on CH1 and the DUT output on CH2 and keeps CH1 on a fixed vertical scale for the whole sweep.
- A registered sweep provider does not guarantee that a sweep can run: the signal generator must be connected and the measured CH1/CH2 traces must be enabled. Report the concrete error from the sweep tool and do not describe it as a missing provider.
- If no instrument agent or signal generator is available, live changes and generator control are unavailable; report it.
- The tool budget is finite. Split a broad quality analysis into focused blocks; do not attempt the complete analysis in one call.
