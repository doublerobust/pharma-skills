#!/usr/bin/env Rscript
# Run from repository root with Rscript clinical-trial-ipd-sim/tests/stage1.R
root <- "clinical-trial-ipd-sim"
ex <- file.path(root,"examples","prospective")
for (f in c("R/rng.R","stage1/engine.R","stage1/bundle.R","stage1/review.R")) source(file.path(root,f))
for (f in c("model.R","validate.R","history.R","project.R","review.R")) source(file.path(ex,f))
study <- read_spec(file.path(ex,"study.json"))
rules <- anc_rules()
cases <- read_spec(file.path(ex,"scenarios.json"))
fail <- function(expr, pattern) {
  message <- tryCatch({ force(expr); "" }, error = conditionMessage)
  if (!grepl(pattern, message, fixed = TRUE)) stop("Expected ", pattern, ", got ", message)
}

# Reproducibility, including changes in cohort size and unrelated stochastic branches.
set.seed(234)
before <- .Random.seed
sim <- function(model = rules, seed = 17) simulate_history(study,model,"TEST",seed)
a <- sim()
stopifnot(identical(a,sim()), !identical(a,sim(seed=18)), identical(before,.Random.seed))
fail(stage_draw(1, "error", function() {runif(1); stop("bad equation")}), "bad equation")
stopifnot(identical(before,.Random.seed))
ext <- c(list(noise = rule("screen","latent","test",function(x,d,p) rnorm(1))), rules)
extra <- sim(ext)
stopifnot(identical(project_events(a$nodes)$value, project_events(extra$nodes)$value))
study$n <- 12
run <- function(path, scenarios = cases) {
  write_bundle(study,rules,scenarios,2027,path,validate_anc,export = export_anc)
}
out <- tempfile()
run(out)
again <- tempfile()
study$n <- 15
run(again)
cohort <- function(dir) read_table(file.path(dir,"representative/nodes.csv"))
one <- cohort(out)
two <- cohort(again)
stopifnot(identical(one$value,two$value[match(one$node,two$node)]), all(one$origin == "generated"))
fail(run(out), "unused output")
bad <- cases
bad[[2]]$expect[["dose2@18"]] <- 1
failed <- tempfile()
fail(run(failed,bad), "expected")
stopifnot(!file.exists(failed))
cat("PASS stable paths, cohort separation, atomic delivery\n")

read_case <- function(name) read_table(file.path(out,"scenarios",name))
n <- read_case("nodes.csv")
e <- read_case("edges.csv")
stopifnot(nrow(read_table(file.path(out,"coverage.csv"))) == 22,
          any(e$parent == "RESTART/decision@15" & e$child == "RESTART/anc@18" & e$relation == "schedule"),
          any(e$parent == "RESTART/onset@15" & e$child == "RESTART/resolution@18"),
          !any(e$child == "RESTART/anc@15"))
day15 <- read_case("day15/episodes.csv")
day28 <- read_case("day28/episodes.csv")
stopifnot(all(day15$ongoing == "TRUE"), all(day15$end_day == ""),
          day28$end_day[day28$subject == "RESTART"] == "18",
          day28$ongoing[day28$subject == "STOP"] == "TRUE",
          !any(read_case("day15/exposure.csv")$subject == "RESTART" &
               read_case("day15/exposure.csv")$day == "18"))
observed <- read_case("provisional_events.csv")
stopifnot(!any(observed$rule %in% c("low","received")))

# The same inputs can support two reviewer calculations without committing
# to either, or changing data seen by the programmer.
register <- read_spec(file.path(ex,"review.json"))
review_run <- function(path, spec, checks = anc_review()) {
  write_bundle(study,rules,cases,2027,path,validate_anc,export = export_anc,
               review = spec, review_checks = checks)
}
reviewed <- tempfile()
review_run(reviewed, register)
meta <- read_spec(file.path(reviewed,"manifest.json"))
stopifnot(read_spec(file.path(out,"manifest.json"))$ambiguity_review$status == "not_performed",
          meta$validation == "PASS", meta$ambiguity_review$status == "needs_review",
          meta$ambiguity_review$open == 1, meta$ambiguity_review$tested == 1,
          identical(register, read_spec(file.path(reviewed,"ambiguity_review.json"))),
          file.exists(file.path(reviewed,"ambiguity_review.md")),
          identical(observed,read_table(file.path(reviewed,"scenarios/provisional_events.csv"))),
          identical(day28,read_table(file.path(reviewed,"scenarios/day28/episodes.csv"))),
          !any(grepl("review",list.files(file.path(reviewed,"scenarios"),recursive = TRUE))))
