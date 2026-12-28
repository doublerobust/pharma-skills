# Run from the repository root. Verify exported contracts, not just internal objects.
here <- "clinical-trial-ipd-sim/examples/keynote189"
source(file.path(here,"load.R"))
fail <- function(expr, reason) {
  msg <- tryCatch({force(expr); ""},error=conditionMessage)
  if (!grepl(reason,msg,fixed=TRUE)) stop("Expected ",reason," but got ",msg)
}
study <- k189_design(30)
ct <- k189_contracts(study,here)
review <- read_spec(file.path(here,"review.json"))
catalog <- k189_catalog(study)
recipes <- k189_recipes()
out <- tempfile()
write_bundle(study,k189_rules(),k189_cases(),189,out,validate_k189,
  export=write_k189,roster=k189_roster(study$n,189),review=review,review_checks=k189_review(),
  handoff=function(stage) k189_handoff(stage,study,ct))
root_dir <- file.path(out,"agents")
graph <- read_spec(file.path(root_dir,"orchestration","dependency_graph.json"))
impact <- function(id) unlist(dependency_impact(graph,id)$affected)
stopifnot(all(c("TABLE.PFS","ANALYSIS.S1","ANALYSIS.S2","CSR.PFS") %in% impact("DEC.THERAPY")),
          !any(c("TABLE.OS","CSR.OS","ANALYSIS.DOR") %in% impact("DEC.THERAPY")),
          all(c("TABLE.OS","TABLE.PFS","ANALYSIS.DOR") %in% impact("SURVIVAL.STATUS")),
          "ANALYSIS.S1" %in% impact("DEC.NE"), !"ANALYSIS.PFS" %in% impact("DEC.NE"),
          "TABLE.OS" %in% impact("RANDOMIZATION.DAY"),
          all(c("TABLE.PFS","TABLE.OS") %in% impact("CUTOFF")))
stopifnot(verify_role(file.path(root_dir,"specification"))$role=="specification")
spec <- read_spec(file.path(here,"analysis.json"))
dict <- read_spec(file.path(here,"concepts.json"))
bad <- review
bad$items[[1]]$selected <- "death_overrides"
fail(study_contracts(study,k189_rules(),k189_tables(),dict,spec,bad,list()),"stale decision")
dict$age$id <- dict$sex$id
fail(study_concepts(dict,k189_rules(),k189_tables()),"duplicate IDs")
fail(compile_expression(list("eval","1"),list(),character()),"Unsupported expression")
fail(compile_expression("$BAD",list(),character()),"forward rule")
cat("PASS contract checks, decision linkage, impact scope and isolation of OS\n")

leaf <- function(role,name,day,home=root_dir) file.path(home,role,name,paste0("calendar_",day))
read_inputs <- function(folder) do.call(rbind, lapply(names(k189_tables()), function(nm)
  read_table(file.path(folder,paste0(nm,".csv")))))
for (cohort in c("representative","scenarios")) {
  prior <- NULL
  for (day in k189_cuts(cohort=="scenarios")) {
    p <- leaf("programming",cohort,day)
    q <- leaf("qc",cohort,day)
    meta <- verify_role(p)
    check_files <- c("study_semantics.json","derivation_rules.json",paste0(names(k189_tables()),".csv"))
    stopifnot(setequal(names(meta$sha256),check_files),meta$calendar_cut==day,verify_role(q)$registry_check=="PASS")
    x <- read_inputs(p)
    qc <- read_table(file.path(q,"expected.csv"))
    cross <- read_table(file.path(q,"crosswalk.csv"))
    stopifnot(all(grepl("^[a-f0-9]{24}$",c(x$subject,x$event_id))),!anyDuplicated(x$event_id),
              setequal(x$event_id,cross$event_id),all(as.numeric(x$calendar_day)<=day),
              !any(x$concept %in% c("death_clock","exit_day","pd_clock")))
    sem <- read_spec(file.path(p,"study_semantics.json"))
    reg <- read_spec(file.path(p,"derivation_rules.json"))
    stopifnot(length(sem$concepts)==29,reg$decisions$DEC.THERAPY$status=="resolved",
              reg$decisions$DEC.NE$status=="provisional")
    check_concept_rows(x,sem$concepts)
    stopifnot(identical(verify_role(q)$source_sha256,meta$sha256),
              identical(unlist(sem$repeat_key),c("subject","concept","day","occurrence")))
    lab <- x[x$concept=="RENAL.CLEARANCE",][1,]
    paired <- rbind(lab,lab)
    paired$occurrence <- c(1L,2L)
    check_concept_rows(paired,sem$concepts)
    fail(check_concept_rows(transform(paired,occurrence=1L),sem$concepts),"repeated")
    fail(check_concept_rows(transform(paired,occurrence=0L),sem$concepts),"positive")
    fail(check_concept_rows(transform(paired,concept="RANDOMIZATION.ARM"),sem$concepts),"Repeat outside")
    prog <- compile_registry(reg,sem$concepts,reg$decisions)
    replay <- replay_programming(p)
    stopifnot(ncol(replay)==19, nrow(replay)==nrow(qc),
              all(replay==qc[match(replay$subject,qc$subject),names(replay)]))
    wrong <- qc
    wrong$pfs_reason[1] <- "wrong_reason"
    fail(check_derivations(prog,x,wrong),"pfs_reason")
    if (!is.null(prior)) {
      prefix <- x[as.numeric(x$calendar_day)<=prior_day,]
      rownames(prefix) <- NULL
      stopifnot(identical(prior,prefix))
    }
    prior <- x
    prior_day <- day
    if (cohort=="representative") {
      folder <- leaf("reporting",cohort,day)
      stopifnot(verify_role(folder)$level=="aggregate")
      counts <- read.csv(file.path(folder,"counts.csv"))
      stopifnot(!"subject" %in% names(counts),all(counts$n==counts$events+counts$censored),
                sum(counts$events[counts$endpoint=="PFS"])==sum(as.integer(qc$pfs_event)))
    } else {
      text <- unlist(lapply(list.files(p,full.names=TRUE),readLines))
      stopifnot(!any(grepl("NEW_THEN_DEATH|death_clock|original_node|qc_calendar|GAP_DEATH",text)))
      id <- unique(cross$subject[cross$original_subject=="NEW_THEN_DEATH"])
      path <- x[x$subject==id,]
      stopifnot(length(id)==1L,any(path$concept=="THERAPY.NEW")== (day>=105),
                any(path$value=="DEATH")== (day>=140),
                qc$pfs_day[qc$subject==id]=="84",qc$pfs_event[qc$subject==id]=="0",
                qc$pfs_reason[qc$subject==id]==if(day==84)"censored_last_assessment" else "censored_new_anticancer_tx")
    }
  }
}
stopifnot(!dir.exists(file.path(root_dir,"reporting","scenarios")))
cat("tamper",file=file.path(p,"scans.csv"),append=TRUE)
fail(verify_role(p),"differ from manifest")
cat("PASS round-trip replay, opaque keys, early cut, private QC, aggregate reporting and checksum failure\n")

