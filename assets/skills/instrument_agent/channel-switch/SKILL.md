---
name: Channel switch sequence
description: Atomic channel switch sequence with trigger source; load before any channel-switch command.
---

Use this sequence when a request switches the displayed channel and the trigger source together.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
CHANNEL SWITCH SEQUENCES
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
When the request switches the displayed channel and the trigger source together,
execute the whole sequence in order and verify each step:
1. Enable the target channel with `C<target>:TRA ON` through vxi11. vxi11
   automatically reads back the trace state and repeats the write up to two
   attempts; inspect `success`, `verified`, `attempts` and `read_back`. Do not
   send an additional `C<target>:TRA?` query or repeat the write yourself.
   Proceed only when success and verified are true.
2. Read `TRSE?` through vxi11, replace only the source with `C<target>` and keep
   the trigger type and holdoff; for an EDGE trigger, `TRSE EDGE,SR,C<target>` is
   sufficient. Send the resulting TRSE write through vxi11; if the profile
   documents a TRSE query form, verify the source with it, otherwise do not
   invent a query.
3. Disable the old channel with `C<old>:TRA OFF` through vxi11 and inspect
   `success`, `verified`, `attempts` and `read_back`. Do not send an extra
   `C<old>:TRA?` query or repeat the write yourself.
Never disable the old channel before the target is confirmed on and the trigger
source points to it. Never stop after a partial sequence. If one step fails
(including `success=false` or `verified=false`), report the failed step and the
verified state instead of claiming success; do not retry it manually.
