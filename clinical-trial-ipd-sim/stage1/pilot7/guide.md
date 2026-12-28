# Pilot 7 KN189 programming benchmark

Use this workflow to test how early programming can detect wrong endpoint
rules, missed data requirements and unsafe mapping assumptions. It is limited
to synthetic KEYNOTE-189 under amendment 189-12. The 570-person global design
and the 15 forced histories come from Stage 1. Two additional boundary
histories are isolated from both cohorts. No Pilot 7 participant is used.
Synthetic assignments are visible.

## Reproduce the run

Use R 4 with jsonlite and openssl, Python 3.12+ and an isolated Python
environment. Run from the directory containing `clinical-trial-ipd-sim/`.
Use fresh destinations. A read-only copy of the [pinned Pilot 7 revision](https://github.com/RConsortium/submissions-pilot7-synthetic-data/tree/2f0ae474bb5774146386451091044de8e92abb1f)
may be prepared separately for offline use. Keep its licenses. The only
required upstream subtree is `kn189/`.

```sh
git clone --filter=blob:none --no-checkout https://github.com/RConsortium/submissions-pilot7-synthetic-data.git pilot7
git -C pilot7 sparse-checkout set kn189
git -C pilot7 checkout --detach 2f0ae474bb5774146386451091044de8e92abb1f
python -m pip install -r clinical-trial-ipd-sim/stage1/pilot7/requirements.txt
python clinical-trial-ipd-sim/stage1/pilot7/benchmark.py pilot7 replay --n 570
python clinical-trial-ipd-sim/tests/pilot7_integration.py --verify replay
```

For a short, disposable integration test use
`python clinical-trial-ipd-sim/tests/pilot7_integration.py --pilot pilot7`.
It uses 30 representative subjects. Always use seed 189 and N=570 for the
full regression counts. The adapter checks normalized hashes of the resolved
specifications and findings, the original ODM archive hash and the Stage 1
analysis rules. Review any changed version before updating the pins.

To transfer a smaller offline dependency, run
`python clinical-trial-ipd-sim/stage1/pilot7/adapter.py pilot7 pilot7-offline`.
Use `pilot7-offline` in place of `pilot7` when running the benchmark.
This snapshot keeps the KN189 license, 28 resolved YAML files, header
names and finding IDs with status. It omits the clinical archive and
protocol quotations. Both paths verify the same pinned subset.

## Read the results

Start with `replay/results.md`. Use `results.json` for each cut's dataset
sizes, observed discrepancies, first detections, competing decision counts
and the [17-finding crosswalk](findings.json). A tested rule can still have
an open scientific question. The benchmark never edits the upstream register.

| Result | Meaning |
|---|---|
| Pilot | PFSCAND from the actual Pilot 7 ADTTE specification. RE is empty, so source OS/PFS are unavailable and the upstream ADSL lacks its source-implied death date. |
| Dated | Rerun the identical ADTTE specification with only the in-memory ADSL.DTHDT input replaced by the DS death date. This isolates death ascertainment. |
| Companion | Independently written [endpoint program](endpoints.py) reads the standardized data and the missed-visit supplement. It applies the Stage 1 working decisions and tests their alternatives. |
| Reference | R produces expected values directly from the original simulation. The independent reviewer checks 19 fields for each subject and rejects discrepancies in the companion program. |

Both candidate durations are converted from inclusive days to elapsed days
by subtracting one. Zero is valid. A candidate difference means the elapsed
day, the event flag or both differ. The report distinguishes records corrected
by supplying death from newly exposed and persistent discrepancies. Aggregate
differences can conceal changes in individual patients. The candidates are
development results with no primary analysis approval. The companion is
separate from Pilot 7 ADTTE.

For the anticancer therapy example, the observed days are 84 for the last
adequate assessment, 105 for therapy and 140 for death. Primary PFS censors
on day 84 and OS counts the death. The therapy override is for comparison
only. The same-day tie and NE conventions remain provisional. The boundary
program exercises each once using the [review fixtures](../../examples/keynote189/review.json).
The decision context links to affected endpoint rules and planned reports.
A change in the SAP requires re-review, updated independent tests and a
new frozen run.

### Incremental evaluation

The benchmark checks that every earlier event, identity and value is
retained without backfill. It runs separate projects for representative
days 180, 365 and 840, scenario days 84 and 840, and a boundary-only cut
at day 210. Never pool scenarios with the representative cohort or count
repeated subjects as new patients.

For each of six specified challenges the report counts the subjects that
would reveal it. It records the first observed cut and cumulative number
of distinct challenges detected. The checks cover using an inclusive day
as elapsed, omitting an observed death, ignoring prior therapy, substituting
primary PFS for each sensitivity analysis, and treating every randomized
subject as dosed. The first three use actual PFSCAND output. The last three
are deliberately wrong alternatives. These are diagnostic probes on known
synthetic histories. They cannot estimate the fraction of real programming
defects found, elapsed development time saved or readiness for submission.

## What goes through Pilot 7

The [source adapter](adapter.py) reads the ODM metadata up to the end of the
metadata definition. It writes the 22 collected-record CSV group headers used
by the [upstream staging interface](https://github.com/RConsortium/submissions-pilot7-synthetic-data/blob/2f0ae474bb5774146386451091044de8e92abb1f/.github/scripts/synthetic_odm.py).
It does not regenerate ODM XML. A fictional calendar origin of 2000-01-01
preserves elapsed and calendar intervals. Opaque identifiers retain a
collision-checked numeric suffix for DM. Generated visit labels, identifiers
and numbers are technical placeholders. A lineage file maps the source
events to their collected-record groups.

- DM, DS, DC, PS, EX, AE, LB_HEM, LB_CHEM, RS and TT receive supported
  observations. All other groups have headers only. No precomputed efficacy
  answers enter RE. TT carries the therapy date without a guessed product.
- RS carries only first-course central results. The separate `missed.csv`
  records known missed opportunities. No observed scan is invented for
  a missed visit. Site and crossover scans remain outside this endpoint.
- The adapter reports unmapped source concepts and actual group counts.
  A header-only domain exercises structure only. A biomarker category
  of GE1 cannot distinguish 1-49% from 50% or above. Inspect TPS, race
  and region defaults in the diagnostic outputs. Exclude these fields
  from downstream analyses.
- The [builder](build.py) executes the resolved yamaa project in a private
  copy. It first runs the unmodified specifications. If the ADSL template
  fails specifically because the recorded platinum agent is missing, the
  private copy returns a missing STRATA instead of inventing a dose. The
  original file is retained separately, and `audit.json` records the exact
  recovery. Other execution failures stop the run. No upstream files change.

All 16 SDTM and 11 ADaM specifications are exercised. The build checks
source dates against standardized dates and available study days, dose
amounts, lab values and central response values. It does not run upstream
XPT, Define-XML, submission validation, or the original 616-subject study.

## Access and replay

The orchestrator is trusted. Only it should see the whole replay directory.
A separate subprocess receives one copied programming leaf at a time. All
project hashes are frozen before the comparison code opens the first QC
file. This local separation is a workflow control. For enterprise access
control, isolate workers in separate workspaces with appropriate permissions.

For independent operation, pass one programming leaf from an R run to
the builder. Record the SHA-256 of `project/audit.json` with the trusted
orchestrator before the reviewer receives the matching QC leaf.

```sh
python clinical-trial-ipd-sim/stage1/pilot7/build.py pilot7 programming_leaf project
python clinical-trial-ipd-sim/stage1/pilot7/compare.py project qc_leaf AUDIT_SHA256
```

The [reviewer](compare.py) uses only the standard library. It checks project
membership, checksums, source hashes, run and cut identities and unique keys.
The digest protects against drift only if it is kept separately. Full replay
writes these digests to `frozen.json`. Keep projects, QC, private identifiers,
case labels and `alternatives.csv` restricted to the review workflow.

Only `handoffs/<cohort>/calendar_<day>/` is intended for subsequent analysis
development. Its CSV contains the opaque subject and the 19 checked fields,
plus a separate manifest with decision provenance and hashes. Never supply
the handoff to a worker whose programming is under evaluation.
