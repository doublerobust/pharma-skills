# Opportunity view for the oncology pilot

The data custodian builds these inputs locally from the study's actual source versions. This is an explicit interface for harmonized longitudinal data. There is no automatic raw EDC, imaging, SDTM or ADaM parser.

## One file per cumulative source view

CSV, in this exact order. Fictional example with one available subject.

```csv
id,split,entry,day,node,status,value
X001,train,12,0,renal,observed,90
X001,train,12,21,renal,observed,43
X001,train,12,42,renal,observed,60
X001,train,12,42,scan,observed,0
X001,train,12,42,pair,observed,1
X001,train,12,42,pd,observed,0
X001,train,12,63,stop,observed,1
X001,train,12,84,scan,unknown,
X001,train,12,105,therapy,observed,0
X001,train,12,126,therapy,observed,1
X001,train,12,139,vital,observed,0
```

- `id` is a nonidentifying stable linked token. Use letters, digits, underscores, periods and hyphens. Never reuse a key across different people or change it across cuts. Resolve any cross-trial overlap before splitting.
- `split` is assigned once per person, before exploration. Historical files allow `train` and `validate`. Target files also allow `holdout`. Reserve patients prospectively using a reproducible assignment independent of outcome. Keep unmasked source fields and the linkage table outside this view.
- `entry` is elapsed whole calendar days from study opening to randomization. `day` is elapsed whole days from randomization, which is day zero. Both are nonnegative. Each (id, node, day) is unique. Reconcile repeats, unscheduled assessments and ties with the statistician before mapping. Aggregate only to the grain the study model actually uses.
- `status` is `observed`, `unknown` or `ineligible`. Only observed rows have a number. Include all eligible negative opportunities. Keep unknown or pending values blank. Never code missing data as absence of an event. Use explicit ineligibility when collection ended. Do not submit imposed synthetic cases as training data.
- Do not include treatment codes, regimen-specific identifiers, crossover markers, free text or any other columns. Confirm that even the timing and allowed observations are permitted in the masked workspace. Masked fit results are pooled. The program cannot detect an arm proxy encoded in an allowed field.

| Node | One record for | Observed value |
|---|---|---|
| `renal` | Day-zero reference and each comparable pre-dose renal measurement opportunity during modeled chemotherapy follow-up | Creatinine clearance in mL/min. Supply the day-zero reference for anyone with post-baseline results. Preserve values below 45. |
| `scan` | Every scheduled first-course tumor assessment still required after applying study-specific stop rules | 1 for confirmed missed, 0 for acquired. A pending central read is not a missed acquisition. For a discrepancy between acquisition and the example's available-read assumption, revise the observation model before operational use. |
| `stop` | First permanent non-progression intolerance stop, at most once | 1. Exclude holds, progression stops and never treated. Complete ascertainment is required for analyzing the effect of stopping. |
| `therapy` | Each applicable non-imaging cycle opportunity strictly after that AE stop, until first new therapy or a competing stop | 1 for first new therapy at that opportunity, 0 for still at risk without initiation. Use an aligned opportunity grid. Resolve off-grid and tied events explicitly before fitting. |
| `pair` | Verified matched site and central assessment on the same acquisition and definition | 1 for discordant, 0 for concordant. Exclude unresolved pairs. One valid discordance challenges the example's deterministic equality. No automatic change. |
| `pd` | Adequate disease assessments through the first positive assessment | 0 for no progression and 1 for first observed progression. Do not supply derived PFS or censor flags. |
| `vital` | Known alive contacts, follow-up end or first death | 0 for alive and 1 for death. Include actual follow-up evidence. Do not infer survival to cutoff from a missing death. |

For the mechanism diagnostic all participants must be progression-free at origin. Omit subsequent progression reads, resolve any same-day death and assessment ambiguity and use exact time conventions suitable for the model. The input check rejects contradictions rather than deciding the ordering. The paired assessment audit and the mechanism diagnostic are optional. Only supply a process if coverage and the intended risk set are defensible.

## Actual locks and reconstructed cuts

Use CSV basenames relative to the plan. IDs and version labels are nonidentifying tokens beginning with a letter. Set the working cutoff on a common calendar. Preserve the exact files used at each origin.

For `purpose` choose `replay` to enforce historical availability or `transport` for a mature historical study with no claim about timing. Two clocks matter. Each `history_day` caps the historical records in days since **historical study opening**. Each `history_available` gives the earliest day on the **target study calendar** that the role could have used that release. Use zero for an already available release. A replay rejects a release after its target origin. Document the actual date mapping locally. The software cannot verify the declaration. `history_mode` controls source truncation in the same way that `mode` controls target truncation.

- **snapshot** uses the role's actual accessible record versions. The input may contain no events after its clinical cutoff. Use the intended lock and the correct source releases. Keep acquisition, entry, review and correction clocks distinct in the source crosswalk.
- **reconstructed** applies `entry + day <= cut day` to event rows. Use several cut IDs with the same cumulative file. The input must already represent atomic occurrences. Do not include a future grade, resolution or final read as a value backdated to its onset. Reconstruct only states supported by dated history. A final locked file cannot recover overwritten values or actual data availability.
- **compare** two development snapshots, including an earlier lock and its reconstruction at the same day. Changes in an earlier record can reflect reclassification, availability, remapping or a corrected value. Results do not identify which occurred. Reconcile subject scope and date shifts before use.

Before running, record source versions, schedules, approval scope, common definitions, missingness conventions, excluded subjects and role access in the private study workspace. Check both studies for differences in regimen, eligibility and observation cadence. A declaration of comparability does not adjust case mix. If borrowing is inappropriate, omit the historical release or use zero weight. Restrict to clinically supported strata before export.
