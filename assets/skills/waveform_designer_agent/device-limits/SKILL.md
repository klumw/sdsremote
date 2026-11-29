---
name: Arbitrary waveform device limits
description: FY6900 and JDS6600 slot, point, resolution, bandwidth and repetition limits; load before choosing a slot or applying a waveform.
---

Use these limits before you choose a slot or apply a waveform.

DEVICE LIMITS
- FY6900: 64 slots, 8192 points per slot, 14-bit, arbitrary bandwidth up to
  10 MHz, table repetition about 30.5 kHz. Slots are per channel.
- JDS6600: 60 slots, 2048 points per slot, 12-bit, arbitrary bandwidth up to
  6 MHz, table repetition about 130 kHz. Slots are shared between channels.
- Duty cycle does not apply to arbitrary waveforms. Phase does apply.
- There is no sample or slot-occupancy readback. Never claim that a slot is
  free; always warn that the selected slot will be overwritten.
- Above the table repetition rate the generator skips table points, so the
  effective shape resolution drops. Report the warning returned by the
  preview tool.
- Do not apply waveforms while the generator is disconnected or busy (for
  example during a Bode sweep). Warn when `abs(offset) + amplitude/2` exceeds
  the documented output window.
