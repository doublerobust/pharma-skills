# Closed JSON expression vocabulary. No source text from a register is evaluated as R.
# Dates are numeric vectors (empty = absent). Scalar flags are 0 or 1.
registry_language <- list(
  syntax="Evaluate in listed order for one subject, using only records through the inclusive cutoff. Arrays start with an operator. $ID refers to an earlier rule. $CUTOFF is elapsed days of follow-up. Other strings and numbers are literals.",
  missing="[] denotes absence. Export absent scalar results as blank. Zero is a valid day. Flags use 1 and 0.",
  days="days(concept, codes...) returns matching elapsed days. Omit codes to select all values.",
  present="1 for a nonempty argument, including numeric zero.",
  first="Earliest day across arguments. Ignore absent values and return absent if none.",
  last_through="last_through(days, limit, fallback) returns the maximum of fallback and days at or before limit.",
  count_between="count_between(days, start, end) counts days strictly inside the interval.",
  confirmed="confirmed(days, interval) tests whether any consecutive sorted pair is at least interval days apart.",
  minus="Subtract the second day from the first, propagating absence.",
  comparisons="lt, eq and ge compare two scalars for less than, equality and greater than or equal. Any absent operand returns 0.",
  flags="both and either apply AND and OR to two flags. choose(flag, yes, no) selects one value.",
  join="Concatenate two strings without a separator.")

registry_ops <- list(
  present = function(x) as.integer(length(x) > 0L),
  first = function(...) { x <- c(...); if (length(x)) min(x) else numeric() },
  last_through = function(x, limit, fallback) max(c(fallback, x[x <= limit])),
  count_between = function(x, start, end) sum(x > start & x < end),
  confirmed = function(x, interval) as.integer(any(diff(sort(x)) >= interval)),
  minus = function(a,b) a - b,
  lt = function(a,b) as.integer(isTRUE(a < b)),
  eq = function(a,b) as.integer(isTRUE(a == b)),
  ge = function(a,b) as.integer(isTRUE(a >= b)),
  both = function(a,b) as.integer(a == 1 && b == 1),
  either = function(a,b) as.integer(a == 1 || b == 1),
  choose = function(flag, yes, no) if (flag == 1) yes else no,
  join = function(a,b) paste0(a,b)
)

# Compile once, retaining the actual references for the impact graph.
compile_expression <- function(expr, concepts, prior) {
  if (!is.list(expr)) {
    check(length(expr)==1 && !is.na(expr), "Invalid registry literal")
    if (is.character(expr) && startsWith(expr, "$")) {
      key <- substring(expr, 2)
      check(key %in% prior, paste("Unknown or forward rule reference", key))
      return(list(refs=key, run=function(v, values) values[[key]]))
    }
    return(list(refs=character(), run=function(v, values) expr))
  }
  if (!length(expr) && is.null(names(expr)))
    return(list(refs=character(), run=function(v, values) numeric()))
  check(length(expr)>0 && is.null(names(expr)) && review_text(expr[[1]]), "Expected expression array")
  op <- expr[[1]]
  args <- expr[-1]
  if (op == "days") {
    check(length(args)>0 && all(vapply(args, review_text, logical(1))), "Invalid days selector")
    key <- args[[1]]
    codes <- unlist(args[-1], use.names=FALSE)
    check(key %in% names(concepts) && all(codes %in% unlist(concepts[[key]]$codes)),
          paste("Invalid concept or value set", key))
    return(list(refs=key, run=function(v, values) {
      keep <- v$concept == key
      if (length(codes)) keep <- keep & v$value %in% codes
      v$day[keep]
    }))
  }
  fn <- registry_ops[[op]]
  check(is.function(fn) && (if (op=="first") length(args)>0 else length(args)==length(formals(fn))),
        paste("Unsupported expression or arity",op))
  terms <- lapply(args, compile_expression, concepts=concepts, prior=prior)
  list(refs=unique(unlist(lapply(terms, function(t) t$refs), use.names=FALSE)),
       run=function(v, values) do.call(fn, lapply(terms, function(t) t$run(v, values))))
}

compile_registry <- function(spec, concepts, decisions) {
  prior <- "CUTOFF"
  compiled <- list()
  fields <- character()
  for (r in spec$rules) {
    check(review_text(r$id) && !r$id %in% c(names(concepts),prior) && review_text(r$source),
          "Rule needs a distinct ID and source")
    fn <- compile_expression(r$expr, concepts, prior)
    if (!is.null(r$decision)) {
      check(review_text(r$decision) && r$decision %in% names(decisions), "Unknown decision")
      fn$refs <- unique(c(fn$refs,r$decision))
    }
    if (!is.null(r$field)) {
      check(review_text(r$field) && !r$field %in% fields, "Duplicate or invalid output field")
      fields <- c(fields,r$field)
      fn$field <- r$field
    }
    compiled[[r$id]] <- fn
    prior <- c(prior, r$id)
  }
  check(length(fields)>0, "No derivation outputs")
  compiled
}

derive_subject <- function(compiled, v, cutoff, return_facts=FALSE) {
  check(whole(cutoff) && length(unique(v$subject)) == 1L, "Expected a single subject and cutoff")
  v$day <- as.numeric(v$day)
  v <- v[v$day <= cutoff, ]
  values <- list(CUTOFF=cutoff)
  result <- list()
  for (key in names(compiled)) {
    fn <- compiled[[key]]
    value <- fn$run(v, values)
    values[[key]] <- value
    if (!is.null(fn$field)) {
      check(length(value)<=1 && !anyNA(value), paste("Invalid result",key))
      result[[fn$field]] <- if (length(value)) as.character(value) else ""
    }
  }
  if (return_facts) values else unlist(result, use.names=TRUE)
}

check_derivations <- function(compiled, events, answers) {
  by_id <- split(events,events$subject)
  check(!anyDuplicated(answers$subject) && setequal(names(by_id),answers$subject),
        "Analysis population mismatch")
  for (i in seq_len(nrow(answers))) {
    id <- answers$subject[i]
    actual <- derive_subject(compiled, by_id[[id]], as.numeric(answers$cutoff[i]))
    expected <- unlist(answers[i,names(actual)], use.names=FALSE)
    expected[is.na(expected)] <- ""
    mismatch <- names(actual)[actual != as.character(expected)]
    check(!length(mismatch),paste("Registry disagrees with QC for", id, paste(mismatch,collapse=", ")))
  }
}
