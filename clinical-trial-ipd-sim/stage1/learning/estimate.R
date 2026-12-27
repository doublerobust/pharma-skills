# Local conditional likelihoods. Features and allowed parent sets come from study code.
# Never evaluate a formula or load a serialized model from an input manifest.
features_matrix <- function(x, terms) {
  m <- matrix(1, nrow(x), 1L, dimnames=list(NULL, "intercept"))
  if (length(terms)) m <- cbind(m, as.matrix(x[,terms,drop=FALSE]))
  check(all(is.finite(m)), "Missing or nonfinite predictor")
  m
}

# Probability mass for a rounded, clipped lab. Reflect the right tail to avoid subtraction
# of nearly equal CDFs. The end bins absorb all mass beyond their outer boundary.
lab_mass <- function(y, mu, scale, family) {
  lo <- ifelse(y <= 45, -Inf, (y-.5-mu)/scale)
  hi <- ifelse(y >= 160, Inf, (y+.5-mu)/scale)
  cdf <- if (family == "student5") function(z) pt(z,5) else pnorm
  cdf(ifelse(lo>0,-lo,hi)) - cdf(ifelse(lo>0,-hi,lo))
}

node_estimate <- function(spec, x, theta, family) {
  if (spec$type=="lab") {
    # Scale location parameters to tens of mL/min for numerical conditioning.
    list(mu=85+10*drop(x %*% head(theta,-1L)), scale=exp(tail(theta,1L)))
  } else {
    eta <- drop(x %*% theta)
    p <- if (family=="cloglog") -expm1(-exp(pmin(eta,30))) else plogis(eta)
    list(mu=pmax(1e-12,pmin(1-1e-12,p)))
  }
}

node_loss <- function(spec, y, pred, family) {
  if (spec$type=="lab")
    -log(pmax(1e-300,lab_mass(y,pred$mu,pred$scale,family)))
  else ifelse(y==1,-log(pred$mu),-log1p(-pred$mu))
}

# Weighted log likelihood, weak quadratic shrinkage. Each patient row enters at most once.
fit_equation <- function(spec, d, choice, w) {
  design <- features_matrix(d,choice$terms)
  lab <- spec$type=="lab"
  if (!nrow(d) || length(unique(d$id))<4L || length(unique(d$y))<2L ||
      qr(design)$rank < ncol(design)) return(NULL)
  center <- if (lab) c(rep(0,ncol(design)),log(10)) else
    c(if (choice$family=="cloglog") log(-log1p(-spec$rate)) else qlogis(spec$rate),
      rep(0,ncol(design)-1L))
  penalty <- rep(1/4,length(center))
  if (!lab) penalty[1] <- 1/9
  objective <- function(theta) {
    pred <- node_estimate(spec,design,theta,choice$family)
    sum(w*node_loss(spec,d$y,pred,choice$family)) + sum(penalty*(theta-center)^2)/2
  }
  lo <- rep(-25,length(center))
  hi <- -lo
  if (lab) {
    lo[length(lo)] <- log(.5)
    hi[length(hi)] <- log(80)
  }
  fit <- tryCatch(optim(center,objective,method="L-BFGS-B",lower=lo,upper=hi),
                  error=function(e) NULL)
  if (is.null(fit) || fit$convergence!=0 || !all(is.finite(fit$par)) ||
      any(fit$par<=lo+1e-6 | fit$par>=hi-1e-6)) return(NULL)
  unname(fit$par)
}

predict_equation <- function(spec, model, d) {
  if (model$id=="protocol") {
    if (spec$type=="lab") return(list(mu=85+20*d$base,scale=9))
    return(list(mu=rep(spec$rate,nrow(d))))
  }
  choice <- spec$choices[[model$choice]]
  node_estimate(spec,features_matrix(d,choice$terms),unlist(model$theta),choice$family)
}

# Subject-cluster sandwich SE of the paired opportunity-weighted mean loss difference.
paired_gain <- function(id, delta) {
  n <- length(delta)
  gain <- mean(delta)
  u <- rowsum(delta-gain, id, reorder=FALSE)
  k <- nrow(u)
  se <- if (k>1) sqrt(k/(k-1)*sum(u^2))/n else NA_real_
  list(gain=gain,se=se)
}

