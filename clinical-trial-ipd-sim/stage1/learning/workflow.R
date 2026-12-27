# Output directories are private. No subject rows, filenames, fit objects, per-patient
# residuals, predictions or inferred treatments are persisted by fitting/scoring.
learning_output <- function(out, build) {
  check(!file.exists(out),"Use a fresh output directory")
  dir.create(dirname(out),recursive=TRUE,showWarnings=FALSE)
  tmp <- tempfile(".learning-",tmpdir=dirname(out))
  check(dir.create(tmp),"Cannot stage output")
  on.exit(if(dir.exists(tmp)) unlink(tmp,recursive=TRUE),add=TRUE)
  build(tmp)
  check(file.rename(tmp,out),"Cannot publish result")
}

tag_rows <- function(d,node,group) {
  if (is.null(d) || !nrow(d)) return(NULL)
  data.frame(node=node,group=group,d,row.names=NULL)
}
combine_save <- function(rows,path) {
  x <- do.call(rbind,rows)
  if(!is.null(x)) save_table(x,path)
}

learn_fit <- function(plan,id,out,specs,frames,patterns) {
  ss <- snapshot(plan,id)
  h <- frames(ss$history)
  development <- ss$target[ss$target$split!="holdout",]
  t <- frames(development)
  checks <- scores <- registers <- fits <- list()
  for(nm in names(specs)) {
    train <- t[[nm]][t[[nm]]$split=="train",]
    source <- h[[nm]][h[[nm]]$split=="train",]
    v <- t[[nm]][t[[nm]]$split=="validate",]
    origin <- "target"
    if (!nrow(v)) {
      origin <- "history"
      v <- h[[nm]][h[[nm]]$split=="validate",]
    }
    item <- learn_equations(specs[[nm]],source,train,v,plan$history_weight,
                            plan$margin,plan$min_subjects)
    scores[[nm]] <- tag_rows(item$scores,nm,origin)
    checks[[nm]] <- tag_rows(item$diagnostics,nm,origin)
    fits[[nm]] <- item$models
    registers[[nm]] <- c(list(rule=specs[[nm]]$rule,validation=origin,
        historical_training=nrow(source),target_training=nrow(train),
        validation_opportunities=nrow(v)),item$review)
  }
  paired <- development[development$node=="pair" & development$status=="observed",]
  pairs <- list(matched=nrow(paired),discordant=sum(paired$value),
    action=if(any(paired$value==1)) "investigate_copied_reader_assumption" else "no_falsification_observed")
  fit <- list(schema="opportunity-1",version=plan$version,cut=id,day=ss$cut$day,
    mode=ss$cut$mode,purpose=plan$purpose,history_version=ss$cut$history_version,
    history_day=ss$cut$history_day,history_available=ss$cut$history_available,
    history_mode=ss$cut$history_mode,history_weight=plan$history_weight,
    fingerprint=fit_fingerprint(ss),models=fits)
  reg <- list(status="review_required",cut=id,history=ss$cut$history_version,
    margin=plan$margin,minimum_validation_subjects=plan$min_subjects,
    criterion="Paired validation log loss gain exceeds margin plus one subject-cluster SE",
    records=list(train_and_validation=nrow(development),unknown=sum(development$status=="unknown"),
        ineligible=sum(development$status=="ineligible"),
        renal_capped=sum(development$node=="renal" & development$value>160,na.rm=TRUE)),
    paired_read_audit=pairs,nodes=registers)
  learning_output(out,function(tmp) {
    files <- c("equations.json","refinements.json")
    write_spec(fit,file.path(tmp,files[1]))
    write_spec(reg,file.path(tmp,files[2]))
    writeLines(learning_brief(reg,scores,fit),file.path(tmp,"review.md"))
    combine_save(scores,file.path(tmp,"validation.csv"))
    combine_save(checks,file.path(tmp,"diagnostics.csv"))
    save_table(patterns(lapply(t,function(d) d[d$split=="validate",])),
               file.path(tmp,"validation_paths.csv"))
    files <- sort(list.files(tmp))
    hashes <- setNames(lapply(file.path(tmp,files),learning_sha),files)
    write_spec(hashes,file.path(tmp,"hashes.json"))
    write_spec(list(approved=FALSE,review_id="",evidence_sha256=learning_sha(file.path(tmp,"hashes.json")),
      selected=lapply(registers,"[[","recommendation")),file.path(tmp,"approval.template.json"))
  })
}

