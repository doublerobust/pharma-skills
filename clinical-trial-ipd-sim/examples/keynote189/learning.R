# The opportunity definitions, candidate parents and generator changes travel together.
# Live subject records are never passed to the graph runner.
k189_estimands <- function() {
  option <- function(kind,terms=character(),parents=character(),family="logit")
    list(kind=kind,terms=terms,parents=parents,family=family)
  rate <- option("parameter")
  list(
    renal=list(type="binary",rate=.035,rule="crcl",
      choices=list(rate=rate,
        baseline=option("function","base","renal"),
        lag=option("dependency",c("base","low"),c("renal","prior crcl")),
        curved=option("function",c("base","low","base2"),c("renal","prior crcl"))),
      alternatives=c("selective retesting","prior hold","persistent patient susceptibility")),
    level=list(type="lab",rule="crcl",
      choices=list(
        rate=option("parameter","base","renal","normal"),
        tails=option("distribution","base","renal","student5"),
        lag=option("dependency",c("base","lag"),c("renal","prior crcl"),"normal"),
        heavy_lag=option("distribution",c("base","lag"),c("renal","prior crcl"),"student5")),
      alternatives=c("unequal cycle spacing","renal measurement method","informative stopping")),
    scan=list(type="binary",rate=.045,rule="bicr",
      choices=list(rate=rate,
        time=option("function","time","day"),
        gap=option("dependency",c("time","gap"),c("day","prior bicr")),
        stop=option("dependency",c("time","off"),c("day","prior off")),
        combined=option("dependency",c("time","gap","off"),c("day","prior bicr","prior off")),
        link=option("function",c("time","gap","off"),c("day","prior bicr","prior off"),"cloglog")),
      alternatives=c("assessment no longer required","vendor delivery lag","site or health status")),
    therapy=list(type="binary",rate=.24,rule="new_tx",
      choices=list(rate=rate,
        elapsed=option("dependency","since","prior AE stop day"),
        nonlinear=option("function",c("since","early"),"prior AE stop day")),
      alternatives=c("opportunity grid mismatch","competing progression","follow-up loss"))
  )
}

renal_inputs <- function(baseline,prior) {
  z <- (baseline-85)/20
  data.frame(base=z,base2=z^2,low=as.numeric(prior<45),lag=(prior-85)/20)
}
scan_inputs <- function(day,previous,discontinued)
  data.frame(time=log1p(day/84),gap=as.numeric(previous),off=as.numeric(discontinued))
therapy_inputs <- function(elapsed)
  data.frame(since=log1p(elapsed/21),early=as.numeric(elapsed<=42))

# Strictly earlier events. The submitted opportunity list must include negative outcomes.
k189_frames <- function(x) {
  observed <- x$status=="observed"
  a <- x[observed,]
  stop_rows <- a[a$node=="stop",]
  check(!anyDuplicated(stop_rows$id),"Supply one first-course non-PD AE stop")
  a$stop_day <- stop_rows$day[match(a$id,stop_rows$id)]
  lagged <- function(d) {
    prev <- c(NA_real_,d$value)[seq_len(nrow(d))]
    prev[!duplicated(d$id)] <- NA_real_
    prev
  }
  keys <- c("id","split","entry","day","calendar")
  frame <- function(d,y,features)
    data.frame(d[,keys,drop=FALSE],y=y,features,row.names=NULL)
  renal <- x[x$node=="renal" & x$status!="ineligible",]
  baseline <- renal[renal$day==0 & renal$status=="observed",]
  ref <- baseline$value[match(renal$id,baseline$id)]
  check(!anyNA(ref),"Each renal series needs an observed day-zero baseline")
  f <- renal_inputs(ref,lagged(renal))
  post <- renal$day>0 & renal$status=="observed" & !is.na(f$lag)
  low <- frame(renal,as.numeric(renal$value<45),f)[post,]
  level <- frame(renal,pmin(160,round(renal$value)),f)[post & renal$value>=45,]
  # An unknown previous assessment is not a confirmed non-miss. Drop its immediate
  # successor from the common comparison set. No later outcome fills that gap.
  scan <- x[x$node=="scan" & x$status!="ineligible",]
  prior <- lagged(scan)
  prior[!duplicated(scan$id)] <- 0
  off <- stop_rows$day[match(scan$id,stop_rows$id)]
  sc <- frame(scan,scan$value,scan_inputs(scan$day,prior==1,!is.na(off) & off<scan$day))
  sc <- sc[scan$status=="observed" & !is.na(prior),]
  therapy <- a[a$node=="therapy",]
  check(all(!is.na(therapy$stop_day) & therapy$day>therapy$stop_day),
        "Therapy opportunity requires an earlier AE stop")
  first <- therapy[therapy$value==1,]
  check(!anyDuplicated(first$id) && !any(therapy$day>first$day[match(therapy$id,first$id)],na.rm=TRUE),
        "Therapy opportunities must end at first start")
  tx <- frame(therapy,therapy$value,therapy_inputs(therapy$day-therapy$stop_day))
  list(renal=low,level=level,scan=sc,therapy=tx)
}

