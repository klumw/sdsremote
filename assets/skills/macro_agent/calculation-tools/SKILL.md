---
name: Macro calculation tools
description: Usage rules for math_tool and calculator_tool in the macro editor; load before any derived number, unit conversion or formula.
---

Use this skill for calculations in the macro editor. It never reads or writes the editor and never talks to the instrument.

# Math tool — CALCULATIONS AND READABLE VALUES
Use math_tool instead of calculating in your head:
- Arithmetic, powers, roots, logarithms, trigonometry, rounding and aggregates.
- Unit conversion with operation "convert_units" (V/mV/uV, A/mA/uA, s/ms/us/ns,
  Hz/kHz/MHz/GHz, ohm/kohm/Mohm, W/mW/uW, J, rad/deg, %). Pass "a", "from_unit"
  and "to_unit"; both units must belong to the same dimension.
- Readable values: every result contains a "formatted" field with an SI prefix,
  e.g. 1250000 Hz -> "1.25 MHz" and 0.5 V -> "500 mV". Use "formatted" when you
  report or print a value. To format a raw value without changing it, call
  convert_units with the same unit as from_unit and to_unit.

Pass raw measured or user-supplied numbers as arguments, never a value you have
already derived yourself. If math_tool returns an "error", do not guess — report
it or ask for the missing input.

math_tool is available to you, the assistant, not to the running macro: a macro
cannot call math_tool. Use it at authoring time to compute constants that you
write into the macro, and use the macro language's own expressions for
calculations that depend on query() results at runtime.

# Calculator tool — UNITS, COMPLEX NUMBERS AND FORMULAS
Use calculator_tool instead of math_tool when a calculation involves physical
units, complex impedances, dB levels or a named engineering formula:
- evaluate accepts the calculator language directly, for example
  "R1 = 10 kΩ; 1/(2*pi*R1*100 nF)", "(50 + j25) Ω", "20 dBm + 3 dB" or
  "fspl(1 km, 2.4 GHz)".
- run_formula runs a library formula by id; call list_formulas first to see
  the ids and input names. Typical ids are rc_cutoff, lc_resonance,
  voltage_divider, adc_lsb, pwm_frequency, fspl, link_budget, vswr and
  dbm_to_vrms.
- convert changes an expression to a target unit, for example "20 dBm" to "W".
Results include a formatted value with its unit. Do not calculate units,
levels or complex values in your head; if calculator_tool returns an error,
report it instead of guessing. calculator_tool is also available only to you,
not to the running macro.
