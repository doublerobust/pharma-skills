# Reviewing protocol ambiguities

Start with the decisions a programmer must make. Work backwards from each
requested output to the records and rules it needs. Review the applicable
amendment, text, tables, footnotes and available SAP or charter together.
Retain each locator and the scope of the review. Distinguish missing guidance,
conflicting clauses and multiple readings of one clause. A missing simulation
parameter belongs in the assumption register unless it changes a specification.

## Find a patient for whom the answer changes

For each rule identify the population, trigger, time origin, window, required
evidence, action or derived value, exceptions and stopping condition. Try zero,
one and multiple applicable rules. Check which clause wins when two apply.
Separate eligibility, confirmation, timing and precedence. Words such as
“always” may describe only one of these. Do not infer universal precedence.
Check whether apparently different rules govern different outputs. An
all-randomized population and a summary limited to observed values can
coexist. Ask how missing outcomes enter the specified analysis. A footnote
may explicitly narrow a general rule. If the scope is clear, test the
exception instead of reporting a conflict.

| Decision | Useful challenge | Observable difference |
|---|---|---|
| Population or denominator | Randomized but never dosed, wrong treatment, missing baseline | Membership, arm or denominator |
| Baseline or visit selection | Two equally close visits, unscheduled repeat, same day as dosing with no times | Selected value, change or visit |
| Clinical conduct or collection | A repeat result reaches a restart threshold on the final permitted day | Dose, recheck or follow-up path |
| Efficacy or safety | Rescue before assessment, ongoing episode at cutoff, partial onset date | Response, imputation, category or count |
| Time to event | Competing events in both orders and tied, missed confirmation, later data cut | Date, indicator or reason |

Keep only questions that change the requested work. Lead with those affecting
the primary analysis, safety, denominators or data that may never be collected.
Use one decision per ID. Give the study statistician the smallest example,
each defensible reading and its specific result, the affected output and a
precise decision question.
Identify who can answer, including a clinical or collection owner when needed.
State what extra observation would distinguish unknown timing from a true tie.
If the source supports no concrete alternatives, record the gap and needed
evidence. Do not invent choices just to fill a form.

- **Analysis** — Hold observable events and cutoff fixed. Vary only the disputed
  rule. Check a nearby case where the readings agree and, for timing questions,
  cuts just before and after the relevant event. Preserve unrelated endpoints.
- **Conduct or observation** — Hold upstream history and random streams fixed.
  Branch at the disputed decision and recompute its descendants. A changed
  visit schedule can change what is observable. Never force the answer.
- **Scope** — Keep source limitations and pending decisions visible. Continue
  unaffected work. Historical frequency, a previous study, an eCRF field or
  agreement between two programs cannot settle the intended rule.

## Record and revisit the decision

For review alone, a short list using these fields suffices. Label hand-worked
examples as such. For a runnable study, pair [review.json](../examples/prospective/review.json)
with [review.R](../examples/prospective/review.R). The [oncology register](../examples/keynote189/review.json)
also shows study-specific decisions and isolated tests. Keep review material
outside the clinical graph and programmer inputs.

Use the study ID as `study`, the exact `protocol_version` (both strings), the reviewed `scope`
and an array of `items`. An empty array means no issues identified in that scope.
For each item record a stable `id`, `source` locator(s), `issue`, `impact`,
`question`, `owner` and `status`. Use one text field per value. Start IDs and
option names with a letter and use letters, digits and underscores.

| Status | Meaning and permitted use |
|---|---|
| `open` | No answer chosen. Show alternatives only in review. If no test is possible yet, give a `gap` explaining what is missing instead. |
| `provisional` | Record the `selected` option and `basis` for a working implementation. Flag affected answers as conditional. Request a decision. |
| `resolved` | Record `selected`, `basis` and `decision_source` citing the applicable document or explicit study clarification. Limit it to the specified question. |

For each test give a short `history`, elapsed study `day` cutoff and a named
`scenario`. For an input the generator cannot produce, a `fixture` map of
observable `rule@day` keys to string values can replace `scenario`. This tests a derivation
in isolation and earns no graph coverage. Give each entry in `options` a
stable name, a `rule` and a predeclared `result` that distinguishes the readings.
Write expected answers independently of the code under test.

Supply `write_bundle()` with `review` and a list of `review_checks` named by
tested item ID. Each function receives `(events, day)` for one case through
the cutoff. Return `list(results = c(option_name = "result", ...))` from
the competing calculations. For a selected option also return `implemented`
from the actual study program. Never copy an expectation into that field.
For a conduct decision use the shared prefix and study-specific branch logic.

Revisit affected IDs as amendments, SAPs, collection designs or clarifications
arrive. Preserve the old bundle and decision provenance. Reopen superseded
decisions, update the source version, rules and independent expectations, and
rerun the same cases. Check for unintended changes outside the affected
outputs. A passing comparison verifies the declared example only.
