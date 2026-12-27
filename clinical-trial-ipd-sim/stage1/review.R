# Reviewer-only comparisons. The study supplies the interpretations and calculations.
review_text <- function(x) is.character(x) && length(x) == 1L && !is.na(x) && nzchar(trimws(x))

review_events <- function(item, events, rules) {
  id <- item$id
  check(xor(is.null(item$scenario), is.null(item$fixture)), paste(id, "needs one case source"))
  if (!is.null(item$scenario)) {
    check(review_text(item$scenario), paste(id, "invalid scenario"))
    x <- events[events$subject == item$scenario & as.numeric(events$day) <= item$day, ]
    check(nrow(x) > 0, paste(id, "unknown or empty scenario at cutoff"))
    return(x)
  }
  # Isolated derivation input, never injected into a simulated cohort.
  f <- item$fixture
  keys <- names(f)
  check(is.list(f) && length(f) && !is.null(keys) && !anyDuplicated(keys) &&
          all(grepl("^[A-Za-z][A-Za-z0-9_]*@(0|[1-9][0-9]*)$",keys)) &&
          all(vapply(f, review_text, logical(1))), paste(id, "invalid fixture"))
  rule <- sub("@.*", "", keys)
  day <- sub(".*@", "", keys)
  check(all(as.numeric(day) <= item$day) && all(rule %in% names(rules)) &&
          all(vapply(rules[rule], function(r) r$kind %in% observable_kinds, logical(1))),
        paste(id, "fixture must use observable rules through the cutoff"))
  rows <- data.frame(subject = id, node = paste(id, keys, sep = "/"), day = day,
    rule = rule, value = unname(unlist(f)), unit = unname(vapply(rules[rule], `[[`, "", "unit")))
  rows[order(as.numeric(day)), ]
}

review_item <- function(x, checks, study, rules, events) {
  fields <- c("source","issue","question","impact","owner","status")
  id <- x$id
  check(!anyDuplicated(names(x)) && all(vapply(x[fields], review_text, logical(1))) &&
          x$status %in% c("open","provisional","resolved"), paste(id, "invalid review fields"))
  chosen <- x$status != "open"
  if (chosen) {
    check(review_text(x[["selected"]]) && review_text(x[["basis"]]), paste(id, "missing selection or basis"))
  } else check(is.null(x$selected) && is.null(x$basis), paste(id, "open question has a selection"))
  if (x$status == "resolved") {
    check(review_text(x[["decision_source"]]), paste(id, "missing decision source"))
  } else check(is.null(x$decision_source), paste(id, "unresolved item has a decision source"))
  lines <- c(paste("##", id, "/", x$status), "", paste0("**", x$question, "**"), "",
    x$issue, "", paste("**Impact**", x$impact), "", paste("**Source**", x$source),
    "", paste("**Owner**", x$owner), "")
  if (!is.null(x$gap)) {
    check(!chosen && review_text(x$gap) &&
            !any(c("scenario","fixture","options","day","history") %in% names(x)),
          paste(id, "an untested gap must be open"))
    return(c(lines, paste("**Untested gap**", x$gap), ""))
  }
  check(whole(x$day) && x$day <= study$end_day && review_text(x$history),
        paste(id, "invalid cutoff or history"))
  input <- review_events(x, events, rules)
  opts <- x$options
  keys <- names(opts)
  check(is.list(opts) && length(opts) >= 2L && valid_id(keys) && !anyDuplicated(keys) &&
          all(vapply(opts, function(o) is.list(o) && review_text(o$rule) && review_text(o$result),
                     logical(1))), paste(id, "invalid options"))
  expected <- vapply(opts, `[[`, "", "result")
  check(length(unique(trimws(expected))) > 1L, paste(id, "case does not distinguish readings"))
  check(!chosen || x$selected %in% keys, paste(id, "unknown selection"))
  actual <- checks[[id]](input, x$day)
  result <- actual[["results"]]
  check(is.character(result) && !anyDuplicated(names(result)) && setequal(names(result), keys) &&
          identical(result[keys], expected), paste(id, "comparison differs from expected results"))
  if (chosen) {
    check(identical(actual[["implemented"]], expected[[x$selected]]),
          paste(id, "implementation differs from selection"))
  } else check(is.null(actual[["implemented"]]), paste(id, "open question has an implementation"))
  label <- if (is.null(x$scenario)) "Isolated fixture" else paste("Scenario", x$scenario)
  lines <- c(lines, paste0("**",label,", through day ",x$day,"** ",x$history), "")
  for (key in keys)
    lines <- c(lines, paste("-", paste0("**",key,"**"), opts[[key]]$rule, "**Result**", result[[key]]))
  if (!chosen) return(c(lines, "", "No interpretation selected.", ""))
  c(lines, "", paste(if (x$status == "resolved") "**Decision**" else "**Working choice**",
                     paste0(x$selected, "."), x$basis), "",
    if (x$status == "resolved") c(paste("**Decision source**", x$decision_source), ""))
}

write_review <- function(review, checks, study, rules, events, folder) {
  check(!anyDuplicated(names(review)) && review_text(study$id) && review_text(study$protocol_version) &&
          identical(review[["study"]], study$id) &&
          identical(review[["protocol_version"]],study$protocol_version),
        "Review study or protocol version mismatch")
  items <- review$items
  check(review_text(review$scope) && is.list(items) && is.null(names(items)), "Invalid review scope or items")
  ids <- vapply(items, `[[`, "", "id")
  check(!length(ids) || (valid_id(ids) && !anyDuplicated(ids)), "Invalid or duplicate review ID")
  tested <- ids[vapply(items, function(x) is.null(x$gap), logical(1))]
  check(is.list(checks) && length(checks) == length(tested) && setequal(names(checks), tested) &&
          all(vapply(checks, is.function, logical(1))), "Supply one check per tested review ID")
  sections <- lapply(items, review_item, checks = checks, study = study, rules = rules, events = events)
  status <- vapply(items, `[[`, "", "status")
  state <- if (!length(items)) "none_identified" else if (any(status != "resolved"))
    "needs_review" else "resolved_in_scope"
  summary <- list(status = state, open = sum(status == "open"), provisional = sum(status == "provisional"),
                  resolved = sum(status == "resolved"), tested = length(tested))
  lines <- c(paste("#", study$id, "/ Ambiguity review"), "",
    paste("Protocol",study$protocol_version,"/ Model",study$model_version), "", review$scope, "",
    sprintf("%d open / %d provisional / %d resolved / %d checked",
            summary$open, summary$provisional, summary$resolved, summary$tested), "",
    "Synthetic examples for review only. Passing checks do not settle interpretation.", "",
    unlist(sections[order(status == "resolved")], use.names = FALSE))
  writeLines(enc2utf8(lines), file.path(folder,"ambiguity_review.md"), useBytes = TRUE)
  write_spec(review, file.path(folder,"ambiguity_review.json"))
  summary
}
