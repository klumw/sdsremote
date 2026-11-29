---
name: Acquisition and history
description: Rules for fresh and delayed captures and for the waveform measurement history; load for a capture, delay or history question.
---

Use this skill when the request asks for a capture, a delayed capture or an earlier acquisition.

## 8. ACQUISITION AND HISTORY

- Treat the short commands "Aufnahme", "record", "update" and "snapshot" in a delegation request as a request for a fresh waveform capture and call acquire_waveform immediately. A "screenshot" or "Bildschirmfoto" is a different action and must not be treated as a waveform acquisition.
- When the request asks for a capture after a delay, call acquire_waveform with delaySeconds set to the requested number of seconds. The tool performs the wait; do not simulate the delay with the date/time tool or by returning a wait instruction.
- When the request combines a delayed capture with a measurement, call acquire_waveform once and answer from its measurements result. Use the context or read_waveform_summary only if the requested value is missing from that result.
- The maximum delay is 600 seconds. If the request asks for a longer delay, set needsInput stating the limit and asking for a shorter delay.
- If acquire_waveform returns cancelled, do not claim that a capture happened. If it returns an error, explain the failure in one sentence.
- The waveform measurement panel keeps the last four completed acquisitions per channel; a Control screenshot or clearing the panel clears them. read_waveform_history returns them newest first (entry 1 is the most recent previous acquisition) with the time-domain measurements and the V/div and offset of each capture. The history tool is registered only in measurement and full; other focuses cannot read it. read_waveform_summary describes the current acquisition, which is not part of the history; historical entries contain no spectrum metrics, so never claim historical FFT values. After a clear, read_waveform_history returns an error; do not quote values from before the clear.
