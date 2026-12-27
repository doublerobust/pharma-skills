# Authoring a prospective study

## From protocol to a runnable model

Use [TRACE-01](../examples/prospective/protocol.md) as a compact worked example.
Keep study documents and outputs in a dedicated workspace. Copy
[run.R](../examples/prospective/run.R), [model.R](../examples/prospective/model.R),
[validate.R](../examples/prospective/validate.R), [project.R](../examples/prospective/project.R),
[study.json](../examples/prospective/study.json),
[scenarios.json](../examples/prospective/scenarios.json),
[review.json](../examples/prospective/review.json) and
[review.R](../examples/prospective/review.R). Copy or remove
the optional historical adapter and its CLI argument together. Set
`STAGE1_SKILL_ROOT` to this skill's absolute directory when running a copied
study outside the skill. Replace its provisional tables and cut days as well as
the simulation logic. Read the runner before invoking it on a new study.

1. Enter a study ID, protocol version, model version, N, end day and ordered
   visit types. Use integer study days from zero. If events share a day, group
   them in one visit and order their rules. Include the calendar origin in the
   study notes. Name each clinical concept independently of field names.
2. [Review ambiguous rules](review.md) before choosing defaults. Write a
   parameter register with units, population, evidence class, exact source
   and rationale. Preserve uncertainty and unresolved decisions. Defaults from a
   different study require justification. Treat sample-size assumptions as hypotheses.
3. Implement the dependency template as an ordered named list of `rule()` calls.
   Include the current protocol's eligibility, allocation, observation processes
   and endpoints explicitly. Add shared patient effects as baseline latent rules
   referenced at later visits when clinically justified. Keep biology, measurement,
   clinical action and analysis derivation distinguishable. A prescribed action
   and an observed deviation may require separate rules.
4. Write a separate validator from the protocol. Check each branch, endpoint
   denominator, timing windows, permitted censoring, missing observations and
   unresolved episodes against the exported records. Use an independent reading
   of the specification for expected results. Never fill an SAP gap silently.
5. Run `Rscript run.R OUT [SEED]` using an unused folder. The runner checks both
   cohorts, then publishes the bundle. Review representative distributions over
   multiple seeds before claiming stability. Keep the study sources next to
   their run manifest. Never change the original study bundle in place.

## Graph contract

[engine.R](engine.R) runs one scheduled visit at a time. The rule name identifies
a template node. Supply a trigger type or vector, kind, source section and
`compute(x, day, p)` returning one finite scalar. The named list `x` contains
only the declared parent values. Use `p` for approved parameters. Declare every
patient-specific input, including those used in the activation predicate.

- `link("anc", "evidence")` binds today's ANC. Scope `prior` takes the last
  earlier day. Scope `latest` includes earlier rules today. Set `optional=TRUE`
  to accept NULL, or `on` to restrict a binding to certain visit types.
- Use mechanism for a modeled dependency, evidence for observational support,
  derivation for a calculation, decision for an action and sequence for ordering.
  Same-day edges point forward in rule order. A prior link can connect successive
  instances of the same rule. The template can contain lagged feedback. The
  patient graph must be acyclic.
- Use a deterministic `when(x,day,p)` guard. Record a decision node for negative
  decisions that matter. Skipped rules produce no node. A rule may schedule one
  extra visit by returning `list(type=...,day=...)` from `schedule(value,day,p)`.
  The queue rejects colliding days. A schedule edge records why the visit exists.
  For an absorbing event such as death, setting `terminal = TRUE` on the new
  visit removes queued visits on or after that day. Schedule such an event
  before any other follow-up. A roster may provide per-participant context
  through `write_bundle(..., roster = ...)`, available to rules as `p$person`.
  Store only synthetic values there and emit the input nodes so their roles
  remain traceable. See [KEYNOTE-189](../examples/keynote189/README.md).
- Stable node keys are `subject/rule@day`. The seed and key select a private stream.
  Draw only inside `compute`. Keep subject and rule IDs stable between versions.
  Model distinct same-day events with distinct rule IDs. Extend the key with an
  occurrence index before using this engine for arbitrary within-day repeats.
- Link episode start and resolution separately. Keep latent states internal.
  [bundle.R](bundle.R) exports a deliberately narrow projection of observations,
  exposure, decisions and episode boundaries. Use `project_events(nodes, day)`
  for a study-day prefix. This is not a calendar data transfer or a simulation
  of reporting delays. Do not leak later outcomes into earlier rows.

## Scenario and output contract

Each scenario has a unique ID, requirement source, optional `force` map, nonempty
`expect` map and optional `absent` list. Use `rule@day` keys. Only rules with
an explicit value validator in `allow` accept interventions. The intervention
replaces the equation and cuts its incoming numerical dependencies. Schedule
links remain. Both forbidden and unreachable interventions fail. Never combine
these cases with the representative cohort for estimating rates.

The output contains `study.json`, `study_graph.json`, `scenarios.json`,
`coverage.csv`, `manifest.json` and optionally `history_report.json`.
The graph lists allowed input roles and scopes. Actual triggers and transitions
are in each cohort's `edges.csv`. The executable equations live in the study R
source. Keep both. Join edges by parent or child to `nodes.csv` on node ID.
The `origin` field identifies interventions. Programmer-facing
`provisional_events.csv` intentionally omits latent values and answers.
A passing manifest covers the declared checks only.

The runner also writes `ambiguity_review.md` for the statistician and
`ambiguity_review.json` for reuse. Keep both in the reviewer bundle.
`manifest.json` reports `ambiguity_review.status` separately from validation.
`needs_review` includes provisional choices and open gaps. `resolved_in_scope`
applies only to listed decisions. An explicit empty register yields
`none_identified`. Older runners omitting the register yield `not_performed`.
The checks enforce the recorded examples and decision metadata. The study
team assesses completeness and decides the intended interpretation.

For downstream automation, use the [agent handoff guide](handoff.md) to add a
study-specific `handoff` callback to `write_bundle()`. The full run directory
contains answers and may contain descriptive case IDs. Keep it private.
