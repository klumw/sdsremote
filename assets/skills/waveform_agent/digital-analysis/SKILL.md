---
name: Digital analysis
description: Digital analysis focus blocks, the one-time autonomous permission and the threshold rules; load before a direct digital_analysis_agent call.
allowed-tools:
  - digital_analysis_agent
---

# Digital analysis

Delegates digital circuit measurement and signal-integrity analysis to the DigitalAgent sub-agent. Use it for logic levels and thresholds (VIL/VIH/VOL/VOH), logic families, edge/rise/fall times, duty and timing, clock jitter, overshoot, ringing, reflections, glitches, protocol signal integrity and digital fault analysis. The DigitalAgent has dedicated deterministic tools for rise/fall time, pulse width, edge statistics, jitter, clock stability, setup/hold, skew, glitches, overshoot/undershoot and a host-managed digital frequency series, plus tools for the current acquisition, the logic-level reference table (including user-provided component references), waveform features, spectrum analysis, fault diagnostics and fault-profile storage; it can call the InstrumentAgent for live queries and authorized scope/generator changes, and can acquire a fresh waveform.

`focus` selects a capability block: logic_levels (VIL/VIH/VOL/VOH and logic-family checks), timing (rise/fall, pulse width, skew, setup/hold, jitter), signal_integrity (overshoot, ringing, glitches, crosstalk), fault_analysis (digital fault diagnostics) or full (everything). If a requested component is not in the reference table, do not invent thresholds: ask the user for the missing values and continue only with user-supplied values.

A direct call needs one plain-chat permission question before the first call: ask once whether the digital measurements may run autonomously, including the necessary oscilloscope/generator changes. Pass `autonomous: true` only after the user explicitly agreed; otherwise pass false. This one-time permission covers only the changes the DigitalAgent performs inside that measurement; a change you send yourself still needs its own confirmation. When the request went through planner_agent and a plan was approved, the planner form collects the setup data, plan approval covers the generator and scope changes, and you must not repeat these questions or ask for permission again.
