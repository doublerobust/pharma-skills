# 'here' points to the study directory, whether bundled or copied.
root <- normalizePath(Sys.getenv("STAGE1_SKILL_ROOT",file.path(here,"..","..")))
for (file in c("R/skill_root.R","R/rng.R","stage1/engine.R","stage1/bundle.R",
               "stage1/review.R","stage1/impact.R","stage1/registry.R","stage1/contracts.R",
               "stage1/handoff.R","stage1/requests.R")) source(file.path(root,file))
for (file in c("design","model","cases","pfs","project","reference","validate","review",
               "requests","handoff")) source(file.path(here,paste0(file,".R")))
