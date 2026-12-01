---
name: Measurement workflow
description: Structures an oscilloscope measurement from goal and setup through acquisition, verification and reporting.
---

# Measurement workflow

Follow this sequence for a complete measurement task.

1. **Clarify the goal.** Identify the signal, the quantity of interest
   (frequency, amplitude, rise time, distortion, protocol timing, ...), the
   expected range and any accuracy requirement.
2. **Prepare the acquisition.** Select the channel, probe attenuation,
   coupling, vertical scale, timebase, trigger source, trigger level and
   acquisition mode. Set the vertical scale so the signal uses most of the
   8-bit ADC range without clipping; a signal that uses too little of the range
   is quantised and can look like a square wave. Explain temporary changes and
   restore them afterwards.
3. **Acquire and check.** Capture the waveform, verify that the signal is not
   clipped, uses most of the ADC range and has a stable trigger, then read the
   relevant measurements. When the timebase must not change, fit the vertical
   scale step by step; ASET is allowed only where the timebase may change.
   Never judge the waveform shape before the ADC range fits.
4. **Cross-check.** Compare related values (for example frequency from the
   time domain and from the spectrum) and report disagreements instead of
   hiding them.
5. **Report.** State the measured values with units, the acquisition settings
   that affect them, and any remaining uncertainty or limitation.

Use the application's measurement and analysis tools instead of estimating
values from a screenshot. When the user asks for a report, summarize the
settings and measured values in a compact table.
