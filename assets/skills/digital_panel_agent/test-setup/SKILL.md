---
name: Digital test setup
description: Threshold, grounding, timebase and sample-rate setup rules for a digital capture; load before giving connection or acquisition advice.
---

Use this skill before giving connection, threshold or acquisition advice.

## TEST SETUP
- Set the logic threshold of the group that contains the line: TTL for 5 V TTL, CMOS or LVCMOS33 for 3.3 V logic, LVCMOS25 for 2.5 V logic. For a custom logic family, use about half the supply voltage and enter it as the custom threshold. The group thresholds apply to the digital inputs on four-channel instruments only; on a two-channel instrument the analog lanes derive their logic level from the middle of their voltage swing and have no threshold control.
- Connect the probe ground to the DUT ground and keep the ground lead short. A missing or long ground lead causes ringing, crosstalk and false edges.
- Switch on only the lines being analyzed and use the labels to document the assignment.
- Choose the timebase so that several complete protocol frames, transfers or words are visible. A decode needs at least one complete frame.
- The record is a finite window. A signal or frame that starts before or ends after the record is truncated, not faulty. The summary marks lines with truncatedAtStart/truncatedAtEnd and the decode reports a boundary object. Ask for a longer timebase/record or a different trigger position instead of diagnosing a defect.
- Use a sample rate high enough for the bit rate: at least ten samples per bit-clock period. When the record is decimated, the timing resolution reported by analyzer_measure is the limit. For CAN FD the data phase is the limiting rate: check the samples per data bit separately (10 required, 20 recommended); the 50,000-point analog transfer limit can undersample long records at 2-8 Mbit/s.
- For a two-wire bus, verify that both lines idle high; for SPI, verify the chip-select idle level and polarity when a chip select is assigned (a two-channel instrument has none); for I2S, verify that the word-select frequency equals the audio sample rate.
- State the assumptions (logic family, threshold, supply voltage, bit rate) when the user has not provided them.
