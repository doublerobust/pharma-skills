# Downstream programming exercises see only observable events through a cut.
# Day zero is randomization. Calendar day zero is the start of synthetic recruitment.
day_of <- function(v, id, value = NULL) {
  keep <- v$rule == id
  if (!is.null(value)) keep <- keep & v$value == value
  as.integer(v$day[keep][1])
}

k189_analysis <- function(v, cutoff) {
  take <- v$rule %in% c("scan0","bicr")
  scans <- data.frame(day = as.integer(v$day[take]), status = v$value[take])
  death <- day_of(v,"outcome","DEATH")
  lost <- day_of(v,"outcome","LOST")
  stop_day <- day_of(v,"off","AE")
  next_day <- day_of(v,"new_tx","TRUE")
  # Printed p91: apply the new-therapy row only in the absence of PD/death.
  # The exercise stops imaging at new therapy, but retains all-cause deaths.
  after_new <- !is.na(next_day) && !is.na(death) && death > next_day
  pfs <- k189_pfs(scans, death, next_day, cutoff, stop_day)
  alternate <- if (after_new) k189_pfs(scans, death, next_day, cutoff, stop_day, "censor") else pfs
  # Confirmed response. This model generates PR, SD, PD and missed scans only.
  pr <- scans$day[scans$status == "PR"]
  confirmed <- length(pr) >= 2 && any(diff(pr) >= 28)
  pd <- day_of(v,"bicr","PD")
  last_scan <- max(scans$day[!scans$status %in% c("MISSED","NE")])
  dor_event <- !is.na(pd) || !is.na(death)
  dor_end <- if (dor_event) min(pd,death,na.rm=TRUE) else last_scan
  stopifnot(identical(as.character(pfs$analysis),c("primary","sensitivity1","sensitivity2")))
  data.frame(subject = v$subject[1], cutoff = cutoff, randomized_arm = v$value[v$rule=="arm"],
    itt = 1L, asat = as.integer(any(v$rule=="study_drug")),
    pfs_day = pfs$day[1], pfs_event = pfs$event[1], pfs_reason = pfs$reason[1],
    death_after_new_tx = after_new, alternative_day = alternate$day[1],
    alternative_event = alternate$event[1],
    s1_day = pfs$day[2], s1_event = pfs$event[2], s1_reason = pfs$reason[2],
    s2_day = pfs$day[3], s2_event = pfs$event[3], s2_reason = pfs$reason[3],
    os_day = min(cutoff,death,lost,na.rm=TRUE), os_event = as.integer(!is.na(death)),
    response = as.integer(confirmed), first_response = if (confirmed) pr[1] else NA,
    dor_days = if (confirmed) dor_end-pr[1] else NA,
    dor_event = if (confirmed) as.integer(dor_event) else NA)
}

k189_cut <- function(events, calendar) {
  x <- events
  x$day <- as.integer(x$day)
  entries <- x[x$rule == "entry",]
  start <- as.integer(entries$value[match(x$subject, entries$subject)])
  x$calendar_day <- start + x$day
  x <- x[x$calendar_day <= calendar,]
  stopifnot(nrow(x)>0)
  # Scenario entry day is set to zero by construction.
  by_id <- split(x,x$subject)
  answers <- do.call(rbind,lapply(by_id,function(v) {
    ans <- k189_analysis(v, calendar - as.integer(v$value[v$rule == "entry"]))
    stopifnot(all(ans[c("pfs_day","s1_day","s2_day","os_day")] <= ans$cutoff))
    ans
  }))
  list(events = x, answers = answers)
}

write_k189 <- function(events, folder, study) {
  test <- basename(folder) == "scenarios"
  dirs <- if (test) c(84,840) else c(180,365,840)
  for (d in dirs) {
    z <- k189_cut(events,d)
    check_table11(z$events,z$answers)
    x <- z$events
    cut <- file.path(folder, paste0("calendar_",d))
    check(dir.create(cut), "Cannot create cut")
    baseline <- c("entry","age","sex","ecog","tps","smoke","platinum","bsa","renal","arm")
    tabs <- list(baseline = baseline, dosing = c("study_drug","pemetrexed","platinum_mg","crossover","cross_dose"),
      scans = c("scan0","bicr","site","cross_scan"),
      safety = c("crcl","chemo","ae","baseline_anc","nadir_anc","neutropenia","reduction"),
      followup = c("off","new_tx","outcome"))
    for (nm in names(tabs)) {
      rows <- x[x$rule %in% tabs[[nm]],]
      if (nm == "followup") rows <- rows[rows$rule != "new_tx" | rows$value == "TRUE",]
      save_table(rows,file.path(cut,paste0(nm,".csv")))
    }
    save_table(z$answers,file.path(folder,paste0("qc_calendar_",d,".csv")))
    if (test && d == 840) verify_cases(z$answers)
  }
}
