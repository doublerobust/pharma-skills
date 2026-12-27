# Run from repository root. No network, patient data or other trial dependencies.
root <- "clinical-trial-ipd-sim"
here <- file.path(root,"examples/keynote189")
for (f in c("R/skill_root.R","R/rng.R","stage1/engine.R","stage1/bundle.R")) source(file.path(root,f))
for (f in c("design","model","cases","pfs","project","reference","validate")) source(file.path(here,paste0(f,".R")))
design <- k189_design(30)
roster <- k189_roster(30,189)
stopifnot(identical(roster,k189_roster(30,189)), !identical(roster,k189_roster(30,190)))
out <- tempfile()
counts <- write_bundle(design,k189_rules(),k189_cases(),189,out,validate_k189,
                       export = write_k189,roster = roster)
stopifnot(counts$representative$subjects == 30)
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
stopifnot(any(e$parent=="GAP_DEATH/exit_day@0" & e$child=="GAP_DEATH/outcome@168"),
          !any(v$subject=="GAP_DEATH" & v$day>=168 & v$rule!="outcome"))
# Reject a real dose error even when node order is unchanged.
v$value[v$node=="RENAL_RECOVERY/platinum_mg@42"] <- "750"
stopifnot(inherits(try(validate_k189(v,e,design),silent=TRUE),"try-error"))
cat("PASS stratification, paths, dose checks, imaging, PFS, OS, response and calendar cuts\n")
