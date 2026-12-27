# Independent boundary tests for KEYNOTE-189 first-course PFS derivation
# (`examples/keynote189/pfs.R`) per Protocol MK-3475-189-12 Table 11 (printed p. 91).

locate_pfs_source <- function() {
  candidates <- c(
    file.path("examples", "keynote189", "pfs.R"),
    file.path("..", "examples", "keynote189", "pfs.R"),
    file.path("clinical-trial-ipd-sim", "examples", "keynote189", "pfs.R"),
    file.path("ipd-stage1", "clinical-trial-ipd-sim", "examples", "keynote189", "pfs.R")
  )
  cmd_args <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", cmd_args, value = TRUE)
  if (length(file_arg) == 1L) {
    script_dir <- dirname(normalizePath(sub("^--file=", "", file_arg), mustWork = FALSE))
    candidates <- c(
      file.path(script_dir, "..", "examples", "keynote189", "pfs.R"),
      candidates
    )
  }
  for (path in candidates) {
    if (file.exists(path)) {
      return(normalizePath(path, mustWork = TRUE))
    }
  }
  stop("Could not locate examples/keynote189/pfs.R")
}

source(locate_pfs_source())

n_passed <- 0L

mk_scans <- function(days, statuses) {
  data.frame(
    day = as.integer(days),
    status = as.character(statuses),
    stringsAsFactors = FALSE
  )
}

assert_pfs <- function(res, exp_day, exp_event, exp_reason = NULL, label = "") {
  stopifnot(
    is.data.frame(res),
    identical(names(res), c("analysis", "day", "event", "reason")),
    identical(res$analysis, c("primary", "sensitivity1", "sensitivity2")),
    is.integer(res$event),
    all(res$event %in% c(0L, 1L)),
    is.character(res$reason),
    all(!is.na(res$reason) & nzchar(res$reason))
  )
  if (!identical(as.numeric(res$day), as.numeric(exp_day))) {
    stop(sprintf(
      "[%s] day mismatch: got (%s), expected (%s)",
      label,
      paste(res$day, collapse = ", "),
      paste(exp_day, collapse = ", ")
    ))
  }
  if (!identical(res$event, as.integer(exp_event))) {
    stop(sprintf(
      "[%s] event mismatch: got (%s), expected (%s)",
      label,
      paste(res$event, collapse = ", "),
      paste(exp_event, collapse = ", ")
    ))
  }
  if (!is.null(exp_reason) && !identical(res$reason, exp_reason)) {
    stop(sprintf(
      "[%s] reason mismatch: got (%s), expected (%s)",
      label,
      paste(res$reason, collapse = ", "),
      paste(exp_reason, collapse = ", ")
    ))
  }
  n_passed <<- n_passed + 1L
}

assert_error <- function(expr, label = "") {
  errored <- tryCatch({
    force(expr)
    FALSE
  }, error = function(e) TRUE)
  if (!errored) {
    stop(sprintf("[%s] expected an error but succeeded", label))
  }
  n_passed <<- n_passed + 1L
}

# 1. Return types & 4-argument backwards compatibility
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "PR", "CR")),
  death = NA,
  next_tx = NA,
  cutoff = 120
)
stopifnot(is.integer(res$day))
assert_pfs(
  res,
  exp_day = c(84, 84, 84),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_last_assessment", 3L),
  label = "Row1_on_tx_CR_PR_censored_at_last_scan_not_cutoff"
)

# 2. Row 1: Trailing NE and MISSED do not advance last adequate assessment
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147), c("BASELINE", "SD", "NE", "MISSED")),
  death = NA,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(42, 42, 42),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_last_assessment", 3L),
  label = "Row1_trailing_NE_and_MISSED"
)

# 3. Row 1: Baseline only, MISSING_BASELINE, and empty scans
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "NE", "MISSED")),
  death = NA,
  next_tx = NA,
  cutoff = 100
)
assert_pfs(
  res,
  exp_day = c(0, 0, 0),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_baseline_only", 3L),
  label = "Row1_baseline_only_with_NE_MISSED"
)

