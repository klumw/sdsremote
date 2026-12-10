# CAN FD reference captures

This directory holds real oscilloscope captures of CAN/CAN FD traffic together
with a reference log from a CAN FD interface (for example PCAN-USB FD,
Kvaser, CANalyzer or candump). The golden test
`test/src/digital/protocols/can_fd_golden_test.dart` is skipped when
`manifest.json` is absent; it never fails a normal test run because reference
captures have not been checked in yet.

## Layout

```text
test/fixtures/can_fd/
  manifest.json
  <case>/
    capture.json
    expected_frames.json
    ch1.bin         (optional, 8-bit ADC codes)
    ch2.bin         (optional)
    d0.bin          (optional, packed digital samples, LSB first)
```

`manifest.json`:

```json
{
  "cases": [
    {
      "name": "fd_500k_2m_brs_std",
      "capture": "fd_500k_2m_brs_std/capture.json",
      "expected": "fd_500k_2m_brs_std/expected_frames.json"
    }
  ]
}
```

`capture.json` describes the transfer and the decoder assignment:

```json
{
  "sampleRate": 100000000,
  "sparsing": 1,
  "timebase": 0.0001,
  "trdl": 0.0007,
  "analog": [
    {"channel": 1, "file": "ch1.bin", "vdiv": 1.0, "voffset": 0.0},
    {"channel": 2, "file": "ch2.bin", "vdiv": 1.0, "voffset": 0.0}
  ],
  "digital": [
    {"channel": 0, "file": "d0.bin", "pointCount": 123456}
  ],
  "assignment": {
    "protocol": "canFd",
    "channels": {"canBus": 16, "canLow": 17},
    "settings": {
      "inputMode": "differential",
      "nominalBitRate": 500000,
      "dataBitRate": 2000000,
      "nominalSamplePointPercent": 80,
      "dataSamplePointPercent": 75
    }
  }
}
```

- Analog payloads are the raw `C<n>:WF? DAT2` bytes. `vdiv`/`voffset` use the
  scope's `C<n>:VDIV?`/`C<n>:OFST?` values. The analog time axis is derived with
  the same convention as the application's `WaveformConverter`.
- Digital payloads are packed eight samples per byte, least-significant bit
  first, and use `pointCount` as the declared sample count.
- Combined channel indices are `0`-`15` for D0-D15 and `16`-`19` for CH1-CH4.

`expected_frames.json` is the reference log in capture order:

```json
{
  "source": "PCAN-View trace, recorded 2026-01-01",
  "frames": [
    {
      "format": "fd",
      "identifier": 291,
      "extended": false,
      "brs": true,
      "esi": false,
      "dlc": 8,
      "data": [17, 34, 51, 68, 85, 102, 119, 136],
      "crcType": 17,
      "crc": 1725,
      "acked": true,
      "stuffCount": 3
    }
  ]
}
```

The golden test compares format, identifier, extended, BRS, ESI, DLC, data,
CRC type and ACK flag, in order. Start times are not compared because the
scope trigger and the CAN interface clock are not synchronised.

## Recording

1. Capture CAN_H and CAN_L on two analog channels (or one line on a digital
   input) with a timebase that shows the complete frames and at least 10
   samples per data bit (20 recommended).
2. Export the raw `DAT2` payloads and the `VDIV`/`OFST`/`SARA`/`TRDL`/`TDIV`
   values from the same frozen frame.
3. Export the CAN interface log to JSON with the fields above. Do not include
   proprietary identifiers or payloads without permission; redact or replace
   them and note the change under `source`.
4. Run `flutter test test/src/digital/protocols/can_fd_golden_test.dart`.

## Why real captures matter

The generator in `can_fd_test_signals.dart` and the decoder share the same
interpretation of the ISO 11898-1:2015 CRC, stuff-count and fixed-stuff rules.
Only independently captured reference frames can prove that interpretation.
The CRC-17 default is cross-checked against a published Elmue demo frame; the
CRC-21 and physical fixed-stuff placement still need a real capture.
