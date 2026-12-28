# KEYNOTE-189 · Stage 1 programming exercise

The input is the [31 May 2022 public protocol and SAP, amendment 189-12](https://cdn.clinicaltrials.gov/large-docs/80/NCT02578680/Prot_SAP_001.pdf).
Printed pages below are one less than the PDF page number. The source hash
is in [design.R](design.R). The amendment mentions actual enrollment and trial
outcomes (pp12, 43, 96–99). This is a prospective-style exercise using planning
inputs from a later document. It cannot serve as a blinded historical benchmark.
No individual participant data, published efficacy estimates or actual allocation
lists were used for fitting.

For an offline historical fit or a masked database replay, follow the
[learning guide](../../stage1/learning/guide.md). Its [runner](learn.R) uses
a separate reviewed input view. The synthetic arm and treatment columns in
these example outputs do not belong in the masked view.

## Run and inspect

From the repository root, with R 4, jsonlite and openssl, use a fresh output directory.

```sh
Rscript clinical-trial-ipd-sim/examples/keynote189/run.R clinical-trial-ipd-sim/outputs/keynote189 189
Rscript clinical-trial-ipd-sim/tests/keynote189.R
Rscript clinical-trial-ipd-sim/tests/keynote189_pfs.R
Rscript clinical-trial-ipd-sim/tests/impact.R
Rscript clinical-trial-ipd-sim/tests/agents.R
```

The last optional argument to the runner changes N for smoke tests, in multiples
of three. Use the default 570 for the prospective global design. The Japanese
extension is outside the global cohort (pp135,138).

Give the programmer **one** `agents/programming/<cohort>/calendar_<day>/`
directory. This has opaque keys, five long tables, a concept dictionary,
derivation rules and a manifest. The original calendar folders elsewhere in
the reviewer run contain descriptive case IDs that disclose later events.
Each programming row has a subject, event ID, elapsed day from
randomization, concept, value, unit and calendar day. Day 0 is randomization and
the first planned dose. Day 42 means 42 elapsed days. Do not add one to durations
when comparing with these checks. The registry and production conventions may differ.

- Representative cuts use calendar days 180, 365 and 840 from opening recruitment.
  A late entrant contributes less follow-up. The complete graph covers up to 840
  days **per person** and therefore includes information beyond a calendar cut.
- The separate scenario cohort starts at calendar zero. Compare days 84 and 840.
  Check `NONPD_NEW` before and after subsequent therapy. Check `GAP_PD` and
  `GAP_DEATH` for two missed assessments. In `CROSS` the centrally documented
  day-42 PD remains the event even though day 126 brings another PD.
- Keep `qc_calendar_*.csv`, the graph files, and the intervention and coverage
  registers with the reviewer. Synthetic assignments are visible in this exercise.
  These tables have no claim to match a sponsor's raw, SDTM or ADaM structure.

## Generate an optional yamaa project

Follow the [yamaa guide](../../stage1/yamaa/guide.md) to execute a programming
cut, review provisional mappings and quantify how the alternative PFS rules
change ADTTE. The [mapping metadata](yamaa_concepts.json) augments the clinical
dictionary. Empty target lists keep the observation in staging. The full test
uses all five cuts and additional isolated fixtures for the two boundary cases.

## Replay R Consortium Pilot 7

Use the [Pilot 7 benchmark](../../stage1/pilot7/guide.md) for an external
standardization pipeline. This separate test uses the same sealed programming
cuts, two review-only boundary fixtures and a fixed upstream revision.

## Exercise the agent interface

Run these commands from `clinical-trial-ipd-sim/`. The first two need no
cohort. The third builds [ten matched pairs](request.json) in a new directory.

```sh
Rscript examples/keynote189/agents.R catalog
Rscript examples/keynote189/agents.R impact PFS_NEW_THEN_DEATH
Rscript examples/keynote189/agents.R generate examples/keynote189/request.json outputs/paired
Rscript examples/keynote189/agents.R verify outputs/paired/agents/programming/requested/calendar_84
Rscript stage1/replay.R outputs/paired/agents/programming/requested/calendar_84
```

The [analysis registry](analysis.json) encodes the current exercise only.
Changing the therapy precedence decision reaches the three PFS analyses
and their dependent outputs. Try `impact PFS_NE` for a more local change or
`impact SURVIVAL.STATUS` for an input shared with OS and duration of response.
The graph labels planned figures, model results and report sections. The
runner computes aggregate event counts only for the representative cohort.

The paired example fixes PR on days 42 and 84, intolerance on day 63 and
new therapy on day 105. Death moves from day 140 to day 175. The clinical
inputs agree through day 105. Check the primary censoring **reason** before
and after therapy as well as the unchanged PFS day. OS and the simplified
duration of response change with death. Keep these cases separate from
representative analyses. See the [interface and access rules](../../stage1/handoff.md).

## What drives the graph

| Printed pages | Implemented | Limits and assumptions |
|---|---|---|
| 15–16, 29–30, 43, 98 | Planned 570, 2:1 within the three stratification factors, with unevaluable TPS grouped below 1% | M1 uses independent synthetic baseline distributions, proportional integer rounding and within-stratum permutation. Age, ECOG and baseline renal values are constrained. Other eligibility is assumed. |
| 15–16, 33–35, 41 | Q3W, four platinum administrations, pemetrexed maintenance, 35 cap on the initial masked agent, separate renal holds | M3 uses fixed BSA and simulated calculated CrCl values. No raw creatinine reconstruction. Recheck at next Q3W visit. Missed chemotherapy is made up by administered cycle count. Masked drug remains on schedule. |
| 16–17, 63–65 | Imaging at weeks 6, 12, every 9 weeks through 48, then every 12. Follow-up after non-PD discontinuation. | M2 uses nominal days with missed visits. A single concordant site/central read is the default, without review latency. No lesion-level reconstruction, extra end-of-treatment scans, formal irRECIST confirmation or treatment beyond PD. |
| 16, 65, 77 | Placebo crossover after documented central PD, at least 21 days after chemotherapy. New 12-week scan clock. | M4 uses a composite indicator for other eligibility and agreement, immediate start when eligible, then Q3W to recorded PD or 35 administrations. No second course or post-final-analysis global switch. |
| 75–76, 89–93 | ITT, simplified as-treated membership, OS, confirmed PR, DOR, three first-course PFS analyses | Survival is ascertained at cutoff or last contact. All treated patients receive their assigned regimen. No CR simulation, formal hypothesis testing, PFS2, post-progression response analysis or submission datasets. |

### Unvalidated assumptions

**M1.** Uniform accrual over 365 days. The working age, sex, ECOG, BSA, smoking,
platinum and TPS distributions are in [design.R](design.R) and [model.R](model.R).
These include a small hypothetical probability of never being treated.

**M2.** Two independent exponential clocks conditional on assignment generate
latent progression and death. The planning control medians of 6.5 months for
PFS and 13 for OS imply the progression rate by subtraction of hazards. The
planning HR of 0.70 multiplies both hazards. Recorded PFS is discretized by
imaging and affected by censoring. The p98 response assumptions seed response
propensities. Confirmation, missing scans and competing events change realized
rates. The model uses the OS loss assumption as a common loss clock, without
a separate PFS dropout process. Death precedes same-day scans or dosing.
No observed efficacy result is a pass condition.

**M3.** Event probabilities for intolerance, treatment holds and renal variation
are illustrative. A hypothetical extra day-10 measurement exercises a single
first-cycle ANC nadir rule from Tables 3 and 6 (pp35,40). Assume no fever,
platelets at least 50,000/µL, combination attribution and recovery by the
next dose. The 499 and 500 cases straddle the protocol's reduction threshold.
Only that one reduction and permanent intolerance are modeled here. There is
no full CTCAE safety model. Baseline renal eligibility and the on-treatment
threshold are distinct. Dosing is synthetic test logic only.

**M4.** Operational choices include probabilistic new therapy after non-PD
discontinuation and an illustrative crossover probability. The control
crossover is a programming scenario, without a modeled causal effect on OS.
Crossover screening criteria are bundled. Commercial pemetrexed continuation,
specific brain metastasis and radiation timing paths, DMC actions, and global
unblinding by amendment date remain open.

### When new anticancer therapy precedes death

Trial expert review clarified the ordering of Table 11 on printed p91.
Evaluate whether progression or death occurred by the start of new anticancer
therapy. If neither occurred, censor primary PFS and sensitivity 1 at the last
adequate assessment before the new therapy. Sensitivity 2 counts the therapy
start as an event. A subsequent death remains an OS event and cannot reopen PFS.
The QC flag `death_after_new_tx` identifies this sequence. See [pfs.R](pfs.R)
for the separate working convention for same-day ties.

The reviewer bundle includes `ambiguity_review.md` and the machine-readable
[register](review.json). [Review calculations](review.R) compare both readings
against the same case. Same-day therapy and death, and the treatment of
non-evaluable scans, remain provisional. These two isolated inputs exercise
the derivation only. They add no patients to either cohort.

In `NEW_THEN_DEATH`, the patient stops study treatment on day 63, has a stable
scan on day 84, starts new therapy on day 105 and dies on day 140. The day-105
and day-140 cuts both give primary and sensitivity 1 censoring at 84 and a
sensitivity 2 event at 105. Only the later cut records the OS death at 140.

See [cases.R](cases.R) for interventions and [validate.R](validate.R) for
independent expected days, censoring and dosing checks. [reference.R](reference.R)
recomputes the three Table 11 day/event pairs for each participant at each cut
from the synthetic events. Agreement checks implementation consistency within
the chosen assumptions. Assumptions should
be reviewed against the applicable protocol version and supplemental SAP
before any use beyond synthetic programming development.
