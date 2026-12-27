# Independent review of the Table 11 results, using a wide history of exported rows.
# These checks do not call the programming derivation in pfs.R.
check_table11 <- function(events, answers) {
  by_id <- split(events,events$subject)
  expected <- lapply(by_id, function(v) {
    t <- as.numeric(v$day)
    first <- function(selector) min(c(t[selector],Inf))
    pd <- first(v$rule=="bicr" & v$value=="PD")
    death <- first(v$rule=="outcome" & v$value=="DEATH")
    new <- first(v$rule=="new_tx" & v$value=="TRUE")
    off <- first(v$rule=="off" & v$value=="AE")
    fail <- min(pd, death)
    adequate <- v$rule=="bicr" & v$value %in% c("SD","PR","CR")
    last <- max(c(0,t[adequate & t<=min(fail,new)]))
    # Independently order the competing dates in the complete observed history.
    if (is.finite(fail) && fail <= new) {
      gaps <- sum(v$rule=="bicr" & v$value=="MISSED" & t>last & t<fail)
      return(c(fail,1, if (gaps >= 2) c(last,0) else c(fail,1),fail,1))
    }
    replacement <- if (is.finite(new)) new else off
    c(last,0,last,0,if (is.finite(replacement)) c(replacement,1) else c(last,0))
  })
  keys <- c("pfs_day","pfs_event","s1_day","s1_event","s2_day","s2_event")
  matched <- vapply(seq_len(nrow(answers)),function(i) {
    all(as.numeric(answers[i, keys]) == expected[[answers$subject[i]]])
  },logical(1))
  if (!all(matched)) stop("Table 11 disagreement for ", paste(head(answers$subject[!matched]),collapse=", "))
}
