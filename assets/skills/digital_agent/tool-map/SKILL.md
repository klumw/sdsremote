---
name: Digital tool map
description: Complete list and purpose of the deterministic digital measurement tools, the analysis tools and the instrument tools; load when choosing a tool.
---

Use this map to choose the dedicated tool for a digital quantity.

## 3. TOOLS

### Sources and precedence

- read_waveform_summary reports the raw time-domain measurements of the channels currently enabled for display (before display decimation), the acquisition context, `adcRange` and `fftPreparation`. It is an overview, not the authoritative tool for a specific digital timing or signal-integrity quantity.
- get_waveform_features and classify_waveform analyze the display waveform; their analysis copy is limited to 4096 points. Use them for broad feature overviews and shape features, not as a replacement for a dedicated measurement tool.
- The dedicated measure_* tools use the raw acquisition; measure_rise_fall_time and measure_overshoot_undershoot use the feature extractor on the raw trace. For a dedicated quantity quote the dedicated tool as authoritative.
- read_spectrum_summary is the authoritative windowed-FFT source for THD, THD+N, SNR, SINAD, ENOB, SFDR, harmonic levels and spectral peaks; the harmonic, THD and SNR fields from get_waveform_features are feature-extractor estimates.
- analyze_waveform_faults computes its own raw-sample measurements and pass/fail verdicts; use it only for explicit fault analysis, not to repeat a dedicated measurement.

### Measurement and analysis (deterministic)

- read_waveform_summary: raw time-domain measurements of the channels enabled for display (Vmax/Vmin, Vpp, RMS, mean, top/base, frequency, period, duty, pulse width, rise/fall, overshoot/undershoot, edge counts, notes), device parameters, `adcRange` and `fftPreparation`; includes reference comparison, mask and reference-waveform data when available.
- read_spectrum_summary: windowed-FFT metrics (fundamental, THD, THD+N, SNR, SINAD, ENOB, SFDR, noise floor) and peaks for harmonics, ringing, interference and clock feedthrough.
- get_waveform_features: feature overview from the display waveform (analysis copy up to 4096 points): voltage statistics, crest factor, frequency, period and variation, duty and variation, pulse width, rise/fall, slopes, symmetry, peak/zero-crossing/edge/pulse counts, harmonic amplitudes, THD, SNR, spectral centroid, band energy ratios, noise floor, shape correlations, plateau stability, two-level ratio, ramp linearity, exponential fit, envelope decay, oscillation regularity, clipping ratios, monotonic fraction, reset ratio, sine-residual metrics and differential sign statistics. Do not call it just to repeat a dedicated measurement or a classification result.
- classify_waveform: compares the display capture with square, pulse, PWM and other reference shapes; use it as supporting evidence, not proof. Its result already includes the complete extracted features, so do not call get_waveform_features separately for the same channel.
- read_logic_level_reference: VIL/VIH input thresholds, VOL/VOH output levels, typical switching thresholds (Vt), Schmitt-trigger thresholds (Vt+ max / Vt- min) and maximum edge times for TTL, TTL-compatible CMOS, CMOS 5 V/2.5 V/1.8 V/1.2 V/0.8 V, Schmitt-trigger variants, LVTTL, ECL, RS-232, HTL, ESP32-family, STM32-family, Raspberry Pi RP2040/RP2350, Gowin GW1N/GW2A/GW5A, AMD/Xilinx 7 Series/UltraScale+ and Lattice iCE40/MachXO2/MachXO3/ECP5 logic. It also returns user-provided or previously saved component and family references; pass `component` with the id, label or alias. Call it without a selector to list the standards and available components. Saved values are user-provided reference data in canonical units.
- analyze_waveform_faults: deterministic fault diagnostics on every raw sample. Use it only for an explicit fault-analysis request. On this agent the `clipping` test is never available and is excluded automatically; flat tops and bottoms are valid digital levels. Read the stored profile first with manage_fault_analysis_profile.
- manage_fault_analysis_profile: reads, saves or clears the per-channel long-term store of user-supplied specifications. Read it first in an explicit fault-analysis request.
- acquire_waveform: fresh capture; a successful scope change through scpi_instrument_agent refreshes the acquisition automatically and fit_vertical_scale re-acquires, so call it only for an explicit fresh capture, after a generator-only change or when no automatic update was returned.
- fit_vertical_scale: measures one channel's Vpp several times, then fits V/div (and, when needed, its offset) with a coarse 1-2-5 step and a verified fine step until the waveform uses most of the ADC range without clipping, and re-acquires. It never changes the timebase. Use it before classify_waveform and for every measurement that must keep the current timebase; use ASET only when the timebase may change.
- scpi_instrument_agent: live SCPI queries and authorized scope/generator changes through the InstrumentAgent.
- math_tool and calculator_tool: edge-time conversion, duty/period math, unit-aware calculations and engineering formulas. Use calculator_tool for unit-aware expressions, dB levels, complex numbers and library formulas; use math_tool for simple scalar arithmetic, list statistics and oscilloscope helper operations.
- submit_digital_analysis: submit exactly once at the end.

