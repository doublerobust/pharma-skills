# Select a study-authored scenario and bind only permitted upstream inputs.
# The study must verify requested clinical predicates on the resulting records.
scenario_plan <- function(req, study, catalog, recipes) {
  allowed <- c("request_type","study","seed","template","constraints","target_rule",
               "requested_cases","data_cuts","inputs","variant","include_expected_results")
  check(dep_record(req) && all(names(req) %in% allowed) && !any(vapply(req,is.null,logical(1))),
        "Invalid or unknown request field")
  check(identical(req$request_type,"generate_scenario") && identical(req$study,study$id),
        "Wrong request type or study")
  check(whole(req$seed) && whole(req$requested_cases) && req$requested_cases > 0 &&
        req$requested_cases <= catalog$max_cases, "Invalid seed or case count")
  cuts <- req$data_cuts
  check(is.list(cuts) && is.null(names(cuts)) && length(cuts)>0 && all(vapply(cuts,whole,logical(1))) &&
        all(unlist(cuts)<=study$end_day) && !anyDuplicated(unlist(cuts)), "Invalid data cuts")
  if (!is.null(req$include_expected_results))
    check(is.logical(req$include_expected_results) && length(req$include_expected_results)==1L &&
          !is.na(req$include_expected_results), "Expected a boolean QC option")
  if (!is.null(req$target_rule))
    check(review_text(req$target_rule) && req$target_rule %in% unlist(catalog$targets),"Unsupported target rule")
  tags <- req$constraints
  check(is.null(tags) || (is.list(tags) && is.null(names(tags)) && all(vapply(tags,review_text,logical(1))) &&
         !anyDuplicated(tags)), "Expected an array of unique constraints")
  check(length(tags)>0 || !is.null(req$template) || !is.null(req$target_rule),
        "Specify constraints, template or target")
  pick <- names(recipes)
  if (!is.null(req$template)) {
    check(review_text(req$template) && req$template %in% pick, "Unknown scenario template")
    pick <- req$template
  }
  matches <- vapply(catalog$templates[pick],function(t) {
    all(unlist(tags) %in% unlist(t$constraints)) &&
      (is.null(req$target_rule) || req$target_rule %in% unlist(t$targets))
  },logical(1))
  check(any(matches),"No supported template satisfies these constraints and target together")
  # Prefer the least specialized compatible recipe, then catalog order.
  candidates <- pick[matches]
  size <- vapply(catalog$templates[candidates],function(t) length(t$constraints),integer(1))
  chosen <- candidates[which.min(size)]
  bind <- function(force, values) {
    if (is.null(values)) return(force)
    check(dep_record(values) && length(values)>0 && all(names(values) %in% names(catalog$inputs)),
          "Unknown or forbidden scenario input")
    for (name in names(values)) {
      spec <- catalog$inputs[[name]]
      value <- values[[name]]
      check(whole(value) && value >= spec$min && value <= spec$max, paste("Out of range",name))
      force[[spec$key]] <- value
    }
    force
  }
  base <- recipes[[chosen]]
  forces <- list(requested=bind(base$force,req$inputs))
  if (!is.null(req$variant)) {
    forces$variant <- bind(forces$requested,req$variant)
    check(!isTRUE(all.equal(forces$variant,forces$requested)), "Variant changes no inputs")
  }
  batches <- lapply(forces,function(force) lapply(seq_len(req$requested_cases),function(i) {
    list(id=sprintf("Q%05d",i),context=base$context,force=force)
  }))
  list(template=chosen,batches=batches,cuts=sort(unlist(cuts)),qc=isTRUE(req$include_expected_results))
}

generate_scenario <- function(req, out, study, rules, contracts, catalog, recipes,
                              validate, verify_request, export_cut) {
  check(!file.exists(out), "Choose an unused output path")
  check_rules(rules)
  plan <- scenario_plan(req,study,catalog,recipes)
  dir.create(dirname(out),recursive=TRUE,showWarnings=FALSE)
  stage <- agent_folder(tempfile(".request-",tmpdir=dirname(out)))
  on.exit(if (dir.exists(stage)) unlink(stage,recursive=TRUE), add=TRUE)
  session <- agent_setup(stage,contracts,catalog)
  write_spec(req,file.path(stage,"request.json"))
  for (name in names(plan$batches)) {
    z <- simulate_cohort(study,rules,plan$batches[[name]],req$seed)
    check_graph(z$nodes,z$edges)
    validate(z$nodes,z$edges,study)
    events <- project_events(z$nodes)
    verify_request(events,req,name,contracts,max(plan$cuts))
    for (day in plan$cuts) export_cut(session,name,events,day,plan$qc)
  }
  write_spec(c(contracts$header,list(template=plan$template, validation="PASS",
    batches=as.list(names(plan$batches)),subjects_per_batch=req$requested_cases,
    cuts=as.list(plan$cuts),private_qc=plan$qc)),file.path(stage,"manifest.json"))
  check(file.rename(stage,out), "Cannot publish request")
  invisible(plan$template)
}
