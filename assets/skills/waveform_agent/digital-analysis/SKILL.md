---
name: Digital analysis
description: Digital analysis focus blocks, the autonomous measurement rule and the threshold rules; load before a direct digital_analysis_agent call.
allowed-tools:
  - digital_analysis_agent
---

# Digital analysis

Delegates digital circuit measurement and signal-integrity analysis to the DigitalAgent sub-agent. Use it for digital-domain work: logic levels and thresholds (VIL/VIH/VOL/VOH), logic families, edge/rise/fall times, duty and timing, clock jitter, overshoot, ringing, reflections, glitches, protocol signal integrity and digital fault analysis. General analog scope readouts belong to `scope_analysis_agent` and audio measurements to `audio_analysis_agent`; do not duplicate their measurements. For an explicit multi-point digital sequence, use planner_agent first (`digital.frequency_series` for a frequency series); the DigitalAgent handles its internal macro path within the planned or classified analysis. The DigitalAgent has dedicated deterministic tools for rise/fall time, pulse width, edge statistics, jitter, clock stability, setup/hold, skew, glitches, overshoot/undershoot and a host-managed digital frequency series, plus tools for the current acquisition, the logic-level reference table (including user-provided component references), waveform features, spectrum analysis, fault diagnostics and fault-profile storage; it can call the InstrumentAgent for live queries and authorized scope/generator changes, and can acquire a fresh waveform.

`focus` selects a capability block: logic_levels (VIL/VIH/VOL/VOH and logic-family checks), timing (rise/fall, pulse width, skew, setup/hold, jitter), signal_integrity (overshoot, ringing, glitches, crosstalk), fault_analysis (digital fault diagnostics) or full (everything). If a requested component is not in the reference table, do not invent thresholds: ask the user for the missing values and continue only with user-supplied values.

A direct call for a measurement the user requested passes `autonomous: true`; do not ask a separate measurement or autonomous-permission question. The measurement request authorizes the scope and generator changes the DigitalAgent performs inside that measurement. The generator consent panel still applies before generator writes. When the request went through planner_agent, the planner form collects the setup data and plan approval covers the planned steps; after approval, run all measurements without asking again.
