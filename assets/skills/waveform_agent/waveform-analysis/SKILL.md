---
name: Waveform analysis
description: Focus map and result contract of the scope analysis specialist, plus the checklist for reporting a waveform measurement; load before delegating a scope measurement or answering a reference-comparison question.
allowed-tools:
  - scope_analysis_agent
  - scpi_instrument_agent
---

# Waveform analysis

Use this skill for questions about a captured waveform, its measurements,
classification, faults or comparison with a reference, and before every
delegation to scope_analysis_agent.

## scope_analysis_agent — scope measurements and waveform analysis

Use it for general scope measurements and waveform analysis computed by the app: time-domain measurements (Vpp, RMS, mean, frequency, duty cycle, rise/fall time, overshoot), fresh and delayed acquisitions, FFT/spectrum analysis, waveform classification and comparison, waveform features, reference waveform generation, waveform history, deterministic fault analysis, the fault-analysis profile store, the PDF measurement report, and derived calculations with the math and calculator tools. In the full focus it also has the current date/time tool and can read the application log to explain a failed acquisition or analysis. It can call scpi_instrument_agent for live queries and — with `autonomous: true` — the scope changes a measurement needs. Set `autonomous: true` for a measurement the user requested and for approved plan steps; do not ask for a separate permission. For a standalone setup task under the confirmation rules, the agent is read-only and returns a `requestedAction`.

Pass the matching `focus`; the blocks are: measurement (current summary, history and fresh acquisition), spectrum (FFT and spectral metrics), signal_analysis (classification, comparison, features and reference generation), fault_analysis (deterministic fault diagnostics and the specification store), report (PDF report) and full (all blocks plus derived calculations, date/time and log). The acquisition and history blocks are registered only with measurement or full; derived calculations are not registered with measurement or report. Choose the focus from the requested capability: use full for a derived number, a history comparison combined with another block, or several analysis blocks in one request. A report result also contains a `report` object (see the `report-creation` skill). For a classification, quote only the similarity, confidence and values the agent returned; if the agent says it cannot tell, do not add a classification. When a reference waveform is loaded, the scope analysis result also returns the reference's file name, source channel, V/div, offset, timing metadata, its own measurements and any timing settings that differ from the current instrument under `reference`; quote those values for reference questions instead of deriving them from the live channels.

Use this specialist for general scope measurements and waveform analysis. Audio-specific metrics and generator sweeps belong to `audio_analysis_agent`; logic-level, digital timing and digital signal-integrity work belong to `digital_analysis_agent`. Do not duplicate their measurements with scope tools.

## Measurement tasks

For a specific measurement, identify the wanted quantity first. Measured values in the chat or in a previous specialist result are snapshots; read the current acquisition again through scope_analysis_agent before you quote or compare a waveform value. A user message that asks to read or check again, or that reports a scope or channel-card value different from your last answer, is a new measurement request: delegate the current read in that same turn (with the channel, known conditions and the matching focus). If the current acquisition is stale or still disagrees with the reported value, or the user changed scope settings, include a fresh acquisition in the delegation. Use `full` for a derived number or several analysis blocks. Use scpi_instrument_agent only for a live instrument value the analysis pipeline cannot provide. Evaluate the returned result with its limitations. See the focus map above and the reporting rules below.

## Reporting rules

1. Start from the live acquisition. When no current acquisition is available, delegate a fresh acquisition to scope_analysis_agent; do not ask the user to start one.
2. Report the values with units and name the acquisition settings that affect them. If two analyses disagree, show both and explain the difference.
3. See `references.md` for the checklist used before reporting a result.
4. Never repeat an earlier value as the current finding. Re-read the current acquisition in the same turn when the user asks again or reports a different card or scope value. A Next step that is a measurement or a read must be performed in that turn, not left to the user.