res <- k189_pfs(
  scans = mk_scans(c(0, 42), c("MISSING_BASELINE", "NE")),
  death = NA,
  next_tx = NA,
  cutoff = 100
)
assert_pfs(
  res,
  exp_day = c(0, 0, 0),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_missing_baseline", 3L),
  label = "Row1_missing_baseline_no_event"
)

res <- k189_pfs(
  scans = mk_scans(integer(0), character(0)),
  death = NA,
  next_tx = NA,
  cutoff = 100
)
assert_pfs(
  res,
  exp_day = c(0, 0, 0),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_no_assessment", 3L),
  label = "Row1_empty_scans"
)

# 4. Row 1 with treatment discontinuation (Sensitivity 2 event vs Primary/S1 censor)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "SD")),
  death = NA,
  next_tx = NA,
  cutoff = 120,
  discontinuation = 95
)
assert_pfs(
  res,
  exp_day = c(84, 84, 95),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_last_assessment", "censored_last_assessment", "treatment_discontinuation"),
  label = "Row1_discontinued_before_cutoff"
)

# Discontinuation on exact cutoff (inclusive) vs after cutoff (still on tx)
res_inc <- k189_pfs(
  scans = mk_scans(c(0, 42), c("BASELINE", "SD")),
  death = NA,
  next_tx = NA,
  cutoff = 95,
  discontinuation = 95
)
assert_pfs(
  res_inc,
  exp_day = c(42, 42, 95),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_last_assessment", "censored_last_assessment", "treatment_discontinuation"),
  label = "Row1_discontinuation_at_exact_cutoff"
)

res_exc <- k189_pfs(
  scans = mk_scans(c(0, 42), c("BASELINE", "SD")),
  death = NA,
  next_tx = NA,
  cutoff = 94,
  discontinuation = 95
)
assert_pfs(
  res_exc,
  exp_day = c(42, 42, 42),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_last_assessment", 3L),
  label = "Row1_discontinuation_after_cutoff_still_on_tx"
)

res_d0 <- k189_pfs(
  scans = mk_scans(0, "BASELINE"),
  death = NA,
  next_tx = NA,
  cutoff = 30,
  discontinuation = 0
)
assert_pfs(
  res_d0,
  exp_day = c(0, 0, 0),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_baseline_only", "censored_baseline_only", "treatment_discontinuation"),
  label = "Row1_discontinuation_day0"
)

# 5. Row 2: New anticancer therapy before PD/death (with & without discontinuation)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "SD")),
  death = NA,
  next_tx = 60,
  cutoff = 120
)
assert_pfs(
  res,
  exp_day = c(42, 42, 60),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_new_anticancer_tx", "censored_new_anticancer_tx", "new_anticancer_tx"),
  label = "Row2_next_tx_ignores_post_next_tx_SD"
)

# New therapy takes priority over earlier discontinuation in Sensitivity 2
res <- k189_pfs(
  scans = mk_scans(c(0, 42), c("BASELINE", "SD")),
  death = NA,
  next_tx = 75,
  cutoff = 120,
  discontinuation = 50
)
assert_pfs(
  res,
  exp_day = c(42, 42, 75),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_new_anticancer_tx", "censored_new_anticancer_tx", "new_anticancer_tx"),
  label = "Row2_next_tx_priority_over_earlier_discontinuation"
)

# Cutoff between discontinuation and next_tx: S2 uses discontinuation until next_tx observed
res_mid <- k189_pfs(
  scans = mk_scans(c(0, 42), c("BASELINE", "SD")),
  death = NA,
  next_tx = 75,
  cutoff = 60,
  discontinuation = 50
)
assert_pfs(
  res_mid,
  exp_day = c(42, 42, 50),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_last_assessment", "censored_last_assessment", "treatment_discontinuation"),
  label = "Row1_cutoff_between_discontinuation_and_next_tx"
)

