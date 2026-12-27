# Fail before delivery if an expected path, a graph link or a study invariant is broken.
read_spec <- function(path) jsonlite::read_json(path, simplifyVector = FALSE)
write_spec <- function(object, path) jsonlite::write_json(object, path, pretty = TRUE,
  auto_unbox = TRUE, digits = NA, null = "null")
read_table <- function(path) read.csv(path, colClasses = "character", na.strings = NULL,
                                     check.names = FALSE, stringsAsFactors = FALSE)
save_table <- function(x, path) write.csv(x, path, row.names = FALSE, na = "")

scenario_checks <- function(nodes, cases) {
  rows <- list()
  for (s in cases) {
    expect <- s$expect
    absent <- unlist(s$absent)
    keys <- c(names(expect), absent)
    check(length(expect) && length(names(expect)) == length(expect) && !anyDuplicated(keys),
          "Each case needs unique, named expectations")
    for (key in keys) {
      node <- paste(s$id, key, sep = "/")
      index <- match(node, nodes$node)
      missing <- key %in% absent
      target <- if (missing) "<absent>" else as.character(expect[[key]])
      actual <- if (is.na(index)) "<absent>" else nodes$value[index]
      check(missing == is.na(index) && actual == target,
            paste("Scenario", node, "expected", target, "found", actual))
      rows[[length(rows)+1L]] <- c(subject = s$id, requirement = s$source,
          key = key, expected = target, observed = actual, status = "PASS")
    }
  }
  bind_rows1(rows, c("subject","requirement","key","expected","observed","status"))
}

simulate_cohort <- function(study, rules, subjects, seed) {
  records <- lapply(subjects, function(s) {
    individual <- study
    if (!is.null(s$context)) individual$params$person <- s$context
    simulate_history(individual,rules,s$id,seed,s$force)
  })
  combine <- function(key) do.call(rbind, lapply(records, "[[", key))
  list(nodes = combine("nodes"), edges = combine("edges"))
}

# Project only observable records. Stable event IDs survive remapping and successive cuts.
observable_kinds <- c("observation","exposure","episode_start","episode_end","decision")
project_events <- function(nodes, day = Inf) {
  nodes[as.numeric(nodes$day) <= day & nodes$kind %in% observable_kinds,
        c("subject","node","day","rule","value","unit")]
}

write_bundle <- function(study, rules, cases, seed, out, validate, evidence = NULL, export = NULL,
                         roster = NULL, review = NULL, review_checks = list(), handoff = NULL) {
  check_rules(rules)
  check(whole(seed) && whole(study$n) && study$n > 0 && whole(study$end_day),
        "Invalid seed, N or end day")
  check(!file.exists(out), "Choose an unused output path")
  if (is.null(roster)) roster <- lapply(seq_len(study$n), function(i) list(id = sprintf("P%05d", i)))
  check(length(roster) == study$n, "Roster must match planned N")
  ids <- vapply(c(roster, cases), function(s) s$id, character(1))
  check(valid_id(ids) && !anyDuplicated(ids), "Overlapping or invalid subject IDs")
  check(length(cases) > 0, "Declare at least one coverage scenario")
  check(!is.null(review) || !length(review_checks), "Missing ambiguity register")
  review_summary <- list(status = "not_performed")
  dir.create(dirname(out), recursive = TRUE, showWarnings = FALSE)
  stage <- tempfile(pattern = ".building-", tmpdir = dirname(out))
  check(dir.create(stage), "Cannot create output folder")
  on.exit(if (dir.exists(stage)) unlink(stage, recursive = TRUE), add = TRUE)
  write_spec(study, file.path(stage,"study.json"))
  write_spec(cases, file.path(stage,"scenarios.json"))
  graph <- lapply(rules, function(r) {
    c(r[c("on","kind","source","unit","inputs")],
      list(intervenable = !is.null(r$allow), schedules_visit = !is.null(r$schedule)))
  })
  write_spec(graph, file.path(stage,"study_graph.json"))
  if (!is.null(evidence)) write_spec(evidence, file.path(stage,"history_report.json"))

  cohorts <- list(representative = roster, scenarios = cases)
  counts <- list()
  for (name in names(cohorts)) {
    folder <- file.path(stage, name)
    dir.create(folder)
    z <- simulate_cohort(study, rules, cohorts[[name]], seed)
    for (key in names(z)) save_table(z[[key]], file.path(folder,paste0(key,".csv")))
    n <- read_table(file.path(folder,"nodes.csv"))
    e <- read_table(file.path(folder,"edges.csv"))
    check_graph(n,e)
    check(setequal(unique(n$subject), vapply(cohorts[[name]], function(s) s$id, character(1))),
          "Incomplete roster")
    validate(n, e, study)
    if (name == "representative") check(all(n$origin == "generated"), "Forced population")
    else {
      coverage <- scenario_checks(n,cases)
      save_table(coverage, file.path(stage,"coverage.csv"))
    }
    events <- project_events(n)
    save_table(events, file.path(folder,"provisional_events.csv"))
    if (!is.null(export)) export(events, folder, study)
    if (name == "scenarios" && !is.null(review)) {
      review_summary <- write_review(review, review_checks, study, rules, events, stage)
    }
    counts[[name]] <- list(subjects = length(unique(n$subject)), nodes = nrow(n), edges = nrow(e))
  }
  if (!is.null(handoff)) handoff(stage)
  write_spec(list(stage = 1L, synthetic = TRUE, study = study$id, agent_handoff = !is.null(handoff),
                  protocol_version = study$protocol_version, model_version = study$model_version,
                  seed = seed, r_version = R.version.string, cohorts = counts,
                  scenario_assertions = nrow(coverage), validation = "PASS",
                  ambiguity_review = review_summary),
             file.path(stage,"manifest.json"))
  check(file.rename(stage,out), "Cannot publish output folder")
  message("Ambiguity review: ", review_summary$status)
  invisible(counts)
}
