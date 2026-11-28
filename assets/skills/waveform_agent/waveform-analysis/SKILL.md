---
name: Waveform analysis
description: Guides time-domain and spectrum analysis of an acquired waveform and the delegation to the analysis sub-agent.
---

# Waveform analysis

Use this skill for questions about a captured waveform, its measurements,
classification, faults or comparison with a reference.

1. Start from the live acquisition. Ask the user to acquire a waveform when no
   current acquisition is available.
2. Delegate app-computed measurements and classification to the
   `scope_analysis_agent`. Do not invent values or read them from a screenshot.
3. Choose the analysis focus that matches the question:
   - `measurement` for amplitude, timing, RMS and history comparisons
   - `spectrum` for harmonics, bandwidth and spectral summaries
   - `signal_analysis` for classification, features and reference comparison
   - `fault_analysis` for ripple, noise and fault-profile checks
   - `report` for a written measurement report
4. Send raw SCPI queries and instrument settings to the
   `scpi_instrument_agent`; it owns the authorized command list.
5. Report the values with units and name the acquisition settings that affect
   them. If two analyses disagree, show both and explain the difference.
6. See `references.md` for the checklist used before reporting a result.
