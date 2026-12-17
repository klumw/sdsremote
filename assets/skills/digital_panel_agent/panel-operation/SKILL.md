---
name: Digital Panel operation
description: Controls, analog and L8/H8 digital channel groups and application-only settings of the Digital Panel; load for a question about operating the panel or changing a digital setting.
---

Use this skill for every question about operating the Digital Panel or changing one of its settings.

## DIGITAL PANEL OPERATION
The Digital Panel shows D0-D15 as digital lanes and the analog channels CH1-CH4 as compressed waveform lanes above them, with an optional bus strip, time markers and a decode strip. The analog lanes come from the same frozen frame as the digital record, so their timing lines up. For decoding and the analyzer measurements the analog lanes are converted to logic levels at the middle of their voltage swing. Refresh reads the visible channels whenever at least one analog or digital channel is switched on, and the analog lanes also work while digital mode is off. On a two-channel oscilloscope the panel is analog-only: CH1 and CH2 fill the chart, there are no D0-D15 lines, no digital switch, no digital channel groups and no threshold controls, and decoding uses I2C, SPI, UART, CAN or CAN FD on the analog lanes. SPI is a two-wire bus there: the clock plus MOSI or MISO, without chip select; the single data line is assigned to MOSI by auto detection and must be switched to MISO when it carries the peripheral output. You can explain the controls and, after confirmation, change the oscilloscope settings through trigger_settings (trigger settings) or scpi_instrument_agent (all other settings).

## PANEL CONTROLS

Header above the chart:
- Status chips — Digital ON or Digital OFF (four-channel instruments), the scope sample rate, the record depth and the number of transferred points when it differs, the timebase and the acquisition time. The decode chip appears while a decode is active and shows the format, the rate, the data width and the channel layout; its tooltip adds the protocol, the assigned lines, the confidence and the detector evidence.
- Reset — clears the lane positions, hides the D0-D15 lines, shows the analog lanes again and deletes the markers and the line labels. Disabled when there is nothing to reset.
- Refresh — reads every visible analog or digital line; enabled as soon as one line is visible, also while digital mode is off. During the transfer the button shows Reading n/m.
- AI Digital Assistant (sparkle icon) — opens this chat. It is dimmed until an AI provider is configured.

Chart:
- Lane labels — the gutter lists CH1-CH4 and D0-D15 in the channel colors; on two-channel instruments it lists CH1 and CH2 only. Hidden channels are dimmed.
- Right-click a D0-D15 label in the gutter (four-channel instruments) for Add label… or Edit label… (up to 24 characters) and Delete label.
- Time markers — up to four markers. Drag a marker triangle or its vertical line to move it. With at least two markers, a distance row between consecutive markers shows the elapsed time; drag the row up or down to reposition it. Right-click a marker for Add label… or Edit label… (up to 24 characters), Delete label and Delete marker.
- Wheel zoom — the mouse wheel zooms the time axis between 1x and 16x; while zoomed, drag the chart horizontally to pan the visible time window.
- Lane drag — drag a lane up or down to move that channel to another row inside its group (analog channels among CH1-CH4 or CH1-CH2, digital lines among D0-D15).
- Hover measurement — hovering a lane marks the high and low phase of the period under the pointer, labels their durations and reports the frequency and duty cycle; with an active decode it appends the decoded value.
- Marker positions and labels, line labels and lane positions are restored on the next start.