# NEW_THEN_DEATH: the therapy date fixes all three analyses. A later death
# must leave them unchanged even on the cut where that death first appears.
for (cut in c(105, 139, 140, 250)) {
  assert_pfs(
    k189_pfs(mk_scans(c(0,42,84),c("BASELINE","SD","SD")),140,105,cut,63),
    exp_day = c(84,84,105), exp_event = c(0L,0L,1L),
    exp_reason = c("censored_new_anticancer_tx","censored_new_anticancer_tx","new_anticancer_tx"),
    label = paste0("death_after_new_therapy_cut_",cut)
  )
}
# Both a post-therapy scan showing PD and a post-therapy death are excluded.
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147), c("BASELINE", "SD", "PD", "MISSED")),
  death = 200,
  next_tx = 60,
  cutoff = 250,
  discontinuation = 50
)
assert_pfs(
  res,
  exp_day = c(42, 42, 60),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_new_anticancer_tx", "censored_new_anticancer_tx", "new_anticancer_tx"),
  label = "Row2_next_tx_before_PD_and_death"
)

# Same-day adequate scan with next_tx (scan_day == next_tx included in censoring window)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "PR")),
  death = NA,
  next_tx = 84,
  cutoff = 120
)
assert_pfs(
  res,
  exp_day = c(84, 84, 84),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c("censored_new_anticancer_tx", "censored_new_anticancer_tx", "new_anticancer_tx"),
  label = "Row2_tie_PR_same_day_as_next_tx"
)

# Missing baseline + next_tx before any adequate scan
res <- k189_pfs(
  scans = mk_scans(c(0, 42), c("MISSING_BASELINE", "NE")),
  death = NA,
  next_tx = 60,
  cutoff = 120
)
assert_pfs(
  res,
  exp_day = c(0, 0, 60),
  exp_event = c(0L, 0L, 1L),
  exp_reason = c(
    "censored_new_anticancer_tx_missing_baseline",
    "censored_new_anticancer_tx_missing_baseline",
    "new_anticancer_tx"
  ),
  label = "Row2_missing_baseline_before_next_tx"
)

# 6. Row 3: PD or death after <= 1 missed assessment
# 0 missed before PD; earlier discontinuation does NOT override documented PD in S2
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "PD")),
  death = 150,
  next_tx = 100,
  cutoff = 200,
  discontinuation = 50
)
assert_pfs(
  res,
  exp_day = c(84, 84, 84),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Row3_PD_0_missed_overrides_earlier_discon_and_later_next_tx_death"
)

# 1 MISSED before PD
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147), c("BASELINE", "SD", "MISSED", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(147, 147, 147),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Row3_PD_after_1_MISSED"
)

# 1 NE before PD
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147), c("BASELINE", "PR", "NE", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(147, 147, 147),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Row3_PD_after_1_NE"
)

# 1 MISSED before death; extra MISSED rows after death must not be counted
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210), c("BASELINE", "SD", "MISSED", "MISSED", "MISSED")),
  death = 110,
  next_tx = NA,
  cutoff = 250,
  discontinuation = 60
)
assert_pfs(
  res,
  exp_day = c(110, 110, 110),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("death", 3L),
  label = "Row3_death_after_1_MISSED_ignoring_post_death_MISSED"
)

# Non-consecutive missed scans separated by SD (not >= 2 consecutive)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210), c("BASELINE", "MISSED", "SD", "MISSED", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 250
)
assert_pfs(
  res,
  exp_day = c(210, 210, 210),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Row3_nonconsecutive_missed_reset_by_SD"
)

# Earlier >= 2 missed gap resolved by later SD before PD
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210, 273), c("BASELINE", "SD", "MISSED", "MISSED", "SD", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 300
)
assert_pfs(
  res,
  exp_day = c(273, 273, 273),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Row3_earlier_2_missed_resolved_by_SD"
)

# First RECIST 1.1 PD wins even if later scan shows SD or confirmatory PD (irRECIST)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 112, 147), c("BASELINE", "SD", "PD", "SD", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(84, 84, 84),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Row3_first_PD_wins_over_subsequent_SD_and_PD"
)

# 7. Row 4: PD or death after >= 2 missed/NE assessments
# 2 MISSED after SD before PD
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210), c("BASELINE", "SD", "MISSED", "MISSED", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 250
)
assert_pfs(
  res,
  exp_day = c(210, 42, 210),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("pd", "censored_missed_assessments_before_pd", "pd"),
  label = "Row4_PD_after_2_MISSED"
)