score_equations <- function(spec, models, d) {
  if (!nrow(d)) return(NULL)
  preds <- lapply(models,function(m) predict_equation(spec,m,d))
  losses <- Map(function(p,m) node_loss(spec,d$y,p,m$family),preds,models)
  do.call(rbind,lapply(names(models),function(id) {
    pred <- preds[[id]]
    # For the lab the location differs from E[clipped observation].
    estimated <- if (spec$type=="lab") {
      dist <- if (models[[id]]$family=="student5") function(q) pt(q,5) else pnorm
      45+Reduce("+",lapply(seq(45.5,159.5,1),function(q) dist((pred$mu-q)/pred$scale)))
    } else pred$mu
    comp <- paired_gain(d$id,losses$protocol-losses[[id]])
    data.frame(model=id,patients=length(unique(d$id)),opportunities=nrow(d),
               log_loss=mean(losses[[id]]),observed=mean(d$y),predicted=mean(estimated),
               mse=mean((d$y-estimated)^2),gain_vs_protocol=comp$gain,cluster_se=comp$se)
  }))
}

# Cross-patient validation diagnostics under the original parents. A nonzero association
# is a lead for review, not proof that the predictor acts causally.
residual_checks <- function(spec,models,d) {
  if (!nrow(d)) return(NULL)
  reference <- if ("updated_rate" %in% names(models)) "updated_rate" else "protocol"
  p <- predict_equation(spec,models[[reference]],d)
  residual <- d$y-p$mu
  terms <- unique(unlist(lapply(spec$choices,"[[","terms")))
  do.call(rbind,lapply(terms,function(term) {
    z <- d[[term]]
    data.frame(reference=reference,predictor=term,patients=length(unique(d$id)),
      residual_correlation=if(length(unique(z))>1 && length(unique(residual))>1)
        cor(z,residual) else NA_real_,
      distinct_values=length(unique(z)))
  }))
}

learn_equations <- function(spec,h,t,v,weight,margin,min_subjects) {
  models <- list(protocol=list(id="protocol",family=if(spec$type=="lab") "normal" else "logit"))
  skipped <- character()
  for (source in c("history","target","updated")) {
    d <- switch(source,history=h,target=t,updated=if(weight>0) rbind(h,t) else t)
    weights <- if (source=="updated" && weight>0) c(rep(weight,nrow(h)),rep(1,nrow(t))) else
      rep(1,nrow(d))
    for (label in names(spec$choices)) {
      choice <- spec$choices[[label]]
      id <- paste(source,label,sep="_")
      theta <- fit_equation(spec,d,choice,weights)
      if (is.null(theta)) {
        skipped <- c(skipped,id)
        next
      }
      models[[id]] <- list(id=id,choice=label,family=choice$family,
        terms=as.list(c("intercept",choice$terms,if(spec$type=="lab") "log_scale")),
        theta=as.list(theta),training_patients=length(unique(d$id)),training_rows=nrow(d))
    }
  }
  scores <- score_equations(spec,models,v)
  # Compare each candidate to its immediate simpler alternative on the SAME patients.
  # Select within the updated family. Other sources remain frozen comparators.
  current <- "protocol"
  review <- list()
  losses <- lapply(models,function(m) node_loss(spec,v$y,predict_equation(spec,m,v),m$family))
  supported <- length(unique(v$id))>=min_subjects && length(unique(v$y))>=2L
  for (label in names(spec$choices)) {
    id <- paste0("updated_",label)
    if (is.null(models[[id]])) next
    candidate <- spec$choices[[label]]
    comp <- if (nrow(v)) paired_gain(v$id,losses[[current]]-losses[[id]]) else
      list(gain=NA_real_,se=NA_real_)
    keep <- supported && is.finite(comp$se) && comp$gain > margin + comp$se
    review[[id]] <- c(list(candidate=id,comparator=current,kind=candidate$kind,
      family=candidate$family,terms=as.list(candidate$terms),
      proposed_inputs=as.list(candidate$parents),decision=if(!supported) "insufficient_validation"
        else if(keep) "shortlist" else "retain_comparator"),comp)
    if (keep) current <- id
  }
  list(models=models,scores=scores,diagnostics=residual_checks(spec,models,v),
       review=list(status=if(!supported) "insufficient_validation" else "needs_review",
                   recommendation=current,skipped=as.list(skipped),comparisons=review,
                   alternatives=spec$alternatives))
}
