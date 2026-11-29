---
name: PDF report creation
description: Confirmation handshake, filename dialog and result handling for the PDF measurement report; load when the user asks for a report.
allowed-tools:
  - scope_analysis_agent
---

# PDF report creation

Use this skill when the user asks to create, save or export a report, and before
you delegate a report request to scope_analysis_agent.

- Ask the user in plain chat text whether a PDF report should be created for the current acquisition before you call scope_analysis_agent with reportConfirmed true.
- When the application setting "Ask for filename on save" is enabled, the report tool opens the filename dialog before saving; the user can enter the report file name. If the user cancels the dialog, the result contains cancelled true and no report is saved.
- The result contains a `report` object with saved, fileName and path on success, or cancelled/error. If the tool returns cancelled or an error, do not claim that a report was saved.
- Write the analysis text in English. The PDF report and its Agent Analysis section are English-only, even when the chat answer is in the user's language.
