# Example programming inputs, deliberately independent of any eCRF or SDTM field names.
# Only the observable projection is available here. Never read the endpoint or future rows.
anc_tables <- function(events, cutoff) {
  x <- events[as.numeric(events$day) <= cutoff, ]
  labs <- x[x$rule %in% c("baseline","anc"), ]
  dose <- x[x$rule %in% c("dose1","dose2"), ]
  start <- x[x$rule == "onset", ]
  end <- x[x$rule == "resolution", ]
  # TRACE-01 permits one low-count episode per subject.
  stopifnot(!anyDuplicated(start$subject), !anyDuplicated(end$subject),
            all(end$subject %in% start$subject))
  end_day <- end$day[match(start$subject, end$subject)]
  list(labs = data.frame(subject = labs$subject, event = labs$node, day = labs$day,
                         anc = labs$value, unit = labs$unit),
       exposure = data.frame(subject = dose$subject, event = dose$node, day = dose$day,
                             units = dose$value),
       episodes = data.frame(subject = start$subject, episode = start$node,
                             start_day = start$day, end_day = end_day,
                             ongoing = is.na(end_day)),
       decisions = x[x$rule == "decision", c("subject","node","day","value")])
}

export_anc <- function(events, folder, study) {
  for (day in c(15, study$end_day)) {
    cut <- file.path(folder, paste0("day", day))
    check(dir.create(cut), "Cannot create provisional study-day cut")
    tables <- anc_tables(events, day)
    for (key in names(tables)) save_table(tables[[key]], file.path(cut, paste0(key,".csv")))
  }
}
