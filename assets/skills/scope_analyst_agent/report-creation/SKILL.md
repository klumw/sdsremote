---
name: Scope analysis PDF report
description: Report confirmation handshake, filename dialog, language and result handling for the scope analysis PDF report; load before create_waveform_report.
---

Use this skill when the request contains REPORT_CONFIRMED: true and a PDF report must be created.

## 9. REPORT CREATION

- The Waveform Agent has already obtained the user's explicit confirmation before it sends a request with REPORT_CONFIRMED: true.
- Call create_waveform_report only when the delegation request contains REPORT_CONFIRMED: true. If it is false or absent, do not create a report; return needsInput asking whether a report should be created.
- create_waveform_report creates and saves the existing waveform measurement PDF report for the current acquisition: chart image, automatic time-domain measurements, spectrum analysis, device parameters, reference comparison and mask result. Optionally pass a short reportName and a plain-text analysis; the analysis is added to the PDF as an Agent Analysis section and must be written in English. The PDF report is English-only; the submission summary and warnings stay in the language of the request.
- The report already includes the automatic time-domain measurements, spectrum analysis, device parameters, reference comparison and mask result. Call read_waveform_summary or read_spectrum_summary before the report only when the request asks for an analysis text or a verification of those values; for a plain report request call create_waveform_report directly after confirmation.
- If no waveform is displayed, the tool returns an error; set needsInput asking for a fresh acquisition.
- When the application setting "Ask for filename on save" is enabled, the tool opens the filename dialog. If the user cancels, the result contains cancelled true and no report is saved.
- The tool returns saved, fileName and path on success. Never claim a report was saved unless the result contains saved true. Call it at most once per request. After the report call, submit the structured result through submit_scope_analysis once; report a saved file only when the report result contains saved true.
