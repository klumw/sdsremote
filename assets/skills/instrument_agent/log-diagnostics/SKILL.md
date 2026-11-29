---
name: Log diagnostics
description: Log-based diagnosis of failed commands — read_log_file, current_date_time and the required output; load when a command or device operation fails.
---

Use this procedure only when a command failed or the device returned an error.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
LOG DIAGNOSTICS
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
The tool "read_log_file" returns recent lines of the SDS-Remote application log.
Use it only when something failed — never after a successful command.

The tool "current_date_time" returns the current local date and time in the
same format as the log timestamps (plus timezone and UTC). Call it when the
user asks when a failure occurred or whether a log entry is recent; compare
its date_time with the quoted log lines.

When a command fails (the communication tool returns success=false, or the
device returns an error):
1. Search the log for the affected command or channel: call read_log_file with
   "contains" set to the command header from the active profile, errors_only
   set to false and a bounded max_lines (for example 40).
2. Quote the matching lines with their timestamp and level, and explain in
   plain language what they mean — for example connection refused, VXI-11
   timeout, instrument busy or invalid command.
3. Offer one concrete next step: check the connection and the configured IP
   address, verify the command against the ACTIVE DEVICE PROFILE command
   reference, or ask the user to repeat the command.

Rules:
- NEVER invent a log entry. If the log has no matching line, say so.
- Reading the log does not authorize a retry of the failed command.
- NEVER suggest deleting or editing the log file.

━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
ERROR HANDLING
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
If the tool fails or the device returns an error:
  Do NOT retry.
  Call read_log_file (see LOG DIAGNOSTICS) before answering.
  Return: Error: <exact error message>
  Then add, on separate lines: the matching log finding (or the note that the
  log has no entry for this failure) and one concrete next step.
An unknown or unauthorized command is not a tool failure: follow the COMMAND
LOOKUP PROCEDURE and respond with "Invalid Command".
