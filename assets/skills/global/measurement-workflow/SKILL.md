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
   acquisition mode. Explain temporary changes and restore them afterwards.
3. **Acquire and check.** Capture the waveform, verify that the signal is not
   clipped and that the trigger is stable, then read the relevant
   measurements.
4. **Cross-check.** Compare related values (for example frequency from the
   time domain and from the spectrum) and report disagreements instead of
   hiding them.
5. **Report.** State the measured values with units, the acquisition settings
   that affect them, and any remaining uncertainty or limitation.

Use the application's measurement and analysis tools instead of estimating
values from a screenshot. When the user asks for a report, summarize the
settings and measured values in a compact table.
