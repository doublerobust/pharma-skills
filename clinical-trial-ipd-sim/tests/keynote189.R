# Run from repository root. No network, patient data or other trial dependencies.
root <- "clinical-trial-ipd-sim"
here <- file.path(root,"examples/keynote189")
for (f in c("R/skill_root.R","R/rng.R","stage1/engine.R","stage1/bundle.R","stage1/review.R")) source(file.path(root,f))
for (f in c("design","model","cases","pfs","project","reference","validate","review")) source(file.path(here,paste0(f,".R")))
design <- k189_design(30)
roster <- k189_roster(30,189)
stopifnot(identical(roster,k189_roster(30,189)), !identical(roster,k189_roster(30,190)))
out <- tempfile()
register <- read_spec(file.path(here,"review.json"))
counts <- write_bundle(design,k189_rules(),k189_cases(),189,out,validate_k189,
                       export = write_k189,roster = roster,review = register,review_checks = k189_review())
meta <- read_spec(file.path(out,"manifest.json"))$ambiguity_review
stopifnot(counts$representative$subjects == 30, counts$scenarios$subjects == 15,
          meta$status == "needs_review", meta$resolved == 1, meta$provisional == 2, meta$tested == 3)
read <- function(path) read.csv(file.path(out,path), stringsAsFactors = FALSE)
a <- read("scenarios/qc_calendar_84.csv")
b <- read("scenarios/qc_calendar_840.csv")
# New therapy wasn't known on day 84. Later events must not leak into the earlier cut.
stopifnot(a$s2_day[a$subject=="NONPD_NEW"]==63,b$s2_day[b$subject=="NONPD_NEW"]==105,
          a$os_event[a$subject=="GAP_DEATH"]==0,b$os_event[b$subject=="GAP_DEATH"]==1,
          a$pfs_event[a$subject=="GAP_PD"]==0,b$pfs_event[b$subject=="GAP_PD"]==1)
for (tab in c("dosing","scans","baseline","safety","followup")) {
  early <- read(paste0("representative/calendar_180/",tab,".csv"))
  final <- read(paste0("representative/calendar_840/",tab,".csv"))
  stopifnot(all(early$calendar_day<=180),
            identical(early$node,final$node[final$calendar_day<=180]))
}
v <- read("scenarios/nodes.csv")
e <- read("scenarios/edges.csv")
# Compare the same subject at each event boundary, including the later OS death.
case <- project_events(v[v$subject=="NEW_THEN_DEATH",])
item <- register$items[[1]]
check_item <- function(x) review_item(x,k189_review(),design,k189_rules(),case)
early_item <- item
early_item$day <- 105
early_events <- review_events(early_item,case,k189_rules())
stopifnot(!any(early_events$rule == "outcome"), any(early_events$rule == "new_tx"))
item$selected <- "death_overrides"
stopifnot(inherits(try(check_item(item),silent=TRUE),"try-error"))
item <- register$items[[1]]
item$decision_source <- NULL
stopifnot(inherits(try(check_item(item),silent=TRUE),"try-error"))
item <- register$items[[2]]
item$fixture[["death_clock@0"]] <- "60"
stopifnot(inherits(try(check_item(item),silent=TRUE),"try-error"))
item <- register$items[[2]]
item$fixture[["bicr@84"]] <- "SD"
stopifnot(inherits(try(check_item(item),silent=TRUE),"try-error"))
cat("PASS independent review selections, rationale and fixture boundaries\n")
at_day <- function(day) k189_cut(case, day)$answers
before <- at_day(104)
start <- at_day(105)
death <- at_day(140)
pfs_cols <- grep("^(pfs|s1|s2)_",names(start))
stopifnot(before$s2_day == 63, start$s2_day == 105, start$s2_event == 1,
          start$pfs_day == 84, start$pfs_event == 0, start$s1_day == 84, start$s1_event == 0,
          identical(start[pfs_cols],death[pfs_cols]),
          !start$death_after_new_tx, death$death_after_new_tx,
          start$os_event == 0, death$os_event == 1, death$os_day == 140)
stopifnot(any(e$parent=="GAP_DEATH/exit_day@0" & e$child=="GAP_DEATH/outcome@168"),
          !any(v$subject=="GAP_DEATH" & v$day>=168 & v$rule!="outcome"))
# Reject a real dose error even when node order is unchanged.
v$value[v$node=="RENAL_RECOVERY/platinum_mg@42"] <- "750"
stopifnot(inherits(try(validate_k189(v,e,design),silent=TRUE),"try-error"))
cat("PASS stratification, paths, dose checks, imaging, PFS, OS, response and calendar cuts\n")
