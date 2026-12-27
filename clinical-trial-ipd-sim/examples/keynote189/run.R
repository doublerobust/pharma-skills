#!/usr/bin/env Rscript
# Rscript clinical-trial-ipd-sim/examples/keynote189/run.R OUT [SEED] [N]
args <- commandArgs(TRUE)
script <- sub("^--file=", "", grep("^--file=",commandArgs(FALSE),value=TRUE)[1])
here <- dirname(normalizePath(script))
source(file.path(here,"load.R"))
check(length(args) %in% 1:3, "Usage: run.R OUT [SEED] [N multiple of 3]")
seed <- if (length(args)>1) as.numeric(args[2]) else 189
check(whole(seed), "Enter a nonnegative integer seed")
design <- k189_design(if (length(args)>2) as.numeric(args[3]) else 570)
contracts <- k189_contracts(design,here)
counts <- write_bundle(design, k189_rules(), k189_cases(), seed, args[1],
  validate_k189, export = write_k189, roster = k189_roster(design$n,seed),
  review = read_spec(file.path(here,"review.json")), review_checks = k189_review(),
  handoff = function(stage) k189_handoff(stage,design,contracts))
cat("PASS synthetic global cohort",counts$representative$subjects,
    "scenarios",counts$scenarios$subjects,"in",normalizePath(args[1]),"\n")
