#!/usr/bin/env Rscript
# Trusted runner. Never give a programming agent the parent directory.
args <- commandArgs(TRUE)
script <- sub("^--file=", "", grep("^--file=",commandArgs(FALSE),value=TRUE)[1])
here <- dirname(normalizePath(script))
source(file.path(here,"load.R"))
usage <- "agents.R catalog | impact ID [ID ...] | generate REQUEST.json OUT | verify LEAF"
check(length(args)>0,usage)
study <- k189_design()
ct <- k189_contracts(study,here)
catalog <- k189_catalog(study)
emit <- function(x) cat(jsonlite::toJSON(x,auto_unbox=TRUE,pretty=TRUE,null="null"),"\n")
switch(args[1],
  verify = {
    check(length(args)==2,usage)
    emit(verify_role(args[2]))
  },
  catalog = {
    check(length(args)==1,usage)
    emit(catalog)
  },
  impact = {
    check(length(args)>1,usage)
    changes <- args[-1]
    links <- vapply(ct$decision_links,function(d) d$id,"")
    matched <- changes %in% links
    changes[matched] <- names(links)[match(changes[matched],links)]
    emit(dependency_impact(ct$graph,changes))
  },
  generate = {
    check(length(args)==3,usage)
    generate_scenario(read_spec(args[2]),args[3],study,k189_rules(),ct,catalog,k189_recipes(),
                      validate_k189,verify_k189_request,k189_role_cut)
    emit(read_spec(file.path(args[3],"manifest.json")))
  },
  stop(usage,call.=FALSE))
