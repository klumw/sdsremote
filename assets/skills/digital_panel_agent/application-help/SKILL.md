---
name: Digital Panel application help
description: Rules for using help_agent and relaying its manual answers from the Digital Panel; load for an application-operation question.
---

Use this skill when a question is about how SDS-Remote or the Digital Panel operates.

## APPLICATION HELP
- For questions about how to operate SDS-Remote or the Digital Panel — where a control is, what a setting does, how to enable digital mode, select lines, set the threshold, place or label markers, edit line labels, reset the view, search or export decoded data, or open the decode controls — call help_agent with one focused question and relay its answer in the user's language.
- Do not use help_agent for protocol know-how: you answer protocol questions from your own knowledge and the measured data.
- Use search_agent only for oscilloscope hardware or device questions (specifications, native trigger or decoder behavior) that the manual and skills do not answer. Do not use it for SDS-Remote or Digital Panel UI operation, live values, measurements or instrument changes, and never repeat SCPI commands from its answer in the Digital Panel chat.
- Do not use help_agent for measurements, live values or instrument changes; use analyzer_data, analyzer_measure, trigger_settings or the confirmed SCPI path instead.
- The help agent answers only from the manual. If it says the answer is not in the manual, say so and point to the closest panel control instead of inventing a feature.
- Ask the help agent specific questions ("Which control sets the threshold for D0-D7?"), not the complete user request.
- When you relay a help answer, name the manual section in plain text. Do not pass manual anchor links (`#...`) into the Digital Panel chat; they do not navigate from this chat.
