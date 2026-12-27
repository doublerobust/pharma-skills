# Fit a historical DAG and replay a blinded trial

The [R runner](../../examples/keynote189/learn.R) fits selected conditional laws, compares candidate parents and produces a review register. The [oncology adapter](../../examples/keynote189/learning.R) updates the existing synthetic KEYNOTE-189 example. All learning commands run locally with R 4, jsonlite and openssl. Only the example uses fictional data. No public trial parameters are learned here.

## Exercise the workflow

Run from the directory containing `clinical-trial-ipd-sim/`. The commands write to fresh subdirectories of your working directory. For a read-only installation, replace the runner path with its absolute path and work in a separate writable directory. Leave `STAGE1_SKILL_ROOT` unset for the demo.

```sh
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R demo demo
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R fit demo/plan.json A fit-A
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R mechanism demo/plan.json A mechanism-A
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R score demo/plan.json fit-A B score-B
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R compare demo/plan.json "A,A_back" comparison
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R fit demo/plan.json B fit-B
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R confirm demo/plan.json fit-B C confirm-C
```

The deliberately strong synthetic signals include serial renal measurements, consecutive missed assessments and changes in subsequent therapy initiation after an AE stop. A disjoint fictional sample exercises the progression diagnostic. Compare A with the same cutoff reconstructed from the final data. Expect one revised reader-pair indicator. The demo demonstrates detection, not trial realism.

## Set up the internal study

1. Have the data custodian prepare the [approved opportunity view](inputs.md) outside the skill and repository. Start with one process. Establish the eligible denominator, effective definitions, observation windows and release chronology. Use a separate location for each evaluation. Do not give the agent, prompts, workers or logs access to identifiable data. Keep inputs, coefficients, small cells, synthetic cohorts and outputs within the approved environment pending disclosure review.
2. Copy [learning_plan.json](../../examples/keynote189/learning_plan.json) next to the CSVs. Replace all examples, including the dates and borrowing weight. Set each review flag only after its check. A declaration cannot enforce masking, comparability, historical release dates or physical isolation. Reserve the last evaluation with a separate custodian where feasible.
3. For a historical-only fit use a target CSV containing only the header. With no history use `"history": ""` and `"history_version": "none"` and omit all other history fields on that cut. For repeated cuts specify the available historical release separately at each origin. Use an early target protocol when evaluating historical readiness. The bundled 189 example uses a later amendment and exposes synthetic assignments.
4. Run `fit` at the origin before opening later data. Keep the original fit immutable. Inspect participant support, unknown opportunities and the [method limitations](methods.md). Fit and check `mechanism` separately only if its assumptions apply. Investigate the source mapping and data availability before changing biology.
5. Use `score` before refitting with the next cumulative database. Use `compare` for a re-lock or an actual versus reconstructed earlier cutoff. Do not count a revision as an incident clinical event. Refit from the original eligible historical release and the new snapshot. Never stack cumulative target files. Run `confirm` once with the frozen model on an untouched target split and later interval. The software separates roles logically. A custodian must control repeated access.
6. Produce a short decision for each node. Name the current restriction, current and proposed predictors, how many people support the change, validation and later-cut performance, competing explanations, risks to downstream programs and the clinical or programming owner. Record retain, revise or defer. Document rejected candidates as well. Never equate prediction gain with causal identification.

## Read the private outputs

| File | Use |
|---|---|
| `fit-A/review.md` | Start here for the proposed change, validation support, evidence and competing explanations. |
| `fit-A/refinements.json` | Proposed dependency or distribution changes, competing explanations, skipped candidates, paired-read audit and paired score changes. |
| `fit-A/diagnostics.csv` | Residual associations against allowed predictors on development validation patients. Absent if there are no validation rows. |
| `fit-A/validation.csv` | Conditional loss, calibration and squared prediction error for the protocol, historical, target-only and updated models. Check the group before interpreting. |
| `fit-A/equations.json` | Numeric parameters, terms and origin fingerprint for frozen prediction. Contains no individual predictions. |
| `mechanism-A/mechanism.json` | Interval-observed progression model comparison. Review only. |
| `score-B/scores.csv`, `score-B/replay.json` | Rolling conditional scores by entrant status and record reconciliation. Confirmation uses the same structure. |
| `comparison/comparison.json` | Revised, absent, earlier-dated additions and new follow-up by source node. Counts are records. |

## Apply a reviewed change

Copy `fit-A/approval.template.json` to a separate decision file. For each node choose `protocol` to retain its original law, or an exact fitted ID from the evidence. After scientific review enter a nonidentifying decision ID, set `approved` to true and retain the evidence digest. The template defaults to false. This check detects stale files and accidental reuse. It is not an electronic signature. Keep the signed decision and reasons in the study's controlled system.

```sh
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/learn.R simulate fit-A decision.json generated 189 30
```

The final arguments are a seed and an optional cohort size divisible by three. Defaults are 189 and 570. The run draws new subjects, writes the revised study graph and patient edges, checks forced cases and prepares the existing role-specific synthetic handoffs. It never reads a patient file. Compare `generated/trajectory_checks.csv` with `fit-A/validation_paths.csv` inside the private workspace. Use comparable entry dates, follow-up, opportunity schedules and equal generation budgets before interpreting differences. Run multiple seeds. When fitting only historical data the target validation path table is empty of observations.

Assess programming utility separately. Freeze derivation branches, program version and equal-sized unforced cohorts before opening the next lock. Count distinct later real patterns absent from each cohort and verified code or specification failures they would expose. Keep the guaranteed scenarios separate. The runner does not measure saved time or prove a submission workflow.

For another study, reuse the [estimator](estimate.R) and [workflow](workflow.R). Define admissible parents, transforms, eligibility, estimation rows, likelihood and draw together. Add tests for negative opportunities, historical comparability, changed cutoffs, unsupported strata, temporal order, graph edges and the downstream specification. The fixed threshold, schedule and decision rules belong to the worked example.