load_equations <- function(folder,specs) {
  hashes <- read_spec(file.path(folder,"hashes.json"))
  check(all(c("equations.json","refinements.json") %in% names(hashes)) &&
        all(names(hashes) %in% c("equations.json","refinements.json","review.md","validation.csv","diagnostics.csv","validation_paths.csv")) &&
        all(vapply(names(hashes),function(n) identical(hashes[[n]],learning_sha(file.path(folder,n))),
                   logical(1))),"Fit evidence changed")
  fit <- read_spec(file.path(folder,"equations.json"))
  check(identical(fit$schema,"opportunity-1") && identical(names(fit$models),names(specs)),
        "Unsupported fit version or nodes")
  for (nm in names(specs)) {
    spec <- specs[[nm]]
    for (id in names(fit$models[[nm]])) {
      m <- fit$models[[nm]][[id]]
      check(identical(id,m$id),"Unexpected model label")
      if (id=="protocol") next
      cnd <- spec$choices[[m$choice]]
      check(!is.null(cnd) && identical(cnd$family,m$family) &&
          identical(unlist(m$terms),c("intercept",cnd$terms,if(spec$type=="lab") "log_scale")) &&
          length(m$theta)==length(m$terms) && all(is.finite(unlist(m$theta))),"Invalid fitted equation")
    }
  }
  fit
}

# Rolling one-step conditional scores on the next portion of follow-up. Never use
# later corrections of the origin prefix to construct earlier predictors.
learn_score <- function(plan,folder,next_id,out,specs,frames,holdout=FALSE) {
  fit <- load_equations(folder,specs)
  a <- snapshot(plan,fit$cut)
  b <- snapshot(plan,next_id,FALSE)
  check(identical(plan$version,fit$version) && identical(a$cut$mode,fit$mode) &&
        identical(plan$purpose,fit$purpose) && identical(a$cut$history_day,fit$history_day) &&
        identical(a$cut$history_available,fit$history_available) &&
        identical(a$cut$history_mode,fit$history_mode) &&
        identical(a$cut$history_version,fit$history_version) &&
        a$cut$day==fit$day && b$cut$day>fit$day &&
        identical(fit_fingerprint(a),fit$fingerprint),"Fit origin changed or next cut is not later")
  # Check stable roles before filtering. A reassigned subject must never enter holdout.
  lock_delta(a$target,b$target,fit$day)
  check(!length(intersect(a$history$id,b$target$id)),"Later entrants overlap historical participants")
  subset_rows <- function(x) x[(x$split=="holdout")==holdout,]
  first <- subset_rows(a$target)
  last <- subset_rows(b$target)
  # An earlier subject newly entering the extract lacks a trustworthy prefix.
  add <- last[last$calendar>fit$day & (last$entry>fit$day | last$id %in% first$id),]
  full <- rbind(first,add)
  d <- frames(full[order(full$id,full$day,full$node),])
  scores <- list()
  for (nm in names(specs)) {
    z <- d[[nm]]
    z <- z[z$calendar>fit$day,]
    for (type in c("all","continuing","entrant")) {
      index <- switch(type,all=rep(TRUE,nrow(z)),continuing=z$entry<=fit$day,entrant=z$entry>fit$day)
      scores[[paste(nm,type)]] <- tag_rows(score_equations(specs[[nm]],fit$models[[nm]],
                                                            z[index,]),nm,type)
    }
  }
  check(length(scores)>0,"No eligible next-interval observations in this split")
  learning_output(out,function(tmp) {
    combine_save(scores,file.path(tmp,"scores.csv"))
    write_spec(list(origin=fit$cut,through=next_id,mode=b$cut$mode,
      population=if(holdout) "holdout" else "development",
      score="rolling conditional likelihood on observed opportunities",
      changes=lock_delta(first,last,fit$day),unknown=sum(add$status=="unknown"),
      ineligible=sum(add$status=="ineligible"),evidence_sha256=learning_sha(file.path(folder,"hashes.json"))),
      file.path(tmp,"replay.json"))
  })
}

