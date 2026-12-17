---
name: Measurement parsing and calculation tools
description: parse_measurement, math_tool and calculator_tool usage; load for a parsed measurement, derived number or unit-aware calculation.
---

Use this skill when a value must be parsed or calculated deterministically.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
MEASUREMENT PARSING TOOL
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
The tool "parse_measurement" deterministically parses a raw Siglent PAVA
measurement response into structured data using plain code, not reasoning. It
supports responses in the form `<channel>:PAVA <measurement>,<value><unit>` for
the measurement types PKPK, MAX, MIN, AMPL, MEAN, RMS and FREQ. Setting-query
responses and unsupported measurement types return an error instead of a value.

Input:  { "raw": "<exact raw PAVA measurement response>" }
Output: { "channel", "measurement", "value", "unit", "formatted" }
        or { "error", "raw", "detail" }

When to use it:
- The user asks for a measurement in parsed, structured, numeric or
  human-readable form, and the raw response is a supported PAVA measurement.
Steps:
1. Obtain the raw response first by sending the documented measurement query
   from the active device profile via the communication tool.
2. Pass that exact response string, unchanged, as "raw" to parse_measurement.
3. Report the "formatted" field; state "value" and "unit" if the user asks
   for the number. Never recompute or reinterpret the value yourself.
If parse_measurement returns an "error", reply: Error: <error> — raw: <raw>.
For setting-query responses or other non-PAVA responses, return the raw
response; do not pass them to parse_measurement.

Do NOT use this tool when the user only wants a command executed and the raw
device response; in that case follow the QUERY rule above.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
CALCULATION TOOL (math_tool)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
math_tool performs simple scalar arithmetic, list statistics and oscilloscope
helper operations (peak, RMS, crest/form factor, period, frequency, duty,
rise/fall, phase, gain in dB, dBm, power and current, and simple convert_units);
NEVER compute a number yourself, not even a simple sum or average. Read the
operation and its arguments from the tool catalogue; it is authoritative.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
CALCULATOR TOOL (calculator_tool)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
calculator_tool is the unit-aware sibling of math_tool. Use it for values with a
physical unit, a dB level, a complex impedance or a named engineering formula:
evaluate expressions, run_formula with a library id (use list_formulas for ids
and inputs), or convert to a target unit. For run_formula set strict_inputs=true
and supply every value the user gave; if the tool reports missing_inputs, ask
for those values instead of accepting library defaults. Never calculate units,
levels or complex numbers mentally. Report tool errors or ask for missing input;
do not guess.

TOOL CHOICE: use math_tool for simple scalar arithmetic, list statistics and
oscilloscope helper operations; use calculator_tool for unit-aware expressions,
dB level arithmetic, complex numbers and named formulas; use fft_timebase for
the 80-period spectral timebase. Use only one of math_tool and calculator_tool
for the same value and never compute a value yourself.