# Replace only conditional draws. Existing activation, forced interventions, deterministic
# decisions and analysis rules still run in the original engine.
fitted_k189_rules <- function(selected) {
  specs <- k189_estimands()
  rules <- k189_rules()
  active <- function(node) !is.null(selected[[node]]) && selected[[node]]$id!="protocol"
  depends <- function(node,terms) active(node) &&
    any(specs[[node]]$choices[[selected[[node]]$choice]]$terms %in% terms)
  draw <- function(node,d) predict_equation(specs[[node]],selected[[node]],d)
  if (active("renal") || active("level")) {
    r <- rules$crcl
    if (depends("renal","low") || depends("level","lag"))
      r$inputs$previous_lab <- link("crcl","sequence","prior",TRUE)
    r$source <- "Fitted renal opportunity model"
    r$compute <- function(x,d,p) {
      if (d==0) return(x$ref)
      f <- renal_inputs(x$ref,if(is.null(x$previous_lab)) x$ref else x$previous_lab)
      risk <- if(active("renal")) draw("renal",f)$mu else p$renal_drop
      if (runif(1)<risk) return(sample(30:44,1))
      if (!active("level")) return(round(clip(x$ref+rnorm(1,0,9),45,160)))
      q <- draw("level",f)
      z <- if (selected$level$family=="student5") rt(1,5) else rnorm(1)
      round(clip(q$mu+q$scale*z,45,160))
    }
    rules$crcl <- r
  }
  if (active("scan")) {
    original <- rules$bicr$compute
    if (depends("scan","off")) rules$bicr$inputs$off <- link("off","sequence","prior",TRUE)
    rules$bicr$compute <- function(x,d,p) {
      p$missed <- draw("scan",scan_inputs(d,identical(x$previous,"MISSED"),
                                          identical(x$off,"AE")))$mu
      original(x,d,p)
    }
    rules$bicr$source <- "Fitted missed assessment model"
  }
  if (active("therapy")) {
    if (depends("therapy","since")) {
      stopped <- rule(rules$off$on,"state","First non-PD AE stop day",function(x,d,p) d,
        list(reason=link("off","sequence",optional=TRUE)),unit="days",
        when=function(x,d,p) identical(x$reason,"AE"))
      rules <- append(rules,list(stop_day=stopped),after=match("off",names(rules)))
      rules$new_tx$inputs$stopped <- link("stop_day","sequence","prior",TRUE)
    }
    rules$new_tx$source <- "Fitted new therapy model"
    rules$new_tx$compute <- function(x,d,p) {
      gap <- if (is.null(x$stopped)) 0 else d-x$stopped
      runif(1)<draw("therapy",therapy_inputs(gap))$mu
    }
  }
  check_rules(rules)
  rules
}

# Same definitions for the development validation subjects and unforced simulations.
path_rates <- function(z) {
  rate <- function(label,d,eligible) {
    x <- d[eligible,]
    data.frame(pattern=label,patients=length(unique(x$id)),opportunities=nrow(x),
               events=sum(x$y),rate=if(nrow(x)) mean(x$y) else NA_real_)
  }
  r <- z$renal
  s <- z$scan
  t <- z$therapy
  rbind(rate("low_after_low",r,r$low==1),rate("low_after_normal",r,r$low==0),
        rate("miss_after_miss",s,s$gap==1),rate("miss_without_prior_miss",s,s$gap==0),
        rate("miss_after_stop",s,s$off==1),rate("start_within_42d_per_opportunity",t,t$early==1),
        rate("start_later_per_opportunity",t,t$early==0))
}

check_generated_paths <- function(stage,cut) {
  x <- read_table(file.path(stage,"representative","nodes.csv"))
  entries <- x[x$rule=="entry",]
  x <- x[x$rule %in% c("crcl","new_tx","bicr") | (x$rule=="off" & x$value=="AE"),]
  x$day <- as.numeric(x$day)
  x$entry <- as.numeric(entries$value[match(x$subject,entries$subject)])
  x$calendar <- x$entry+x$day
  x <- x[x$calendar<=cut,]
  val <- as.numeric(x$value %in% c("TRUE","MISSED","AE"))
  renal <- x$rule=="crcl"
  val[renal] <- as.numeric(x$value[renal])
  keys <- c(crcl="renal",new_tx="therapy",bicr="scan",off="stop")
  d <- data.frame(id=x$subject,split=rep("generated",nrow(x)),entry=x$entry,day=x$day,
          node=unname(keys[x$rule]),status=rep("observed",nrow(x)),value=val,calendar=x$calendar)
  d <- d[order(d$id,d$day,d$node),]
  generated <- path_rates(k189_frames(d))
  save_table(generated,file.path(stage,"trajectory_checks.csv"))
}
