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
```

The first run needs no network or observed data. Inspect
`scenarios/provisional_events.csv` for RESTART, then use `scenarios/edges.csv`
to trace the repeat assessment back to the initial hold. Check `coverage.csv`
for the exact threshold, restart, last eligible day and permanent stop.
Each cohort's `day15/` and `day28/` folders contain provisional lab, exposure,
episode and decision tables. At day 15 RESTART's episode is open. The day 28
cut includes the later resolution. These are synthetic programming fixtures.
The second run uses two small, entirely invented historical lab exports.

For a real public protocol, try the [KEYNOTE-189 exercise](examples/keynote189/README.md).
It produces a synthetic 570-person cohort and separate test paths with calendar
cuts, dose records, imaging and review answers. No observed IPD is needed.

Read the [study authoring guide](stage1/guide.md) and
[historical input contract](stage1/history.md) before adapting the example.
The direct historical importer is specific to paired ANC values. The simulation
engine accepts new studies through R rules. It does not parse PDFs automatically.

The [original retrospective examples](retrospective-readme.md) and their
[agent instructions](retrospective.md) remain available separately.
