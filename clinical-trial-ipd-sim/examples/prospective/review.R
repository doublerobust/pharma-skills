# Both calculations stay with the reviewer. Neither changes the episode end date.
anc_review <- function() list(
  SAFETY_ONGOING = function(events, day) {
    ep <- anc_tables(events, day)$episodes
    check(nrow(ep) == 1L && ep$ongoing && is.na(ep$end_day), "Expected one ongoing episode")
    elapsed <- day - as.integer(ep$start_day)
    complete <- ep[!ep$ongoing, ]
    list(results = c(observed = paste(elapsed, "days observed, ongoing"),
                     completed = if (!nrow(complete)) "Excluded from duration summary"))
  }
)
