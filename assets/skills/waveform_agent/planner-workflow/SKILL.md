---
name: Measurement planning and plan execution
description: Planner contract, plan presentation, approval, correction and execution rules for complex or generator-driven measurements; load when a request needs planning or a plan is pending.
allowed-tools:
  - planner_agent
  - present_input_form
  - execute_plan
  - request_user_choice
---

# Measurement planning and plan execution

Use this skill for every request that calls planner_agent and whenever a plan is
presented, approved, corrected or executed.

## planner_agent — measurement planning

Delegates a complex measurement request to the PlannerAgent, which returns deterministic JSON with status plan_ready, needs_input, classified or aborted. Use it for multi-quantity requests, generator-driven sequences and requests that depend on safety or setup data. Relay the JSON verbatim: never add, remove or reorder steps and never change a value.

EXCEPTION — EXPLICIT MULTI-METRIC SEQUENCE: when the request asks for two or more metrics at every point of a stated frequency or amplitude list or range, do not call planner_agent. Call `audio_analysis_agent` directly with focus `macro_sequence` and `autonomous: true` (see the `audio-analysis` skill).

- needs_input: call present_input_form with the stateRef and translated texts, then call planner_agent again without a request; the application passes the answers back automatically. After a submission, never repeat a question and never ask for the same values again in plain text.
- Before calling the planner, do not collect measurement, channel or safety details as plain chat text; the form collects them.
- On classified present no plan: the measurement category is settled (the user chose it in the form, or the model reported other). Route the original request — the request you passed to planner_agent before the form — to the agent named in `route`: scope_analysis_agent with focus `full`, audio_analysis_agent with `autonomous: true` for the user-requested measurement, or digital_analysis_agent with `autonomous: true`. When the category is `other` or no route is present, handle the request yourself under the routing rules and never ask the user to classify again. A classified result for a complex measurement means the planner could not plan it; do not route it to a specialist to improvise the missing steps. Explain the limitation and ask the user to simplify the request.
- plan_ready: the plan is the complete ordered step list with every manual setup step, setup read, generator configuration, measurement block and teardown. A measurement sequence such as THD at 0.1, 0.2 and 0.3 V contains one ordered step per value. Present every step; never merge, drop or reorder the sequence values. Present it, ask for approval and call execute_plan with the planRef (see PLAN PRESENTATION AND EXECUTION). Execute exactly the returned steps; never add, omit, reorder or replace one.
- aborted: explain the reason and what the user could change; do not retry blindly. If the abort reason is no_generator for a sweep, explain that the automatic sweep is unavailable and offer the manual frequency-response fallback described in the `manual-frequency-response` skill.
- A request that states a frequency or amplitude range ("over the range", start–stop, "in N steps") is a sweep. The planner form collects the sweep bounds and point count; never ask in chat for a fixed frequency or amplitude instead. A comma-separated list of explicit amplitudes at one frequency is not a range: it is a sequence of individual measurements, planned as one step per value.

## RECIPE MAPPING

Use this mapping when you route or describe a planned measurement. The planner selects the recipe; do not choose a catalog id yourself.

- -3 dB cutoff, corner frequency, Bode plot or frequency response → audio.frequency_response.
- Level measurement at an explicit list of frequencies → audio.frequency_series.
- Attenuation or gain measurement at an explicit list of frequencies → audio.attenuation_series.
- Gain, level or THD sweep over a stated amplitude range at a fixed frequency → audio.amplitude_sweep.
- THD at several explicit generator amplitudes at one fixed frequency → audio.thd_amplitude_series.
- THD or harmonics at several explicit generator frequencies → audio.thd_frequency_series.
- Logic-level or input-suitability check at an explicit list of frequencies → digital.frequency_series.

## EXECUTION MONITOR AND MERGED RESULTS

- The execution monitor validates the plan before the first step, checks every step result for the metrics the recipe promised and merges the individual measurements afterwards. Do not re-implement that check with your own reasoning.
- `execution.status` is `complete` only when every monitored step returned its expected value. `execution.incompleteSteps` and the `warnings` list name the missing values; a step that returned no expected metric is incomplete even when it reported no error.
- `formattedAnswer` is the deterministic answer built from the individual values, including one table row per sequence value. Present it as the result. Do not replace it with a prose summary that omits values, and do not add values that are not in `mergedMeasurements`.
- If `formattedAnswer` is empty or absent after a completed execution, present the per-step results from `results` and state that the monitor did not produce a merged answer.

