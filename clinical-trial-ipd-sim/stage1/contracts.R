# Join study-authored semantics to the actual rule names and projection. Only
# this private adapter knows the simulation names. Public keys are concept IDs.
study_concepts <- function(dictionary, rules, tables) {
  keys <- unlist(tables, use.names=FALSE)
  ids <- vapply(dictionary, function(d) d$id, "")
  check(valid_id(names(tables)) && !anyDuplicated(names(tables)) && !anyDuplicated(keys) &&
        !anyDuplicated(names(dictionary)) && setequal(keys, names(dictionary)) &&
        all(grepl("^[A-Z][A-Z0-9.]*$",ids)) && !anyDuplicated(ids),
        "Dictionary and table mapping disagree or contain duplicate IDs")
  public <- list()
  for (nm in names(tables)) for (key in tables[[nm]]) {
    d <- dictionary[[key]]
    r <- rules[[key]]
    check(!is.null(r) && r$kind %in% observable_kinds && review_text(d$definition) &&
          review_text(d$type) && d$type %in% c("code","integer","number"), paste("Invalid concept",key))
    if (d$type=="code") {
      check(is.list(d$codes) && length(d$codes)>0 && !anyDuplicated(d$codes) &&
            all(vapply(d$codes, review_text, logical(1))) &&
            all(unlist(d$fixture_only) %in% unlist(d$codes)), paste("Invalid codes",key))
    }
    public[[d$id]] <- c(d[c("definition","type")], list(unit=r$unit, source=r$source, table=nm),
                        d[intersect(names(d),c("codes","fixture_only","mapping"))])
  }
  list(ids=ids, concepts=public)
}

check_concept_rows <- function(x, concepts) {
  keys <- c("subject","day","concept")
  if ("occurrence" %in% names(x)) {
    check(all(grepl("^[1-9][0-9]*$",x$occurrence)), "Use positive occurrence numbers")
    multiple <- unique(x$concept[x$occurrence!=1])
    check(all(vapply(multiple,function(id) isTRUE(concepts[[id]]$mapping$repeatable),logical(1))),
          "Repeat outside declared grain")
    keys <- c(keys,"occurrence")
  }
  check(all(x$concept %in% names(concepts)) && !anyNA(x$value) &&
        !anyDuplicated(x[keys]), "Unknown or repeated observable")
  for (id in unique(x$concept)) {
    spec <- concepts[[id]]
    rows <- x[x$concept==id,]
    ok <- if (spec$type=="code") {
      all(rows$value %in% setdiff(unlist(spec$codes), unlist(spec$fixture_only)))
    } else {
      y <- suppressWarnings(as.numeric(rows$value))
      all(is.finite(y)) && (spec$type=="number" || all(y==floor(y)))
    }
    check(ok && all(rows$unit==spec$unit), paste("Value or unit outside dictionary",id))
  }
}

# Link each public decision alias to the private register. Do not copy example
# histories, option results or descriptive scenario IDs into programming inputs.
study_contracts <- function(study, rules, tables, dictionary, spec, review, timing) {
  check(identical(spec$study,study$id) && identical(review$study,study$id) &&
        identical(spec$protocol_version,study$protocol_version) &&
        identical(review$protocol_version,study$protocol_version) && review_text(spec$version),
        "Study or protocol version mismatch in agent contracts")
  dict <- study_concepts(dictionary,rules,tables)
  decisions <- list()
  for (alias in names(spec$decisions)) {
    link <- spec$decisions[[alias]]
    hit <- Filter(function(x) identical(x$id,link$id), review$items)
    check(length(hit)==1 && hit[[1]]$status %in% c("resolved","provisional") &&
          review_text(link$selected) && identical(hit[[1]]$selected,link$selected),
          paste("Unsupported or stale decision",alias))
    item <- hit[[1]]
    decisions[[alias]] <- c(item[intersect(c("source","status","selected","basis","decision_source"),names(item))],
                            list(instruction=item$options[[item$selected]]$rule))
  }
  compiled <- compile_registry(spec,dict$concepts,decisions)
  nodes <- edges <- list()
  add <- function(id, kind, inputs=character(), source=NULL) {
    nodes[[length(nodes)+1L]] <<- list(id=id,kind=kind,source=source)
    for (parent in unique(inputs)) edges[[length(edges)+1L]] <<- list(from=parent,to=id)
  }
  add("CUTOFF","cutoff",timing$entry_concept)
  for (id in names(dict$concepts)) add(id,"concept",source=dict$concepts[[id]]$source)
  for (id in names(decisions)) add(id,"decision",source=decisions[[id]]$source)
  for (r in spec$rules) {
    refs <- compiled[[r$id]]$refs
    if (any(refs %in% names(dict$concepts))) refs <- c(refs,"CUTOFF")
    add(r$id,"rule",refs,r$source)
  }
  for (d in spec$deliverables) {
    check(length(d$uses)>0 && d$kind %in% c("analysis","table","planned"),"Invalid deliverable")
    add(d$id,d$kind,unlist(d$uses,use.names=FALSE))
  }
  graph <- list(nodes=nodes,edges=edges)
  check_dependencies(graph)
  for (id in names(decisions)) {
    impact <- dependency_impact(graph,id)
    check(length(impact$affected)>0, paste("Unused decision",id))
    decisions[[id]]$affects <- impact$affected
  }
  header <- list(schema_version="1.0",study=study$id,protocol_version=study$protocol_version,
                 model_version=study$model_version,registry_version=spec$version,synthetic=TRUE)
  semantics <- c(header,list(timing=timing, key=as.list(c("subject","concept","day")),
                             grain="One observable concept per subject per elapsed day. IDs are text.",
                             absence="No record available at this cut. Explicit missing codes are distinct.",
                             concepts=dict$concepts))
  registry <- c(header,list(scope=spec$scope, language="stage1-expressions-1",
                            operators=registry_language, decisions=decisions,rules=spec$rules))
  list(header=header, ids=dict$ids, semantics=semantics, registry=registry, compiled=compiled,
       graph=c(header,graph), decision_links=spec$decisions)
}
