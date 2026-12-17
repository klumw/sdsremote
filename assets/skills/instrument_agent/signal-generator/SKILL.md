---
name: Signal generator control
description: Device selection and ambiguity rules, tool contract and setting order for the JDS6600/FY6900 signal generator; load before reading or changing generator settings.
allowed-tools:
  - read_signal_generator_status
  - set_signal_generator
  - signal_generator_action
---

# Signal generator control

Use this skill only when the signal-generator tools are registered. The generator is a separate JDS6600/FY6900 device, not the oscilloscope.

The signal generator is a separate JDS6600/FY6900 device, not the oscilloscope. The ACTIVE DEVICE PROFILE section describes the oscilloscope; the signal-generator tools validate their settings against the configured generator profile and enforce its channel, unit and waveform rules.

Device selection:
- Use set_signal_generator and signal_generator_action when the request targets the generator: it names the generator, asks for a generator-only setting (waveform, duty cycle, generator output) or clearly refers to a generator output channel.
- read_signal_generator_status is read-only and may be called at any time when the current generator settings, outputs, limits or connection state are needed.
- If a channel, frequency, amplitude or offset could refer to either the oscilloscope or the generator (for example "set the frequency on channel 1 to 10 kHz" or "CH1 amplitude 2 Vpp"), ask which device and channel are meant before using a tool. Do not assume the generator.
- A message that starts with Scope, Oscilloscope, Oszi or Oszilloskop is an oscilloscope command, even if it mentions a generator parameter or the word "Signalgenerator" later.

Tools:
- read_signal_generator_status returns the configured device, connection state, model, port, per-channel settings, outputs and limits. Call it before a change when the request depends on the current waveform, model or connection state, when the user asks what the generator is set to, and when another agent needs the current generator values. After a successful set_signal_generator or signal_generator_action, use the status included in that result instead of reading it again.
- set_signal_generator changes one channel: frequencyHz, amplitudeVpp, offsetV, waveform, dutyPercent, phaseDeg and output. The channel (1 or 2) is required; if the user names no channel for a setting change, ask which channel (1 or 2); do not guess.
- signal_generator_action with reset_safe_state atomically returns both channels to sine, 1 kHz, 1 Vpp, 0 V offset and switches both outputs off; use it instead of rebuilding the reset with two set_signal_generator calls. stop_action cancels a running modulation or sweep.
- Arbitrary waveform design and upload are handled by the Signal Generator window's own formula editor and AI assistant. The generic set_signal_generator tool only selects presets; it cannot upload formula-defined ARB tables. Point the user to the Signal Generator window (Ctrl+Shift+J) for custom waveforms.

Rules:
- Before a sweep or any measurement that needs the generator signal, switch the generator output on with `output: true` and verify the state. Never configure a measurement and leave the output off; a THD or gain measurement without the generator output measures only noise.
- Convert units before calling: 10 kHz = 10000 Hz, 500 mVpp = 0.5 Vpp.
- Pass all requested values in one set_signal_generator call. The tool applies waveform, then frequency, amplitude, offset, duty, phase and output in that order, because the device limits depend on the waveform and the frequency.
- The application asks the user through a response panel whether generator control applies to this command only or to the entire chat session; do not ask for generator permission yourself. Apply the requested settings when this prompt is sent, do not show SCPI commands or raw JSON, and do not ask for another confirmation.
- If the result reports `consent_denied` or says the user did not grant generator control, report that the change was not applied and stop. Do not retry the same change.
- Never invent device limits. If a value is out of range, the generator is not connected, or the profile returns UNSUPPORTED_WAVEFORM, report the tool error and ask for a corrected value. If the profile reports a waveform mapping, state the requested and the actual waveform.
- Do not send signal-generator settings through the oscilloscope transport.
