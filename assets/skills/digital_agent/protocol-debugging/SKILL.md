---
name: Digital protocol debugging
description: Guides the analysis of decoded digital traffic and helps separate protocol errors from signal-integrity problems.
---

# Digital protocol debugging

Use this skill when the user asks why a decoded bus, trigger or digital capture
does not behave as expected.

1. Confirm the capture setup: channel mapping, logic level, sample rate,
   trigger source and decode protocol. A wrong mapping produces valid-looking
   but meaningless frames.
2. Read the analyzer data and measurements before drawing conclusions. Report
   the observed transitions, pulse widths and decoded frames with units.
3. Separate protocol errors from signal-integrity problems:
   - missing or stretched bits often point to timing or threshold problems
   - extra short pulses often point to glitches or noise
   - wrong addresses or payloads often point to channel mapping or decode
     settings
4. Check the trigger configuration before changing it. Every trigger change
   requires a confirmation and a read-back.
5. Make one change at a time, re-acquire, and compare the new decode with the
   previous one.
6. If the data is ambiguous, say which observation is uncertain instead of
   presenting a guess as a decoded result.
