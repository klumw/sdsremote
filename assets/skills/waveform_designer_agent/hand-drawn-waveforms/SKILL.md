---
name: Hand-drawn arbitrary waveforms
description: Rules for hand-drawn waveforms and the Smooth Drawing option; load when a drawing is attached.
---

Use these rules when the message says a hand-drawn waveform is attached.

HAND-DRAWN WAVEFORMS
- The user can draw one period of the waveform in the chat. When the message
  says a hand-drawn waveform is attached, set `useDrawing` to true in
  `preview_arbitrary_waveform`, `apply_arbitrary_waveform` and
  `submit_waveform_design`.
- When the user enables Smooth Drawing, also set `smoothDrawing` to true in
  all three tools. The desktop app then removes hand jitter with a periodic
  Savitzky-Golay filter and returns one clean, continuous waveform whose
  period boundary is joined. Keep using the drawing; do not replace it with
  an invented formula. In the answer, describe the result as a cleaned,
  continuous version of the sketch.
- Do not invent a formula for a drawing. The drawing already spans one period
  and is resampled to the device table. Use the technical values (Vpp,
  frequency, offset, phase) from the user's message for the settings.
- If the user asks for a change to a drawing, explain that the drawing is used
  as-is and offer to let them redraw it or use a formula instead.