# 2 MISSED from BASELINE before death -> S1 censors at day 0
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "MISSED", "MISSED")),
  death = 120,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(120, 0, 120),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("death", "censored_missed_assessments_before_death", "death"),
  label = "Row4_death_after_2_MISSED_from_baseline"
)

# Mixed NE + MISSED before PD -> counts as 2 inadequate assessments
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210), c("BASELINE", "PR", "NE", "MISSED", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 250
)
assert_pfs(
  res,
  exp_day = c(210, 42, 210),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("pd", "censored_missed_assessments_before_pd", "pd"),
  label = "Row4_PD_after_NE_plus_MISSED"
)

# 2 NE before death -> counts as 2 inadequate assessments
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147), c("BASELINE", "CR", "NE", "NE")),
  death = 180,
  next_tx = NA,
  cutoff = 250
)
assert_pfs(
  res,
  exp_day = c(180, 42, 180),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("death", "censored_missed_assessments_before_death", "death"),
  label = "Row4_death_after_2_NE"
)

# MISSING_BASELINE + 1 post-baseline MISSED + death (<= 1 post-baseline missed)
res <- k189_pfs(
  scans = mk_scans(c(0, 42), c("MISSING_BASELINE", "MISSED")),
  death = 60,
  next_tx = NA,
  cutoff = 100
)
assert_pfs(
  res,
  exp_day = c(60, 60, 60),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("death", 3L),
  label = "Row3_missing_baseline_1_post_missed_death"
)

# MISSING_BASELINE + 2 post-baseline MISSED + death (>= 2 post-baseline missed)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("MISSING_BASELINE", "MISSED", "MISSED")),
  death = 120,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(120, 0, 120),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("death", "censored_missed_assessments_before_death", "death"),
  label = "Row4_missing_baseline_2_post_missed_death"
)

# 8. Cutoff inclusivity / exclusivity boundaries
res_at <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "PD")),
  death = 90,
  next_tx = 85,
  cutoff = 84
)
assert_pfs(
  res_at,
  exp_day = c(84, 84, 84),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Cutoff_inclusive_PD_on_cutoff"
)

res_before <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "PD")),
  death = 90,
  next_tx = 85,
  cutoff = 83
)
assert_pfs(
  res_before,
  exp_day = c(42, 42, 42),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_last_assessment", 3L),
  label = "Cutoff_excludes_PD_on_cutoff_plus_1"
)

res_c0_alive <- k189_pfs(
  scans = mk_scans(c(0, 42), c("BASELINE", "PD")),
  death = 10,
  next_tx = 5,
  cutoff = 0
)
assert_pfs(
  res_c0_alive,
  exp_day = c(0, 0, 0),
  exp_event = c(0L, 0L, 0L),
  exp_reason = rep("censored_baseline_only", 3L),
  label = "Cutoff_0_baseline_only"
)

res_c0_death <- k189_pfs(
  scans = mk_scans(0, "BASELINE"),
  death = 0,
  next_tx = 0,
  cutoff = 0
)
assert_pfs(
  res_c0_death,
  exp_day = c(0, 0, 0),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("death", 3L),
  label = "Cutoff_0_death_tie_with_next_tx"
)

# 9. Tie-breaking & edge cases
# PD and death on the same day (<= 1 missed vs >= 2 missed)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84), c("BASELINE", "SD", "PD")),
  death = 84,
  next_tx = NA,
  cutoff = 100
)
assert_pfs(
  res,
  exp_day = c(84, 84, 84),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd_and_death", 3L),
  label = "Tie_PD_and_death_same_day"
)

res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210), c("BASELINE", "SD", "MISSED", "MISSED", "PD")),
  death = 210,
  next_tx = NA,
  cutoff = 250
)
assert_pfs(
  res,
  exp_day = c(210, 42, 210),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("pd_and_death", "censored_missed_assessments_before_pd_and_death", "pd_and_death"),
  label = "Tie_PD_and_death_same_day_after_2_missed"
)

