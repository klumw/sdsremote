---
name: Specification parameter mapping
description: Deterministic mapping from extracted specification parameters to the fault-analysis specification; load when explaining which parameter feeds which limit.
---

The tool performs this mapping. Use this reference only to explain the mapping or to check which specification a parameter feeds.

## MAPPING
The tool maps the following parameters deterministically to the fault-analysis specification. You do not perform this mapping:
- peak_to_peak_voltage → amplitude range
- high_level_voltage / low_level_voltage → amplitude expected Vmax/Vmin with tolerance
- dc_offset / baseline_voltage → DC offset with tolerance
- absolute_max_voltage / absolute_min_voltage → clipping limits
- frequency → frequency error with tolerance
- rise_time / fall_time → maximum edge times
- duty_cycle → duty cycle with tolerance
- propagation_delay → delay with tolerance
- jitter_time / jitter_percent → maximum jitter
- settling_time / overshoot → settling limits
- ringing_amplitude / ringing_frequency → ringing threshold and frequency limits
- noise_rms_voltage / snr → maximum noise and minimum SNR
- thd → maximum THD
- crosstalk_db / crosstalk_percent → maximum crosstalk
- spurious_level / spurious_amplitude → spurious limits
- amplitude_stability → maximum amplitude variation
- transient_amplitude / transient_width → transient threshold and duration
- glitch_width → minimum valid pulse width

All other parameters are still extracted and shown in the table; they are informational for the Waveform Agent.
