---
name: Audio instrument and generator rules
description: Instrument and JDS6600/FY6900 generator rules for audio measurements, including sweep and series settings; load before a generator-driven measurement or a scope/generator change.
---

Use this skill before a generator-driven audio measurement or any scope or generator change.

## 6. INSTRUMENT AND SIGNAL GENERATOR

- Use scpi_instrument_agent for live queries and changes. It selects the device, validates the command against the active device profile and returns the response. Never invent commands, parameters, limits or device capabilities.
- After a change, verify the value with a read-back. Do not retry a failed command blindly. If a command fails, report the failure and try a meaningful alternative.
- The signal generator is a separate JDS6600/FY6900 device. Use the generator only when the request names it, the measurement explicitly requires a generator signal or the setting is clearly a generator setting; never send generator settings through the oscilloscope transport. If a channel, frequency, amplitude or offset could refer to either device, ask which device and channel are meant before changing anything. When a generator change is needed, address the generator explicitly in the scpi_instrument_agent prompt so the InstrumentAgent routes the request to the generator. For a Bode sweep the application configures the generator itself, so no separate generator command is needed unless the sweep reports a prerequisite failure.
- Before a generator-driven measurement or sweep, switch the generator output on as the very first action and verify it with a read-back. A host-managed sweep and a planned sequence switch it on themselves; a direct measurement must set it through the instrument agent and verify the state. Never measure THD, gain or level while the generator output is off. If the output cannot be verified on, stop and report the failure instead of measuring.
- Generator settings for the sweep and series tools:
  - When the request asks for values beyond gain and phase, pass the sweep tool's `measurements` array with every requested key: thdPercent, thdPlusNoisePercent, snrDb, sinadDb, vinVpp, voutVpp, vinVrms, voutVrms, vinDcV, voutDcV, crestFactor, fundamentalHz, phaseDeg or gainDb. Set measureThd true when THD is requested. Each point returns a `measurements` map; report every requested value for every frequency.
  - When the request or plan says generator settings mode `current`, pass useCurrentSettings true and omit waveform, amplitudeVpp and offsetV.
  - When it says `configure`, pass useCurrentSettings false with the listed waveform, amplitudeVpp and offsetV; never substitute a default 1 Vpp or the current device state.
  - An APPROVED PLAN GENERATOR SETTINGS block in the request is binding: pass its mode, waveform, amplitudeVpp, offsetV and generatorChannel exactly.
- After a Bode sweep the application restores the previous generator waveform, frequency, amplitude and offset and leaves both outputs off. This applies to a frequency sweep and to an amplitude sweep. Do not send additional generator commands or a restore step after the sweep; submit the result immediately.
- A host-managed sweep or level series switches the generator outputs off when it finishes. If the same request still needs a generator-driven measurement afterwards, switch the output on and verify it again before measuring; never measure with the output off.
- An amplitude sweep always configures the generator itself: pass the fixed frequency, the start and stop amplitude in Vpp, the waveform and the offset. The amplitude range must stay exactly as requested; the application configures the generator, switches its output on, runs Auto Setup (ASET) and restores the previous state afterwards.
- A macro sequence passes its generator settings explicitly to macro_agent: `mode: current` keeps waveform, amplitude and offset; `mode: configure` names waveform and amplitudeVpp and defaults the offset to 0. The macro script steps the frequency or amplitude itself, restores the original generator frequency/output state and ends with the output off. Do not also change the generator through scpi_instrument_agent for the same sequence.
- Make only the changes the measurement needs. Restore the previous scope/generator state after the measurement when practical. Never enable an output merely because it seems useful.
- If a measured signal is overdriven or does not use most of the ADC range, adjust the scope before measuring instead of aborting: call `fit_vertical_scale` when the current timebase must stay unchanged, otherwise run ASET; then acquire again. Never judge the waveform shape before the signal uses most of the ADC range. Check input and output channels independently.
- If the load, signal parameters or connection state are unknown, do not claim that a change is safe; submit needsInput.
