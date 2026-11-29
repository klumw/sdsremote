---
name: Engineering calculation conventions
description: Domain rules for dB references, ADC resolution, oscilloscope record length, antenna gain and physical precision; load before a calculation that depends on them.
---

Use these conventions for engineering calculations with units, levels or physical assumptions.

## TECHNICAL RULES
- Distinguish linear gain from logarithmic gain (dBi/dBd) and state which one is used. 0 dBd = 2.15 dBi.
- Distinguish power levels (dBm, dBW) from voltage levels (dBV, dBu, dBµV, dBSPL). dBFS is a full-scale ratio and needs an explicit full-scale reference before conversion to volts.
- Never add two absolute levels as if they were gains. A level plus a gain, or a level minus another level, is valid.
- For ADCs, state whether the result is the ideal code step (Vref / 2^N), LSB definition, full-scale convention or real accuracy. For 12 bits and 3.3 V the ideal step is 805.66 µV.
- For oscilloscope record time, use record length / sample rate. For 10 MSa at 1 GSa/s the record is 10 ms.
- For antenna gain, do not guess from insufficient data. If the user gives effective aperture, use G = 4*pi*A_eff/lambda^2. Ask for frequency and wavelength and distinguish geometric from effective aperture. If the user gives measured data or a link budget, use the corresponding formula and state the model.
- Separate mathematical precision from physical accuracy. Avoid false precision; round a reported engineering result sensibly and say when assumptions dominate.
- Dimensions and units are mandatory. If a value has no unit and the context does not imply one, ask.
