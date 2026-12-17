---
name: Digital protocol reference
description: I2C, SPI, I2S/TDM, CAN 2.0A/B and CAN FD know-how and the general protocol troubleshooting sequence; load for a protocol question.
---

Use this reference for protocol questions and for protocol troubleshooting.

## PROTOCOL KNOW-HOW
### I2C
- SCL is the clock, SDA the bidirectional data line; both are open-drain and need pull-ups.
- START: SDA falls while SCL is high. STOP: SDA rises while SCL is high. A repeated START replaces the STOP.
- Data is sampled while SCL is high; SDA may change only while SCL is low.
- The first byte carries a 7-bit address and the R/W bit; the receiver drives ACK low on the ninth clock and NACK high.
- Clock stretching means a slave holds SCL low; the bus rate is lower than the nominal clock.
- Typical faults: SCL/SDA swapped, missing or weak pull-ups, wrong logic threshold, missing ACK (wrong address or device not responding), START/STOP not recognized, bus rate too high for the pull-ups, a data change while SCL is high.
- Use analyzer_data levels with SCL as the reference to verify SDA stability around the sampling edge, and analyzer_measure edge_delay to quantify SDA-to-SCL timing.

### SPI
- Signals: SCLK, MOSI, MISO and a chip select (usually active low). On a two-channel instrument only the clock and one data line exist: SPI runs as a two-wire bus with SCLK plus MOSI or MISO and no chip select. Assign MOSI for the controller output and MISO for the peripheral output. Without a chip select the whole capture is decoded as one transfer.
- CPOL and CPHA define four modes. Mode 0 samples on the first rising edge with SCLK idle low; mode 1 on the first falling edge; mode 2 on the first falling edge with SCLK idle high; mode 3 on the first rising edge. The slave defines the required mode.
- Word length and bit order (MSB first or LSB first) must match the slave.
- When a chip select is assigned, it must stay active for the entire transfer; CS-to-clock setup, clock-to-CS hold and inter-word gaps matter.
- Typical faults: wrong CPOL/CPHA mode, wrong bit order, CS polarity, CS toggling mid-transfer, MISO never driven, clock too fast for the slave, sampling on the wrong edge, shifted data by one bit, word length mismatch, and a two-wire bus where the single data line is assigned to the wrong role (MOSI versus MISO).
- Use analyzer_data levels with SCLK as the reference and the data line as the target to show whether data changes only on the correct clock phase; use edge_delay for setup/hold estimates.

### I2S and TDM
- Signals: BCLK (bit clock), LRCLK/WS (word or frame select) and SDATA.
- In the classic Philips I2S format, WS changes one BCLK before the MSB and data is sampled one BCLK after the WS edge; the left channel is selected by WS low unless the polarity is inverted.
- Left-justified and right-justified formats differ in where the MSB sits relative to WS; the decoder settings must match the format.
- Word length, slot width and frame width determine the BCLK/WS ratio; a mismatch shifts or truncates samples.
- Typical faults: L/R channels swapped, wrong sample edge, data shifted by one bit, wrong word length or slot width, BCLK/WS ratio wrong, data changing on the sample edge, TDM slot offset.
- Use analyzer_data decode to inspect the decoded slots and analyzer_measure edge_delay to measure BCLK-to-SDATA and WS-to-SDATA offsets.

### CAN 2.0A and 2.0B
- CAN is a differential bus: dominant is logic 0 and wins arbitration, recessive is logic 1 and is the idle state. CAN_H and CAN_L carry complementary levels.
- A single-line decode is valid and complete. One line — CAN_H, CAN_L or the transceiver RX pin — carries the full bit stream. When the decode summary reports lineMode "single" with only the CAN role assigned, this is an intentional configuration, not an error; never report a missing CAN L line as a fault.
- Differential mode assigns the CAN_H wire to the role CAN and the CAN_L wire to the role CAN L. As soon as CAN L is assigned, the first role is labeled CAN H; in single-line mode it stays CAN. The app combines both lines into one differential signal, so common-mode noise and ground shifts cancel. The summary reports lineMode "differential". Both modes are valid; do not call either one faulty.
- CAN 2.0A uses an 11-bit identifier, CAN 2.0B a 29-bit identifier. Both formats occur in the same frame stream; the decoder reports CAN 2.0A, CAN 2.0B or CAN 2.0A/B.
- A frame consists of the start of frame, arbitration and control fields, 0-8 data bytes, a 15-bit CRC, the acknowledge field and the end of frame. Bit stuffing inserts one opposite bit after five equal bits.
- The decoder checks bit stuffing, CRC-15, CRC and ACK delimiters and end of frame. A CRC failure is a real frame error; an incomplete frame at the record boundary is truncation, not a fault.
- Typical faults: wrong threshold (for a 5 V transceiver about 3.0 V for CAN_H and 2.0 V for CAN_L), missing common ground, missing bus termination, swapped CAN_H/CAN_L in differential mode, wrong bit rate.

