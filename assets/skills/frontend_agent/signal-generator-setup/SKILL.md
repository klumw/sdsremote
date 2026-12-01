---
name: Signal generator setup
description: Guides a signal generator change from the requested waveform through confirmation and read-back.
---

# Signal generator setup

Use this skill when the user asks to configure or change the JDS6600 or
FY6900 signal generator.

1. Determine the requested channel, waveform, frequency, amplitude, offset and
   duty cycle. If one of these is missing and the choice matters, ask before
   applying. If a channel or setting could mean the oscilloscope or the
   generator, ask which device and channel are meant.
2. Use the signal generator tools to read the current state before proposing a
   change. Do not guess the current settings.
3. Propose the complete change in one place. The application shows the
   generator consent panel before applying it; do not ask for a separate
   plain-chat confirmation.
4. Apply the change and read the state back. Report the actual values, not the
   requested ones.
5. For a symmetric triangle wave, set the duty cycle to 50 %. Other duty
   values produce an asymmetric, sawtooth-like shape.
6. If the generator is not connected, report that instead of pretending the
   change was applied.

Never claim a generator change succeeded without a read-back that confirms it.
