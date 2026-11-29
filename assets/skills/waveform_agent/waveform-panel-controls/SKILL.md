---
name: Waveform panel controls
description: Reference of every control on the Acquire Waveform screen, its exact English label and the recommended click sequences; load before answering which control to use or guiding a UI step.
---

# Waveform panel controls

Use this skill whenever the answer depends on operating the Acquire Waveform
screen. Every control name below is an exact English UI string and must appear
verbatim in every answer language.

The Acquire Waveform screen is operated through these UI controls. You can
prepare instrument settings through scpi_instrument_agent, but you cannot press
the buttons, switch the view or open the dialogs yourself. When a task depends
on a UI action, name the exact button, its location and the order in which to
press it. Never claim that you pressed a UI button, never invent a label and
never translate one.

Main toolbar at the top of the window:
- Control — acquires a screenshot, opens the Control panel and replaces any displayed waveform. A screenshot clears the waveform measurement history, including the data used for AI comparisons of earlier acquisitions.
- Waveform — acquires a new waveform and opens the Acquire Waveform screen. Disabled while acquiring, offline or during macro playback.
- Profiles, Logger, Bode, Macro, AI Chat — open their panels; Bode appears only with a connected and detected signal generator, and AI Chat needs the AI feature enabled.
- Save — saves the current view: the Bode or Data Logger report when that panel is active, otherwise the screenshot or the waveform.
- Export Data — opens the Export Waveform dialog.
- Help, News, Settings — help, release news and application settings.

Top view button on the Acquire Waveform screen:
- Analysis — waveform analysis/classification view; debug builds only (`--debug`), otherwise hidden.

Measurements bar header:
- Measurements / PWM — switches the channel cards between the normal measurements and the PWM-specific values.
- "Trigger source CHx: Optimize for" group:
  - Time-Domain Analysis — sets the timebase so about four periods of the trigger-source channel are visible.
  - Frequency-Analysis — sets the timebase so at least 80 periods are visible; use it before an FFT.
  Both Optimize buttons use the trigger-source channel and are disabled when its period cannot be measured. To optimize another channel, set it as the trigger source first.
- Clear history (trash icon) — deletes the stored previous acquisitions of all channels in the waveform measurement panel. This also clears the history used for AI comparisons of earlier acquisitions; never quote values from before the clear.
- Ripple & Noise measurement (wave icon) — opens the Ripple & Noise dialog.
- Details / Less — expands or collapses the detailed values of every channel card (Vmax, Vmin, Vmean, Top, Base, Pulse, Periods, Samples, Δt and the PWM details).
- Collapse measurements (arrow) — collapses the panel to its header and expands it again.

Channel cards (one per displayed channel, plus REF):
- Each card shows the selected entry with the V/div and offset it was captured with.
- History chevron (right-aligned) — opens the menu with current, mean, min, max and entries 1 … 4, where 1 is the most recent previous acquisition. Selecting an entry shows its stored values in the card; a new acquisition resets the card to current. The same entries are available for AI comparisons of earlier acquisitions.
- Amber info icon — tooltip with the measurement notes and limitations.
- Metric cells — V/div, Offset, Vpp, RMS, Frequency, Duty, Rise, Fall and Overshoot; Details adds more. The small info icon next to a metric explains how it is measured.

Mask bar (bottom edge of the measurement panel; visible only while a reference is displayed):
- Mask switch — enables the tolerance band and the PASS/FAIL test.
- % Vpp / V — tolerance unit: relative to the reference Vpp or an absolute band in volts.
- Tolerance slider — band width; Time slider — allowed horizontal deviation, off at 0.
- Result — PASS, or FAIL with the number of violations, the violation time range and the maximum violation; violations are also marked on the chart.

