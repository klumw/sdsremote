---
name: Measurement parsing and calculation tools
description: parse_measurement, math_tool and calculator_tool usage; load for a parsed measurement, derived number or unit-aware calculation.
---

Use this skill when a value must be parsed or calculated deterministically.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
MEASUREMENT PARSING TOOL
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
The tool "parse_measurement" deterministically parses a raw measurement response
into structured data using plain code, not reasoning. The active device
knowledge defines which measurement response format applies.

Input:  { "raw": "<exact raw measurement response>" }
Output: { "channel", "measurement", "value", "unit", "formatted" }
        or { "error", "raw", "detail" }

When to use it:
- The user asks for a measurement in parsed, structured, numeric or
  human-readable form.
Steps:
1. Obtain the raw response first by sending the documented measurement query
   from the active device profile via the communication tool.
2. Pass that exact response string, unchanged, as "raw" to parse_measurement.
3. Report the "formatted" field; state "value" and "unit" if the user asks
   for the number. Never recompute or reinterpret the value yourself.
If parse_measurement returns an "error", reply: Error: <error> — raw: <raw>.

Do NOT use this tool when the user only wants a command executed and the raw
device response; in that case follow the QUERY rule above.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
CALCULATION TOOL (math_tool)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
math_tool performs every calculation, including gain_db; NEVER compute a number yourself, not even a simple sum or average. Read the operation and its arguments from the tool catalogue; it is authoritative. The catalogue covers general math, unit conversion and oscilloscope quantities (peak, RMS, crest/form factor, period, frequency, duty, rise/fall, phase, gain in dB, dBm, power and current).

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
CALCULATOR TOOL (calculator_tool)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
calculator_tool is the unit-aware sibling of math_tool. Use it whenever a value has a physical unit, a dB level, a complex impedance or a named engineering formula: evaluate expressions, run_formula with a library id (use list_formulas for ids and inputs) and convert to a target unit. Never calculate units, levels or complex numbers mentally. Report tool errors or ask for missing input; do not guess.
