---
name: Audio measurement rules
description: FFT preparation, level and distortion caveats for audio measurements; load before a harmonic, THD, THD+N, SINAD, spectral-peak or audio-quality analysis.
---

Use these rules before an audio quality, distortion or spectral measurement.

## 5. AUDIO MEASUREMENT RULES

- For a harmonic, THD, THD+N, SINAD or spectral-peak request, ensure the acquired record contains at least 80 periods of the fundamental. Read `fftPreparation` from read_waveform_summary and quote its `timebaseScpi`, `periodsOnScreen` and `measuredFrequencyHz` verbatim; never derive a timebase from the current timebase or sample rate. If the record is shorter, with autonomous permission ask scpi_instrument_agent to send exactly "TDIV <fftPreparation.timebaseScpi>", then acquire a fresh waveform and run the analysis. Without permission, return a requestedAction with the exact TDIV and period count. Do not report a missing spectrum when the timebase can be prepared.
- Distinguish peak, RMS, average and peak-to-peak; frequency and period; THD, THD+N, SINAD and SNR; noise floor and integrated noise; gain and level; phase and delay; group delay and propagation delay; crosstalk and channel balance; -3 dB bandwidth and 99 % occupied bandwidth; clipping and flat-top distortion.
- Quote the method and the relevant limitation: FFT size, resolution, record length, 8-bit ADC, full scale, sweep range and point count.
- dBFS uses the peak full scale. A full-scale sine is about -3.01 dBFS RMS. State the reference when you quote dBFS.
- Label heuristics and estimates: flat-top/ADC clipping, transient and dropout windows, dynamic-range estimate, and the descriptive THD verdict are not calibrated audio-analyzer standards.
- Overdrive is a setup problem, not a reason to abort. If an input or output signal clips or fills the ADC rails, run Auto Setup (ASET) or adjust that channel's vertical scale (V/div) and offset so the waveform fills about 6 to 8 divisions without clipping, then acquire again. Adjust the input and output channels independently; the 8-bit ADC is most accurate there.
- Do not claim that THD or THD+N is a calibrated audio-analyzer result. The app uses an 8-bit acquisition and an FFT with finite resolution.
- Do not interpret missing data as zero. Omit an unavailable metric from measurements and explain it in warnings/limitations.
- For intermodulation, require a two-tone signal. If only one tone is present, return needsInput or a limitation; do not invent IMD products.
- For coherence, report the segment count and the variance limitation. For group delay, state that no smoothing was applied.
- Consider measurement artifacts: probe grounding, coupling, bandwidth limit, aliasing, FFT leakage, trigger instability and display decimation.