req <- read_spec(file.path(here,"request.json"))
generate <- function(r,path) generate_scenario(r,path,study,k189_rules(),ct,catalog,recipes,
                                               validate_k189,verify_k189_request,k189_role_cut)
path <- tempfile()
stopifnot(generate(req,path)=="PR_TX_DEATH")
pair <- file.path(path,"agents")
for (day in c(84,105,140,210)) {
  inputs <- function(batch) read_inputs(leaf("programming",batch,day,pair))
  expected <- function(batch) read_table(file.path(leaf("qc",batch,day,pair),"expected.csv"))
  a <- expected("requested")
  b <- expected("variant")
  stopifnot(nrow(a)==10,identical(a$subject,b$subject), all(a$response=="1"),
            identical(a[grep("^(pfs|s1|s2)_",names(a))],b[grep("^(pfs|s1|s2)_",names(b))]))
  if (day<140) stopifnot(identical(inputs("requested"),inputs("variant")))
  if (day==140) stopifnot(all(a$os_event=="1"),all(b$os_event=="0"))
  if (day==210) stopifnot(all(a$os_day=="140"),all(b$os_day=="175"),all(b$pfs_day=="84"))
}
# A clinical intervention must regenerate downstream dosing, not just change
# a derived endpoint. Day zero has no measurable follow-up and still replays.
anc <- list(request_type="generate_scenario",study=study$id,seed=189,template="ANC_LOW",
            constraints=list("nadir_below_500"),variant=list(nadir_anc=500),
            requested_cases=1,data_cuts=list(0,21))
path <- tempfile()
generate(anc,path)
pair <- file.path(path,"agents")
by_batch <- function(batch,day) leaf("programming",batch,day,pair)
platinum <- function(batch) {
  x <- read_inputs(by_batch(batch,21))
  as.numeric(x$value[x$concept=="EXPOSURE.PLATINUM.DOSE" & x$day=="21"])
}
stopifnot(identical(read_inputs(by_batch("requested",0)),read_inputs(by_batch("variant",0))),
          replay_programming(by_batch("requested",0))$pfs_day=="0",
          platinum("requested")==562.5,platinum("variant")==750)
# Regenerate every recipe and verify every advertised tag against resulting data.
for (id in names(catalog$templates)) {
  entry <- catalog$templates[[id]]
  r <- list(request_type="generate_scenario",study=study$id,seed=189,template=id,
            requested_cases=1,data_cuts=list(840),constraints=entry$constraints)
  if (length(entry$targets)) r$target_rule <- entry$targets[[1]]
  plan <- scenario_plan(r,study,catalog,recipes)
  z <- simulate_cohort(study,k189_rules(),plan$batches$requested,189)
  validate_k189(z$nodes,z$edges,study)
  verify_k189_request(project_events(z$nodes),r,"requested",ct,840)
}
path <- tempfile()
r <- req
r$variant <- NULL
r$include_expected_results <- FALSE
generate(r,path)
stopifnot(!dir.exists(file.path(path,"agents","qc")),!dir.exists(file.path(path,"agents","reporting")))
invalid <- function(change, reason) {
  path <- tempfile()
  r <- req
  r[names(change)] <- change
  fail(generate(r,path),reason)
  stopifnot(!file.exists(path))
}
invalid(list(constraints=list("never_treated","crossover")),"No supported template")
invalid(list(data_cuts=list(84)),"target not exercised")
invalid(list(data_cuts=list(105,105)),"Invalid data cuts")
invalid(list(variant=list(pfs_event=1)),"forbidden")
invalid(list(variant=list(death_day=20)),"Unreachable")
invalid(list(variant=list(death_day=140L)),"changes no inputs")
invalid(list(variant=list(death_day=211)),"not observed")
invalid(list(force=list(arm="control")),"unknown request field")
cat("PASS all recipes, matched variants, request rejection, optional QC and atomic publication\n")
