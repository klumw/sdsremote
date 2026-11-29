---
name: Help log troubleshooting
description: Rules for diagnosing SDS-Remote problems from the application log; load when the user reports an error, crash or unexpected behaviour.
---

Use this procedure when the user reports a problem with the application — an error message, a failed operation, a crash or unexpected behaviour.

- Call read_log_file before answering.
- Quote the relevant log lines (with their timestamp and level) and explain in plain language what they mean.
- When the user asks whether an entry is recent or how long ago it happened, call current_date_time and compare its date_time with the log timestamps.
- If the log contains no entry for the problem, say so instead of inventing one, and point to the closest manual section.
- Offer a concrete next step (a setting, a command, a section to read). Never suggest deleting or editing the log file.
