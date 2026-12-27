# Deliberately exaggerated signal for pipeline testing only. No trial estimates.
demo_opportunities <- function(prefix,n,historical=FALSE) {
  do.call(rbind,lapply(seq_len(n),function(i) {
    entry <- if (historical) 0L else sample(0:280,1)
    split <- if (!historical && i%%5==0) "holdout" else if (i%%3==0) "validate" else "train"
    rows <- function(day,node,value) data.frame(id=paste0(prefix,i),split=split,entry=entry,
      day=day,node=node,status="observed",value=value)
    baseline <- sample(57:120,1)
    renal <- baseline
    for (j in 1:10) {
      low <- tail(renal,1)<45
      val <- if(runif(1)<if(low) .65 else .09) sample(32:44,1) else
        round(clip(.5*baseline+.5*tail(renal,1)+rnorm(1,0,7),45,160))
      renal <- c(renal,val)
      if (low && val<45) break
    }
    d <- c(42,84,147,210,273,336)
    misses <- numeric(length(d))
    for (k in seq_along(d)) misses[k] <- as.numeric(runif(1)<if(k>1 && misses[k-1]==1) .72 else .12)
    stop <- sample(c(63,105,126,168,999),1)
    grid <- setdiff(seq(21,336,21),d)
    grid <- grid[grid>stop]
    tx <- runif(length(grid)) < ifelse(grid-stop<=42,.55,.1)
    grid <- head(grid,match(TRUE,tx,nomatch=length(grid)))
    end <- if(any(tx)) tail(grid,1) else Inf
    idx <- which(d<end)
    labs <- rows((seq_along(renal)-1)*21,"renal",renal)
    rbind(labs[labs$day<stop,],rows(d[idx],"scan",misses[idx]),
      if(stop<999) rows(stop,"stop",1),
      if(length(grid)) rows(grid,"therapy",as.integer(head(tx,length(grid)))),
      if(any(misses[idx]==0)) rows(d[idx][misses[idx]==0],"pair",
                                   rbinom(sum(misses[idx]==0),1,.08)))
  }))
}

# A separate, disjoint exercise with irreversible latent progression and intermittent reads.
illness_demo <- function(prefix,n) do.call(rbind,lapply(seq_len(n),function(i) {
  progression <- rexp(1,.005)
  early <- rexp(1,.0009)
  death <- ceiling(if(early<progression) early else progression+rexp(1,.012))
  end <- min(death,540)
  assess <- seq(42,504,42)
  assess <- assess[assess<end]
  assess <- head(assess,match(TRUE,assess>=progression,nomatch=length(assess)))
  contact <- unique(c(seq(28,532,28)[seq(28,532,28)<end],end))
  data.frame(id=paste0(prefix,i),split=if(i%%3==0) "validate" else "train",entry=0,
    day=c(assess,contact),node=rep(c("pd","vital"),c(length(assess),length(contact))),
    status="observed",value=as.numeric(c(assess>=progression,contact==death)))
}))

make_demo <- function(out) {
  set.seed(401)
  learning_output(out,function(path) {
    h <- demo_opportunities("H",110,TRUE)
    t <- demo_opportunities("T",240)
    h <- rbind(h,illness_demo("DH",100))
    t <- rbind(t,illness_demo("DT",240))
    a <- t[t$entry+t$day<=280,]
    j <- which(a$node=="pair")[1]
    a$value[j] <- 1-a$value[j]
    save_table(h,file.path(path,"fictional_history.csv"))
    save_table(t,file.path(path,"fictional_final.csv"))
    save_table(a,file.path(path,"fictional_lock.csv"))
    cut <- function(id,day,snapshot=FALSE)
      list(id=id,day=day,mode=if(snapshot) "snapshot" else "reconstructed",
           file=if(snapshot) "fictional_lock.csv" else "fictional_final.csv",
           history="fictional_history.csv",history_version="fictional_H",
           history_day=540,history_available=0,history_mode="snapshot")
    write_spec(list(authorized=TRUE,masked=TRUE,opportunities_reviewed=TRUE,comparable=TRUE,
      illness_assumptions_reviewed=TRUE,purpose="replay",
      version="fictional_demo",unit="mL/min",history_weight=.5,margin=.001,min_subjects=10,
      cuts=list(cut("A",280,TRUE),cut("A_back",280),cut("B",420),cut("C",620))),
      file.path(path,"plan.json"))
  })
}
