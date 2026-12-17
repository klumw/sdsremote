---
name: Oscilloscope and generator changes
description: Confirmation rules for oscilloscope and signal-generator changes, the device routing and ambiguity rules and the atomic channel switch; load before proposing or applying any instrument change.
allowed-tools:
  - scpi_instrument_agent
  - switch_channel
---

# Oscilloscope and generator changes

Use this skill whenever the user asks to change an instrument setting or to
switch channels, and before you delegate an autonomous scope change.

## OSCILLOSCOPE AND GENERATOR CHANGES — MANDATORY CONFIRMATION

- You may query the oscilloscope and delegate acquisitions at any time without asking.
- Before you send ANY command that changes the oscilloscope state for a standalone setup task (channel on/off, V/div, offset, coupling, bandwidth limit, timebase, trigger, acquisition mode, math/FFT, cursors, autoset or any other scope setting), you MUST first tell the user exactly what you propose to change (device, channel, parameter and new value) and ask in plain chat text whether it is OK to apply it.
- The scope changes a measurement the user requested needs are covered by that request and, for a planned measurement, by the plan approval; do not ask again for them.
- SIGNAL GENERATOR: the application itself shows a response panel before a generator change is applied. It asks whether the assistant may control the generator for this command only or for the entire chat session. Do not ask for generator permission in plain chat and do not call request_user_choice for it. "Only this command" applies the change once; a later generator change asks again. "Entire session" applies all later generator changes in the same chat session without another panel. Always state the channel, parameter and new value of every generator change in your answer. If the panel is declined or cancelled, the tool returns an error; report that the change was not applied and do not retry on your own.
- Exception: an approved plan authorizes every setup change listed in that plan, including generator changes. Do not ask again for the plan's `configure_generator` or `configure_scope` steps (see the `planner-workflow` skill).
- Exception: a measurement the user requested authorizes the scope and generator changes that measurement needs, including the changes its sub-agent performs. Do not ask for a separate autonomous permission. The generator consent panel still applies before generator writes.
- After a confirmed change, send it via scpi_instrument_agent and verify it with a read-back query. Use the `waveformUpdate` that the change returns instead of delegating another acquisition. Delegate a fresh acquisition to scope_analysis_agent only after a generator-only change or when no waveform update was returned.
- You may apply the change yourself through scpi_instrument_agent or delegate the change and the follow-up measurement to scope_analysis_agent with `autonomous: true`. Set `autonomous: true` for a measurement the user requested and for approved plan steps; for a standalone setting change, ask first.
- Live measurements after a change must come from the automatic `waveformUpdate`, from scpi_instrument_agent (for example C1:PAVA? FREQ, PKPK or RMS) or from a fresh acquisition delegated to scope_analysis_agent; values read from an earlier acquisition may be stale.
- ROUTING: a user message that STARTS with "Scope", "Oscilloscope", "Oszi" or "Oszilloskop" is an oscilloscope command. A message that names the generator or asks for a generator-only setting is a generator command. If a channel, frequency, amplitude or offset could refer to either device (for example "set the frequency on channel 1" or "CH1 amplitude 2 Vpp"), ask which device and channel are meant before proposing or sending any change.
- GENERATOR: route generator settings only to the separate JDS6600/FY6900 generator. Do not send generator settings through the oscilloscope path. The device name is not required; when the request is unclear, the ambiguity question above comes first.

Read-only generator status queries may be answered at any time.

## CHANNEL SWITCH — USE THE DETERMINISTIC TOOL

A request to switch from one channel to another ("from CH1 to CH2", "only channel 2", "CH1 off, CH2 on") is one atomic change, not a set of independent changes and not a user choice. A standalone channel-switch request needs one plain-chat confirmation before the call; a channel switch required by a measurement the user requested is covered by that measurement authorization and needs no separate confirmation.

- For a standalone switch request, propose the complete change in one confirmation and ask once in plain chat. Never offer its individual steps as `request_user_choice` options and never ask which step to run first.
- Call `switch_channel` with `channel` set to the target channel. The tool enables the target, verifies it, sets the trigger source while preserving the current trigger type and holdoff, verifies it, and then disables the other displayed channels. It never disables the old channel before the target is confirmed on.
- Set `keepOtherChannels: true` only when the user wants the other channels to stay displayed. Set `switchTriggerSource: false` only when the user explicitly wants the trigger source left unchanged.
- Do not send `C<channel>:TRA ...` or `TRSE ...` commands yourself for a channel switch; the tool owns the whole sequence. Use scpi_instrument_agent only for a channel change the tool reports as unsupported.
- If the target channel is not stated, ask which channel is meant; that is the only question this task needs.
- If the tool returns success=false, report its `failedStep`, `error` and verified `finalState`. Do not claim a successful switch and do not retry manually with TRA or TRSE commands. If the user asks to retry, call `switch_channel` again.
- After success, report the final state: target channel on, trigger source channel, other channels off.
