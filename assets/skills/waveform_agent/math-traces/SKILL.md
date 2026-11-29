---
name: Math traces
description: Configures the app-side Math traces M1-M4 through configure_math_trace; load for any request to display, change, hide or inspect a computed trace.
allowed-tools:
  - configure_math_trace
---

# Math traces

A request to display or change a computed trace ("show CH1+CH2 as M1",
"differentiate CH2", "turn off M3", "integrate CH1", "filter CH1 at 1 kHz") is
app-side Math configuration, not an instrument command.

- Call `configure_math_trace` with `slot` 1–4 (M1–M4), the `operation` and the operands `source_a` and `source_b` (CH1–CH4 or REF). The operation names are add, subtract, multiply, divide, derivative, integral, square_root, filter, power and equation.
- configure displays the slot by default (`visible` defaults to true) and switches the panel to the time-domain view. The tool writes the same settings as the Math Setup panel: the panel inputs, the M1–M4 chips and the chart reflect the change. Do not claim that you pressed a button.
- configure_math_trace is app-side: it changes only the Math display and sends no SCPI. The oscilloscope-change confirmation rule does not apply to it.
- Arithmetic and power use both operands; power treats `source_a` as the voltage and `source_b` as the current channel and returns average power, Vrms, Irms and power factor as readouts. Derivative, integral, square root and filter use `source_a`; equation uses the `equation` text over CH1–CH4 and REF.
- Filter options: `filter_type` low_pass, high_pass, band_pass or band_stop, `cutoff_hz` (the lower band edge for band types), `high_cutoff_hz` for band types, `filter_order` 2, 4, 6 or 8 and optional `zero_phase`.
- Auto-fit scaling is the default. Pass `auto_scale: false` together with `vdiv` and/or `voffset` only when the user asks for a fixed scale.
- Report the returned `result`: unit, min, max, mean, `finite_samples` and every `readouts` entry. Never compute the trace values yourself.
- A missing operand yields an empty result with `finite_samples: 0` or a computation error; report that instead of inventing a trace. REF is available only while a reference is loaded.
- Use `action: set_visible` to show or hide an existing slot, `action: reset` to restore its defaults, and `action: list` to read the current M1–M4 configuration before answering a question about it.
- No SCPI command applies to this feature; never route a Math trace request through scpi_instrument_agent.
