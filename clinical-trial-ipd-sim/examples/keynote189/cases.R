# Inputs and expected paths are distinct. Override only exogenous case inputs.
k189_cases <- function() {
  case <- function(id, source, last, force, expect, absent = character(),
                   arm = "experimental", exit = 850, death = 900, give = TRUE) {
    days <- if (last >= 21) seq(21,last,21) else numeric()
    # Keep competing stochastic intercurrent events out of a focused test.
    f <- list("treated@0" = give, "death_clock@0" = death, "lost_clock@0" = exit,
              "pd_clock@0" = 9999, "response_clock@0" = 9999)
    for (d in days) {
      f[[paste0("intolerance@",d)]] <- FALSE
      f[[paste0("crcl@",d)]] <- 88
    }
    for (key in names(force)) f[[key]] <- force[[key]]
    list(id = id, source = source, context = list(case = TRUE,tps = "NE",platinum = "CARBO",
         smoke = "NEVER",arm = arm),force = f,expect = expect,absent = as.list(absent))
  }
  list(
    case("GAP_PD","Table 11",189,
         list("bicr@42"="SD","bicr@84"="MISSED","bicr@147"="MISSED","bicr@210"="PD"),
         list("off@210"="PD"),c("study_drug@210","bicr@273")),
    case("GAP_DEATH","Table 11",147,
         list("bicr@42"="SD","bicr@84"="MISSED","bicr@147"="MISSED"),
         list("outcome@168"="DEATH"),c("study_drug@168","bicr@210"), death = 168),
    case("ONE_MISS","Table 11",126,
         list("bicr@42"="SD","bicr@84"="MISSED","bicr@147"="PD"),
         list("off@147"="PD"),"crossover@147"),
    case("NONPD_NEW","Table 11",42,
         list("bicr@42"="PR","intolerance@63"=TRUE,"bicr@84"="PR","new_tx@105"=TRUE),
         list("off@63"="AE","bicr@84"="PR","new_tx@105"=TRUE),
         c("pemetrexed@63","bicr@147","crossover@147")),
    case("NEW_THEN_DEATH","Table 11: new therapy before death",42,
         list("bicr@42"="SD","intolerance@63"=TRUE,"bicr@84"="SD","new_tx@105"=TRUE),
         list("off@63"="AE","new_tx@105"=TRUE,"outcome@140"="DEATH"),"bicr@147",death = 140),
    case("NONPD_OFF","Table 11",42,
         list("bicr@42"="SD","intolerance@63"=TRUE,"bicr@84"="SD"),
         list("off@63"="AE","outcome@100"="LOST"),"study_drug@63",exit = 100),
    case("CROSS","p77",21,
         list("bicr@42"="PD","cleared@42"=TRUE,"cross_scan@126"="PD"),
         list("off@42"="PD","crossover@42"=200,"stratum@0"="LT1_NE_CARBO_NEVER",
              "cross_dose@105"=200,"cross_scan@126"="PD"),
         c("pemetrexed@42","study_drug@42","bicr@84","cross_dose@126"),arm = "control"),
    case("NO_CROSS","p77",21,
         list("bicr@42"="PD","cleared@42"=FALSE),
         list("off@42"="PD"),"crossover@42",arm = "control"),
    case("PR_UNCONFIRMED","pp64,89",63,
         list("bicr@42"="PR","bicr@84"="PD"),
         list("off@84"="PD"),"bicr@147"),
    case("ANC_LOW","Tables 3,6",42,
         list("nadir_anc@10"=499,"crcl@21"=125,"crcl@42"=125,"bicr@42"="SD"),
         list("neutropenia@10"="ANC_LT500","platinum_mg@21"=562.5,"platinum_mg@42"=562.5,
              "study_drug@21"="PEMBRO_200MG"),exit=50),
    case("ANC_BOUNDARY","Tables 3,6",21,
         list("nadir_anc@10"=500,"crcl@21"=125),list("platinum_mg@21"=750),
         "neutropenia@10",exit=30),
    case("RENAL_RECOVERY","pp34,41,63",105,
         list("renal@0"=130,"crcl@21"=44,"crcl@42"=45,"bicr@42"="SD","bicr@84"="SD"),
         list("platinum_mg@0"=750,"chemo@21"="HOLD","chemo@42"="GIVE",
              "platinum_mg@42"=350,"chemo_no@84"=4,"chemo_no@105"=5,"bicr@42"="SD"),
         c("pemetrexed@21","platinum_mg@105"),exit = 110),
    case("RENAL_STOP","pp34,41",42,
         list("crcl@21"=44,"crcl@42"=44,"bicr@42"="SD"),
         list("chemo@42"="STOP","study_drug@42"="PEMBRO_200MG"),
         c("pemetrexed@42","pemetrexed@63","crossover@42"),exit = 60),
    case("UNTREATED","pp89-90",0,list(),
         list("off@0"="NEVER_TREATED","outcome@30"="LOST"),
         c("study_drug@0","pemetrexed@0","platinum_mg@0"),exit = 30,give = FALSE),
    case("LONG","pp15-16,63",840,
         setNames(as.list(rep("SD",12)),paste0("bicr@",c(42,84,147,210,273,336,420,504,588,672,756,840))),
         list("study_drug@714"="PEMBRO_200MG","chemo_no@735"=36,"bicr@420"="SD"),
         c("platinum_mg@84","study_drug@735","bicr@399"))
  )
}
