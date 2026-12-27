# KEYNOTE-189 prospective development fixture. Time is elapsed days from randomization.
# Public 189-12, printed pages. No observed outcome statistics or participant data.
k189_design <- function(n = 570L) {
  check(whole(n) && n > 0 && n %% 3 == 0, "Use a positive multiple of three")
  horizon <- 840L
  scans <- c(42,84,seq(147,336,63),seq(420,horizon,84))
  list(id = "KEYNOTE189_SYNTHETIC", protocol_version = "189-12_2022-05-31",
    model_version = "prospective-1.1", n = n, end_day = horizon,
    source = "https://cdn.clinicaltrials.gov/large-docs/80/NCT02578680/Prot_SAP_001.pdf",
    sha256 = "909d07cdb5631ac51002e618219a918c77671a8978169ebd351d04652c5cc74c",
    visits = lapply(sort(c(10,seq(0,horizon,21))),function(d)
      list(day = d, type = if (d == 0) "start" else if (d==10) "nadir" else
        if (d %in% scans) "image" else "cycle")),
    params = list(accrual = 365, scans = scans, horizon = horizon,
      os_months = 13, pfs_months = 6.5, hr = 0.7, loss_monthly = 0.001,
      p_response = c(control = .45, experimental = .60),
      missed = .045, early_stop = .012, renal_drop = .035, p_cross = .42),
    evidence = list(
      clarification = "Table 11, trial expert review: starting new anticancer therapy before PD or death closes first-course PFS follow-up. A later death still counts for OS.",
      fixed = "pp15-16,43 allocation, induction, maintenance. pp63-64 imaging. pp34-35,40-41 chemotherapy. p77 crossover. pp89-93 endpoints.",
      planning = "p98 planned accrual and control medians, HR, response proportions and OS dropout. No actual outcomes targeted.",
      hypothetical = "See README.md for case mix, observation, toxicity, discontinuation, transition and follow-up assumptions."),
    open_questions = c("Adjudicate same-day ties and non-evaluable scans against the supplemental SAP.",
      "No dated global unblinding switch, retreatment, full irRECIST or operational data collection."))
}

# Generate strata first. Use proportional integer rounding then permute within strata.
# This is one reproducible allocation algorithm, not a reconstruction of the IRT.
k189_roster <- function(n, seed) {
  ids <- sprintf("K%04d",seq_len(n))
  draw <- function(label, f) stage_draw(seed,paste0("roster/",label),f)
  pd <- draw("tps",function() sample(c("LT1","GE1","NE"),n,TRUE,c(.32,.62,.06)))
  plat <- draw("platinum",function() sample(c("CIS","CARBO"),n,TRUE,c(.3,.7)))
  smoke <- draw("smoke",function() sample(c("NEVER","EVER"),n,TRUE,c(.16,.84)))
  strata <- paste(ifelse(pd == "GE1","GE1","LT1_NE"),plat,smoke,sep = "_")
  groups <- split(seq_len(n),strata)
  target <- lengths(groups)*2/3
  counts <- floor(target)
  extra <- round(n*2/3 - sum(counts))
  plus <- order(-(target-counts),draw("tie",function() runif(length(groups))))[seq_len(extra)]
  counts[plus] <- counts[plus]+1
  arm <- rep("control", n)
  for (g in names(groups)) {
    idx <- groups[[g]]
    take <- draw(g,function() sample.int(length(idx),counts[g]))
    arm[idx[take]] <- "experimental"
  }
  lapply(seq_len(n), function(i) list(id = ids[i], context =
    list(tps = pd[i], platinum = plat[i], smoke = smoke[i], arm = arm[i])))
}
