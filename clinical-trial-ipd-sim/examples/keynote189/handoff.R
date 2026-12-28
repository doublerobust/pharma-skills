k189_contracts <- function(study, here, rules=k189_rules()) {
  input <- function(name) read_spec(file.path(here,paste0(name,".json")))
  review <- input("review")
  timing <- list(day="Elapsed days from randomization, day zero inclusive",
                 calendar_day="Elapsed days from recruitment opening",
                 entry_concept="RANDOMIZATION.DAY",
                 cutoff="Inclusive calendar cut minus entry day. No reporting delay modeled.")
  dictionary <- input("concepts")
  mappings <- input("yamaa_concepts")
  check(setequal(names(mappings),vapply(dictionary,"[[","","id")),"Incomplete concept mapping")
  for (key in names(dictionary)) {
    m <- mappings[[dictionary[[key]]$id]]
    check(m$grain %in% c("subject","assessment","event","administration","decision") &&
          is.logical(m$repeatable) && length(m$repeatable)==1 && is.list(m$targets),
          "Invalid provisional mapping")
    dictionary[[key]]$mapping <- c(m,list(status="provisional"))
  }
  ct <- study_contracts(study,rules,k189_tables(),dictionary,input("analysis"),review,timing)
  ct$semantics$record_key <- "event_id"
  ct$semantics$repeat_key <- c(ct$semantics$key,"occurrence")
  ct$semantics$grain <- "One concept per subject and day unless a stable positive occurrence is supplied."
  ct$registry$deliverables <- input("analysis")$deliverables
  # The graph cannot generate these two isolated boundary conditions.
  for (item in review$items) if (!is.null(item$fixture)) {
    v <- review_events(item,NULL,rules)
    v$concept <- unname(ct$ids[v$rule])
    actual <- derive_subject(ct$compiled,v,item$day)
    field <- switch(item$id, PFS_DATE_TIE="pfs", PFS_NE="s1", stop("Unmapped fixture"))
    label <- if (actual[[paste0(field,"_event")]]=="1") "Event" else "Censored"
    check(paste(label,"on day",actual[[paste0(field,"_day")]]) == item$options[[item$selected]]$result,
          paste("Registry disagrees with decision fixture",item$id))
  }
  ct
}

# Report only aggregate layout inputs for unforced cohorts.
k189_counts <- function(answers) {
  arms <- split(answers, answers$randomized_arm)
  do.call(rbind,lapply(arms,function(a) {
    data.frame(arm=a$randomized_arm[1], population="ITT", n=sum(a$itt),
               endpoint=c("PFS","OS"),events=c(sum(a$pfs_event),sum(a$os_event)),
               censored=c(sum(a$pfs_event==0),sum(a$os_event==0)))
  }))
}

k189_role_cut <- function(session, cohort, events, day, include_qc=TRUE) {
  z <- k189_cut(events,day)
  check_table11(z$events,z$answers)
  x <- z$events
  x <- x[x$rule!="new_tx" | x$value=="TRUE",]
  report <- if (cohort=="representative") k189_counts else NULL
  agent_cut(session,cohort,day,x,z$answers,report,include_qc)
}

k189_handoff <- function(stage, study, ct) {
  session <- agent_setup(stage,ct,k189_catalog(study))
  for (cohort in c("representative","scenarios")) {
    for (day in k189_cuts(cohort=="scenarios")) {
      # Use the reviewer tables as the independent targets for this same cut.
      folder <- file.path(stage,cohort,paste0("calendar_",day))
      x <- do.call(rbind,lapply(names(k189_tables()),function(nm)
        read_table(file.path(folder,paste0(nm,".csv")))))
      x$calendar_day <- as.numeric(x$calendar_day)
      x$day <- as.numeric(x$day)
      answers <- read.csv(file.path(stage,cohort,paste0("qc_calendar_",day,".csv")),
                          stringsAsFactors=FALSE)
      agent_cut(session,cohort,day,x,answers,if (cohort=="representative") k189_counts)
    }
  }
}
