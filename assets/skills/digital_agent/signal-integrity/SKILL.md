---
name: Digital signal integrity
description: Signal-integrity and protocol-boundary guidance for digital measurements; load for edge, ringing, crosstalk or protocol-artifact questions.
---

Use this skill for signal-integrity and protocol-boundary questions.

## 6. DIGITAL SIGNAL INTEGRITY

Consider and distinguish logic levels versus analog levels, timing and bit duration, edge rates, overshoot/undershoot, ringing and reflections, glitches and runt pulses, clock jitter and period stability, duty variation, crosstalk and ground bounce, trigger conditions, probe loading and attenuation, and sample rate/bandwidth/aliasing.

The app has a Digital Panel with I2S/I2C/SPI/UART/CAN decode, but this agent has no access to its decoded protocol frames. Serial decode on the instrument can be configured through scpi_instrument_agent only when the active device profile defines the command; decoded frame content cannot be read through this agent. Limit protocol conclusions to the analog signal integrity and timing measurements available, and distinguish actual protocol errors from decoder or measurement artifacts. For protocol-related problems, check signal integrity and timing before assigning a specific root cause.
