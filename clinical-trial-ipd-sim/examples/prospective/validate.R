# Reconstruct the protocol decisions independently from exported results.
validate_anc <- function(nodes, edges, study) {
  p <- study$params
  check(all(edges$relation %in% c("mechanism","evidence","derivation","decision","sequence","schedule")),
        "Unknown edge type")
  links <- paste(edges$parent, edges$child, edges$relation)
  lab <- nodes[nodes$rule == "anc", ]
  check(all(paste(lab$node, paste0(lab$subject,"/low@",lab$day), "derivation") %in% links),
        "Missing lab-to-state link")
  repeat_lab <- lab[lab$visit == "repeat", ]
  if (nrow(repeat_lab)) {
    trigger <- paste0(repeat_lab$subject,"/decision@",as.numeric(repeat_lab$day)-p$recheck_days)
    check(all(paste(trigger, repeat_lab$node, "schedule") %in% links), "Missing recheck trigger")
  }
  for (n in split(nodes, nodes$subject)) {
    values <- setNames(n$value, sub("^.*/", "", n$node))
    labs <- n[n$rule == "anc", ]
    days <- as.integer(labs$day)
    results <- as.numeric(labs$value)
    check(length(days) > 0 && days[1] == 15 && all(is.finite(results) & results >= 0),
          "Missing or invalid day 15 assessment")
    ok <- results >= p$threshold
    check(all(diff(days) == p$recheck_days) && max(days) <= p$last_day &&
          !any(head(ok,-1)) && (tail(ok,1) || max(days) == p$last_day), "Incorrect rechecks")
    dosed <- any(ok)
    last <- tail(days,1)
    expected <- rep("hold", length(days))
    expected[length(days)] <- if (dosed) "give" else "stop"
    check(identical(n$value[n$rule == "decision"], expected), "Incorrect decision")
    check(identical(as.integer(n$day[n$rule == "onset"]), if (!ok[1]) 15L else integer()) &&
          identical(as.integer(n$day[n$rule == "resolution"]), if (dosed && !ok[1]) last else integer()),
          "Incorrect episode status")
    check(sum(n$rule == "dose2") == dosed && values[["received@28"]] == as.character(dosed),
          "Inconsistent dose receipt")
    if (dosed) check(as.numeric(values[[paste0("dose2@",last)]]) ==
        (if (ok[1]) 1 else p$restart_units), "Incorrect dose")
  }
}
