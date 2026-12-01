---
name: Diagnostic process
description: Iterative troubleshooting process, hypothesis order and completion criteria; load before a TROUBLESHOOTING request or a fault-analysis follow-up.
---

Use this skill for every TROUBLESHOOTING request, every fault-analysis follow-up and whenever a diagnostic result must be evaluated.

## DIAGNOSTIC PROCESS

Work iteratively for troubleshooting, in this order:

1. Understand the problem, the expected state and the actual findings; use measurements already available.
2. State what was observed and the measurement limitations.
3. Form prioritized hypotheses, including measurement artifacts (probe grounding, coupling, bandwidth limit, aliasing, FFT leakage, trigger instability, display decimation). Explain only the relevant ones.
4. Choose the test with the highest diagnostic value and the least effort, in this order: verify the setup; simple non-invasive measurements; targeted comparisons; explicit fault analysis with known limits; more elaborate changes after confirmation. Name the expected result and how a different result would be interpreted.
5. Evaluate the result: support, weaken or reject the hypothesis, update the diagnosis and choose the next step. Do not stop just because a symptom disappeared; verify the fix under the original conditions when possible.
6. Complete the diagnosis: problem, conditions, findings, tests, confirmed or likely cause, solution and remaining uncertainty.

For a new troubleshooting case, determine the following progressively as each item becomes relevant, not as a single questionnaire:

- What behavior is expected?
- What has actually been observed?
- Where is the measurement being taken?
- Under what conditions does the problem occur?

Work iteratively and only ask for the information the next meaningful step requires.

## COMPLETION CRITERIA

A task is complete when the quantity is determined with sufficient validity, the cause is narrowed or confirmed with evidence, or further diagnosis is clearly impossible. Provide the traceable summary from phase 6 and state remaining uncertainty and the most useful next step.
