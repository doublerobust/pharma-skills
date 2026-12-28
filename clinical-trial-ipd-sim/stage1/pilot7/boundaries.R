# Trusted fixture maker. Keep these records separate from both simulated cohorts.
args <- commandArgs(TRUE)
stopifnot(length(args)==1, !file.exists(args[1]))
script <- sub("^--file=", "", grep("^--file=",commandArgs(FALSE),value=TRUE)[1])
here <- file.path(dirname(normalizePath(script)),"..","..","examples","keynote189")
source(file.path(here,"load.R"))
study <- k189_design(30)
rules <- k189_rules()
ct <- k189_contracts(study,here)
cases <- Filter(function(x) !is.null(x$fixture), read_spec(file.path(here,"review.json"))$items)
stopifnot(setequal(vapply(cases,"[[","","id"),c("PFS_DATE_TIE","PFS_NE")))
# NE is restricted to these review fixtures by the generator.
ct$semantics$concepts$TUMOR.BICR$fixture_only <- NULL
x <- do.call(rbind,lapply(cases,function(item) {
  item$fixture <- c(list("entry@0"="0","age@0"="60","sex@0"="F","arm@0"="control",
                         "ecog@0"="1","tps@0"="LT1","platinum@0"="CIS","smoke@0"="NEVER"),
                    item$fixture)
  review_events(item,NULL,rules)
}))
session <- agent_setup(args[1],ct,k189_catalog(study))
z <- k189_cut(x,210)
agent_cut(session,"boundaries",210,z$events,z$answers)