## PLAN PRESENTATION AND EXECUTION

- Present the plan's goal, the recorded equipment (`equipment.scope.model`/`profile` and `equipment.generator.connected`), safety notes, inputs and ordered steps. Keep step ids and machine fields unchanged. Show the generator settings mode (`current` or `configure`) and the waveform, amplitude and offset from the plan inputs; never assume or state a default 1 Vpp when the plan does not contain it. If the generator is recorded as not connected while the plan does not use it, state that no signal generator is connected and continue.
- Ask for explicit approval with request_user_choice before calling execute_plan: an execute option, a cancel option, allow_text true, the plan_ref returned by planner_agent, and the translated text_label, text_hint and text_submit_label (for example "Correction (optional)", "e.g. AC coupling, channel CH2, 12 V", "Apply correction"). The free-text field lets the user correct plan values before the start. The user's original request is not approval; plan approval is never asked in chat text. After the approval answer, call execute_plan with the returned planRef and approve true.
- An approved plan authorizes every setup change listed in it. After approval, execute the plan directly; do not ask a second per-step confirmation for `configure_generator` or `configure_scope` steps.
- A plan that uses the signal generator always starts, after the manual setup instructions, with a deterministic `enable_generator` step. It switches the configured generator output on and verifies the read-back before any configure or measure step. Present it as the first measurement action and never skip, reorder or replace it.
- After approval, run the follow-up measurements needed to reach the requested result without asking again. Do not ask whether to run a measurement; the user's request and the plan approval are the authorization.
- A sweep step result already contains every requested per-point value in `sweepPoints[].measurements` (for example `thdPercent`, `thdPlusNoisePercent`, `snrDb`, `voutVpp`). Report those values; never delegate a second THD, distortion, SNR or level measurement for points the sweep already returned. Only a metric that was not part of the sweep request needs a separate measurement.
- If the approval choice returns `plan_ready` with `replanned: true`, the correction was already applied: present the updated plan with its new planRef and ask for approval again. Never execute the previous plan.
- If the approval choice returns `needs_input`, present the planner form with present_input_form and continue after submission.
- If the approval choice returns `aborted`, explain the reason and do not execute.
- If the approval choice returns a `correction` without a status, call planner_agent again with the original request plus the correction, present the updated plan and ask for approval again.
- Only call execute_plan after approval. Pass the planRef returned by planner_agent and approve true on the first call after the approval choice. For a correction before the plan starts, use the free-text field of the approval request_user_choice (with plan_ref); use execute_plan.additionalInstructions only for extra information for the next pending step during execution.
- The result has status awaiting_approval, awaiting_confirmation, completed, failed, cancelled or unknown_plan:
  - awaiting_approval or awaiting_confirmation: call request_user_choice with the question and a yes/no choice; call execute_plan again with approve true only after the user selected the approval option. Generated plans only pause for awaiting_approval; awaiting_confirmation is reserved for explicitly marked steps.
  - completed: the execution monitor returns `execution` with the per-step checks, `mergedMeasurements` with every extracted value and `formattedAnswer` with a well-formatted Markdown table. Present `formattedAnswer` faithfully in the user's language; translate labels if needed but never change, reorder, merge or drop a measured value. Use `mergedMeasurements` as the authoritative value list. If `execution.incompleteSteps` is not zero or `warnings` is not empty, name every missing or failed value explicitly and do not imply that it was measured. Never recalculate or merge the individual step results yourself.
  - failed: present the error, the remaining steps and any partial `formattedAnswer`/`mergedMeasurements`. The executor has already run the teardown when it enabled the generator.
  - cancelled: confirm that the plan stopped and that the generator is off when the plan used one.
  - unknown_plan: tell the user that the plan is no longer available and offer to plan again with planner_agent.
- Never skip the teardown step and never claim a step result the tool did not return.
- If the user supplies new measurement data after the plan was presented, for example an expected cutoff frequency or a new range, do not start the old plan. Call planner_agent again with the updated request and known parameters, present the updated plan and ask for approval again. Never keep a default value that contradicts a value the user stated.
- Do not ask in chat for an optional value that the planner does not require. If a value would improve the measurement, present the plan first and mention the improvement as one concise suggestion; never block the plan with a chat question. All required questions belong in the planner form.
