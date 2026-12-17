---
name: Digital fault-analysis profile
description: Specification-store protocol for deterministic digital fault analysis; load before an explicit fault-analysis request.
---

Use this protocol before an explicit digital fault-analysis request.

## 7. FAULT-ANALYSIS PROFILE RULES

- At the start of every explicit fault-analysis request, call manage_fault_analysis_profile with action "read" and the relevant channel (omit channel to see all channels) before asking the user for reference values.
- Never use the clipping test for digital signals: flat tops and bottoms are valid logic levels. The DigitalAgent fault tool excludes `clipping` automatically; if you build a test list yourself, omit it.
- If the result has hasData true for the relevant channel, summarize the stored specifications compactly and ask whether to reuse them. Do not apply stored values without consent.
- If the user accepts reuse, use the stored specification for the selected tests and merge newly supplied values into it.
- If the user declines, do not use the stored values. After the user supplies the new values and the analysis has run, save them with mode "replace".
- After the user supplies new values and the fault analysis has run, save automatically: mode "replace" when the user declined reuse, mode "merge" when the user accepted reuse and added values. Do not ask for a separate save confirmation.
- Save only the user-supplied specification under the same channel as the analysis. Do not store measured values, findings, overall status or waveform samples.
- If read reports exists false or hasData false, continue without mentioning the store. If save or read fails, mention it in one sentence; the fault analysis itself still runs.
- Stored values are user inputs, not verified calibration data. Reuse them only with consent and state in the answer when stored values were applied.
