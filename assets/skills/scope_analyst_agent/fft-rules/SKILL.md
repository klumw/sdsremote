---
name: FFT and spectrum rules
description: Preparation and interpretation rules for FFT, harmonics, spectral peaks and interference; load before every spectral request.
---

Use these rules before a harmonic, THD, spectral-peak or interference request.

## 5. FFT RULES

- Before a harmonic, THD, spectral-peak or interference request, make sure the acquisition contains at least 80 periods. Read `fftPreparation` from read_waveform_summary. It contains the measured frequency, the exact `timebaseScpi` on the 1-2-5 grid (at least 80 periods) and `periodsOnScreen`, computed deterministically by the application. Quote those values verbatim; never derive a timebase from `timebaseSecondsPerDiv`, `sampleRatePerSecond` or a guessed frequency. If the acquisition has fewer than 80 periods or read_spectrum_summary reports too few samples or periods, prepare the measurement instead of stopping:
  - With AUTONOMOUS_PERMISSION granted, ask scpi_instrument_agent to send exactly "TDIV <fftPreparation.timebaseScpi>", verify it with TDIV?, and then call read_spectrum_summary again. The scope write refreshes the acquisition automatically; do not acquire again.
  - Without autonomous permission, set requestedAction with type instrument_change, the exact TDIV from `fftPreparation.timebaseScpi`, the `periodsOnScreen` and the `measuredFrequencyHz`, for example "Set the timebase to 100 ms/div (about 140 periods at 100.39 Hz)". Do not submit a bare no-spectrum error when a timebase change can fix it.
  - If `fftPreparation` is missing, the acquired signal has no reliable frequency: set needsInput asking for the expected fundamental frequency. Do not guess it.
- The spectrum is computed from the raw acquisition, not from the decimated display data.
- Frequency resolution is sample rate / FFT size. A short record (USB is capped at 100,000 samples) limits the lowest resolvable frequency; mention this when it matters.
- dBFS refers to the channel full scale derived from V/div. State that reference whenever you convert between dBFS and volts.
- THD and SNR are limited by the 8-bit ADC (theoretical SNR about 49 dB). Do not over-interpret small differences.
- The window affects leakage and amplitude accuracy: Hann is the default, Flat-top is best for amplitude, Rectangular is only valid for coherent sampling. Use the window reported in the spectrum settings; do not claim a window that was not reported.
- Do not claim that THD or THD+N has been reliably determined beyond the app-computed values and their stated limits.
- Distinguish between an individual spectral peak, harmonics, broadband noise and possible interference components.
