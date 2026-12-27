# The study-specific paths are exercised in tests/agents.R. Use a small
# diamond here to check the general ordering and validation contracts.
root <- "clinical-trial-ipd-sim"
for (f in c("stage1/engine.R","stage1/bundle.R","stage1/impact.R")) source(file.path(root,f))
node <- function(id) list(id=id,kind="analysis")
edge <- function(a,b) list(from=a,to=b)
graph <- list(nodes=lapply(c("OS","PFS","KM","DEATH","REPORT","TIE"),node),
              edges=list(edge("DEATH","OS"),edge("DEATH","PFS"),edge("TIE","PFS"),
                         edge("PFS","KM"),edge("KM","REPORT"),edge("OS","REPORT")))
roundtrip <- function(x) {
  file <- tempfile()
  write_spec(x,file)
  read_spec(file)
}
stopifnot(identical(graph,roundtrip(graph)))
impact <- dependency_impact(graph,"TIE")
stopifnot(identical(impact,list(changed=list("TIE"),affected=list("PFS","KM","REPORT"),
                                unaffected=list("DEATH","OS"))),
          identical(impact,roundtrip(impact)))
multi <- dependency_impact(graph,c("PFS","DEATH","PFS"))
reverse <- list(nodes=rev(graph$nodes),edges=rev(graph$edges))
stopifnot(identical(multi,dependency_impact(reverse,c("DEATH","PFS"))),
          identical(multi$changed,list("DEATH","PFS")),
          identical(multi$affected,list("OS","KM","REPORT")),
          identical(multi$unaffected,list("TIE")))
solo <- list(nodes=list(node("One.A-1")),edges=list())
leaf <- dependency_impact(roundtrip(solo),"One.A-1")
stopifnot(identical(leaf$affected,list()),identical(leaf,roundtrip(leaf)))
fail <- function(expr,reason) {
  msg <- tryCatch({force(expr); ""},error=conditionMessage)
  if (!grepl(reason,msg,fixed=TRUE)) stop("Expected ",reason," but got ",msg)
}
extra <- function(e) check_dependencies(list(nodes=graph$nodes,edges=c(graph$edges,list(e))))
fail(extra(edge("OS","X")),"Dangling")
fail(extra(edge("DEATH","OS")),"Duplicate edge")
fail(extra(edge("REPORT","PFS")),"Cycle")
fail(extra(edge("OS","OS")),"Cycle")
fail(extra(list(from_id="KM",to="OS")),"Invalid edge")
fail(dependency_impact(graph,"MISSING"),"Unknown changed")
fail(dependency_impact(graph,NA_character_),"non-NA character")
fail(check_dependencies(list(nodes=list(),edges=list())),"non-empty")
fail(check_dependencies(list(nodes=list(node("A"),node("A")),edges=list())),"Duplicate node")
fail(check_dependencies(list(nodes=list(list(id="A",kind="")),edges=list())),"Invalid node kind")
for (id in list("x/y","a b","A\n",NA_character_,NULL,1,c("A","B"))) {
  fail(check_dependencies(list(nodes=list(node(id)),edges=list())),"Invalid node ID")
}
cat("PASS impact order, JSON roundtrip, isolation, cycles and invalid inputs\n")
