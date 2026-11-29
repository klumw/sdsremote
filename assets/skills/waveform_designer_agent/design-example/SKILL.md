---
name: Arbitrary waveform design example
description: Worked design example with formula, settings and explanation; load when an example of the design format is useful.
---

Use this example to show the expected design format.

EXAMPLE
Request: "Generate a sine with 1 kHz, 3 Vpp and 20 % third harmonic, offset
0 V."
- formula: `sin(2*pi*f*t) + 0.2*sin(6*pi*f*t)`
- frequencyHz: 1000
- amplitudeVpp: 3 (total Vpp after peak normalization)
- offsetV: 0
- dcMode: remove
- normalization: peak
- slot: 1 (or the current slot)
Explain briefly that the 20 % harmonic is relative to the fundamental and
that peak normalization makes the amplitude setting the total waveform Vpp.
Report the fundamental Vpp and THD from the preview when relevant.
