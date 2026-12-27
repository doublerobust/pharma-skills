# Stage 1 has no dependency on the EDC, ODM or retrospective TrialSim configuration.
# The runner sources R/rng.R first. One rule instance per subject, day and rule ID.
check <- function(ok, message) if (!isTRUE(ok)) stop(message, call. = FALSE)
valid_id <- function(x) is.character(x) && length(x) > 0L &&
  all(!is.na(x) & grepl("^[A-Za-z][A-Za-z0-9_]*$", x))
whole <- function(x) is.numeric(x) && length(x) == 1 && is.finite(x) &&
  x >= 0 && x <= .Machine$integer.max && x == floor(x)

link <- function(rule, relation, scope = "same", optional = FALSE, on = NULL) {
  check(relation %in% c("mechanism", "evidence", "derivation", "decision", "sequence"),
        "Unknown relationship")
  check(scope %in% c("same", "prior", "latest"), "Unknown parent scope")
  list(rule = rule, relation = relation, scope = scope, optional = optional, on = on)
}

rule <- function(on, kind, source, compute, inputs = list(), unit = "",
                 when = function(x, day, p) TRUE, schedule = NULL, allow = NULL) {
  check(!length(inputs) || (valid_id(names(inputs)) && !anyDuplicated(names(inputs))),
        "Use distinct named input roles")
  check(valid_id(on) && is.character(source) && nzchar(source), "Invalid trigger or source")
  check(kind %in% c("latent", "state", "observation", "decision", "exposure",
                    "episode_start", "episode_end", "endpoint"), "Unknown node kind")
  list(on = on, kind = kind, source = source, inputs = inputs, unit = unit,
       compute = compute, when = when, schedule = schedule, allow = allow)
}

# Same-day dependencies must already be ordered. A recurrent rule can read its own prior state.
check_rules <- function(rules) {
  ids <- names(rules)
  check(valid_id(ids) && !anyDuplicated(ids), "Invalid or duplicate rule ID")
  for (id in ids) for (a in rules[[id]]$inputs) {
    check(a$rule %in% ids, paste("Unknown parent of", id))
    check(all(a$on %in% rules[[id]]$on), paste("Unknown parent trigger for",id))
    if (a$scope != "prior")
      check(match(a$rule, ids) < match(id, ids), paste("Cycle or unordered parent of", id))
  }
}

# Give each node a repeatable stream independent of branch count, cohort size or ordering.
stage_draw <- function(seed, key, f) {
  h <- 0
  for (b in utf8ToInt(key)) h <- (131 * h + b) %% 2147483647
  stream <- new_substream(seed, h)
  # Capture errors inside draw so the shared utility still restores the caller's RNG.
  result <- stream$draw(function() tryCatch(f(), error = identity))
  if (inherits(result, "error")) stop(result)
  result
}

bind_rows1 <- function(rows, columns) {
  if (!length(rows)) return(as.data.frame(setNames(rep(list(character()), length(columns)), columns)))
  as.data.frame(do.call(rbind, rows), stringsAsFactors = FALSE)
}

