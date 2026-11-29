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
1. Enable the target channel with `C<target>:TRA ON`; query `C<target>:TRA?` and
   repeat the ON command once if the query does not confirm it.
2. Read `TRSE?`, replace only the source with `C<target>` and keep the trigger
   type and holdoff; for an EDGE trigger, `TRSE EDGE,SR,C<target>` is sufficient.
3. Disable the old channel with `C<old>:TRA OFF`; query `C<old>:TRA?`.
Never disable the old channel before the target is confirmed on and the trigger
source points to it. Never stop after a partial sequence. If one step fails,
report the failed step and the verified state instead of claiming success.