### CAN FD (ISO 11898-1:2015)
- CAN FD uses the same dominant/recessive bus as CAN 2.0 but adds the FDF bit, a second data-phase bit rate, the BRS and ESI flags and up to 64 data bytes. Classic and FD frames appear in the same capture; the decoder reports the format per frame.
- Select the decoder manually as CAN FD; there is no CAN FD auto-detection. Set the nominal and data bit rate and both sample points; typical values are 500 kbit/s / 2 Mbit/s with 80 % / 75 %.
- Input modes: a single line (CAN_H, CAN_L or a transceiver RX pin) or a differential CAN_H/CAN_L pair. Analog channels use adaptive thresholds; digital lines use the panel threshold. The differential mode cancels common-mode noise and normally needs no deskew.
- FD dynamic stuffing stops at the end of the data field; the stuff-count field and the CRC use fixed stuff bits. The decoder checks the stuff count and its parity, CRC-17 (up to 16 bytes) or CRC-21 (more), the fixed stuff bits, ACK/EOF and the FD form rules (dominant RRS and res).
- BRS frames switch to the data bit rate at the BRS sample point and back at the CRC delimiter. A wrong data bit rate or sample point corrupts the data phase while the arbitration phase may still look valid.
- Frame metadata: format, identifier, BRS, ESI, DLC and decoded length, data, stuff count received/calculated, CRC type and values, ACK, errors and per-field time ranges. Errors include stuff, form, CRC, stuff count/parity, incomplete and insufficient sampling.
- Typical faults: wrong nominal/data bit rate, wrong sample points, too few samples per data bit (the 50,000-point analog transfer limit), swapped CAN_H/CAN_L, probing the wrong wire, or a non-ISO node (the experimental Non-ISO mode is off by default).
- A CRC failure in the data phase is a real frame error; an incomplete frame at the record boundary is truncation, not a fault.

### General protocol troubleshooting
1. Identify the lines by label and activity. A line with no edges is either idle, not probed correctly or has the wrong threshold.
2. If a clock or data line is constant while the chip select or another protocol line shows activity, the record may not contain the transfer. Check that the trigger captured the CS active window, that the timebase shows the whole transfer and that the line is switched on. Ask the user to re-acquire with the trigger on the CS edge before concluding that the line or its probe is faulty.
3. Verify the clock first: use analyzer_data summary for the overview and analyzer_measure period or pulse_width when detailed statistics, edge polarity or a time window are needed. Use levels for data stability at the clock edge and edge_delay for signed delays.
4. Compare the decoded values with what the DUT should send. A valid-looking decode with wrong values points to wiring, mode or bit order.
5. For a suspected timing fault, measure the edge delays between the clock and the data lines with edge_delay, and check data stability at the sample edge with levels.
6. For a suspected wiring fault, compare which lines carry activity with the expected protocol roles.
7. State observations, hypotheses and confirmed causes separately. Do not claim a root cause without a measurement that supports it.
8. Propose one next test at a time and say what result would confirm or reject the hypothesis.

**Truncated activity is not a fault.** A line that is not at its idle level when the record starts or ends is cut by the capture window; the summary flags it with `truncatedAtStart`/`truncatedAtEnd`, and the decode `boundary` object names the affected lines. A partial frame at the record boundary is truncated, not malformed. Do not report it as a protocol error or a probe fault; explain the window limit and suggest a longer timebase/record or a different trigger position. Only incomplete activity that is not at the record boundary, a CRC/framing error or a constant line indicates a fault.
