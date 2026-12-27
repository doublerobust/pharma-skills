# Protocol-defined clinical pathways with illustrative probability models.
# All times are elapsed days. Latent clock values never enter programmer tables.
k189_rules <- function() {
  initial <- "start"
  all <- c("start","cycle","image")
  later <- c("cycle","image")
  today <- function(id, rel = "derivation") link(id,rel)
  past <- function(id, rel = "sequence") link(id,rel,"prior",optional = TRUE)
  current <- function(id, rel = "decision") link(id,rel,"latest",optional = TRUE)
  maybe <- function(id, rel = "decision") link(id,rel,optional = TRUE)
  flag <- function(v) is.logical(v) && length(v) == 1 && !is.na(v)
  clock <- function(v) whole(v) && v > 0
  root <- function(fn, kind = "observation", unit = "", source = "M1", allow = NULL)
    rule(initial,kind,source,fn,unit = unit, allow = allow)
  # Independent competing exponential clocks conditional on randomized arm.
  # The minimum has the planning PFS median BEFORE scan discretization.
  clock_rule <- function(progression) {
    rule(initial, "latent", "p98/M2", function(x,d,p) {
      rate <- if (progression) 1/p$pfs_months - 1/p$os_months else 1/p$os_months
      hr <- if (x$arm == "experimental") p$hr else 1
      ceiling(rexp(1,log(2)*hr*rate/(365.25/12)))
    }, list(arm = today("arm","mechanism")), unit = "days", allow = clock)
  }
  # Initial phase only. No global unblinding date is inferred from outcomes.
  list(
    entry = root(function(x,d,p) if (isTRUE(p$person$case)) 0 else sample.int(p$accrual,1)-1,
                 unit = "calendar_day", source = "p98/M1"),
    age = root(function(x,d,p) round(clip(rnorm(1,64,9),18,85)),unit = "years"),
    sex = root(function(x,d,p) if (runif(1)<.6) "M" else "F"),
    ecog = root(function(x,d,p) rbinom(1,1,.6), source = "p29/M1"),
    tps = root(function(x,d,p) p$person$tps, source = "p43/M1"),
    platinum = root(function(x,d,p) p$person$platinum, source = "p43/M1"),
    smoke = root(function(x,d,p) p$person$smoke, source = "p43/M1"),
    stratum = rule(initial,"state","p43",function(x,d,p)
        paste(if (x$tps == "GE1") "GE1" else "LT1_NE",x$drug,x$smoke,sep = "_"),
        list(tps = today("tps"),drug = today("platinum"),smoke = today("smoke"))),
    arm = rule(initial,"decision","p43/M1",function(x,d,p) p$person$arm,
        list(stratum = today("stratum","decision"))),
    bsa = root(function(x,d,p) round(clip(rnorm(1,1.8,.18),1.3,2.4),2),unit = "m2"),
    renal = root(function(x,d,p) round(clip(rnorm(1,87,22),50,155)),unit = "mL/min",source = "p30/M3",
                 allow = function(v) whole(v) && v>=50),
    scan0 = root(function(x,d,p) "BASELINE",source = "p63/M2"),
    treated = root(function(x,d,p) runif(1)>.006,kind = "state",allow = flag),
    baseline_anc = root(function(x,d,p) round(clip(rnorm(1,4400,1200),1500,12000)),
                        unit="cells/uL",source="p30/M3"),
    death_clock = clock_rule(FALSE),
    pd_clock = clock_rule(TRUE),
    lost_clock = root(function(x,d,p) ceiling(rexp(1,-log1p(-p$loss_monthly)/(365.25/12))),
                      "latent","days","p98/M2",clock),
    exit_day = rule(initial,"latent","M2",function(x,d,p) min(x$death,x$loss),
        list(death = today("death_clock"),loss = today("lost_clock")),unit = "days",
        schedule = function(v,d,p) {
          if (v <= p$horizon) list(type = "exit",day = v,terminal = TRUE)
        }),
    response_clock = rule(initial,"latent","p98/M2", function(x,d,p) {
        if (runif(1)<p$p_response[[x$arm]]) sample(c(42,84,147),1,prob = c(.6,.3,.1)) else 9999
      },list(arm = today("arm","mechanism")),unit = "days",allow = clock),
    # After non-PD discontinuation keep assessing until a study-defined stop.
    bicr = rule("image","observation","pp63-64/M2",function(x,d,p) {
        if (runif(1)<p$missed) "MISSED" else if (x$pd<=d) "PD" else
          if (x$pr<=d) "PR" else "SD"
      },list(pd = past("pd_clock","evidence"),pr = past("response_clock","evidence"),
             previous = past("bicr"),new = past("new_tx")),
      when = function(x,d,p) !identical(x$previous,"PD") && !isTRUE(x$new),
      allow = function(v) v %in% c("SD","PR","MISSED","PD")),
    site = rule("image","observation","pp63-68/M2",function(x,d,p) x$central,
      list(central = maybe("bicr","sequence")),when = function(x,d,p)
        !is.null(x$central) && x$central != "MISSED",
      allow = function(v) v %in% c("SD","PR","PD")),
    # A non-PD permanent stop is distinguished from a temporary component hold.
    intolerance = rule(later,"state","M3",function(x,d,p) runif(1)<p$early_stop,
      list(stop = past("off"),pd = current("bicr"),treated = past("treated")),
      when = function(x,d,p) x$treated && is.null(x$stop) && !identical(x$pd,"PD"),allow = flag),
    ae = rule(later,"episode_start","M3",function(x,d,p) "INTOLERANCE",
      list(flag = maybe("intolerance","evidence")),when = function(x,d,p) isTRUE(x$flag)),
    off = rule(all,"decision","pp16,64,77/M3",function(x,d,p) {
        if (!x$treated) "NEVER_TREATED" else if (identical(x$pd,"PD")) "PD" else "AE"
      },list(stop = past("off"),treated = current("treated"),pd = current("bicr"),
             toxicity = maybe("ae")),
      when = function(x,d,p) is.null(x$stop) &&
        (!x$treated || identical(x$pd,"PD") || !is.null(x$toxicity))),
    # New non-study treatment. Same-day scans precede dosing. Do not start on scan days.
    new_tx = rule("cycle","decision","p64/M4",function(x,d,p) runif(1)<.24,
      list(stop = past("off"),previous = past("new_tx"),pd = past("bicr")),
      when = function(x,d,p) identical(x$stop,"AE") && !isTRUE(x$previous) &&
        !identical(x$pd,"PD"),allow = flag),
    crcl = rule(all,"observation","pp30,41/M3",function(x,d,p) {
        if (d == 0) x$ref else if (runif(1)<p$renal_drop) sample(30:44,1)
        else round(clip(x$ref + rnorm(1,0,9),45,160))
      },list(ref = current("renal","mechanism"),stop = current("off"),prev = past("chemo")),
      when = function(x,d,p) is.null(x$stop) && !identical(x$prev,"STOP"),
      unit = "mL/min",allow = function(v) whole(v) && v>0),
    chemo = rule(all,"decision","p41",function(x,d,p) {
        if (x$result>=45) "GIVE" else if (identical(x$prev,"HOLD")) "STOP" else "HOLD"
      },list(result = maybe("crcl"),prev = past("chemo")),
      when = function(x,d,p) !is.null(x$result)),
    chemo_no = rule(all,"state","p15/M3",function(x,d,p)
        if (is.null(x$n)) 1 else x$n+1,
      list(action = maybe("chemo"),n = past("chemo_no")),
      when = function(x,d,p) identical(x$action,"GIVE")),
    study_drug = rule(all,"exposure","pp15-16,34",function(x,d,p)
        if (x$arm == "experimental") "PEMBRO_200MG" else "SALINE",
      list(arm = current("arm"),stop = current("off")),
      when = function(x,d,p) is.null(x$stop) && d < 35*21),
    # A focused Table 6 pathway. Fixed platelets >=50k, afebrile and recovered
    # by the next cycle. Assess only the first induction nadir in this fixture.
    nadir_anc = rule("nadir","observation","M3",function(x,d,p)
        if (isTRUE(p$person$case)) 1600 else round(max(50,x$bl*.42 + rnorm(1,0,660))),
      list(bl=past("baseline_anc","mechanism"),dose=past("pemetrexed","sequence")),
      when=function(x,d,p) !is.null(x$dose), unit="cells/uL", allow=function(v) whole(v)),
    neutropenia = rule("nadir","episode_start","p40/M3",function(x,d,p) "ANC_LT500",
      list(lab=maybe("nadir_anc","evidence")),when=function(x,d,p) !is.null(x$lab) && x$lab<500),
    reduction = rule("nadir","decision","pp34-35,40/M3",function(x,d,p) as.integer(x$lab<500),
      list(lab=maybe("nadir_anc"),ae=maybe("neutropenia")),when=function(x,d,p) !is.null(x$lab)),
    pemetrexed = rule(all,"exposure","pp34-35",function(x,d,p)
        round((if (isTRUE(x$reduced==1)) 375 else 500)*x$bsa,2),
      list(n = maybe("chemo_no"),bsa = current("bsa","derivation"),reduced = past("reduction","decision")),
      when = function(x,d,p) !is.null(x$n),unit = "mg"),
    platinum_mg = rule(all,"exposure","pp15,34-35",function(x,d,p) {
        reduced <- isTRUE(x$reduced==1)
        if (x$drug == "CIS") round((if (reduced) 56 else 75)*x$bsa,2)
        else (if (reduced) 3.75 else 5)*min(150,x$renal+25)
      },
      list(n = maybe("chemo_no"),drug = current("platinum"),bsa = current("bsa","derivation"),
           renal = maybe("crcl","derivation"),reduced = past("reduction","decision")),
      when = function(x,d,p) !is.null(x$n) && x$n<=4,unit = "mg"),
    # Screen on PD day. All other eligibility conditions assumed met unless indicated.
    cleared = rule("image","state","p77/M4",function(x,d,p) runif(1)<p$p_cross,
      list(arm = past("arm"),reason = maybe("off"),last = past("chemo"),site = maybe("site")),
      when = function(x,d,p) x$arm == "control" && identical(x$reason,"PD") &&
        identical(x$site,"PD") && identical(x$last,"GIVE"),allow = flag),
    crossover = rule("image","exposure","p77/M4",function(x,d,p) 200,
      list(eligible = maybe("cleared"),prior_chemo = past("pemetrexed")),
      when = function(x,d,p) isTRUE(x$eligible) && !is.null(x$prior_chemo),unit = "mg"),
    # Open-label crossover has its own clock. Never feed these images into first-course PFS.
    cross_start = rule("image","state","pp65,77",function(x,d,p) d,
      list(first = maybe("crossover","sequence")),when = function(x,d,p) !is.null(x$first)),
    cross_scan = rule(later,"observation","p65/M4",function(x,d,p)
        if (runif(1)<.28) "PD" else "SD",
      list(start = past("cross_start"),previous = past("cross_scan")),
      when = function(x,d,p) !is.null(x$start) && (d-x$start)%%84==0 &&
        !identical(x$previous,"PD"),allow = function(v) v %in% c("SD","PD")),
    cross_dose = rule(later,"exposure","p16/M4",function(x,d,p) 200,
      list(start = past("cross_start"),scan = current("cross_scan")),
      when = function(x,d,p) !is.null(x$start) && d-x$start < 35*21 &&
                              !identical(x$scan,"PD"),unit = "mg"),
    outcome = rule("exit","observation","p89/M2",function(x,d,p)
        if (x$death == d) "DEATH" else "LOST",
      list(death = past("death_clock","evidence"),loss = past("lost_clock","evidence")))
  )
}
