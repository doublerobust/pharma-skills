#!/usr/bin/env Rscript
# Reference replay reads one programming bundle. Emit results on stdout.
args <- commandArgs(TRUE)
script <- sub("^--file=", "", grep("^--file=",commandArgs(FALSE),value=TRUE)[1])
here <- dirname(normalizePath(script))
for (f in c("engine","bundle","review","registry","contracts","handoff"))
  source(file.path(here,paste0(f,".R")))
check(length(args)==1L,"Usage: Rscript stage1/replay.R PROGRAMMING_CUT")
write.csv(replay_programming(args[1]), row.names=FALSE)
