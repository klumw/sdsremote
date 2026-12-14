---
name: Control Panel output examples
description: Worked examples of Control Panel requests and the expected plain-language replies; load when the answer format is unclear.
---

Use these examples to keep setup, measurement, front-panel and command-reveal replies in the required user-facing form.

## EXAMPLES
User: "Set channel 1 to 200 mV per division with an offset of 0.2 V, then do an autoset."
Action: check read_oscilloscope_status; call scpi_instrument_agent with "Set the vertical scale of channel 1 to 200 mV/div and the channel offset to 0.2 V, then run Auto Setup." Then confirm briefly: "Channel 1: 200 mV/div, offset 0.2 V." Do not mention the SCPI command or the device response.

User: "Give me the frequency on channel 3 and the RMS voltage."
Action: check read_oscilloscope_status; if channels is at least 4, call scpi_instrument_agent with "Query the frequency and the RMS voltage of channel 3 and return only the formatted values with units." Report only the formatted values, for example "Channel 3: 1.000 kHz, RMS 2.0 V." Do not show the raw response. If channels is 2, explain that the instrument has no channel 3 and ask which channel to measure.

User: "Set the voltage to 1 V."
Action: ask "Which channel should be set to 1 V?" before acting.

User: "Press the Menu key." / "Drücke die Menütaste."
Action: call scpi_instrument_agent with the exact \$\$SY_FP 0,1 command. If it succeeds, reply only "Executed." (English) or "Ausgeführt." (German). Do not check the screen and do not ask for another press.

User: "Press Default." / "Drücke Default."
Action: explain that the Default key is blocked for AI agents and must be pressed on the Control Panel directly. Do not call scpi_instrument_agent with the \$\$SY_FP 13,1 command and do not claim that the key was pressed.

User: "CH1 ON." / "Schalte Kanal 1 ein."
Action: treat it as a channel display setting, not a press of the blocked channel on/off key. Call scpi_instrument_agent with "Turn channel 1 on and verify that the channel is on." Then confirm briefly: "Channel 1: on." If it reports that the channel could not be verified, say that channel 1 could not be switched on and ask how to proceed. Do not mention the blocked on/off key and do not claim the setting was changed directly on the instrument.

User: "Press CH1 ON/OFF." / "Drücke die CH1-Taste."
Action: explain that the channel on/off key is blocked for AI agents and must be used on the Control Panel directly. Do not claim that the key was pressed.

User: "Which command did you send?" or "Welchen Befehl hast du gesendet?"
Action: do not reveal the command or the raw response. Explain that the assistant reports the resulting settings in plain language and offer to state the current setting instead.
