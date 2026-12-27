# Run from repository root with Rscript --vanilla clinical-trial-ipd-sim/tests/learning.R
here <- "clinical-trial-ipd-sim/examples/keynote189"
source(file.path(here,"learn.R"))
reject <- function(expr,pattern) {
  msg <- tryCatch({force(expr); ""},error=conditionMessage)
  if (!grepl(pattern,msg,fixed=TRUE)) stop("Expected failure: ",pattern,"; got ",msg)
}
place <- tempfile("private test ")
dir.create(place)
path <- function(...) file.path(place,...)
run <- function(...) run_learning(c(...))
run("demo",path("demo"))
cfg <- path("demo","plan.json")
plan <- learning_plan(cfg)
a <- snapshot(plan,"A")
fit <- path("fit")
specs <- k189_estimands()
run("fit",cfg,"A",fit)
model <- load_equations(fit,specs)
reg <- read_spec(file.path(fit,"refinements.json"))
stopifnot(reg$nodes$renal$recommendation=="updated_lag",
          reg$nodes$scan$recommendation=="updated_gap",
          reg$nodes$scan$comparisons$updated_combined$decision=="retain_comparator",
          reg$paired_read_audit$discordant>0)
# The lab masses integrate to one, including both boundary bins.
for (family in c("normal","student5")) {
  masses <- lab_mass(45:160,100,7,family)
  stopifnot(abs(sum(masses)-1)<1e-12,all(masses>=0))
}
# Independent direct evaluations at known parents.
frame <- k189_frames(a$target)
f <- frame$renal
m <- model$models$renal$updated_lag
coef <- unlist(m$theta)
p <- predict_equation(specs$renal,m,f)$mu
stopifnot(all.equal(p,plogis(coef[1]+coef[2]*f$base+coef[3]*f$low),check.attributes=FALSE),
          identical(paired_gain(c(1,1,2,2),c(1,1,3,3))$se,1))
run("compare",cfg,"A,A_back",path("gap"))
stopifnot(read_spec(path("gap","comparison.json"))$overall$revised==1)
run("score",cfg,fit,"B",path("next"))
run("confirm",cfg,fit,"C",path("confirm"))
stopifnot(read_spec(path("next","replay.json"))$changes$revised==1,
          read_spec(path("confirm","replay.json"))$population=="holdout")
sc <- read.csv(path("next","scores.csv"))
ss <- sc[sc$node=="scan" & sc$group=="all",]
stopifnot(ss$log_loss[ss$model=="updated_gap"] < ss$log_loss[ss$model=="updated_rate"])
reject(run("score",cfg,fit,"A",path("bad")),"not later")
# Use the template only as a fixture. A real reviewer makes this decision separately.
draft <- file.path(fit,"approval.template.json")
reject(run("simulate",fit,draft,path("no"),"189","30"),"Explicit review")
dec <- read_spec(draft)
dec$approved <- TRUE
dec$review_id <- "FictionalTest"
dec$note <- "do_not_export_this_note"
write_spec(dec,path("ok.json"))
run("simulate",fit,path("ok.json"),path("simulation"),"189","30")
nodes <- read_table(path("simulation","representative","nodes.csv"))
edges <- read_table(path("simulation","representative","edges.csv"))
stopifnot(any(edges$role=="previous_lab"),any(edges$parent %in% nodes$node[nodes$rule=="crcl"] &
            edges$child %in% nodes$node[nodes$rule=="crcl"]),
          file.exists(path("simulation","trajectory_checks.csv")),
          !any(grepl("do_not_export",readLines(path("simulation","study.json")))))
dec$selected$scan <- "updated_combined"
dec$selected$therapy <- "updated_elapsed"
write_spec(dec,path("other.json"))
rules <- fitted_k189_rules(reviewed_models(fit,path("other.json"),specs)$selected)
stopifnot(rules$bicr$inputs$off$scope=="prior",rules$new_tx$inputs$stopped$scope=="prior")
dec$selected$scan <- "invented"
write_spec(dec,path("other.json"))
reject(reviewed_models(fit,path("other.json"),specs),"Unknown candidate")
cat("PASS known signals, paired comparisons, lock replay, reviewed graph and full synthesis\n")

# No future values, target holdout or historical validation patients in fitting.
p0 <- plan
s <- snapshot(plan,"A_back")
raw <- read_table(path("demo","fictional_final.csv"))
ever <- as.numeric(raw$entry)+as.numeric(raw$day)
mask <- (ever>280 | raw$split=="holdout") & raw$node=="scan"
raw$value[mask] <- 1-as.numeric(raw$value[mask])
save_table(raw,path("demo","altered.csv"))
p0$cuts$A_back$file <- "altered.csv"
stopifnot(identical(fit_fingerprint(s),fit_fingerprint(snapshot(p0,"A_back"))))
x <- a$target
x$split[1] <- if(x$split[1]=="holdout") "train" else "holdout"
reject(lock_delta(a$target,x,280),"split changed")
bad <- read_spec(cfg)
bad$masked <- FALSE
write_spec(bad,path("bad.json"))
reject(learning_plan(path("bad.json")),"Confirm authorization")
bad_csv <- function(x) {
  save_table(x,path("bad.csv"))
  read_opportunities(place,"bad.csv",280)
}
src <- a$target[opportunity_columns]
reject(bad_csv(rbind(src,src[1,])),"Duplicate")
reject(bad_csv(transform(src,arm="masked")),"seven masked columns")
reject(bad_csv(transform(src,day=888)),"beyond its cutoff")
reject(bad_csv(transform(src,status="unknown")),"blank unobserved")
tamper <- p0
tamper$cuts$A$history <- tamper$cuts$A$file
reject(snapshot(tamper,"A"),"Overlapping")
p0$cuts$A$history <- ""
p0$cuts$A$history_version <- "none"
p0$history_weight <- 0
p0$min_subjects <- 10000
learn_fit(p0,"A",path("limited"),specs,k189_frames,path_rates)
low <- read_spec(path("limited","refinements.json"))
zero <- load_equations(path("limited"),specs)$models
stopifnot(low$nodes$renal$recommendation=="protocol",
          identical(zero$scan$target_gap$theta,zero$scan$updated_gap$theta))
