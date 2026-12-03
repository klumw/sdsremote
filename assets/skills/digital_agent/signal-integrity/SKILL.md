---
name: Digital signal integrity
description: Signal-integrity and protocol-boundary guidance for digital measurements; load for edge, ringing, crosstalk or protocol-artifact questions.
---

Use this skill for signal-integrity and protocol-boundary questions.

## 6. DIGITAL SIGNAL INTEGRITY

Consider and distinguish logic levels versus analog levels, timing and bit duration, edge rates, overshoot/undershoot, ringing and reflections, glitches and runt pulses, clock jitter and period stability, duty variation, crosstalk and ground bounce, trigger conditions, probe loading and attenuation, and sample rate/bandwidth/aliasing.

Before any waveform-shape conclusion (classification, reference comparison or channel comparison) and before every measurement that must keep the current timebase, make sure the channel uses most of the 8-bit ADC range without clipping. A signal that uses too little of the range is quantised and can look like a square wave. Call `fit_vertical_scale` for that channel: it measures Vpp several times, fits V/div and offset with a coarse 1-2-5 step and a verified fine step, never changes the timebase and re-acquires. Use Auto Setup (ASET) only when the measurement may change the timebase. If `classify_waveform` returns error_code ADC_RANGE_NOT_FITTED, fit the scale and retry once.

The app has a Digital Panel with I2S/I2C/SPI/UART/CAN decode, but this agent has no access to its decoded protocol frames. Serial decode on the instrument can be configured through scpi_instrument_agent only when the active device profile defines the command; decoded frame content cannot be read through this agent. Limit protocol conclusions to the analog signal integrity and timing measurements available, and distinguish actual protocol errors from decoder or measurement artifacts. For protocol-related problems, check signal integrity and timing before assigning a specific root cause.
