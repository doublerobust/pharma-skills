# Standard report contract for equally allocated PH trials with fixed triggers.
# accept_timing: the user's rationale for accepting a timing conflict. Without
# it a conflict stops the run. Power below target warns but does not stop.
write_survival_design <- function(out_dir, setting, endpoint, events, gamma, R, lambdaC, hr,
                                  eta, alpha = .025, power = .90, sfu = sfLDOF,
                                  futility = NULL, min_followup = 0, min_gap = 0,
                                  final_followup = 0, n_sim = 10000, sfupar = NULL,
                                  accept_timing = NULL) {
  stopifnot(endpoint %in% c("OS", "PFS", "DFS"), length(events) >= 2,
            all(is.finite(events)), all(events > 0), all(events == floor(events)),
            length(lambdaC) == 1, hr > 0, hr < 1, alpha > 0, alpha < .5,
            power > .5, power < 1, final_followup >= 0,
            is.null(futility) || .finite_scalar(futility),
            is.null(accept_timing) || (is.character(accept_timing) && length(accept_timing) == 1 &&
                                         !is.na(accept_timing) && nzchar(trimws(accept_timing))))
  notes <- character(0)
  k <- length(events)
  n <- sum(gamma * R)
  if (abs(n - round(n)) > 1e-8) gsd_stop("Accrual must yield a whole number of participants.")
  n <- round(n)
  times <- withCallingHandlers(
    vapply(events, find_event_time, numeric(1), lambdaC = lambdaC, hr = hr,
           eta = eta, gamma = gamma, R = R),
    warning = function(w) {
      notes <<- c(notes, conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  tc <- check_timing(times, sum(R), min_followup, min_gap)
  final_short <- times[k] - sum(R) < final_followup - 1e-9
  gaps <- diff(times)
  conflicts <- c(
    if (tc$ia_during_enrollment) sprintf("an interim falls before enrollment ends (month %.1f)", sum(R)),
    if (!tc$min_followup_met) sprintf("follow-up at the first look is %.1f months after enrollment, minimum %g",
                                      times[1] - sum(R), min_followup),
    if (any(gaps < min_gap - 1e-9)) sprintf("smallest gap between looks is %.1f months, minimum %g", min(gaps), min_gap),
    if (any(gaps < 6)) sprintf("data cuts less than 6 months apart would overlap (smallest gap %.1f months)", min(gaps)),
    if (final_short) sprintf("final follow-up is %.1f months after enrollment, minimum %g",
                             times[k] - sum(R), final_followup))
  if (length(conflicts)) {
    detail <- paste0(paste(conflicts, collapse = "; "), ". Projected months: ",
                     paste(round(times, 1), collapse = ", "))
    if (is.null(accept_timing))
      gsd_stop("Review timing before delivery: ", detail, ". Present the options in post_design.md, then ",
               "adjust the design or set accept_timing to the user's rationale.")
    if (final_short) {
      tc$all_constraints_met <- FALSE
      tc$violations_flagged <- TRUE
    }
    tc$user_accepted <- TRUE
    tc$user_rationale <- accept_timing
    notes <- c(notes, paste0("Timing conflict accepted by the user: ", detail, ". Rationale: ", accept_timing))
  }
  b <- gs_bounds(events, alpha, hr, sfu = sfu, sfupar = sfupar, test.type = if (is.null(futility)) 1 else 4,
                 beta = 1 - power, sflpar = futility)
  if (b$power < power - 1e-9)
    notes <- c(notes, sprintf(paste0("Calculated power %.2f%% is below the %.2f%% target. ",
      "Consider more events, a different futility rule, or a revised target."),
      100 * b$power, 100 * power))
  spec <- list(events = events, times = times, lambdaC = lambdaC, hr = hr, eta = eta,
               gamma = gamma, R = R, alpha = alpha, z_upper = b$z, power = b$power)
  if (!is.null(futility)) spec$z_lower <- b$z_lower
  spending <- b$design$upper$name
  if (!is.null(sfupar))
    spending <- paste0(spending, " (sfupar = ", paste(sfupar, collapse = ", "), ")")
  # The gate compares this with the script on disk to catch later edits.
  script <- file.path(out_dir, "gsd_design.R")
  script_md5 <- if (file.exists(script)) unname(tools::md5sum(script)) else NULL
  for (note in notes) message("WARN  ", note)
  results <- c(list(report_format = "survival-v1", disease_setting = setting, endpoints = endpoint,
                    total_N = n, power_target = power, alpha = alpha, n_sim = n_sim,
                    min_followup = min_followup, final_followup = final_followup, min_gap = min_gap,
                    feasible_range = NULL, enroll_duration = sum(R), timing_checks = tc,
                    ia_time = times[1], fa_time = times[k], events_ia = events[1], events_fa = events[k],
                    spending = spending, futility = futility, spec = spec,
                    design_warnings = as.list(notes), design_script_md5 = script_md5),
               report_fields(tolower(endpoint), b, alpha))
  write_results(results, out_dir)
}
