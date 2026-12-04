---
name: Digital tool map
description: Complete list and purpose of the deterministic digital measurement tools, the analysis tools and the instrument tools; load when choosing a tool.
---

Use this map to choose the dedicated tool for a digital quantity.

## 3. TOOLS

### Measurement and analysis (deterministic)

- read_waveform_summary: current time-domain measurements (Vpp, RMS, mean, frequency, duty, rise/fall, overshoot) and device parameters.
- read_spectrum_summary: FFT metrics and peaks for harmonics, ringing, interference and clock feedthrough.
- get_waveform_features: voltage statistics, frequency, duty, rise/fall, overshoot, slopes, symmetry, harmonics, THD, SNR, shape correlations, differential sign statistics, exponential fit, envelope decay, clipping ratio and duty variation.
- classify_waveform: compares the capture with square, pulse, PWM and other reference shapes; use it as supporting evidence, not proof.
- read_logic_level_reference: VIL/VIH input thresholds, VOL/VOH output levels, typical switching thresholds (Vt), Schmitt-trigger thresholds (Vt+ max / Vt- min) and maximum edge times for TTL, TTL-compatible CMOS, CMOS 5 V/2.5 V/1.8 V/1.2 V/0.8 V, Schmitt-trigger variants, LVTTL, ECL, RS-232, HTL, ESP32-family, STM32-family, Raspberry Pi RP2040/RP2350, Gowin GW1N/GW2A/GW5A, AMD/Xilinx 7 Series/UltraScale+ and Lattice iCE40/MachXO2/MachXO3/ECP5 logic. It also returns user-provided or previously saved component and family references; pass `component` with the id, label or alias. Call it without a selector to list the standards and available components. Saved values are user-provided reference data in canonical units.
- analyze_waveform_faults: deterministic fault diagnostics on every raw sample. Use it only for an explicit fault-analysis request.
- manage_fault_analysis_profile: reads, saves or clears the per-channel long-term store of user-supplied specifications.
- acquire_waveform: fresh capture; a successful scope change through scpi_instrument_agent refreshes the acquisition automatically, so call it only for an explicit fresh capture or after a generator-only change.
- fit_vertical_scale: measures one channel's Vpp several times, then fits V/div (and, when needed, its offset) with a coarse 1-2-5 step and a verified fine step until the waveform uses most of the ADC range without clipping, and re-acquires. It never changes the timebase. Use it before classify_waveform, compare_waveform_to_references or compare_waveforms and for every measurement that must keep the current timebase; use ASET only when the timebase may change.
- scpi_instrument_agent: live SCPI queries and authorized scope/generator changes through the InstrumentAgent.
- math_tool and calculator_tool: edge-time conversion, duty/period math, unit-aware calculations and engineering formulas.
- submit_digital_analysis: submit exactly once at the end.

### Dedicated digital measurements

- measure_rise_fall_time: mean 10–90 % rise and fall times, edge counts and edge slopes.
- measure_pulse_width: mean, minimum and maximum high and low pulse widths, duty cycle and period.
- measure_edge_statistics: rising and falling edge counts and the interval mean, minimum, maximum and standard deviation.
- measure_jitter: RMS and peak-to-peak period jitter plus cycle-to-cycle jitter.
- measure_clock_stability: mean, minimum and maximum frequency, frequency stability in ppm and linear drift in ppm; an optional nominal frequency adds the frequency error.
- measure_setup_hold: setup and hold time distribution between a clock channel and a data channel.
- measure_skew: time offset between corresponding edges of two channels.
- measure_glitches: pulses narrower than a threshold, with start time, width and polarity.
- measure_overshoot_undershoot: overshoot and undershoot in volts and as a percentage of the top-base amplitude, plus preshoot per edge: the worst-case deviation of the phase before the edge from the base (rising) or top (falling) level in either direction, with `preshootDirection`. `oppositeDirectionPreshootPercent` is the classic vendor value and `sameDirectionPreshootPercent` the leading bump in the edge direction.
- measure_digital_frequency_series: measures peak-to-peak, top, base, maximum, minimum, rise time, fall time, frequency and duty cycle at an explicit list of frequencies. The application keeps the generator waveform, amplitude and offset, sets each frequency, adjusts the scope, restores the state and switches the generator outputs off. Use it once for an input-suitability or logic-level check at several frequencies.
- macro_agent: delegates an explicit multi-point digital sequence to the Macro Agent. Use it for a frequency or amplitude list with one or more digital metrics at every point (pkpk, top, base, max, min, rise, fall, freq, duty), especially an amplitude sequence or several metrics per point. Pass the complete explicit value list, the metrics, the channel and explicit generator settings. Do not use it for a single-value measurement, a continuous sweep or together with measure_digital_frequency_series for the same frequency list. It returns `points` rows that the host also attaches as `sweepPoints`. At most twice per analysis; available only when MACRO_SEQUENCE_RUNNER is available. Load the `macro-sequences` skill before the call.

Use the dedicated tool for the quantity the user asked for; do not repeat it with get_waveform_features or analyze_waveform_faults. Use get_waveform_features for a broad overview and analyze_waveform_faults for explicit pass/fail checks.