bad <- register
bad$items[[1]]$options$observed$result <- "14 days observed, ongoing"
rejected <- tempfile()
fail(review_run(rejected,bad), "differs from expected")
stopifnot(!file.exists(rejected))

check_review <- function(spec, checks = anc_review()) {
  path <- tempfile()
  dir.create(path)
  write_review(spec,checks,study,rules,observed,path)
}
bad <- register
bad$protocol_version <- "superseded"
fail(check_review(bad), "version mismatch")
bad <- register
bad$study <- "DIFFERENT_STUDY"
fail(check_review(bad), "study or protocol version mismatch")
bad <- register
bad$items <- rep(bad$items,2)
fail(check_review(bad), "duplicate review")
bad <- register
bad$items[[1]]$scenario <- "P00001"
fail(check_review(bad), "unknown or empty scenario")
bad <- register
bad$items[[1]]$selected <- "observed"
fail(check_review(bad), "open question")
bad <- register
bad$items[[1]]$options$completed$result <- bad$items[[1]]$options$observed$result
fail(check_review(bad), "does not distinguish")
fail(check_review(register,list()), "one check")
gap <- register
gap$items[[1]][c("options","scenario","history","day")] <- NULL
gap$items[[1]]$gap <- "The reporting shell is unavailable."
stopifnot(check_review(gap,list())$open == 1, check_review(gap,list())$tested == 0)
gap$items <- list()
stopifnot(check_review(gap,list())$status == "none_identified")
cat("PASS open questions, coverage gaps, protocol versions and reviewer separation\n")

row <- e[1,]
fail(validate_anc(n, e[-1,], study), "Missing lab-to-state link")
fail(validate_anc(n, e[e$relation != "schedule",], study), "Missing recheck trigger")
row$parent <- "STOP/anc@15"
fail(check_graph(n,row), "Cross-subject")
row$parent <- "BOUNDARY/received@28"
fail(check_graph(n,row), "backward")
row$parent <- "missing"
fail(check_graph(n,row), "missing node")
invalid <- rules
invalid$anc$inputs$future <- link("decision","decision")
fail(check_rules(invalid), "Cycle")
inject <- function(values) simulate_history(study,rules,"TEST",1,values)
fail(inject(list("anc@15"=2,"anc@18"=1)),"Unreachable")
fail(inject(list("dose2@15"=1,"anc@15"=2)),"Forbidden")
fail(inject(list("anc@15"=-1)),"Forbidden")
cat("PASS paths, graph integrity, intervention guards, early and final tables\n")

config <- file.path(ex,"fixtures/history.json")
fit <- learn_history(study,config)
f <- fit$study$params
prior <- study$params
unchanged <- setdiff(names(prior),c("post_mean","slope","post_sd"))
# Independently check centering and the unit crosswalk using the old export.
train <- read.csv(file.path(ex,"fixtures/old.csv"))
x <- train$ANC0 / 1000
y <- train$ANC15 / 1000
b <- cov(x,y)/var(x)
stopifnot(abs(b - f$slope) < 1e-10,
          abs(mean(y) + b * (prior$baseline_mean - mean(x)) - f$post_mean) < 1e-10,
          identical(f[unchanged],prior[unchanged]))
tmp <- tempfile()
dir.create(tmp)
stopifnot(all(file.copy(list.files(dirname(config),full.names = TRUE),tmp)))
local_config <- file.path(tmp,"history.json")
test <- read.csv(file.path(tmp,"later.csv"))
test$pre_dose <- test$pre_dose + 1
save_table(test,file.path(tmp,"later.csv"))
refit <- learn_history(study,local_config)
stopifnot(identical(f,refit$study$params),
          refit$report$fitted_score$rmse != fit$report$fitted_score$rmse)
test$participant[1] <- train$SUBJ[1]
save_table(test,file.path(tmp,"later.csv"))
fail(learn_history(study,local_config),"Overlapping")
test$participant[1] <- test$participant[2]
save_table(test,file.path(tmp,"later.csv"))
fail(learn_history(study,local_config),"unique")
cat("PASS historical unit conversion, held-out evaluation and identity checks\n")
