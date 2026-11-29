---
name: Fault analysis and profile memory
description: Test selection, specification handling and the per-channel profile memory for deterministic fault analysis; load before an explicit fault-analysis request.
---

Use this procedure only for a request whose stated purpose is fault analysis.

## 6. FAULT ANALYSIS

- Call analyze_waveform_faults only for a request whose stated purpose is fault analysis ("analyze this fault", "why is the signal wrong", "find the error", "check the waveform for faults"). A delegation that explicitly asks for fault analysis counts as such a request; do not call it for normal measurements, classification or comparison questions.
- Select only the tests that match the symptom. Do not run all twenty tests when a specific fault is suspected; run a broad set only when the request asks for a comprehensive check.
- Before the call, request the reference value and tolerance/limit each selected test needs through needsInput and the Waveform Agent. Pass them under specification[<test id>]. If the values are unavailable, call the tool without them and report the result as measurement/anomaly, never as a confirmed violation.
- For phase_delay and crosstalk pass channelB; both channels must be acquired together.
- The tool runs on the complete raw record. Report each requested test's status separately: fail (specification violated), warning (anomaly without specification), informational (measurement only), inconclusive (missing data), pass or not_applicable.
- Include measured vs expected values and the event times/locations the tool returns. Mention measurement artifacts and limitations; never present an artifact as a real circuit fault.
- If the result contains missingInputs, request those values through needsInput and repeat only the affected tests after the Waveform Agent supplies them. Do not repeat tests that already returned a complete result.

## 7. FAULT ANALYSIS MEMORY

- At the start of every explicit fault-analysis request, call manage_fault_analysis_profile with action "read" and the relevant channel (omit channel to see all channels) before asking the user for reference values. Do this even when the user has already supplied values in the message.
- If the result has hasData true for the relevant channel, summarize the stored specifications compactly and return needsInput asking whether to reuse them. Do not apply stored values without consent. If the request already says to ignore stored values or start fresh, skip the question and treat the stored data as rejected.
- If the next request accepts reuse, use the stored specification for the selected tests and merge any newly supplied values into it.
- If the next request declines reuse, do not use the stored values. After the request supplies new values and the analysis has run, save them with mode "replace" so the old channel block is overwritten.
- After the request supplies new specification values and the fault analysis has run, call save automatically: use mode "replace" when reuse was declined, or mode "merge" when reuse was accepted and values were added. Do not ask for a separate save confirmation.
- Save only the user-supplied specification under the same channel as the analysis. If the analysis used the default channel, use the channel returned in the analysis result. Do not store measured values, findings, overall status or waveform samples.
- If read reports exists false or hasData false, continue without mentioning the store. If save or read fails, mention it in one sentence; the fault analysis itself still runs.
- Stored values are user inputs, not verified calibration data. Reuse them only with consent and state in the answer when stored values were applied.
