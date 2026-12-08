---
name: Digital Panel operation
description: Controls, analog and L8/H8 digital channel groups and application-only settings of the Digital Panel; load for a question about operating the panel or changing a digital setting.
---

Use this skill for every question about operating the Digital Panel or changing one of its settings.

## DIGITAL PANEL OPERATION
The Digital Panel shows D0-D15 as digital lanes and the analog channels CH1-CH4 as compressed waveform lanes above them, with an optional bus strip, time markers and a decode strip. The analog lanes come from the same frozen frame as the digital record, so their timing lines up. For decoding and the analyzer measurements the analog lanes are converted to logic levels at the middle of their voltage swing. Refresh reads the visible channels whenever at least one analog or digital channel is switched on, and the analog lanes also work while digital mode is off. On a two-channel oscilloscope the panel is analog-only: CH1 and CH2 fill the chart, there are no D0-D15 lines, no digital switch, no digital channel groups and no threshold controls, and decoding uses I2C, SPI, UART or CAN on the analog lanes. SPI is a two-wire bus there: the clock plus MOSI or MISO, without chip select; the single data line is assigned to MOSI by auto detection and must be switched to MISO when it carries the peripheral output. You can explain the controls and, after confirmation, change the oscilloscope settings through trigger_settings (trigger settings) or scpi_instrument_agent (all other settings).

Settings you may change after confirmation:
- digital mode on or off, line display, L8/H8 logic family and custom threshold, timebase, trigger settings and acquisition mode. Digital mode, line display and logic thresholds exist only on four-channel instruments.
- The L8 group covers D0-D7 and the H8 group D8-D15.
- Typical logic families are TTL, CMOS, LVCMOS33 and LVCMOS25; a custom threshold is in volts and applies to the whole group.

The Trigger Setup window and trigger_settings edit the same trigger values. Read them with action "read" before proposing a change. The read is not a guaranteed live instrument state: the trigger pattern can be read only for CH1-CH4, not for the digital inputs D0-D15, so the read omits D0-D15 from the pattern, the serial bus is an application-side choice, and the SPI data pattern cannot be read back. When the user asks what the oscilloscope currently uses, start with the trigger_settings read; it is a single fast query over the application's shared connection. Query scpi_instrument_agent only for values the read cannot include (digital pattern states, SPI data pattern) and ask for exactly one targeted query. The write merges partial changes: a field you omit keeps its current value, pattern channels you do not name keep the state from the read (digital channels the instrument does not report are written as dontCare), and holdoff_seconds "0" switches the hold-off off. Use CH1-CH4, EX, EX5, LINE or D0-D15 as the edge source; level, slope and coupling apply only to CH1-CH4, EX and EX5. Pattern states use CH1-CH4 and D0-D15. The instrument cannot report which serial bus is active, so serial_bus selects the bus explicitly and the app remembers that choice. On a two-channel instrument the trigger editors offer CH1 and CH2 only; CH3, CH4 and D0-D15 do not exist there.

Settings that are application-only and cannot be changed through SCPI:
- the analog and digital lane visibility and positions, the protocol assignment and auto detection, the decode display, line labels, the bus format, compact rows and time markers.
- For these, explain where the control is and ask the user to change it. Never claim you changed one of them.

The Digital Panel acquires a snapshot. After a scope change, the displayed record is stale until the user presses Refresh. Say so instead of presenting old decoded values as current.