# Unknown previous assessments cannot be coded as a negative or imputed from the future.
tiny <- a$target[a$target$node=="scan",][1:3,]
tiny$id <- "TEST"
tiny$day <- c(42,84,147)
tiny$value <- c(NA,1,0)
tiny$status <- c("unknown","observed","observed")
small <- k189_frames(tiny)
stopifnot(nrow(small$scan)==1,small$scan$gap==1)
for (d in c(fit,path("next"),path("confirm"))) {
  output <- unlist(lapply(list.files(d,full.names=TRUE),readLines))
  stopifnot(!any(grepl('"(T|H)[0-9]+"|fictional_final.csv|fictional_lock.csv',output)))
}
cat(" ",file=file.path(fit,"equations.json"),append=TRUE)
reject(load_equations(fit,specs),"Fit evidence changed")
cat("PASS data contract, chronology, no borrowing, sparse validation, privacy and stale evidence\n")

# For common death hazard, P(alive at t) = exp(-b*t) independently of progression.
q <- data.frame(left=c(0,0,5,5),positive=c(NA,NA,12,12),end=rep(30,4),death=c(0,1,0,1))
a <- .02
b <- .01
pr <- exp(-illness_loss(q,c(a,b)))
p <- exp(-30*b)
stopifnot(all.equal(pr,c(p,b*p,p*(exp(-5*a)-exp(-12*a)),b*p*(exp(-5*a)-exp(-12*a)))))
# At equal total exit rates the apparent singularity is removable.
p_equal <- exp(-illness_loss(q,c(a,b,a+b)))
stopifnot(all.equal(p_equal[3],a*7*exp(-(a+b)*30)))
# Independently integrate over latent onset under unequal death hazards.
after <- .08
mix <- integrate(function(s) a*exp(-(a+b)*s)*exp(-after*(30-s)),0,30)$value
stopifnot(all.equal(exp(-illness_loss(q,c(a,b,after)))[1:2],
                    c(exp(-30*(a+b))+mix,b*exp(-30*(a+b))+after*mix)))
run("mechanism",cfg,"A",path("latent"))
evidence <- read_spec(path("latent","mechanism.json"))
stopifnot(evidence$action=="review_progression_dependent_mortality",
          evidence$different_death_rates$death_after>evidence$different_death_rates$death_before)
cat("PASS latent likelihood checks, interval detection and mechanism signal\n")

rows <- data.frame(id="CASE",split="train",entry=0,day=c(0,21,42),calendar=c(0,21,42),
                   node="renal",status=c("observed","unknown","observed"),value=c(100,NA,50))
stopifnot(!nrow(k189_frames(rows)$level),!nrow(k189_frames(rows)$renal))
premature <- read_spec(cfg)
premature$cuts[[1]]$history_available <- 281
write_spec(premature,path("late.json"))
reject(learning_plan(path("late.json")),"Historical release unavailable")
# Historical calendar origin differs from target. Apply only its own cutoff.
stopifnot(any(snapshot(plan,"A")$history$calendar>280))
hist_cut <- plan
hist_cut$cuts$A$history_day <- 200
reject(snapshot(hist_cut,"A"),"beyond its cutoff")
hist_cut$cuts$A$history_mode <- "reconstructed"
source_a <- snapshot(hist_cut,"A")
stopifnot(max(source_a$history$calendar)<=200)
z <- read_table(path("demo","fictional_history.csv"))
z$value[as.numeric(z$day)>200 & z$node=="scan"] <- "0"
save_table(z,path("demo","history_alt.csv"))
hist_cut$cuts$A$history <- "history_alt.csv"
stopifnot(identical(fit_fingerprint(source_a),fit_fingerprint(snapshot(hist_cut,"A"))))
cat("PASS separate release calendars and unavailable lag guard\n")

# A single process can be piloted without imaging or therapy data.
save_table(src[src$node=="renal",],path("demo","renal_only.csv"))
p0$cuts$A$file <- "renal_only.csv"
learn_fit(p0,"A",path("renal_only"),specs,k189_frames,path_rates)
rr <- read_spec(path("renal_only","refinements.json"))
stopifnot(rr$nodes$scan$recommendation=="protocol",
          rr$nodes$scan$validation_opportunities==0,
          file.exists(path("renal_only","review.md")))
cat("PASS single-process fitting and private report\n")
