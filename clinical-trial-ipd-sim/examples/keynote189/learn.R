#!/usr/bin/env Rscript
# All operations are local. Only the fictional demo makes example input data.
args <- commandArgs(TRUE)
if (sys.nframe()==0L) {
  script <- sub("^--file=", "", grep("^--file=",commandArgs(FALSE),value=TRUE)[1])
  here <- dirname(normalizePath(script))
}
source(file.path(here,"load.R"))
for (part in c("estimate","snapshots","workflow","illness"))
  source(file.path(root,"stage1","learning",paste0(part,".R")))
source(file.path(here,"learning.R"))
source(file.path(here,"learning_demo.R"))

run_learning <- function(args) {
  specs <- k189_estimands()
  if (length(args)==2 && args[1]=="demo") {
    make_demo(args[2])
  } else if (length(args)==4 && args[1]=="mechanism") {
    illness_review(learning_plan(args[2]),args[3],args[4])
  } else if (length(args)==4 && args[1]=="fit") {
    learn_fit(learning_plan(args[2]),args[3],args[4],specs,k189_frames,path_rates)
  } else if (length(args)==5 && args[1] %in% c("score","confirm")) {
    learn_score(learning_plan(args[2]),args[3],args[4],args[5],specs,k189_frames,args[1]=="confirm")
  } else if (length(args)==4 && args[1]=="compare") {
    plan <- learning_plan(args[2])
    parts <- strsplit(args[3],",",fixed=TRUE)[[1]]
    check(length(parts)==2 && parts[1]!=parts[2],"Specify two distinct cut IDs A,B")
    a <- snapshot(plan,parts[1],FALSE)
    b <- snapshot(plan,parts[2],FALSE)
    check(b$cut$day>=a$cut$day,"Comparison must be chronological")
    aa <- a$target[a$target$split!="holdout",]
    bb <- b$target[b$target$split!="holdout",]
    delta <- lock_delta(aa,bb,a$cut$day)
    nodes <- union(aa$node,bb$node)
    by_node <- setNames(lapply(nodes,function(n)
      lock_delta(aa[aa$node==n,],bb[bb$node==n,],a$cut$day)),nodes)
    learning_output(args[4],function(tmp) write_spec(list(from=parts[1],to=parts[2],
        population="development",overall=delta,by_node=by_node),file.path(tmp,"comparison.json")))
  } else if (length(args) %in% 4:6 && args[1]=="simulate") {
    accepted <- reviewed_models(args[2],args[3],specs)
    seed <- if(length(args)>=5) as.numeric(args[5]) else 189
    n <- if(length(args)>=6) as.numeric(args[6]) else 570
    study <- k189_design(n)
    rules <- fitted_k189_rules(accepted$selected)
    study$model_version <- paste(study$model_version,accepted$version,accepted$cut,
                                 accepted$decision$review_id,sep="+")
    study$evidence$learned <- accepted$decision
    ct <- k189_contracts(study,here,rules)
    write_bundle(study,rules,k189_cases(),seed,args[4],validate_k189,export=write_k189,
      roster=k189_roster(n,seed),review=read_spec(file.path(here,"review.json")),
      review_checks=k189_review(),evidence=accepted$decision,
      handoff=function(stage) {
        k189_handoff(stage,study,ct)
        check_generated_paths(stage,accepted$day)
      })
  } else stop(paste("Usage: learn.R demo OUT | fit PLAN CUT OUT | mechanism PLAN CUT OUT | score PLAN FIT NEXT OUT |",
                    "confirm PLAN FIT NEXT OUT | compare PLAN A,B OUT | simulate FIT DECISION OUT [SEED] [N]"))
  message("PASS ",args[1])
}
if (sys.nframe()==0L) run_learning(args)
