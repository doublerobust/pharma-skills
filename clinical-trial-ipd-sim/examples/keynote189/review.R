# Independent calculations for these small examples only. Compare the selected
# reading with the actual first-course program on exactly the same input rows.
k189_review <- function() {
  describe <- function(d, event) paste(if (event == 1) "Event" else "Censored", "on day", d)
  program <- function(v, day, analysis) {
    s <- v[v$rule %in% c("scan0","bicr"), ]
    p <- k189_pfs(data.frame(day = as.integer(s$day), status = s$value),
      day_of(v,"outcome","DEATH"), day_of(v,"new_tx","TRUE"), day, day_of(v,"off","AE"))
    row <- p[p$analysis == analysis, ]
    describe(row$day, row$event)
  }
  death_case <- function(v, day, tie) {
    death <- day_of(v,"outcome","DEATH")
    therapy <- day_of(v,"new_tx","TRUE")
    check(if (tie) therapy == death else therapy < death, "Unexpected therapy/death order")
    scans <- v[v$rule == "bicr", ]
    check(all(scans$value == "SD") && all(as.integer(scans$day) < therapy), "Expected stable disease")
    last <- max(as.integer(scans$day))
    readings <- c(therapy_first = describe(last, 0))
    readings[if (tie) "event_first" else "death_overrides"] <- describe(death, 1)
    list(results = readings, implemented = program(v, day, "primary"))
  }
  list(
    PFS_NEW_THEN_DEATH = function(events, day) death_case(events, day, FALSE),
    PFS_DATE_TIE = function(events, day) death_case(events, day, TRUE),
    PFS_NE = function(events, day) {
      anchor <- day_of(events, "bicr", "SD")
      pd <- day_of(events, "bicr", "PD")
      t <- as.integer(events$day)
      between <- events$value[events$rule == "bicr" & t > anchor & t < pd]
      check(identical(between, c("NE","MISSED")), "Expected NE then missed scan")
      gap <- function(statuses) {
        if (sum(between %in% statuses) >= 2) describe(anchor, 0) else describe(pd, 1)
      }
      list(results = c(inadequate = gap(c("NE","MISSED")), missed_only = gap("MISSED")),
           implemented = program(events, day, "sensitivity1"))
    }
  )
}
