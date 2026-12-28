# Each leaf is a separate delivery unit. The parent is always private.
agent_folder <- function(path) {
  check(!file.exists(path) && dir.create(path,recursive=TRUE),"Expected a fresh role directory")
  path
}

role_hashes <- function(folder) {
  files <- setdiff(list.files(folder,all.files=TRUE,no..=TRUE),"manifest.json")
  check(length(files)>0 && !any(dir.exists(file.path(folder,files))),"Expected one role leaf")
  hashes <- lapply(files, function(nm) {
    con <- file(file.path(folder,nm),"rb")
    on.exit(close(con))
    paste0(openssl::sha256(con))
  })
  names(hashes) <- files
  hashes
}

seal_role <- function(folder, contracts, role, context=list()) {
  hashes <- role_hashes(folder)
  write_spec(c(contracts$header,list(role=role,purpose="synthetic development only"),
               context, list(sha256=hashes)),file.path(folder,"manifest.json"))
}

verify_role <- function(folder) {
  manifest <- read_spec(file.path(folder,"manifest.json"))
  hashes <- role_hashes(folder)
  check(isTRUE(manifest$synthetic) && setequal(names(hashes),names(manifest$sha256)) &&
        identical(manifest$sha256[names(hashes)],hashes),"Role files differ from manifest")
  manifest
}

agent_metadata <- function(folder, contracts) {
  write_spec(contracts$semantics,file.path(folder,"study_semantics.json"))
  write_spec(contracts$registry,file.path(folder,"derivation_rules.json"))
}

agent_setup <- function(parent, contracts, catalog) {
  root <- agent_folder(file.path(parent,"agents"))
  contracts$header$run_id <- paste(openssl::rand_bytes(16),collapse="")
  spec <- agent_folder(file.path(root,"specification"))
  agent_metadata(spec,contracts)
  write_spec(contracts$graph,file.path(spec,"dependency_graph.json"))
  seal_role(spec,contracts,"specification")
  ops <- agent_folder(file.path(root,"orchestration"))
  write_spec(contracts$graph,file.path(ops,"dependency_graph.json"))
  write_spec(catalog,file.path(ops,"scenario_catalog.json"))
  write_spec(contracts$decision_links,file.path(ops,"decision_links.json"))
  seal_role(ops,contracts,"orchestration")
  list(root=root, contracts=contracts, key=openssl::rand_bytes(32))
}

# Fresh keyed IDs for each run, stable over cuts and paired variants within
# the run. No case labels, source order, future-dependent numbering or seed.
opaque_ids <- function(session, domain, original) {
  if (!length(original)) return(character())
  keys <- unique(original)
  token <- substr(paste0(openssl::sha256(paste(domain,keys,sep="/"),key=session$key)),1,24)
  check(!anyDuplicated(token),"Opaque ID collision")
  token[match(original,keys)]
}

