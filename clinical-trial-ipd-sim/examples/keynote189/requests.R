# Reuse the reviewed upstream interventions. Add a combination that is absent
# from the original 15 paths without changing the standard regression cohort.
k189_recipes <- function() {
  recipes <- k189_cases()
  names(recipes) <- vapply(recipes,function(x) x$id,"")
  pr <- recipes$NONPD_NEW
  pr$id <- "PR_TX_DEATH"
  pr$force[["death_clock@0"]] <- 140
  recipes[[pr$id]] <- pr
  recipes
}

k189_catalog <- function(study) {
  recipe <- function(tags=character(),targets=character())
    list(constraints=as.list(tags),targets=as.list(targets))
  pr <- "documented_partial_response"
  off <- "treatment_discontinuation_due_to_AE"
  tx <- "new_therapy_before_progression"
  death <- "death_after_new_therapy"
  templates <- list(
    GAP_PD=recipe("progression_after_two_missed","S1.GAP"),
    GAP_DEATH=recipe("death_after_two_missed","S1.GAP"),
    ONE_MISS=recipe("progression_after_one_missed"),
    NONPD_NEW=recipe(c(pr,off,tx),c("PFS.NEW_TX","PR.CONFIRMED")),
    NEW_THEN_DEATH=recipe(c(off,tx,death),"PFS.NEW_TX"),
    NONPD_OFF=recipe(off),
    CROSS=recipe("crossover"),
    NO_CROSS=recipe("progression_without_crossover"),
    PR_UNCONFIRMED=recipe(c(pr,"unconfirmed_partial_response")),
    ANC_LOW=recipe("nadir_below_500"),
    ANC_BOUNDARY=recipe("nadir_at_500"),
    RENAL_RECOVERY=recipe("renal_restart"),
    RENAL_STOP=recipe("renal_stop"),
    UNTREATED=recipe("never_treated"),
    LONG=recipe("completed_35_administrations"),
    PR_TX_DEATH=recipe(c(pr,off,tx,death),c("PFS.NEW_TX","PR.CONFIRMED")))
  input <- function(key, min, max) list(key=key,min=min,max=max)
  list(study=study$id,model_version=study$model_version,max_cases=1000L,templates=templates,
       targets=as.list(c("PFS.NEW_TX","PR.CONFIRMED","S1.GAP")),
       inputs=list(death_day=input("death_clock@0",1,study$end_day),
                   loss_day=input("lost_clock@0",1,study$end_day),
                   nadir_anc=input("nadir_anc@10",0,100000),
                   crcl_day21=input("crcl@21",1,500)))
}

# Reject even a matched recipe if the requested facts do not hold by the final
# supplied cut. A paired variant may deliberately leave the original branch.
verify_k189_request <- function(events, req, name, ct, day) {
  v <- k189_cut(events,day)$events
  check(length(unique(v$subject))==req$requested_cases,"Missing requested subjects")
  for (x in split(v,v$subject)) {
    get_day <- function(rule,value=NULL) day_of(x,rule,value)
    death <- get_day("outcome","DEATH")
    tx <- get_day("new_tx","TRUE")
    pd <- get_day("bicr","PD")
    nadir <- as.numeric(x$value[x$rule=="nadir_anc"][1])
    changes <- if (name=="variant") req$variant else req$inputs
    observed <- list(death_day=death,loss_day=get_day("outcome","LOST"),nadir_anc=nadir,
                     crcl_day21=as.numeric(x$value[x$rule=="crcl" & x$day==21][1]))
    for (field in names(changes))
      check(observed[[field]] == changes[[field]], paste("Input not observed through last cut",field))
    if (name=="variant") next
    x$concept <- unname(ct$ids[x$rule])
    facts <- derive_subject(ct$compiled,x,day,return_facts=TRUE)
    if (!is.null(req$target_rule))
      check(facts[[req$target_rule]]==1, "Requested target not exercised")
    missed <- sum(x$rule=="bicr" & x$value=="MISSED")
    flags <- c(documented_partial_response=!is.na(get_day("bicr","PR")),
      treatment_discontinuation_due_to_AE=!is.na(get_day("off","AE")),
      new_therapy_before_progression=!is.na(tx) && (is.na(pd) || tx<pd),
      death_after_new_therapy=!is.na(tx) && !is.na(death) && death>tx,
      progression_after_two_missed=!is.na(pd) && missed==2,
      death_after_two_missed=!is.na(death) && missed==2,
      progression_after_one_missed=!is.na(pd) && missed==1,
      crossover=!is.na(get_day("crossover")),
      progression_without_crossover=!is.na(pd) && is.na(get_day("crossover")),
      unconfirmed_partial_response=!is.na(get_day("bicr","PR")) && facts$PR.CONFIRMED==0,
      nadir_below_500=nadir<500, nadir_at_500=nadir==500,
      renal_restart=any(x$rule=="chemo" & x$value=="GIVE" & x$day>get_day("chemo","HOLD")),
      renal_stop=!is.na(get_day("chemo","STOP")),
      never_treated=!is.na(get_day("off","NEVER_TREATED")),
      completed_35_administrations=sum(x$rule=="study_drug")==35)
    check(all(flags[unlist(req$constraints)]),"Requested constraint missing through last cut")
  }
}
