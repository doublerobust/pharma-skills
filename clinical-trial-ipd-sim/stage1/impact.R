# Reusable acyclic dependency graph validation and downstream impact analysis.
# Source after stage1/engine.R (check) and stage1/bundle.R (read_spec/write_spec).

dep_id <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x) &&
    grepl("\\A[A-Za-z][A-Za-z0-9_.-]*\\z", x, perl = TRUE)
}

dep_record <- function(x) {
  is.list(x) && !is.data.frame(x) && !is.null(names(x)) &&
    !anyNA(names(x)) && all(nzchar(names(x))) && !anyDuplicated(names(x))
}

dep_build <- function(graph) {
  check(dep_record(graph), "Dependency graph must be a named list")
  nodes <- graph[["nodes"]]
  edges <- graph[["edges"]]
  check(is.list(nodes) && !is.data.frame(nodes) && is.null(names(nodes)) && length(nodes) > 0L,
        "Dependency graph must contain a non-empty list of nodes")
  check(is.list(edges) && !is.data.frame(edges) && is.null(names(edges)),
        "Dependency graph must contain a list of edges")

  ids <- character(length(nodes))
  for (i in seq_along(nodes)) {
    n <- nodes[[i]]
    check(dep_record(n), paste("Invalid node record at index", i))
    id <- n[["id"]]
    kind <- n[["kind"]]
    check(dep_id(id), paste("Invalid node ID at index", i))
    check(dep_id(kind), paste("Invalid node kind for", id))
    ids[i] <- id
  }
  dup_node <- anyDuplicated(ids)
  check(!dup_node, paste("Duplicate node ID:", ids[dup_node]))

  # Canonical C-locale ordering makes tie-breaking independent of input order and OS locale.
  ids <- ids[order(ids, method = "radix")]
  n_nodes <- length(ids)
  adj <- vector("list", n_nodes)
  indeg <- integer(n_nodes)

  if (length(edges) > 0L) {
    froms <- character(length(edges))
    tos <- character(length(edges))
    for (i in seq_along(edges)) {
      e <- edges[[i]]
      check(dep_record(e), paste("Invalid edge record at index", i))
      from <- e[["from"]]
      to <- e[["to"]]
      check(dep_id(from) && dep_id(to), paste("Invalid edge endpoint ID at index", i))
      froms[i] <- from
      tos[i] <- to
    }
    from_idx <- match(froms, ids)
    to_idx <- match(tos, ids)
    check(!anyNA(from_idx) && !anyNA(to_idx), "Dangling edge references unknown node ID")
    dup_edge <- anyDuplicated(paste(froms, tos, sep = "\t"))
    check(!dup_edge, paste0("Duplicate edge: ", froms[dup_edge], " -> ", tos[dup_edge]))
    self_loop <- which(from_idx == to_idx)
    check(!length(self_loop), paste("Cycle (self-loop) at node:", froms[self_loop[1L]]))

    grouped <- split(to_idx, from_idx)
    for (k in names(grouped)) adj[[as.integer(k)]] <- sort(grouped[[k]])
    indeg <- tabulate(to_idx, nbins = n_nodes)
  }

  # Lexicographically smallest topological order (Kahn's algorithm).
  topo <- integer(n_nodes)
  done <- logical(n_nodes)
  for (step in seq_len(n_nodes)) {
    u <- which(!done & indeg == 0L)[1L]
    check(!is.na(u), paste("Cycle in dependency graph involving:",
                           paste(ids[!done], collapse = ", ")))
    done[u] <- TRUE
    topo[step] <- u
    if (length(adj[[u]])) indeg[adj[[u]]] <- indeg[adj[[u]]] - 1L
  }

  list(ids = ids, adj = adj, topo = topo)
}

check_dependencies <- function(graph) {
  built <- dep_build(graph)
  invisible(built$ids[built$topo])
}

dependency_impact <- function(graph, changed) {
  built <- dep_build(graph)
  ids <- built$ids
  adj <- built$adj
  topo <- built$topo

  check(is.character(changed) && !anyNA(changed),
        "Changed IDs must be a non-NA character vector")
  unknown <- setdiff(changed, ids)
  check(!length(unknown), paste("Unknown changed node ID:", paste(unknown, collapse = ", ")))

  in_changed <- logical(length(ids))
  if (length(changed)) in_changed[match(unique(changed), ids)] <- TRUE
  reached <- in_changed
  for (u in topo) {
    if (reached[u] && length(adj[[u]])) reached[adj[[u]]] <- TRUE
  }

  topo_ids <- ids[topo]
  in_affected <- reached & !in_changed
  in_unaffected <- !reached
  list(
    changed = as.list(topo_ids[in_changed[topo]]),
    affected = as.list(topo_ids[in_affected[topo]]),
    unaffected = as.list(topo_ids[in_unaffected[topo]])
  )
}