agent_cut <- function(session, cohort, day, events, answers, report=NULL, include_qc=TRUE) {
  ct <- session$contracts
  check(valid_id(cohort) && length(cohort)==1 && whole(day),"Invalid cut identifier")
  label <- paste0("calendar_",day)
  path <- function(role) agent_folder(file.path(session$root,role,cohort,label))
  context <- list(cohort=cohort,calendar_cut=day,assignment="visible synthetic arms")
  check(all(events$calendar_day <= day) && !anyDuplicated(events$node) &&
        all(events$day >= 0) && all(events$day <= events$calendar_day), "Invalid event timing or key")
  x <- data.frame(subject=opaque_ids(session,"subject",events$subject),
                  event_id=opaque_ids(session,"event",events$node),day=events$day,
                  concept=unname(ct$ids[events$rule]),value=events$value,unit=events$unit,
                  calendar_day=events$calendar_day, stringsAsFactors=FALSE)
  # Adapters with repeated same-day records supply a stable source occurrence.
  # Never infer it from the order of opaque IDs or renumber it at a later cut.
  if ("occurrence" %in% names(events)) x$occurrence <- events$occurrence
  check_concept_rows(x,ct$semantics$concepts)
  qc <- answers
  qc$subject <- opaque_ids(session,"subject",answers$subject)
  check(all(day - x$calendar_day + x$day == qc$cutoff[match(x$subject,qc$subject)]),
        "Calendar and subject cutoffs disagree")
  check_derivations(ct$compiled,x,qc)
  crosswalk <- data.frame(subject=x$subject,event_id=x$event_id,original_subject=events$subject,
                          original_node=events$node)
  x <- x[order(x$subject,x$day,x$event_id,method="radix"),]
  folder <- path("programming")
  agent_metadata(folder,ct)
  tables <- vapply(ct$semantics$concepts, function(d) d$table,"")
  for (nm in unique(tables)) {
    rows <- x[tables[x$concept] == nm,]
    save_table(rows,file.path(folder,paste0(nm,".csv")))
  }
  seal_role(folder,ct,"programming",context)
  if (include_qc) {
    source_hashes <- read_spec(file.path(folder,"manifest.json"))$sha256
    folder <- path("qc")
    save_table(crosswalk,file.path(folder,"crosswalk.csv"))
    save_table(qc,file.path(folder,"expected.csv"))
    seal_role(folder,ct,"qc",c(context,list(registry_check="PASS",source_sha256=source_hashes)))
  }
  if (!is.null(report)) {
    check(cohort=="representative","Do not report scenario counts")
    folder <- path("reporting")
    save_table(report(answers),file.path(folder,"counts.csv"))
    pending <- Filter(function(x) x$status != "resolved", ct$registry$decisions)
    write_spec(pending,file.path(folder,"conditional_decisions.json"))
    seal_role(folder,ct,"reporting",c(context,list(level="aggregate",release="development_only")))
  }
  invisible(NULL)
}

# Trusted acceptance check using only the programming leaf. No study source,
# case crosswalk, QC answers or randomization seed are needed.
replay_programming <- function(folder) {
  m <- verify_role(folder)
  check(m$role=="programming" && whole(m$calendar_cut),"Expected one programming cut")
  sem <- read_spec(file.path(folder,"study_semantics.json"))
  reg <- read_spec(file.path(folder,"derivation_rules.json"))
  header <- c("study","schema_version","protocol_version","model_version","registry_version","synthetic")
  check(identical(m[header],sem[header]) && identical(m[header],reg[header]) &&
          identical(reg$language,"stage1-expressions-1"),"Mismatched contracts")
  compiled <- compile_registry(reg,sem$concepts,reg$decisions)
  tabs <- vapply(sem$concepts,function(z) z$table,"")
  check(valid_id(tabs) && setequal(names(m$sha256),c("study_semantics.json","derivation_rules.json",
        paste0(unique(tabs),".csv"))),"Unexpected programming files")
  x <- do.call(rbind,lapply(unique(tabs),function(nm) {
    a <- read_table(file.path(folder,paste0(nm,".csv")))
    check(all(tabs[a$concept]==nm),"Misplaced clinical record")
    a
  }))
  x$day <- as.numeric(x$day)
  x$calendar_day <- as.numeric(x$calendar_day)
  check_concept_rows(x,sem$concepts)
  check(!anyDuplicated(x$event_id) && all(x$calendar_day<=m$calendar_cut) &&
        all(x$day>=0 & x$day==floor(x$day)),"Inconsistent programming cut")
  rows <- lapply(split(x,x$subject),function(v) {
    start <- as.numeric(v$value[v$concept==sem$timing$entry_concept])
    check(whole(start) && all(start+v$day==v$calendar_day),"Inconsistent entry day")
    cutoff <- m$calendar_cut-start
    c(subject=v$subject[1],cutoff=cutoff,derive_subject(compiled,v,cutoff))
  })
  as.data.frame(do.call(rbind,rows),stringsAsFactors=FALSE)
}