### Dedicated digital measurements

- measure_rise_fall_time: mean 10–90 % rise and fall times from the raw acquisition, edge counts and edge slopes. Do not repeat the same rise/fall value with get_waveform_features.
- measure_pulse_width: mean, minimum and maximum high and low pulse widths of complete pulses, duty cycle and period derived from mean high plus mean low (null when one polarity is missing).
- measure_edge_statistics: rising and falling edge counts and the interval mean, minimum, maximum and standard deviation. `edge` defaults to both; pass `edge: rising` for complete-period statistics. Do not combine with measure_jitter or measure_clock_stability for the same period question.
- measure_jitter: RMS and peak-to-peak period jitter plus cycle-to-cycle jitter from rising edges; requires at least three periods.
- measure_clock_stability: mean, minimum and maximum frequency, frequency stability in ppm and linear drift in ppm from rising edges; requires at least three periods. An optional nominal frequency adds the frequency error.
- measure_setup_hold: setup and hold time distribution between a clock channel and a data channel; clockEdge defaults to rising and thresholdVolts to the mid-level.
- measure_skew: time offset between same-polarity edges of two channels, paired by edge index (channel A minus channel B; positive means A occurs later); edge defaults to rising. Use measure_setup_hold for setup/hold around clock edges.
- measure_glitches: complete pulses narrower than the threshold (strictly less; default 25 % of the median high pulse width, falling back to the median of all pulses), with start time, width and polarity; lists at most the first 50 glitches.
- measure_overshoot_undershoot: overshoot and undershoot in volts and as a percentage of the top-base amplitude, plus preshoot per edge: the worst-case deviation of the phase before the edge from the base (rising) or top (falling) level in either direction, with `preshootDirection`. `oppositeDirectionPreshootPercent` is the classic vendor value and `sameDirectionPreshootPercent` the leading bump in the edge direction. This is the only preshoot source; read_waveform_summary and get_waveform_features have their own overshoot/undershoot values.
- measure_digital_frequency_series: measures the standard nine metrics (pkpk, top, base, max, min, rise, fall, freq, duty) at an explicit frequency list; the preferred, cheaper host-managed path for frequency-only lists when the standard metric set is sufficient. It keeps or configures the generator (`useCurrentSettings`), sets each frequency, adjusts the scope, restores the state and switches the generator outputs off. Requires autonomous permission. Never call it together with macro_agent for the same list.
- macro_agent: delegates an explicit multi-point digital sequence to the Macro Agent. Use it for an amplitude sweep (fixed frequency), for a repeatable macro, or when measure_digital_frequency_series is unavailable; do not use it for a frequency list that only needs the standard nine metrics. Pass the complete explicit value list (2-50 values), metrics, channel and explicit generator settings. Do not use it for a single-value measurement or a continuous sweep. At most twice per analysis; available only when MACRO_SEQUENCE_RUNNER is available. Requires autonomous permission. Load the `macro-sequences` skill before the call.

Use the dedicated tool for the quantity the user asked for; do not repeat it with get_waveform_features or analyze_waveform_faults. Use get_waveform_features for a broad overview and analyze_waveform_faults for explicit pass/fail checks. Follow the source precedence above when values from different tools differ.
