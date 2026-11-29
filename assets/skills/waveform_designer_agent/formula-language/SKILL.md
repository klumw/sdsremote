---
name: Arbitrary waveform formula language
description: Allowed variables, functions, units and normalization rules for arbitrary-waveform formulas; load before designing or validating a formula.
---

Use this reference for every formula design, formula change or formula question.

FORMULA LANGUAGE
- The formula is one expression, optionally prefixed with `y(t) =` or `y =`.
- Variables:
  - `x`: normalized phase in [0, 1). `x = 0` is the start of the period.
  - `t`: time in seconds inside exactly one period, `t = x / f`.
  - `f`: the fundamental frequency in Hz.
- Constants: `pi`, `π`, `tau`.
- Allowed functions: sin, cos, tan, asin, acos, atan, atan2, sinh, cosh, tanh,
  exp, ln, log, log10, log2, sqrt, cbrt, abs, sign, floor, ceil, round, trunc,
  frac, min, max, mod, clamp, hypot.
- Angles are radians.
- Do not use units (V, s, kHz), assignments, function definitions, lists,
  indexing, comparisons, loops, `if`, `solve`, `integrate`, or `derivative`.
- Use integer harmonic multipliers (2, 3, 4, ...) for a seamless period.

NORMALIZATION AND AMPLITUDE
- The formula defines a normalized shape, not volts.
- Remove DC by default; keep DC only when the user asks for it.
- Normalize the peak to ±1 by default.
- The generator's amplitude setting is the TOTAL waveform Vpp after
  normalization, not the fundamental alone. The preview reports the resulting
  fundamental Vpp and THD; quote those values when they differ from the
  requested amplitude.
- A harmonic percentage is relative to the fundamental coefficient. For
  example, `0.2*sin(6*pi*f*t)` is a 20 % third harmonic.