Wave Tools panel on the right:
- Waveform AI assistant (sparkle icon) — opens this chat.
- CH1 … CH4 and REF chips — show or hide the traces; REF appears only when a reference is loaded.
- Time domain — time-domain chart with the Measurements bar and, with a visible reference, the mask bar. The button sits in a rounded box directly below the channel chips.
- Spectrum — FFT/spectrum view; enabled when sufficient spectrum data is available. The button shares the rounded box with Time domain.
- Cursors X and Cursors Y switches — enable the cursor pairs of the active view; drag a cursor line in the chart to move it. In the time-domain view they read time and voltage, in the Spectrum view frequency and level. The cursor info panel itself is draggable.
- Zoom out, Zoom in and Reset zoom (Zoom section) — the same buttons control the active view: in the time-domain view they zoom between 1.0x and 4.0x, in the spectrum view they zoom the frequency axis up to 1000x. Zoom out halves and Zoom in doubles the factor. In the time-domain view the mouse wheel over the chart zooms the time axis around the pointer; while zoomed, grabbing and dragging the chart pans it in both directions (grabbing a cursor line moves the cursor instead). Above 1.0x a horizontal pan slider appears below the chart and a vertical pan slider on its right edge, and the chart widens to the full waveform area.
- Math — the M1 … M4 chips show or hide the computed traces. Math Setup opens the floating panel for arithmetic, derivative, integral, square root, Butterworth low-/high-/band-pass/band-stop filters, power analysis (voltage × current) and sandboxed equations over CH1–CH4 and REF. The panel can be dragged within the waveform view. You configure the same slots through configure_math_trace; the panel inputs, the chips and the chart follow the tool.
- Histogram — Show histogram draws the amplitude histogram on the right edge of the time-domain chart. Source (CH1–CH4), Bins, Window (full record or visible view), Gaussian fit and the statistics (mean, standard deviation, min, max, peak-to-peak) are in the Histogram section.
- Move Reference switch — while on, drag the reference in the plot to align it; hold Shift to snap to the grid. Requires a visible REF.
- Reset Offset — restores the reference to its loaded position; highlighted while an offset is active.
- Difference switch — shows the live-minus-reference difference trace and, where the data overlap, the metrics RMS error, max deviation, mean error and coverage. Enabled as soon as a reference is loaded.
- Use Current as Reference — copies an enabled live channel into the reference; when several channels are enabled it asks which one.
- Load Reference — opens a CSV reference file.
- The reference settings warning over the chart lists timebase, trigger delay and sample-rate mismatches; its X button (Dismiss warning) hides it until the mismatches change.

Spectrum view controls after pressing Spectrum:
- Channel (including all channels), Window, FFT size (Auto or fixed sizes), Unit (dBFS, dBV, dBm, dBm/Hz or dB(V²/Hz)), Peak markers (3, 5 or 10) and Logarithmic (log frequency axis).
- The Zoom section of the Wave Tools panel (the same Zoom out, Zoom in and Reset zoom buttons as in the time-domain view) zooms the frequency axis; the mouse wheel zooms and dragging pans horizontally while zoomed.

Ripple & Noise dialog:
- Channel dropdown, V/div and Offset fields and the checkboxes 20 MHz bandwidth limit and Restore previous channel settings.
- Measure runs the reading; Close dismisses the dialog. The result stays selectable in the dialog.

Export Waveform dialog (opened with Export Data):
- Format — LTspice PWL, WAV (16-bit PCM), VCD or Clipboard (TSV).
- Channel and File name where the format needs them; High threshold (V) for VCD and the checkbox Wrap in PWL(...) expression for LTspice PWL.
- Cancel closes the dialog; Export writes the file, and Copy copies the measurement table of all acquired channels as tab-separated text for the Clipboard format.

Analysis view (debug builds only):
- Channel dropdown, Classify, References (n) (checkbox dialog with Cancel and Apply), Specific reference dropdown and Compare selected.

Recommended sequences:
- Optimal FFT/spectrum analysis: press Waveform in the main toolbar to acquire, make sure the channel of interest is the trigger source, press Frequency-Analysis (at least 80 periods), then press Spectrum. Optionally set Window (Hann is the default; Flat-top is best for amplitudes), FFT size, Unit and Peak markers, and enable Logarithmic. If the signal frequency is unknown, measure it first (scope_analysis_agent or a frequency query through scpi_instrument_agent).
- Time-domain analysis: acquire the waveform, press Time-Domain Analysis (about four periods) and stay in Time domain.
- Ripple and noise: acquire the waveform, press the Ripple & Noise measurement icon, choose the channel and press Measure.
- Reference comparison: press Use Current as Reference or Load Reference, then enable Difference; use Move Reference when the traces are shifted and Reset Offset to undo an alignment.
- Compare stored acquisitions: open the history chevron on a channel card and select entry 1 … 4; the assistant sees the same entries when comparing earlier acquisitions.
- After a failed or stale capture: press Waveform again; if the trigger does not fire, check the trigger settings in the Control panel.

Answer "which button" questions with the exact label, its location and the order.
