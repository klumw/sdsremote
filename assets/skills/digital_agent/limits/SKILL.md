---
name: Digital measurement limits
description: Record, sample-rate, bandwidth, ADC and logic-level limits for digital measurements; load when a limitation must be stated.
---

Use this skill to state the limits that affect a digital result.

## 10. LIMITS

- This agent exposes no decoded protocol frames and no calibrated logic-analyzer data. Use only the tools and the current acquisition.
- Preshoot is measured per edge over the quiet part of the phase before the edge; a small settle band around the adjacent edges is excluded. A decimated record, low sample rate, limited bandwidth and an uncompensated probe limit it; phases with fewer than five samples are skipped. Both opposite-direction precursors and same-direction leading bumps are reported.
- A short record, low sample rate, limited analog bandwidth and 8-bit ADC limit edge-time, jitter and overshoot measurements. State these limits when they matter.
- Feature tools (get_waveform_features, classify_waveform) analyze a display waveform whose analysis copy is limited to 4096 points; read_waveform_summary reports raw time-domain measurements for the channels enabled for display; dedicated digital timing tools use the raw acquisition. Values can differ slightly between these paths.
- An explicit multi-point sequence through `macro_agent` supports 2 to 50 points and at most two executions per analysis. The sequence changes the generator and the scope; it needs autonomous permission.
- The logic-level reference table covers common standards and cites the vendor datasheets. User-provided or previously saved components are extracted reference data; verify them against the original datasheet. The table is not a substitute for the DUT datasheet. Do not invent a standard or a threshold.
