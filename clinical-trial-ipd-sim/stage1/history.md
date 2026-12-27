# Optional historical evidence

Historical information can refine the model before the new study has an eCRF.
Use only local, authorized, appropriately de-identified inputs under the study's
access and blinding plan. Keep patient rows outside the repository, prompts,
worker requests and generated bundles. Review derived summaries for disclosure
risk before sharing. Only the bundled fictional fixtures are for public demos.

For longitudinal fitting, candidate dependencies or cumulative blinded updates,
use the [opportunity and database lock workflow](learning/guide.md). It includes
a runnable oncology adapter and a separate interval-observed mortality diagnostic.

## Harmonize before fitting

Record historical versions, population, regimen, assessment windows, censoring,
units, coding definitions, missingness and mapping decisions. A new form name
can still represent the same clinical concept. A maximum grade cannot supply
a sequence of grade changes. Preserve ambiguity in inferred event links.
Separate clinical behavior from measurement frequency and recording practice.

For SDTM sources, map study and subject keys, test code, standardized value,
unit, visit, timing relative to actual dose and collection status. Check
unscheduled, repeated and absent records before pairing. Predefine how to select
a result and document exclusions. There is no generic SDTM or raw EDC parser.

## Paired laboratory example

The [adapter](../examples/prospective/history.R) consumes a local
[manifest](../examples/prospective/fixtures/history.json) with a nonidentifying
version and two CSVs relative to that manifest. Each has one comparable baseline
and day 15 pre-dose ANC pair per participant. Use a stable linked pseudonymous
key across sources. Use separate training and evaluation subjects. Confirm
comparability explicitly. Whole-study unit options are `cells/uL` and `10^9/L`.
Missing, duplicated, overlapping or invalid pairs fail. Restrict this adapter to
complete pairs with justified comparability. Assess selection effects separately.

The adapter fits day 15 ANC conditional on baseline by ordinary least squares,
then centers its intercept at the target reference mean. Only post-dose mean,
slope and residual SD change. It reports independent evaluation RMSE and mean
prediction error before flooring and rounding. The opt-in run produces a
candidate bundle even if the scores worsen. Review before adoption. Keep the
prior model and reserve fresh data for later evaluations. The tiny fictional
example tests plumbing only. Its estimates cannot establish treatment effects.

## Extending the learning loop

For other studies, replace the adapter with a fit appropriate to repeated
measurements, time at risk and censoring. Assess new patients separately from
future visits on known patients. Use stable subject splits across data cuts,
account for corrections and never count earlier observations twice. Compare
simulated and observed paths at comparable follow-up, including conditional
transitions, timing, recurrence and missingness. Track unseen programming cases.

Preserve fixed protocol and endpoint rules. Report discrepancies and candidate
dependencies with evidence, competing explanations and uncertainty. Require
clinical review before changing biological structure. Observed associations
and data entry order alone cannot identify a causal direction. Regenerate a new
version and replay the scenario suite before promoting a change.
