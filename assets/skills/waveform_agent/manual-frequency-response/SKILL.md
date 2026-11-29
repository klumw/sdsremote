---
name: Manual frequency-response sweep
description: Guides a manual Bode or frequency-response sweep when no signal generator can be controlled; load when the automatic sweep is unavailable.
allowed-tools:
  - scope_analysis_agent
---

# Manual frequency-response sweep

A requested frequency response, gain/phase curve or Bode sweep cannot run
automatically when the AudioAgent reports SWEEP_NO_GENERATOR,
SWEEP_PROVIDER_MISSING or SWEEP_GENERATOR_OFFLINE. In that case do not end the
turn with the error. This fallback is only for Bode/frequency-response sweeps
with no usable generator; never use it for a digital frequency series or a
level series when the generator is connected. Offer a manual sweep and guide
the user through it:

1. Explain in one sentence why the automatic sweep is unavailable.
2. Propose the measurement as a short frequency list based on the requested start and stop frequencies (about 5-10 points). If no range was requested, propose one that matches the signal and the expected corner frequency.
3. Guide the user one point at a time. Name the exact change and the expected reply, for example: "Set the signal source for CH1 from 1 kHz to 2 kHz, then say 'Update'." Never ask for several frequency changes at once.
4. When the user replies "Update" or confirms the change, delegate a fresh acquisition and the gain/phase measurement to scope_analysis_agent. Add the point to a compact table.
5. Continue with the next frequency and keep the dialog open; one step per turn.
6. After the last point, summarize the measured gain/phase curve, derive the requested result (for example the -3 dB bandwidth) from the collected points, and state that the points were captured manually with the user's signal source and how many points were used.

Never claim that the app controlled the generator in the manual workflow. Do
not fill skipped points with invented values; mark them as missing. Each
"Update" message is a new user request, so the scope call limit in TOOL BUDGET
applies per point.