simulate_history <- function(study, rules, subject, seed, force = list()) {
  check(valid_id(subject) && length(subject) == 1, "Invalid subject ID")
  check(!length(force) || (!is.null(names(force)) && !anyDuplicated(names(force))),
        "Name interventions by rule@day")
  queue <- study$visits
  seen <- list()
  nodes <- edges <- list()
  used <- character()
  triggers <- unique(unlist(lapply(rules, "[[", "on")))
  last_day <- -Inf
  while (length(queue)) {
    index <- which.min(vapply(queue, function(v) v$day, numeric(1)))
    visit <- queue[[index]]
    queue[[index]] <- NULL
    day <- visit$day
    check(whole(day) && day > last_day && day <= study$end_day,
          "Days must be unique, increasing and within follow-up")
    check(visit$type %in% triggers, paste("Unknown visit", visit$type))
    last_day <- day
    prior <- seen
    for (id in names(rules)) {
      r <- rules[[id]]
      if (!visit$type %in% r$on) next
      parents <- lapply(r$inputs, function(a) {
        if (!is.null(a$on) && !visit$type %in% a$on) return(NULL)
        node <- if (a$scope == "prior") prior[[a$rule]] else seen[[a$rule]]
        if (!is.null(node) && ((a$scope == "same" && node$day != day) ||
                              (a$scope == "prior" && node$day >= day))) node <- NULL
        check(!is.null(node) || a$optional, paste("Missing parent", a$rule, "for", id, day))
        node
      })
      x <- lapply(parents, function(z) z$value)
      active <- r$when(x, day, study$params)
      check(is.logical(active) && length(active) == 1 && !is.na(active), "Invalid activation")
      if (!active) next
      key <- paste0(id, "@", day)
      uid <- paste(subject, key, sep = "/")
      forced <- key %in% names(force)
      if (forced) {
        check(!is.null(r$allow) && isTRUE(r$allow(force[[key]])),
              paste("Forbidden intervention", key))
        value <- force[[key]]
        used <- c(used, key)
      } else {
        value <- stage_draw(seed, uid, function() r$compute(x, day, study$params))
      }
      check(length(value) == 1 && !is.na(value) &&
              (is.character(value) || is.logical(value) || (is.numeric(value) && is.finite(value))),
            paste("Invalid value for", uid))
      seen[[id]] <- list(uid = uid, day = day, value = value)
      nodes[[uid]] <- c(subject = subject, node = uid, day = as.character(day),
                        visit = visit$type, rule = id, kind = r$kind, value = as.character(value),
                        unit = r$unit, origin = if (forced) "forced" else "generated")
      # An intervention replaces the equation. Never claim its numerical inputs caused the set value.
      if (!forced) for (role in names(parents)) {
        a <- parents[[role]]
        if (!is.null(a)) edges[[length(edges) + 1L]] <- c(subject = subject, parent = a$uid,
          child = uid, role = role, relation = r$inputs[[role]]$relation)
      }
      if (!is.null(visit$trigger)) edges[[length(edges) + 1L]] <- c(subject = subject,
        parent = visit$trigger, child = uid, role = "trigger", relation = "schedule")
      if (!is.null(r$schedule)) {
        next_visit <- r$schedule(value, day, study$params)
        if (!is.null(next_visit)) {
          check(whole(next_visit$day) && next_visit$day > day, "Invalid follow-up order")
          # An absorbing event (e.g. death) supersedes even a same-day planned visit.
          if (isTRUE(next_visit$terminal))
            queue <- Filter(function(v) v$day < next_visit$day, queue)
          next_visit$trigger <- uid
          queue[[length(queue) + 1L]] <- next_visit
        }
      }
    }
  }
  check(setequal(used, names(force)), "Unreachable or unknown intervention")
  list(nodes = bind_rows1(nodes, c("subject","node","day","visit","rule","kind","value","unit","origin")),
       edges = bind_rows1(edges, c("subject","parent","child","role","relation")))
}

check_graph <- function(nodes, edges) {
  a <- match(edges$parent, nodes$node)
  b <- match(edges$child, nodes$node)
  check(nrow(nodes) > 0 && !anyDuplicated(nodes$node) && !anyNA(c(a,b)), "Duplicate or missing node")
  check(all(nodes$node == paste0(nodes$subject,"/",nodes$rule,"@",nodes$day)), "Invalid event key")
  check(!anyDuplicated(edges), "Duplicate relationship")
  check(all(nodes$subject[a] == edges$subject & nodes$subject[b] == edges$subject),
        "Cross-subject link")
  check(all(a < b & as.numeric(nodes$day[a]) <= as.numeric(nodes$day[b])),
        "Cycle or backward edge")
}
