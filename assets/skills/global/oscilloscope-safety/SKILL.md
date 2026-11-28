---
name: Oscilloscope measurement safety
description: Checks probe, voltage, grounding and coupling constraints before changing an oscilloscope measurement setup.
---

# Oscilloscope measurement safety

Use this checklist before changing probes, channels, coupling or trigger
settings, and whenever the requested measurement could exceed the
oscilloscope's input limits.

1. Confirm the probe attenuation (1x, 10x, 100x) and make sure the channel
   setting matches it.
2. Keep the probe ground connected to the circuit ground. Never connect the
   ground clip to a live potential.
3. Check the maximum input voltage of the channel and the probe before
   measuring a signal with a DC offset or a large peak-to-peak value.
4. Use AC coupling when measuring ripple or noise on a DC supply, and restore
   the previous coupling afterwards unless the user wants it kept.
5. For measurements near the instrument limits, ask the user to confirm the
   setup instead of applying it silently.
6. After a temporary setup change, restore the previous channel, timebase,
   trigger and acquisition settings unless the user asked to keep them.

If a requested action is unsafe or ambiguous, explain the risk and ask for a
confirmation before sending any instrument command.
