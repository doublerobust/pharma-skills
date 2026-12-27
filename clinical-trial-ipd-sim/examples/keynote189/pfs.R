# MK-3475-189-12, pp 89-91, Table 11. First-course BICR assessments only.
# Times are elapsed days. Cutoff is inclusive. The caller supplies missed visits.
# Working conventions requiring supplemental SAP review:
# * An adequate scan resets gaps. NE counts as missed. No adequate follow-up
#   falls back to day zero. Missing baseline does not erase observed deaths.
# * Within a day PD wins. A scan on a therapy start day precedes dosing.
# * New therapy stops first-course imaging (pp 64,75). By default a later death
#   still counts under p91. The alternative censors at the pre-therapy scan.
#   It is a programming check, separate from the two protocol sensitivities.
k189_pfs <- function(scans, death, next_tx, cutoff, discontinuation = NA_real_,
                     post_tx_death = c("event","censor")) {
  post_tx_death <- match.arg(post_tx_death)
  valid_statuses <- c(
    "BASELINE", "CR", "PR", "SD", "PD", "NE", "MISSED", "MISSING_BASELINE"
  )
  adequate_post_statuses <- c("CR", "PR", "SD")
  gap_statuses <- c("MISSED", "NE")
  baseline_statuses <- c("BASELINE", "MISSING_BASELINE")

  # --- Input validation ------------------------------------------------------
  if (!is.data.frame(scans)) {
    stop("`scans` must be a data.frame with columns `day` and `status`.")
  }
  if (!all(c("day", "status") %in% names(scans))) {
    stop("`scans` must contain columns `day` and `status`.")
  }
  if (!is.numeric(scans$day)) {
    stop("`scans$day` must be numeric or integer.")
  }
  if (any(is.na(scans$day)) || any(!is.finite(scans$day))) {
    stop("`scans$day` must not contain NA, NaN, or infinite values.")
  }

  status_vec <- scans$status
  if (is.factor(status_vec)) {
    status_vec <- as.character(status_vec)
  }
  if (!is.character(status_vec)) {
    stop("`scans$status` must be character.")
  }
  if (any(is.na(status_vec))) {
    stop("`scans$status` must not contain NA values.")
  }
  bad_statuses <- setdiff(unique(status_vec), valid_statuses)
  if (length(bad_statuses) > 0L) {
    stop(
      "Invalid `scans$status` value(s): ",
      paste(bad_statuses, collapse = ", ")
    )
  }

  post_idx <- !(status_vec %in% baseline_statuses)
  if (any(scans$day[post_idx] < 0)) {
    stop("Post-baseline `scans$day` values must be >= 0.")
  }
  base_idx <- status_vec %in% baseline_statuses
  if (any(scans$day[base_idx] > 0)) {
    stop("`BASELINE` and `MISSING_BASELINE` records must have `day <= 0`.")
  }

  validate_optional_day <- function(x, arg_name) {
    if (length(x) != 1L) {
      stop(sprintf("`%s` must be a scalar (length 1) day or NA.", arg_name))
    }
    if (!(is.numeric(x) || is.logical(x))) {
      stop(sprintf("`%s` must be a finite numeric day >= 0 or NA.", arg_name))
    }
    if (is.na(x)) {
      if (is.nan(x)) {
        stop(sprintf("`%s` must not be NaN.", arg_name))
      }
      return(NA_real_)
    }
    if (!is.numeric(x) || !is.finite(x) || x < 0) {
      stop(sprintf("`%s` must be a finite numeric day >= 0 or NA.", arg_name))
    }
    as.numeric(x)
  }

  death_num <- validate_optional_day(death, "death")
  next_tx_num <- validate_optional_day(next_tx, "next_tx")
  discon_num <- validate_optional_day(discontinuation, "discontinuation")

  if (length(cutoff) != 1L || !is.numeric(cutoff) || is.na(cutoff) ||
      is.nan(cutoff) || cutoff < 0) {
    stop("`cutoff` must be a single numeric value >= 0 (Inf allowed).")
  }
  cutoff_num <- as.numeric(cutoff)

  # --- Apply inclusive data cutoff -------------------------------------------
  keep <- scans$day <= cutoff_num & (is.na(next_tx_num) | scans$day <= next_tx_num)
  obs_days <- as.numeric(scans$day[keep])
  obs_status <- status_vec[keep]
  obs_death <- if (!is.na(death_num) && death_num <= cutoff_num) death_num else NA_real_
  obs_next_tx <- if (!is.na(next_tx_num) && next_tx_num <= cutoff_num) next_tx_num else NA_real_
  obs_discon <- if (!is.na(discon_num) && discon_num <= cutoff_num) discon_num else NA_real_

  # --- Sort and collapse same-day scan ties by clinical precedence -----------
  # Precedence (smaller rank wins):
  #   1: PD
  #   2: CR, PR, SD
  #   3: BASELINE
  #   4: NE
  #   5: MISSED
  #   6: MISSING_BASELINE
  status_rank <- function(st) {
    ranks <- c(
      PD = 1L,
      CR = 2L,
      PR = 2L,
      SD = 2L,
      BASELINE = 3L,
      NE = 4L,
      MISSED = 5L,
      MISSING_BASELINE = 6L
    )
    unname(ranks[st])
  }

  if (length(obs_days) > 0L) {
    ord <- order(obs_days, status_rank(obs_status))
    obs_days <- obs_days[ord]
    obs_status <- obs_status[ord]
    first_of_day <- !duplicated(obs_days)
    obs_days <- obs_days[first_of_day]
    obs_status <- obs_status[first_of_day]
  }

  has_baseline <- any(obs_status == "BASELINE")
  has_missing_baseline <- !has_baseline && any(obs_status == "MISSING_BASELINE")

  # --- Helper: last adequate non-PD disease assessment on/before day `t` -----
  last_adequate_assessment <- function(limit_day) {
    adeq_days <- obs_days[obs_status %in% adequate_post_statuses & obs_days <= limit_day]
    if (length(adeq_days) > 0L) {
      return(list(day = max(adeq_days), kind = "last_assessment"))
    }
    if (has_baseline) {
      # Screening/baseline scan at day <= 0 maps to randomization day 0
      return(list(day = 0, kind = "baseline_only"))
    }
    if (has_missing_baseline) {
      return(list(day = 0, kind = "missing_baseline"))
    }
    list(day = 0, kind = "no_assessment")
  }

  # --- Identify first observed PD or death -----------------------------------
  pd_days <- obs_days[obs_status == "PD"]
  first_pd <- if (length(pd_days) > 0L) min(pd_days) else NA_real_

  if (is.na(first_pd) && is.na(obs_death)) {
    first_pd_or_death <- NA_real_
  } else {
    first_pd_or_death <- min(first_pd, obs_death, na.rm = TRUE)
  }

  # --- Evaluate Table 11 rules across the 3 analyses -------------------------
  # Does new anticancer treatment occur strictly before any PD or death?
  next_tx_before_event <- !is.na(obs_next_tx) &&
    (is.na(first_pd_or_death) || (post_tx_death == "censor" && obs_next_tx < first_pd_or_death))

  if (next_tx_before_event) {
    # Table 11, Row 2: No PD and no death prior to new anticancer treatment
    censor_info <- last_adequate_assessment(obs_next_tx)
    censor_reason <- switch(
      censor_info$kind,
      last_assessment = "censored_new_anticancer_tx",
      baseline_only = "censored_new_anticancer_tx_baseline_only",
      missing_baseline = "censored_new_anticancer_tx_missing_baseline",
      no_assessment = "censored_new_anticancer_tx_no_assessment"
    )

    out_day <- c(censor_info$day, censor_info$day, obs_next_tx)
    out_event <- c(0L, 0L, 1L)
    out_reason <- c(censor_reason, censor_reason, "new_anticancer_tx")
  } else if (!is.na(first_pd_or_death)) {
    # Table 11, Rows 3 & 4: documented PD or death
    event_day <- first_pd_or_death
    if (!is.na(first_pd) && !is.na(obs_death) && first_pd == obs_death) {
      event_label <- "pd_and_death"
    } else if (!is.na(first_pd) && first_pd == event_day) {
      event_label <- "pd"
    } else {
      event_label <- "death"
    }

    # Anchor at last adequate non-PD assessment on/before event_day (0 if none).
    # Note: because same-day scans collapse with PD > CR/PR/SD, an adequate scan
    # on event_day only occurs when event_label == "death" and a CR/PR/SD scan
    # happened on the exact day of death (establishing 0 missed prior scans).
    anchor_info <- last_adequate_assessment(event_day)
    anchor_day <- anchor_info$day

    # Count consecutive missed or non-evaluable scheduled assessments strictly
    # between anchor_day and event_day.
    n_missed <- sum(
      obs_days > anchor_day &
        obs_days < event_day &
        obs_status %in% gap_statuses
    )

    if (n_missed >= 2L) {
      # Row 4: PD or death after >= 2 missed disease assessments
      s1_day <- anchor_day
      s1_event <- 0L
      s1_reason <- paste0("censored_missed_assessments_before_", event_label)
    } else {
      # Row 3: PD or death after <= 1 missed disease assessment
      s1_day <- event_day
      s1_event <- 1L
      s1_reason <- event_label
    }

    out_day <- c(event_day, s1_day, event_day)
    out_event <- c(1L, s1_event, 1L)
    out_reason <- c(event_label, s1_reason, event_label)
  } else {
    # Table 11, Row 1: No PD, no death, no new anticancer treatment by cutoff
    censor_info <- last_adequate_assessment(cutoff_num)
    censor_reason <- switch(
      censor_info$kind,
      last_assessment = "censored_last_assessment",
      baseline_only = "censored_baseline_only",
      missing_baseline = "censored_missing_baseline",
      no_assessment = "censored_no_assessment"
    )
    # Sensitivity 2 Row 1: censored at last disease assessment if still on study
    # therapy; progressed at treatment discontinuation otherwise (Table 11, p. 91).
    if (!is.na(obs_discon)) {
      s2_day <- obs_discon
      s2_event <- 1L
      s2_reason <- "treatment_discontinuation"
    } else {
      s2_day <- censor_info$day
      s2_event <- 0L
      s2_reason <- censor_reason
    }

    out_day <- c(censor_info$day, censor_info$day, s2_day)
    out_event <- c(0L, 0L, s2_event)
    out_reason <- c(censor_reason, censor_reason, s2_reason)
  }

  # Preserve integer storage when all output days are exact whole numbers
  if (all(abs(out_day - round(out_day)) < 1e-9) &&
      all(abs(out_day) <= .Machine$integer.max)) {
    out_day <- as.integer(round(out_day))
  }

  data.frame(
    analysis = c("primary", "sensitivity1", "sensitivity2"),
    day = out_day,
    event = as.integer(out_event),
    reason = as.character(out_reason),
    stringsAsFactors = FALSE
  )
}
