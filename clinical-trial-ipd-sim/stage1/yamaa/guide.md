# From a programming cut to a yamaa project

For an existing R Consortium project, use the [Pilot 7 replay](../pilot7/guide.md).
The instructions below generate a new project from the Stage 1 rule registry.

Use this adapter for early programming with **synthetic KEYNOTE-189**. It
runs before annotated eCRFs exist. Treatment assignments are visible. Every
mapping remains provisional, even after a successful comparison. Keep real
records, fitted objects and private expectations out of the project.

## Reproduce the example

Run from the directory containing `clinical-trial-ipd-sim/`. Use R 4 with
jsonlite and openssl for simulation. Use Python 3.12+ with the pinned packages
in an isolated environment. Install from an approved package source. Offline
execution works with the dependencies preinstalled.

```sh
python -m pip install -r clinical-trial-ipd-sim/stage1/yamaa/requirements.txt
Rscript --vanilla clinical-trial-ipd-sim/examples/keynote189/run.R trial 189 570
```

In the programming workspace give the exporter **only** one programming
directory and the adapter scripts. These example paths show where an
orchestrator would place the project. Use a fresh destination each time.

```sh
python clinical-trial-ipd-sim/stage1/yamaa/export.py trial/agents/programming/scenarios/calendar_840 trial/agents/yamaa/scenarios/calendar_840
```

The exporter checks the manifest, study, schema, concept values, units, keys,
entry dates and inclusive calendar cut. It writes a temporary project, runs
yamaa's check and execution steps, saves the results and publishes the folder
on success. Use `--spec-only` to generate the project and typed input copies with
PyYAML alone. A specification-only project has no executable validation record.

Inspect these files before freezing the project.

| File | Purpose |
|---|---|
| `project.yaml`, `codelists.yaml` | Project order, predecessor links and controlled vocabularies |
| `input/`, `staging/` | Five normalized input tables and their specs. Preserve original values, opaque keys, elapsed and calendar days. Add integer and numeric slots and a within-day occurrence. |
| `sdtm/` | Provisional DM, EX, LB and RS projections. Unmapped observations remain in staging. |
| `adam/` | ADSL includes population flags and subject cutoff. TTEBASE holds intermediate endpoint results, response and duration. ADTTE has one row per subject and executable parameter. |
| `traceability.json` | Concept sources, keys, rule expressions, generated columns, decisions, affected analyses and planned deliverables. A planned table or figure is a dependency link only. |
| `audit.json` | Run and cut identity, input and project hashes, yamaa version, variant, executable parameters, blocked rules and provisional decisions |

The CSV results are at the project root. Day zero is randomization. AVAL
uses elapsed days, CNSR equals one minus the event flag. PFSSENS1 and PFSSENS2
are first-course PFS sensitivity analyses. PFS2 is outside scope. No calendar dates,
annotated CRF fields, vendor formats or submission conformance are implied.

## Resolve or compare interpretations

Inspect the decision status in the trace. A resolved selection runs. A
provisional selection runs with its source and rationale. An open or absent
decision blocks dependent derivations and propagates to the affected
analyses, tables and planned outputs. The original R producer requires a
working selection to create a complete QC reference. Use `--defer` to reopen a
decision for a partial project from that cut. Retain the original sealed files.

```sh
python clinical-trial-ipd-sim/stage1/yamaa/export.py trial/agents/programming/scenarios/calendar_840 pending --defer DEC.THERAPY
python clinical-trial-ipd-sim/stage1/yamaa/export.py trial/agents/programming/scenarios/calendar_840 alternative --variant DEC.THERAPY=death_overrides
```

Deferring DEC.THERAPY leaves OS available. Deferring DEC.NE removes only
PFSSENS1 from ADTTE. Separate comparison projects can change **one** interpretation.

| Alias | Working rule | Comparison option |
|---|---|---|
| DEC.THERAPY | Earlier new therapy closes the primary PFS window. A later death still counts for OS. | `death_overrides` allows a subsequent death as the first failure to supersede therapy censoring. |
| DEC.TIE | Include a death on the therapy date, provisionally. | `therapy_first` gives censoring priority in that tie. |
| DEC.NE | Count both NE and MISSED as inadequate for the gap rule, provisionally. | `missed_only` counts MISSED alone. |

Each comparison leaves the selected registry intact. A change accepted by
the study team belongs in its review register, study program, independent
tests and adapter. Regenerate the handoff after a change.

## Independent review

Freeze the whole project and record the audit digest with the orchestrator
before opening the QC directory. File checksums detect drift. They cannot
authenticate a replaced manifest. Keep the QC crosswalk and expected results
in the reviewer workspace. This reviewer uses only the Python standard library.
Omit `--candidate alternative` for a single-project review.

```sh
python clinical-trial-ipd-sim/stage1/yamaa/review.py trial/agents/yamaa/scenarios/calendar_840 trial/agents/qc/scenarios/calendar_840 --candidate alternative --report review.json
```

A pass requires complete, selected results from the same run, cohort and cut,
matching file hashes, unique keys and exact agreement with independent R
expectations. The 25 checks per subject include 6 study IDs and 19 values
covering arm, population flags, cutoff, OS, primary and sensitivity PFS,
response and duration. A blank denotes absence. Day zero is a value.
The candidate summary counts changes against the selected project. It
does not establish that the candidate is correct. Keep reports outside both
projects and QC. Reviewers should quarantine any failed run and reproduce the
discrepancy from the frozen inputs before proposing a rule change.

The acceptance test below generates a new private run. It freezes all five
selected projects before reading QC, then checks decision alternatives,
isolated boundary cases, repeated measurements and failure cases. Omit
`--out validation` for temporary storage. Use `--n 30` for a short run.

```sh
python clinical-trial-ipd-sim/tests/yamaa_integration.py --n 570 --out validation
```

## Adapting the workflow

1. Keep the clinical event model independent of forms. Start from the
   [handoff contract](../handoff.md). Join a study-specific [mapping](../../examples/keynote189/yamaa_concepts.json)
   to concept definitions, types, units and codes. Empty targets mean staging
   only. Current simulated rows default to occurrence 1. A source adapter must
   assign stable occurrence numbers for within-day repeats. The BICR input
   still requires one adjudicated result per day. Multiple reads of a scan
   cannot count as separate missed visits.
2. Replace the study guard in [export.py](export.py), provisional projections,
   population flags and parameter definitions in [project.py](project.py) and
   study-specific review options in [decisions.py](decisions.py). Check the
   [yamaa project API](https://elong0527.github.io/yamaa/articles/api/) and
   [predecessor examples](https://elong0527.github.io/yamaa/articles/sdtm-to-adam/).
3. Reuse [translate.py](translate.py) for the closed registry vocabulary.
   Simple predicates and reductions translate directly. Decompositions use
   helper columns for bounded counts, windows and concatenation. The gap
   count excludes both endpoints and treats an empty set as zero. Confirmation
   uses successive observations of the same response code. Unsupported nodes
   need review and block descendants. A missing population rule stops export.
4. Replace the independent R expectations and the field map in
   [review.py](review.py). Exercise rare cases independently of their
   simulated frequency. Older v1.0 cuts can run with the legacy lab mapping.
   Their QC reports show `inputs_bound=false` when the QC manifest lacks
   programming hashes. Regenerate the cut for full linkage.
5. When annotated forms arrive, revise the source adapter, identifiers,
   terminology, timing and mapping specifications. Preserve the clinical
   history and rerun the same scenarios. Confirm remaining conventions against
   the study SAP before considering production use.
