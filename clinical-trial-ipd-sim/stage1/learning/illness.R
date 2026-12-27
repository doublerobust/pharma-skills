# Diagnostic only. Homogeneous irreversible illness-death model with exact death time,
# intermittent, perfectly classified assessments and non-informative observation/censoring.
# Work in elapsed days. A detected PD says the latent transition happened in (L,R].
illness_frame <- function(x) {
  x <- x[x$node %in% c("pd","vital") & x$status=="observed",]
  ids <- unique(x$id)
  last <- function(node,value) {
    v <- x[x$node==node & x$value==value,]
    v$day[match(ids,v$id)]
  }
  p <- last("pd",1)
  death <- last("vital",1)
  neg <- x[x$node=="pd" & x$value==0,]
  left <- rev(neg$day)[match(ids,rev(neg$id))]
  left[is.na(left)] <- 0
  follow <- rev(x$day)[match(ids,rev(x$id))]
  check(!anyDuplicated(x$id[x$node=="vital" & x$value==1]) &&
        !anyDuplicated(x$id[x$node=="pd" & x$value==1]) &&
        all(is.na(death) | death==follow) && all(is.na(p) | p>left) &&
        !any(!is.na(death) & !is.na(p) & p>=death) &&
        !any(!is.na(death) & death<=left) &&
        !any(x$node=="vital" & x$value==0 & x$day==death[match(x$id,ids)],na.rm=TRUE),
        "Resolve contradictory, repeated positive or tied death and assessment records")
  data.frame(id=ids,split=x$split[match(ids,x$id)],left=left,positive=p,
             end=follow,death=as.numeric(!is.na(death)))
}

# a is progression, b death before progression, c death after progression.
# P01(t) = a * integral_0^t exp(-(a+b)*s - c*(t-s)) ds.
illness_loss <- function(d,rates) {
  a <- rates[1]
  b <- rates[2]
  c <- rates[length(rates)]
  u <- a+b
  gap <- abs(u-c)
  seen <- !is.na(d$positive)
  until <- ifelse(seen,d$positive,d$end)
  dt <- until-d$left
  days <- if (gap==0) dt else -expm1(-gap*dt)/gap
  log01 <- log(a)+log(days)-pmin(u,c)*dt
  # No positive assessment by end. Sum survival probabilities or death densities
  # over both latent states, conditional on the last observed negative.
  path0 <- -u*dt+d$death*log(b)
  path1 <- log01+d$death*log(c)
  m <- pmax(path0,path1)
  logprob <- m + log(exp(path0-m)+exp(path1-m))
  # A positive assessment fixes the state from R through end.
  logprob[seen] <- path1[seen]-c*(d$end[seen]-until[seen])
  u*d$left-logprob
}

illness_fit <- function(d,weights,separate) {
  n <- if(separate) 3L else 2L
  # Decline under-supported mechanisms instead of reporting a boundary estimate.
  present <- !is.na(d$positive)
  if (!any(present) || !any(d$death==1) ||
      (separate && (!any(present & d$death==1) || !any(!present & d$death==1)))) return(NULL)
  fit <- tryCatch(optim(rep(log(.002),n),
    function(q) sum(weights*illness_loss(d,exp(q))),method="L-BFGS-B",
    lower=log(1e-8),upper=log(1),hessian=TRUE),error=function(e) NULL)
  if (is.null(fit) || fit$convergence!=0 || any(!is.finite(fit$hessian)) ||
      any(fit$par<=log(1e-8)+.001 | fit$par>=-.001)) return(NULL)
  eig <- eigen(fit$hessian,symmetric=TRUE,only.values=TRUE)$values
  if (min(eig)<1e-6*max(eig)) return(NULL)
  exp(fit$par)
}

illness_review <- function(plan,id,out) {
  check(isTRUE(plan$illness_assumptions_reviewed),"Review illness-death assumptions explicitly")
  ss <- snapshot(plan,id)
  h <- illness_frame(ss$history[ss$history$split=="train",])
  train <- illness_frame(ss$target[ss$target$split=="train",])
  val <- illness_frame(ss$target[ss$target$split=="validate",])
  if (!plan$history_weight) h <- h[FALSE,]
  d <- rbind(h,train)
  check(nrow(d)>0,"No eligible pd or vital history")
  weights <- c(rep(plan$history_weight,nrow(h)),rep(1,nrow(train)))
  null <- illness_fit(d,weights,FALSE)
  alt <- illness_fit(d,weights,TRUE)
  estimate <- function(r) if (!is.null(r))
    list(progression=r[1],death_before=r[2],death_after=r[length(r)])
  result <- list(cut=id,version=plan$version,purpose=plan$purpose,history=ss$cut$history_version,
      history_day=ss$cut$history_day,history_available=ss$cut$history_available,
      history_weight=plan$history_weight,units="per day",historical=nrow(h),
      target=nrow(train),validation=nrow(val),positive_assessments=sum(!is.na(d$positive)),
      deaths=sum(d$death),equal_death_rates=estimate(null),different_death_rates=estimate(alt),
      action="insufficient_support",scope="Pooled mechanism diagnostic only. No generator change.")
  if (!is.null(null) && !is.null(alt) && nrow(val)>=plan$min_subjects && any(val$death==1) &&
      any(!is.na(val$positive))) {
    x <- illness_loss(val,null)
    y <- illness_loss(val,alt)
    comp <- paired_gain(val$id,x-y)
    result$validation_log_loss <- list(equal=mean(x),different=mean(y))
    result$paired <- comp
    result$action <- if(comp$gain>comp$se+plan$margin) "review_progression_dependent_mortality" else
      "retain_equal_rates_for_now"
  }
  learning_output(out,function(path) write_spec(result,file.path(path,"mechanism.json")))
}
