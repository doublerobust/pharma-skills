# Checks on the emitted data. Independent anchors below use printed pages of 189-12.
validate_k189 <- function(nodes, edges, study) {
  ids <- split(nodes, nodes$subject)
  modeled <- all(grepl("^K[0-9]+$",names(ids)))
  if (modeled) {
    arms <- nodes[nodes$rule=="arm",]
    strata <- nodes[nodes$rule=="stratum",]
    strat <- strata$value[match(arms$subject,strata$subject)]
    check(sum(arms$value=="experimental")*3 == nrow(arms)*2,"Allocation total")
    check(all(abs(tapply(arms$value=="experimental",strat,sum) -
          2*as.numeric(table(strat))/3)<1),"Stratum rounding")
  }
  for (v in ids) {
    day <- as.integer(v$day)
    get <- function(id) v$value[v$rule==id]
    days <- function(id) day[v$rule==id]
    drug <- days("study_drug")
    exposure <- days("pemetrexed")
    pd <- day_of(v,"bicr","PD")
    exit <- days("outcome")
    check(get("stratum") == paste(if(get("tps")=="GE1") "GE1" else "LT1_NE",
                                   get("platinum"),get("smoke"),sep="_"),"Stratum mapping")
    check(if (length(exit)) all(day[v$rule!="outcome"] < exit) else TRUE, "Activity after exit")
    check(length(drug)<=35 && all(drug%%21==0) && all(diff(drug)==21),"Masked drug timing")
    if (length(days("off"))) check(all(c(drug,exposure)<days("off")), "Post-stop exposure")
    check(identical(days("platinum_mg"), head(exposure,4)), "Induction mismatch")
    reduced <- any(as.numeric(get("nadir_anc"))<500)
    check(length(days("neutropenia"))==reduced,"Nadir evidence")
    multiplier <- ifelse(exposure>0 & reduced,375,500)
    check(all(as.numeric(get("pemetrexed"))==round(multiplier*as.numeric(get("bsa")),2)), "Pemetrexed dose")
    cr <- as.numeric(get("crcl"))
    check(cr[1]>=50 || !length(cr), "Screening renal eligibility")
    check(identical(exposure, days("crcl")[cr>=45]),"Renal hold")
    if (length(cr)>1) {
      bad <- which(cr<45)
      consecutive <- bad[(bad-1) %in% bad]
      if (length(consecutive)) check(length(cr) == consecutive[1] &&
        tail(get("chemo"),1)=="STOP","Persistent renal impairment")
    }
    plt <- days("platinum_mg")
    dose <- if (get("platinum")=="CIS") round(ifelse(plt>0 & reduced,56,75)*as.numeric(get("bsa")),2) else
      pmin(5*(cr[match(plt,days("crcl"))]+25),750)*ifelse(plt>0 & reduced,.75,1)
    check(all(as.numeric(get("platinum_mg"))==dose),"Platinum dose")
    scans <- days("bicr")
    new <- day_of(v,"new_tx","TRUE")
    end <- min(c(study$end_day,pd,exit-1,new-1),na.rm=TRUE)
    grid <- c(42,84,147,210,273,336,seq(420,840,84))
    check(all(scans %in% grid) && identical(as.numeric(scans),grid[grid<=end]), "Scan timing or follow-up")
    cross <- days("crossover")
    if (length(cross)) check(length(cross)==1 && get("arm")=="control" &&
      get("off")=="PD" && cross==pd && length(exposure)>0 && cross-max(exposure)>=21 &&
      get("cleared")=="TRUE" && is.na(new), "Crossover eligibility")
    if (length(days("cross_dose")) || length(days("cross_scan"))) {
      check(length(cross)==1 && all((days("cross_scan")-cross)%%84==0) &&
            length(days("cross_dose"))<35 && all(diff(c(cross,days("cross_dose")))==21),
            "Crossover schedule")
      if ("PD" %in% get("cross_scan"))
        check(all(days("cross_dose")<day_of(v,"cross_scan","PD")), "Dosing after second PD")
    }
  }
}

verify_cases <- function(a) {
  check(all(a$itt==1) && a["UNTREATED","asat"]==0 && sum(a$asat==0)==1,"ITT versus ASaT")
  # primary day/event, sensitivity 1 day/event, sensitivity 2 day/event
  expected <- list(GAP_PD = c(210,1,42,0,210,1), GAP_DEATH = c(168,1,42,0,168,1),
    NEW_THEN_DEATH = c(84,0,84,0,105,1),
    ONE_MISS = c(147,1,147,1,147,1), NONPD_NEW = c(84,0,84,0,105,1),
    NONPD_OFF = c(84,0,84,0,63,1), CROSS = c(42,1,42,1,42,1), LONG = c(840,0,840,0,840,0))
  for (id in names(expected)) {
    actual <- unlist(a[id,c("pfs_day","pfs_event","s1_day","s1_event","s2_day","s2_event")])
    check(all(actual == expected[[id]]),paste(id,"Table 11",paste(actual,collapse=" ")))
  }
  check(a["NEW_THEN_DEATH","death_after_new_tx"] && a["NEW_THEN_DEATH","os_day"]==140 &&
        a["NEW_THEN_DEATH","os_event"]==1, "Post-therapy death retained for OS")
  check(a["NONPD_NEW","response"]==1 && a["NONPD_NEW","dor_days"]==42 &&
        a["PR_UNCONFIRMED","response"]==0, "Response confirmation")
  check(a["GAP_DEATH","os_day"]==168 && a["GAP_DEATH","os_event"]==1 &&
        a["NONPD_OFF","os_day"]==100 && a["NONPD_OFF","os_event"]==0, "OS")
}
