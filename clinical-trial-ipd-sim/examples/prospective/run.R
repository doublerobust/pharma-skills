#!/usr/bin/env Rscript
# Rscript clinical-trial-ipd-sim/examples/prospective/run.R OUT [SEED] [HISTORY.json]
arg <- commandArgs(FALSE)
script <- sub("^--file=", "", grep("^--file=", arg, value = TRUE)[1])
example_dir <- dirname(normalizePath(script))
root <- normalizePath(Sys.getenv("STAGE1_SKILL_ROOT", file.path(example_dir, "..", "..")))
for (file in c("R/rng.R", "stage1/engine.R", "stage1/bundle.R", "stage1/review.R")) source(file.path(root,file))
for (file in c("model.R", "validate.R", "history.R", "project.R", "review.R")) source(file.path(example_dir,file))
args <- commandArgs(TRUE)
check(length(args) %in% 1:3, "Usage: run.R OUT [SEED] [HISTORY.json]")
seed <- if (length(args) >= 2) as.numeric(args[2]) else 2027L
study <- read_spec(file.path(example_dir,"study.json"))
cases <- read_spec(file.path(example_dir,"scenarios.json"))
report <- NULL
if (length(args) == 3) {
  result <- learn_history(study, args[3])
  study <- result$study
  report <- result$report
}
counts <- write_bundle(study, anc_rules(), cases, seed, args[1], validate_anc, report, export_anc,
  review = read_spec(file.path(example_dir,"review.json")), review_checks = anc_review())
cat("PASS", study$id, "seed", seed, "representative", counts$representative$subjects,
    "scenarios", counts$scenarios$subjects, "in", normalizePath(args[1]), "\n")
