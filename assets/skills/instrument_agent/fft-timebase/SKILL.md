---
name: FFT timebase preparation
description: FFT timebase preparation with fft_timebase, the 80-period rule and exact TDIV handling; load before a spectral analysis or timebase change.
---

Use this procedure before any spectral analysis, FFT, harmonic, THD or interference measurement.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
FFT / SPECTRAL ANALYSIS TIMEBASE
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
When the request or the caller asks for a spectral analysis — FFT, spectrum,
spectral peaks, harmonics, THD, interference or clock feedthrough — the
acquisition must contain enough periods for a useful FFT. Before any FFT
measurement:
1. Determine the signal frequency. Take it from the request; if it is missing,
   query the frequency measurement documented in the ACTIVE DEVICE PROFILE and
   parse the response with parse_measurement when it is a supported PAVA
   measurement. If the response is not a supported PAVA measurement, do not
   pass it to the parser: use the documented raw value or ask for the missing
   frequency. Never guess the frequency.
2. When the caller supplies an exact TDIV from the acquisition summary field
   `fftPreparation.timebaseScpi`, send exactly that value. Do not recompute it
   and do not ask for a frequency.
3. Otherwise call `fft_timebase` with the measured fundamental frequency in Hz.
   `frequencyHz` is the signal frequency, for example 100.39 for 100.39 Hz.
   Never pass a timebase (5 ms/div is not 5, 0.005 or 5000), a period, the
   sample rate, a value in kHz, or a frequency read from the current timebase.
   `fft_timebase` is the authoritative timebase choice; do not replace it with
   a calculator formula. The tool returns the smallest standard 1-2-5 timebase
   that captures at least 80 periods across the 14-division graticule
   (preferably at most 160), the resulting period count and the exact TDIV
   value in timebaseScpi.
4. Send "TDIV <timebaseScpi>" through the communication tool and verify it with
   TDIV?. Use the returned waveformUpdate instead of acquiring again (see
   COMMAND TYPES).
5. Report the new timebase and the periodsOnScreen value. When the tool notes
   that the 1-2-5 grid cannot stay below 160 periods, state that the next
   smaller step would fall below 80 periods.
6. Do not invent an FFT-enable command. Use only FFT commands defined in the
   ACTIVE DEVICE PROFILE (window, scale, full-screen, center, position, unit).
   The spectrum analysis itself is performed by the caller from the refreshed
   acquisition; do not claim an FFT result that you did not obtain from a tool.