# PD on same day as next_tx: PD takes precedence (including with >= 2 missed)
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 210), c("BASELINE", "SD", "MISSED", "MISSED", "PD")),
  death = NA,
  next_tx = 210,
  cutoff = 250
)
assert_pfs(
  res,
  exp_day = c(210, 42, 210),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("pd", "censored_missed_assessments_before_pd", "pd"),
  label = "Tie_PD_same_day_as_next_tx_after_2_missed"
)

# Death on same day as next_tx: death takes precedence
res <- k189_pfs(
  scans = mk_scans(c(0, 42), c("BASELINE", "SD")),
  death = 60,
  next_tx = 60,
  cutoff = 100
)
assert_pfs(
  res,
  exp_day = c(60, 60, 60),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("death", 3L),
  label = "Tie_death_same_day_as_next_tx"
)

# 2nd MISSED on exact day of death is NOT strictly prior to death -> only 1 missed
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147), c("BASELINE", "SD", "MISSED", "MISSED")),
  death = 147,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(147, 147, 147),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("death", 3L),
  label = "Tie_2nd_MISSED_on_exact_day_of_death"
)

# Adequate SD on exact day of death resets prior 2 MISSED scans -> 0 missed
res <- k189_pfs(
  scans = mk_scans(c(0, 42, 84, 147, 160), c("BASELINE", "SD", "MISSED", "MISSED", "SD")),
  death = 160,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res,
  exp_day = c(160, 160, 160),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("death", 3L),
  label = "Tie_SD_on_exact_day_of_death_resets_gap"
)

# Same-day duplicate scan rows + unsorted input order
res_unsorted <- k189_pfs(
  scans = mk_scans(
    c(147, 42, 84, 0, 84, 147, 42),
    c("SD", "MISSED", "NE", "BASELINE", "MISSED", "PD", "SD")
  ),
  death = NA,
  next_tx = NA,
  cutoff = 200
)
# Day 42 resolves MISSED+SD -> SD; Day 84 resolves NE+MISSED -> NE (1 gap); Day 147 resolves SD+PD -> PD
assert_pfs(
  res_unsorted,
  exp_day = c(147, 147, 147),
  exp_event = c(1L, 1L, 1L),
  exp_reason = rep("pd", 3L),
  label = "Tie_duplicate_same_day_scans_and_unsorted_rows"
)

# Screening BASELINE at day -14 clamps baseline censoring time to day 0
res_neg_base <- k189_pfs(
  scans = mk_scans(c(-14, 42, 84, 147), c("BASELINE", "MISSED", "MISSED", "PD")),
  death = NA,
  next_tx = NA,
  cutoff = 200
)
assert_pfs(
  res_neg_base,
  exp_day = c(147, 0, 147),
  exp_event = c(1L, 0L, 1L),
  exp_reason = c("pd", "censored_missed_assessments_before_pd", "pd"),
  label = "Negative_screening_baseline_clamps_to_day0"
)

# 10. Input validation checks
assert_error(k189_pfs(list(day = 0, status = "BASELINE"), NA, NA, 100), "val_non_df")
assert_error(k189_pfs(mk_scans(0, "UNKNOWN"), NA, NA, 100), "val_bad_status")
assert_error(k189_pfs(mk_scans(c(0, -1), c("BASELINE", "SD")), NA, NA, 100), "val_neg_post_day")
assert_error(k189_pfs(mk_scans(5, "BASELINE"), NA, NA, 100), "val_pos_baseline_day")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), -5, NA, 100), "val_neg_death")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), NA, -1, 100), "val_neg_next_tx")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), NA, NA, -1), "val_neg_cutoff")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), NA, NA, 100, discontinuation = -1), "val_neg_discon")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), NaN, NA, 100), "val_nan_death")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), NA_character_, NA, 100), "val_na_char_death")
assert_error(k189_pfs(mk_scans(0, "BASELINE"), c(10, 20), NA, 100), "val_vec_death")

cat(sprintf("ALL KEYNOTE-189 PFS TESTS PASSED (%d assertions).\n", n_passed))
