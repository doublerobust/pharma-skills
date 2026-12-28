# clinical-trial-ipd-sim · Stage 1

Start statistical programming from a protocol. The agent translates the protocol
into a study-specific R model. The runner generates clinical histories before
collection metadata exist. [SKILL.md](SKILL.md) is the agent entry point.

## Try the fictional study

Use R 4.x with jsonlite. Run from the repository root with fresh output paths.

```sh
Rscript clinical-trial-ipd-sim/examples/prospective/run.R clinical-trial-ipd-sim/outputs/demo
Rscript clinical-trial-ipd-sim/examples/prospective/run.R clinical-trial-ipd-sim/outputs/refit 2027 clinical-trial-ipd-sim/examples/prospective/fixtures/history.json
Rscript clinical-trial-ipd-sim/tests/stage1.R
Rscript clinical-trial-ipd-sim/tests/visit_review.R
```

The first run needs no network or observed data. Inspect
`scenarios/provisional_events.csv` for RESTART, then use `scenarios/edges.csv`
to trace the repeat assessment back to the initial hold. Check `coverage.csv`
for the exact threshold, restart, last eligible day and permanent stop.
Each cohort's `day15/` and `day28/` folders contain provisional lab, exposure,
episode and decision tables. At day 15 RESTART's episode is open. The day 28
cut includes the later resolution. These are synthetic programming fixtures.
The second run uses two small, entirely invented historical lab exports.

Read `ambiguity_review.md` in the run folder for the statistician's questions.
For STOP, including time observed through day 28 would contribute 13 days
to a duration summary. Restricting it to completed episodes excludes this
case. Both leave the recorded episode open. The [review workflow](stage1/review.md)
keeps these alternatives separate until the study team decides.
The [fictional migraine test](tests/visit_review.R) follows a visit tie from
an open question through a working convention to a different SAP decision.

For a real public protocol, try the [KEYNOTE-189 exercise](examples/keynote189/README.md).
It produces a synthetic 570-person cohort and separate test paths with calendar
cuts, dose records, imaging and review answers. No observed IPD is needed.
With the R package `openssl` installed, the example also creates
[role-specific agent inputs](stage1/handoff.md) and supports on-demand paired
scenarios, executable JSON rules and dependency impact queries.

## Run a yamaa project

The [optional yamaa workflow](stage1/yamaa/guide.md) compiles the synthetic
KEYNOTE-189 programming handoff into a project with staged observations,
provisional DM, EX, LB, RS, ADSL and ADTTE datasets, and rule lineage. Compare
competing censoring conventions on the same records. A separate Python reviewer
checks the frozen project against R expectations. The R workflow runs without
Python or yamaa.

## Benchmark R Consortium Pilot 7

The [KN189 integration](stage1/pilot7/guide.md) runs the pinned Pilot 7
SDTM and ADaM specifications on Stage 1 observations. It compares PFS rules
against independent R expectations, links review decisions to upstream
findings and records when each cut first exposes a programming error.

## Fit and review a longitudinal DAG

Use the [offline learning workflow](stage1/learning/guide.md) to compare protocol,
historical and updated conditional models, reconstruct cuts, check interval-observed
progression and replay reviewed rules. The oncology adapter consumes a masked
opportunity table. The [paired ANC example](stage1/history.md) is a separate
minimal adapter. See the [study authoring guide](stage1/guide.md) for new studies.
Neither path automatically parses PDFs or sponsor exports.

The [original retrospective examples](retrospective-readme.md) and their
[agent instructions](retrospective.md) remain available separately.