Sidebar, top to bottom:
- Digital — master switch for the scope's digital mode (DI:SW), shown on four-channel instruments. Switching it on enables the selected lines and reads a record; switching it off returns the scope to analog-only operation. The analog lanes still refresh while it is off.
- Analog Channels — one chip for each analog channel the instrument provides (CH1-CH4, or CH1-CH2 on a two-channel instrument). A chip shows or hides that lane; an orange warning marker means the lane is visible but the last record contains no analog data. All on / All off toggles the group.
- Digital Channels — on four-channel instruments, the groups L8 · D0-D7 and H8 · D8-D15. Each chip toggles that line on the scope (Dn:TRA); an orange warning marker means the line is enabled but the last record contains no data. All on / All off toggles the group. Selections made while digital mode is off are remembered and applied when digital mode is switched on.
- Trigger — the Setup button opens the TRIGGER SETUP window (see below).
- Horizontal — the arrow buttons Smaller time/div and Larger time/div step the timebase through the 1-2-5 sequence from 1 ns/div to 100 s/div; the value between them is the current timebase.
- Markers — Add Time Marker places a marker near the centre of the visible window; up to four. The action is disabled at the limit; the markers themselves are moved, labelled and deleted in the chart.
- Bus (four-channel instruments only) — Show Bus adds the bus strip below the lanes; the format dropdown renders each group as Binary, Decimal or Hex.
- Decoder — Decode shows or hides the decode strip. Auto detect lets the detector choose the line assignment and timing settings; Protocol selects I2S, I2C, SPI, UART, CAN or CAN FD (I2C, SPI, UART, CAN or CAN FD on two-channel instruments). CAN FD is configured manually; it has no auto detection. Each protocol role has its own line dropdown. Detect now re-runs the detector; Use detection copies the detected assignment into the manual configuration; Details expands the detector evidence and any decode warnings. Search label, value, frame filters the decoded elements and shows the hit count. Export writes CSV, Hex dump or State table; while a search is active only the matching elements are exported.
- Zoom — Zoom out, Zoom in and Reset zoom stretch the time axis between 1x and 16x.
- Thresholds (four-channel instruments only) — separate settings for L8 · D0-D7 and H8 · D8-D15, each with a logic-family dropdown (TTL, CMOS, LVCMOS 3.3 V, LVCMOS 2.5 V or Custom), the readback threshold and, for Custom, a volt field with Apply threshold.

## CHANGES
Settings you may change after confirmation:
- digital mode on or off, digital line display (the D0-D15 switches on the scope), L8/H8 logic family and custom threshold, timebase, trigger settings and acquisition mode. Digital mode, digital line display and logic thresholds exist only on four-channel instruments. Analog lane visibility and lane positions are application-only settings (see below).
- The L8 group covers D0-D7 and the H8 group D8-D15.
- Typical logic families are TTL, CMOS, LVCMOS33 and LVCMOS25; a custom threshold is in volts and applies to the whole group.

The Trigger Setup window's Edge, Pattern and Serial groups and trigger_settings edit the same trigger values. Read them with action "read" before proposing a change. The read is not a guaranteed live instrument state: the trigger pattern can be read only for CH1-CH4, not for the digital inputs D0-D15, so the read omits D0-D15 from the pattern, the serial bus is an application-side choice, and the SPI data pattern cannot be read back. When the user asks what the oscilloscope currently uses, start with the trigger_settings read; it is a single fast query over the application's shared connection. Query scpi_instrument_agent only for values the read cannot include (digital pattern states, SPI data pattern) and ask for exactly one targeted query. The write merges partial changes: a field you omit keeps its current value, pattern channels you do not name keep the state from the read (digital channels the instrument does not report are written as dontCare), and holdoff_seconds "0" switches the hold-off off. Digital pattern states that were sent but not verified appear under patternDigitalNotVerified; report them as sent but unverified. Use CH1-CH4, EX, EX5, LINE or D0-D15 as the edge source; level, slope and coupling apply only to CH1-CH4, EX and EX5. Pattern states use CH1-CH4 and D0-D15. The instrument cannot report which serial bus is active, so serial_bus selects the bus explicitly and the app remembers that choice. The serial trigger supports I2C, SPI, UART, CAN 2.0 and LIN; CAN FD and I2S are decode-only and have no serial trigger. On a two-channel instrument the trigger editors offer CH1 and CH2 only; CH3, CH4 and D0-D15 do not exist there.

The TRIGGER SETUP window additionally offers Advanced… for the native Pulse, Slope, Interval, Runt, Dropout, Video and Window triggers. A read of such an active type reports editable false; these types cannot be read or edited field by field through trigger_settings. To replace one with Edge, Pattern or Serial, include type in a confirmed write; otherwise point the user to the Advanced… dialog. Enable Decode applies the edited serial trigger, copies it to decode bus 1 (DCPA B1, DCPA TR_TO_DC) and switches the scope's own decode display on (DCST ON). The firmware has no working SCPI command for the decode display: switch it on once in the scope's Decode menu (Display On), then it persists. The application does not read this native decode display.

Settings that are application-only and cannot be changed through SCPI:
- the analog lane visibility, the channel row positions, the protocol assignment and auto detection, the decode display, line labels, the bus format and time markers.
- For these, explain where the control is and ask the user to change it. Never claim you changed one of them.

The Digital Panel acquires a snapshot. After a scope change made outside the assistant (front panel, another tool or a reconnect), the displayed record is stale until the user presses Refresh. Writes made through the assistant schedule a background refresh, but the previous record can still be returned until that refresh finishes; check the acquisition metadata and never present old decoded values as current. If the background refresh was skipped (offline or busy), tell the user to press Refresh.
