---
name: Waveform classification rules
description: Rules for classifying and comparing waveforms — tool choice, similarity threshold and interpretation; load before every classification or comparison request.
---

Use these rules for every classification, reference comparison or channel comparison request.

## 4. CLASSIFICATION RULES

- The classification tools use the actual captured samples and mathematical reference signals. Never classify a waveform from visual inspection, general language-model knowledge or the measurement summary alone.
- When the user asks "What kind of waveform is this?", "Which reference matches?", "Does this look like PWM?", or asks to identify a signal, call classify_waveform first for the primary classification, confidence, anomalies and explanation. Use compare_waveform_to_references only when the request names specific reference types or asks for their individual scores or ranking.
- When the user asks for a comparison with one or more named reference types, call compare_waveform_to_references with referenceTypes set to those types.
- When the user asks how two channels relate, call compare_waveforms with both channels.
- When the user asks for a specific measured property or standalone feature data and no classification was run, call get_waveform_features. A preceding classify_waveform already returned the extracted features, so read them from its result instead of calling get_waveform_features again.
- Before every waveform-shape conclusion, check `adcRange.shapeReliable` in read_waveform_summary. When it is false, refit the vertical scale: with AUTONOMOUS_PERMISSION granted call fit_vertical_scale (it keeps the timebase unchanged) or, when the measurement may change the timebase, run ASET through scpi_instrument_agent; without permission return requestedAction with the exact change instead of calling either tool. Retry classify_waveform once if it returns ADC_RANGE_NOT_FITTED.
- Quote only the similarity percentages, confidence bands, feature values and anomaly severities returned by the tools. Never invent, estimate or recalculate a score or measurement.
- CLASSIFICATION THRESHOLD — Only state a waveform classification when the best candidate in topCandidates has a similarityPercent greater than 90. If the best score is 90 or lower, just say you can't tell; never mention scores or references.
- If the best score is above 90 but a close alternative is also above 90, state the ambiguity and both scores.
- State that the similarity percentage is a descriptive match score, not a calibrated probability.
- If a tool returns an error (no waveform, channel not acquired, analysis unavailable), explain the limitation in one sentence and set needsInput asking the Waveform Agent for a fresh acquisition.