reviewed_models <- function(folder,approval,specs) {
  fit <- load_equations(folder,specs)
  decision <- read_spec(approval)
  check(isTRUE(decision$approved) && study_label(decision$review_id) &&
        identical(decision$evidence_sha256,learning_sha(file.path(folder,"hashes.json"))) &&
        setequal(names(decision$selected),names(specs)) && !anyDuplicated(names(decision$selected)),
        "Explicit review ID, decision for each node and matching evidence required")
  selected <- list()
  for (nm in names(specs)) {
    id <- decision$selected[[nm]]
    check(study_label(id) && id %in% names(fit$models[[nm]]),"Unknown candidate in review")
    selected[[nm]] <- fit$models[[nm]][[id]]
  }
  # Never copy arbitrary notes or input fields into a synthetic bundle.
  decision <- decision[c("approved","review_id","evidence_sha256","selected")]
  list(selected=selected,decision=decision,cut=fit$cut,day=fit$day,version=fit$version)
}

# Compress the machine register for scientific review. Keep in the private fit directory.
learning_brief <- function(reg,scores,fit) {
  fmt <- function(x) if(!length(x) || !is.finite(x)) "unavailable" else sprintf("%.4f",x)
  text <- c(paste("# DAG review for",reg$cut),"",
    sprintf("Private development evidence for %s, calendar day %s. Historical release %s, weight %s.",
            fit$purpose,fit$day,fit$history_version,fit$history_weight),"",
    "The proposal has not been applied. Positive gain means lower log loss than the named comparator.",
    "The standard error groups observations by patient. Check later scores before approving.","",
    "| Draw | Proposed equation | Validation source | People | Opportunities | Gain over protocol | Cluster SE |",
    "|---|---|---|---:|---:|---:|---:|")
  details <- character()
  for (nm in names(reg$nodes)) {
    node <- reg$nodes[[nm]]
    tab <- scores[[nm]]
    id <- node$recommendation
    chosen <- tab[tab$model==id,]
    text <- c(text,sprintf("| %s | %s | %s | %s | %s | %s | %s |",nm,id,node$validation,
      if(!is.null(tab) && nrow(tab)) chosen$patients else 0,node$validation_opportunities,
      fmt(chosen$gain_vs_protocol),fmt(chosen$cluster_se)))
    details <- c(details,"",paste("##",nm,"under",node$rule),"",
      if(node$status=="insufficient_validation") "Insufficient validation support. Keep the original rule."
      else if(id=="protocol") "No updated candidate cleared the development threshold."
      else {
        item <- node$comparisons[[id]]
        sprintf("Review %s (%s) against %s. Paired gain %s, SE %s.",
                item$kind,item$family,item$comparator,fmt(item$gain),fmt(item$se))
      },
      paste0("Other explanations to check include ",paste(node$alternatives,collapse=", "),"."))
  }
  audit <- reg$paired_read_audit
  c(text,"",sprintf("Matched reader pairs %d. Discordant pairs %d.",audit$matched,audit$discordant),
    if(audit$discordant>0) "Verify linkage and definitions before relying on copied reader results.",
    details,"","## Decision","",
    "Record the retained equation, reason, owner, later-cut score and any newly covered programming case.",
    "Compare validation_paths.csv to the unforced trajectory_checks.csv at comparable follow-up.",
    "The register lists every comparison and skipped candidate. Resolve protocol ambiguities separately.")
}
