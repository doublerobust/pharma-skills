# A different therapeutic area and endpoint. The fictional source specifies
# "closest to day 84 within days 77-91" but says nothing about ties.
root <- "clinical-trial-ipd-sim"
for (f in c("stage1/engine.R","stage1/bundle.R","stage1/review.R")) source(file.path(root,f))
study <- list(id = "MIGRAINE_DEMO", protocol_version = "2", model_version = "1", end_day = 112)
item <- list(id = "WEEK12", owner = "Study statistician", status = "open",
  source = "Fictional migraine protocol, Table 2",
  issue = "The closest eligible diary to day 84 in days 77 to 91 need not be unique.",
  question = "Which of two equally close eligible diaries should supply the Week 12 value?",
  impact = "Selection changes the Week 12 change from baseline.",
  scenario = "TIE", day = 91,
  history = "Baseline is 10 monthly headache days. Eligible diaries report 5 on day 81 and 9 on day 87.",
  options = list(earlier = list(rule = "Prefer the earlier diary.", result = "-5 days"),
                 later = list(rule = "Prefer the later diary.", result = "-1 days")))
events <- data.frame(subject = c("TIE","TIE","TIE","TIE","OTHER"), rule = "diary",
  day = c("0","81","87","112","84"), value = c("10","5","9","4","3"))
compare <- function(events, day) {
  stopifnot(identical(events$day, c("0","81","87")))
  days <- as.integer(events$day)
  values <- as.integer(events$value)
  change <- values - values[days == 0]
  eligible <- which(days >= 77 & days <= 91)
  distance <- abs(days[eligible] - 84)
  ties <- eligible[distance == min(distance)]
  list(results = c(earlier = paste(change[ties[which.min(days[ties])]], "days"),
                   later = paste(change[ties[which.max(days[ties])]], "days")))
}
exercise <- function(question, fn, folder = tempfile()) {
  stopifnot(dir.create(folder))
  spec <- list(study = study$id, protocol_version = study$protocol_version,
               scope = "Week 12 diary selection in a fictional migraine trial.", items = list(question))
  write_review(spec, list(WEEK12 = fn), study, list(), events, folder)
}
stopifnot(exercise(item, compare)$status == "needs_review")

# A working choice does not close a question. Even an explicit decision
# cannot pass if the original derivation still selects the other record.
program <- function(prefer_later) function(events, day) {
  v <- events[as.integer(events$day) %in% 77:91, ]
  t <- as.integer(v$day)
  pick <- order(abs(t - 84), if (prefer_later) -t else t)[1]
  value <- as.integer(v$value[pick]) - as.integer(events$value[events$day == "0"])
  c(compare(events, day), list(implemented = paste(value, "days")))
}
item$status <- "provisional"
item$selected <- "earlier"
item$basis <- "The initial development program sorts tied visits in ascending order."
stopifnot(exercise(item, program(FALSE))$status == "needs_review")
item$status <- "resolved"
item$selected <- "later"
item$decision_source <- "Fictional SAP v1, section 3"
item$basis <- "The fictional SAP specifies the later visit for ties."
stopifnot(inherits(try(exercise(item, program(FALSE)), silent = TRUE), "try-error"),
          exercise(item, program(TRUE))$status == "resolved_in_scope")
cat("PASS visit selection, cutoff isolation and a changed decision on the same patient\n")
