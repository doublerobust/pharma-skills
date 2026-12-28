# Stage 1 handoff to automated workflows

Use the [KEYNOTE-189 runner and CLI](../examples/keynote189/README.md) for a
working example. R 4, jsonlite and openssl are sufficient. Use a fresh output
directory. Stage 1 retains synthetic clinical records and provisional concepts.
Annotated form mappings and final reporting specifications can be added later.

## Deliver one role at a time

Treat the run owner as the trusted simulator. The full directory, request,
templates, simulator source, graphs, raw calendar folders and review materials
can expose future events or answers. Give the downstream worker a copy or
read-only mount of just the chosen leaf. Keep sibling folders and prior
conversations out of its environment. Directory separation alone provides
no filesystem access control.

| Under `agents/` | Intended access |
|---|---|
| `specification/` | Concept dictionary, derivation rules, decision status and dependency graph. No patient records. |
| `orchestration/` | Impact graph, mapping from decision aliases to review IDs and scenario catalog. Keep this separate from programming. |
| `programming/<cohort>/calendar_<day>/` | One cut of observable records, dictionary and rules. Use the same inputs for independent programming in separate workspaces. |
| `yamaa/<cohort>/calendar_<day>/` | Optional [executable project](yamaa/guide.md) generated from one programming cut. Contains copies of synthetic inputs. Keep independent implementations separate. |
| `qc/<cohort>/calendar_<day>/` | Private ID crosswalk and expected results. Use after independent programs submit results. |
| `reporting/representative/calendar_<day>/` | Synthetic counts by arm, denominator, endpoint and outstanding decision context. Development only. |

Each leaf has a manifest with role, versions, run ID, synthetic origin and
SHA-256 file checksums. `verify_role()` checks file membership and contents
against that manifest. It cannot authenticate the manifest. Confirm the
intended role, run and cut with the orchestrator before delivery. Keys are
opaque text, stable across cuts and paired variants within a run. A fresh run
recreates clinical paths from the seed and generates fresh IDs. Compare
runs through private crosswalks. This is a synthetic programming exercise
with visible synthetic treatment assignments. It provides no treatment blind.

The [Pilot 7 benchmark](pilot7/guide.md) runs in a separate directory.
Its `handoffs/<cohort>/calendar_<day>/` contains checked development
outcomes. Never give that directory to programmers being benchmarked.

## Adapt another protocol

1. Follow [the study guide](guide.md) and [review decisions](review.md). Define
   stable concept IDs independent of collection fields. In a private adapter
   map each exported rule to its definition, data type and value set as in
   [concepts.json](../examples/keynote189/concepts.json). `study_concepts()`
   joins the units and source from the study rules and the table from the
   projection. Check units, types, code sets and one record per subject,
   concept and elapsed day. A source with same-day repeats must mark each
   eligible concept as repeatable and provide a positive, stable `occurrence`
   in every table. Keep the source node unique for every occurrence and
   preserve its event ID across cuts. Never infer sequence from opaque keys.
2. Author [analysis.json](../examples/keynote189/analysis.json) from the
   applicable protocol and study decisions. Link a decision alias to its
   register ID and selected option. A missing, open or changed selection
   cannot silently supply an executable answer. Omit affected derivations
   and dependent outputs while a question is open. Record those gaps in
   the review. Provisional choices stay marked on dependent work. Review
   exported descriptions and decision text for case identifiers and answers.
3. Use [contracts.R](contracts.R) to compile the registry and construct
   the dependency graph. Edges come from concept selectors, rule references,
   cutoff, decision links and explicit `uses` lists for deliverables.
   Declare dependencies for groupings and strata as well as numerical values.
   Give each rule and deliverable a distinct ID. Mark unimplemented outputs
   `planned`. The graph covers only declared dependencies. It does not
   capture clinical mechanisms or execute a reporting workflow.
4. Supply a `handoff(stage)` callback to `write_bundle()`. Follow the
   [study adapter](../examples/keynote189/handoff.R) for `agent_setup()`
   and `agent_cut()`. Compare every registered field against separate study
   derivations for the same subjects and cut. Check that a later cut preserves
   earlier input rows and keys when there are no source corrections. Keep
   the original run immutable. Validate isolated review cases separately.
5. Use `dependency_impact(graph, changed)` with one or more IDs to obtain
   changed, affected and unaffected IDs in dependency order. Rebuild the
   affected outputs and check unchanged outputs. For an analysis-only
   change, reuse the same patient histories. If conduct changes, resimulate
   downstream clinical events and reevaluate the analysis inputs.

## Read the rule registry

The dictionary and registry carry schema, study, protocol and model versions.
The versioned expression language is described in `derivation_rules.json`
under `operators`. Evaluate rules in order for one subject through the
inclusive cut. For example, `["first",["days","SURVIVAL.STATUS","DEATH"]]`
selects the first recorded death. A string beginning with `$` refers to a
previous rule or `$CUTOFF`. A `field` names an exported scalar. Other rules
are intermediates. Empty arrays mean absent. Do not treat day zero as missing.
Use [registry.R](registry.R) for the closed operator set. Extend the language
and tests explicitly for unsupported semantics such as partial dates.

The standalone [replay.R](replay.R) reads one programming folder, checks
the file hashes, derives the subject cutoff from enrollment and writes
the registered results to stdout. Keep its results with QC during independent
testing. Agreement verifies the declared interpretations against this
implementation. The study statistician still adjudicates unresolved rules.

## Request test cases

The trusted runner reads a JSON request. Use the study's catalog for supported
names and the [example request](../examples/keynote189/request.json) for syntax.

- Supply `request_type` equal to `generate_scenario`, the study ID, seed,
  positive `requested_cases` within the catalog limit, and distinct calendar
  `data_cuts` within follow-up. Give a template, a set of constraints, a
  target rule, or a compatible combination. All requested constraints and
  the targeted flag must hold for every base subject by the last cut.
- The planner selects the compatible template with the fewest declared
  constraints, breaking ties in catalog order. A template supplies initial
  interventions. Use explicit constraints to require particular results.
  Unsupported combinations fail. This is a bounded catalog, not a general
  constraint solver.
- Optional `inputs` use allowlisted upstream values. A `variant` changes
  those inputs on matched subjects with the same random streams. Its
  downstream results may intentionally differ. The study checks that the
  requested edits are observable. Unreachable interventions fail. Never
  force endpoint dates, derived flags or QC answers.
- `include_expected_results` defaults to false. True adds a separate QC
  leaf. Neither choice puts answers in programming inputs. No reporting
  summary is generated for targeted cases. A failed check prevents publication.

For new studies replace the [catalog and clinical predicates](../examples/keynote189/requests.R)
together. Validate every catalog entry on simulated cases. Keep unsupported
clinical paths as coverage gaps until the model and checks can represent them.
