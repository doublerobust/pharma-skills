# A study adapter supplies a masked opportunity table. Never infer a negative
# opportunity or reconstruct missing values from the later database.
learning_sha <- function(path) {
  con <- file(path,"rb")
  on.exit(close(con))
  paste0(openssl::sha256(con))
}
study_label <- function(s) is.character(s) && length(s)==1L && valid_id(s)
learning_plan <- function(path) {
  p <- read_spec(path)
  check(is.character(p$purpose) && length(p$purpose)==1 && p$purpose %in% c("transport","replay"),
        "Declare historical transport or calendar replay")
  check(isTRUE(p$authorized) && isTRUE(p$masked) && isTRUE(p$comparable) &&
        isTRUE(p$opportunities_reviewed) && identical(p$unit,"mL/min"),
        "Confirm authorization, masked view, comparability, eligibility and renal units")
  check(study_label(p$version) && is.numeric(p$history_weight) && whole(p$min_subjects) &&
        p$min_subjects>=2 && length(p$history_weight)==1 && p$history_weight>=0 &&
        p$history_weight<=1 && is.numeric(p$margin) && length(p$margin)==1 &&
        is.finite(p$margin) && p$margin>=0,"Invalid version, historical weight, margin or minimum")
  check(length(p$cuts)>0 && all(vapply(p$cuts,function(s)
    study_label(s$id) && whole(s$day) && s$mode %in% c("snapshot","reconstructed") &&
    study_label(s$history_version) && is.character(s$history) && length(s$history)==1L &&
    identical(!nzchar(s$history),s$history_version=="none"),logical(1))),
    "Each cut needs ID, day, mode and historical release (or none)")
  names(p$cuts) <- vapply(p$cuts,"[[","","id")
  check(!anyDuplicated(names(p$cuts)),"Duplicate cut ID")
  for (s in p$cuts) if(nzchar(s$history)) {
    check(whole(s$history_day) && s$history_mode %in% c("snapshot","reconstructed"),
          "Give each historical release a source-relative cutoff and mode")
    if(p$purpose=="replay")
      check(whole(s$history_available) && s$history_available<=s$day,
            "Historical release unavailable at this target origin")
  }
  p$folder <- dirname(normalizePath(path))
  p
}

opportunity_columns <- c("id","split","entry","day","node","status","value")
opportunity_key <- function(x) paste(x$id,x$node,x$day,sep="/")
read_opportunities <- function(folder,leaf,cut=Inf,reconstructed=FALSE) {
  check(is.character(leaf) && length(leaf)==1 &&
        grepl("^[A-Za-z0-9_-][A-Za-z0-9_.-]*[.]csv$",leaf),"Use a CSV basename in the plan folder")
  path <- file.path(folder,leaf)
  check(file.exists(path),"Missing opportunity file")
  x <- tryCatch(suppressWarnings(read.csv(path,check.names=FALSE,colClasses="character",
    na.strings=NULL,stringsAsFactors=FALSE,row.names=NULL,fill=FALSE,comment.char="")),
    error=function(e) stop("Could not read the opportunity CSV"))
  check(identical(names(x),opportunity_columns),"Expected only the seven masked columns in order")
  for (field in c("entry","day")) {
    check(all(grepl("^[0-9]{1,8}$",x[[field]])),"Use nonnegative integer elapsed days")
    x[[field]] <- as.numeric(x[[field]])
  }
  x$calendar <- x$entry+x$day
  if (reconstructed) x <- x[x$calendar<=cut,,drop=FALSE]
  check(all(x$calendar<=cut),"Snapshot contains events beyond its cutoff")
  check(all(grepl("^[a-zA-Z0-9_.-]+$",x$id)) &&
        all(x$split %in% c("train","validate","holdout")) &&
        all(x$node %in% c("renal","scan","therapy","stop","pair","pd","vital")) &&
        all(x$status %in% c("observed","unknown","ineligible")),
        "Invalid linked keys, split, node or eligibility status")
  check(!anyDuplicated(opportunity_key(x)),"Duplicate subject, node and day")
  check(!anyDuplicated(unique(x[c("id","entry","split")])$id),"Inconsistent subject entry or split")
  obs <- x$status=="observed"
  check(all(x$value[!obs]=="") && all(grepl("^[0-9]+([.][0-9]+)?$",x$value[obs])),
        "Supply numeric observations and blank unobserved values")
  x$value <- as.numeric(x$value)
  check(all(is.finite(x$value[obs])) && all(x$value[obs & x$node=="renal"]<=1000) &&
        all(x$value[obs & x$node!="renal"] %in% 0:1) &&
        all(x$value[x$node=="stop"]==1) &&
        all(x$day[x$node!="renal"]>0),"Invalid opportunity values or days")
  x <- x[order(x$id,x$day,x$node),]
  rownames(x) <- NULL
  x
}

snapshot <- function(plan,id,with_history=TRUE) {
  s <- plan$cuts[[id]]
  check(!is.null(s),"Unknown cut ID")
  t <- read_opportunities(plan$folder,s$file,s$day,s$mode=="reconstructed")
  h <- if(with_history && nzchar(s$history))
    read_opportunities(plan$folder,s$history,s$history_day,s$history_mode=="reconstructed") else t[FALSE,]
  check(!length(intersect(h$id,t$id)),"Overlapping historical and target participants")
  check(!any(h$split=="holdout"),"Reserve holdout for the target. Use train or validate in history")
  list(cut=s,target=t,history=h)
}

# Hash only rows available for fitting and development evaluation. Exclude future records,
# real IDs in clear text, and the untouched target holdout from all released artifacts.
fit_fingerprint <- function(ss) {
  parts <- lapply(ss[c("history","target")],function(d) {
    d <- d[d$split!="holdout",]
    rownames(d) <- NULL
    d
  })
  paste0(openssl::sha256(serialize(parts,NULL,version=2)))
}

lock_delta <- function(a,b,day) {
  ia <- match(a$id,b$id)
  common <- !is.na(ia)
  check(all(a$entry[common]==b$entry[ia[common]] & a$split[common]==b$split[ia[common]]),
        "Entry or participant split changed across locks")
  i <- match(opportunity_key(b),opportunity_key(a))
  old <- !is.na(i)
  same <- old & b$status==a$status[i] & (b$status!="observed" | b$value==a$value[i])
  list(unchanged=sum(same),revised=sum(old & !same),
       absent=sum(!opportunity_key(a) %in% opportunity_key(b)),
       newly_visible_earlier=sum(!old & b$calendar<=day),
       new_followup=sum(b$calendar>day & b$id %in% a$id),
       new_entries=sum(b$entry>day),
       late_subject_followup=sum(b$calendar>day & b$entry<=day & !b$id %in% a$id))
}
