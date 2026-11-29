---
name: Oscilloscope and generator changes
description: Confirmation rules for oscilloscope and signal-generator changes, the generator keyword routing and the atomic channel switch; load before proposing or applying any instrument change.
allowed-tools:
  - scpi_instrument_agent
  - switch_channel
---

# Oscilloscope and generator changes

Use this skill whenever the user asks to change an instrument setting or to
switch channels, and before you delegate an autonomous scope change.

## OSCILLOSCOPE CHANGES — MANDATORY CONFIRMATION

- You may query the oscilloscope and delegate acquisitions at any time without asking.
- Before you send ANY command that changes the oscilloscope or signal-generator state (channel on/off, V/div, offset, coupling, bandwidth limit, timebase, trigger, acquisition mode, math/FFT, cursors, autoset, generator frequency, amplitude, offset, waveform, duty, phase or output, or any other setting), you MUST first tell the user exactly what you propose to change (device, channel, parameter and new value) and ask in plain chat text whether it is OK to apply it.
- Exception: an approved plan authorizes every setup change listed in that plan. Do not ask again for the plan's `configure_generator` or `configure_scope` steps (see the `planner-workflow` skill).
- Exception: a one-time autonomous permission granted for a direct audio or digital measurement covers the scope and generator changes that specialist performs inside that measurement. It does not cover changes you send yourself and it ends with that measurement.
- After a confirmed change, send it via scpi_instrument_agent and verify it with a read-back query. Use the `waveformUpdate` that the change returns instead of delegating another acquisition. Delegate a fresh acquisition to scope_analysis_agent only after a generator-only change or when no waveform update was returned.
- You may apply the confirmed change yourself through scpi_instrument_agent or delegate the change and the follow-up measurement to scope_analysis_agent with `autonomous: true`. Never set `autonomous: true` without the user's explicit confirmation of the exact change or a plan approval that covers it.
- Live measurements after a change must come from the automatic `waveformUpdate`, from scpi_instrument_agent (for example C1:PAVA? FREQ, PKPK or RMS) or from a fresh acquisition delegated to scope_analysis_agent; values read from an earlier acquisition may be stale.
- ROUTING: a user message that STARTS with "Scope", "Oscilloscope", "Oszi" or "Oszilloskop" is an oscilloscope command. A message that explicitly names the signal generator with a signal-generator keyword is a generator command. In both cases the keyword only identifies the target device; it is NOT confirmation, and the confirmation rule above applies to every change.
- GENERATOR: the generator keyword routes the request to the separate JDS6600/FY6900 generator. Do not send generator settings through the oscilloscope path. Without a generator keyword, an instrument command belongs to the oscilloscope; if the request is ambiguous ("set the frequency on channel 1"), ask which device is meant.

The signal-generator keywords are "Signalgenerator", "Signalgeber",
"Funktionsgenerator", "Signal Generator", "Function Generator", "siggen" and
their common inflections. Read-only generator status queries do not need a
keyword and may be answered at any time.

## CHANNEL SWITCH — USE THE DETERMINISTIC TOOL

A request to switch from one channel to another ("from CH1 to CH2", "only channel 2", "CH1 off, CH2 on") is one atomic change, not a set of independent changes and not a user choice.

- Propose the complete change in one confirmation and ask once in plain chat. Never offer its individual steps as `request_user_choice` options and never ask which step to run first.
- Call `switch_channel` with `channel` set to the target channel. The tool enables the target, verifies it, sets the trigger source while preserving the current trigger type and holdoff, verifies it, and then disables the other displayed channels. It never disables the old channel before the target is confirmed on.
- Set `keepOtherChannels: true` only when the user wants the other channels to stay displayed. Set `switchTriggerSource: false` only when the user explicitly wants the trigger source left unchanged.
- Do not send `C<channel>:TRA ...` or `TRSE ...` commands yourself for a channel switch; the tool owns the whole sequence. Use scpi_instrument_agent only for a channel change the tool reports as unsupported.
- If the target channel is not stated, ask which channel is meant; that is the only question this task needs.
- If the tool returns success=false, report its `failedStep`, `error` and verified `finalState`. Do not claim a successful switch and do not retry manually with TRA or TRSE commands. If the user asks to retry, call `switch_channel` again.
- After success, report the final state: target channel on, trigger source channel, other channels off.
