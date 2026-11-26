# Dependency-light regression tests. Run from the repository root with:
# Rscript --vanilla tests/run_tests.R
source("R/detect_best_community.R")
stopifnot(requireNamespace("igraph", quietly = TRUE))

passed <- 0L
failed <- character()
check <- function(label, expression) {
  tryCatch({
    force(expression)
    passed <<- passed + 1L
    cat("PASS:", label, "\n")
  }, error = function(e) {
    failed <<- c(failed, paste(label, conditionMessage(e), sep = ": "))
    cat("FAIL:", label, "-", conditionMessage(e), "\n")
  })
}
capture_warnings <- function(expression) {
  messages <- character()
  value <- withCallingHandlers(force(expression), warning = function(w) {
    messages <<- c(messages, conditionMessage(w))
    invokeRestart("muffleWarning")
  })
  list(value = value, warnings = messages)
}
expect_error <- function(expression) {
  error <- tryCatch({force(expression); NULL}, error = function(e) e)
  stopifnot(inherits(error, "error"))
}
expect_missing_summary <- function(result) {
  stopifnot(identical(result$best_algorithm, NA_character_),
            identical(result$best_modularity, NA_real_),
            identical(result$num_communities, NA_integer_))
}
verify_scores <- function(result) {
  stopifnot(is.null(result$error), igraph::is_igraph(result$graph))
  w <- if (result$settings$weighted)
    igraph::edge_attr(result$graph, "weight") else
      rep(1, igraph::ecount(result$graph))
  for (algorithm in names(result$memberships)) {
    membership <- result$memberships[[algorithm]]
    q <- igraph::modularity(result$graph, membership, weights = w,
                            directed = igraph::is_directed(result$graph))
    row <- result$scores[result$scores$algorithm == algorithm, ]
    stopifnot(isTRUE(all.equal(q, row$modularity, tolerance = 1e-12)),
              row$num_communities == length(unique(membership)),
              length(membership) == igraph::vcount(result$graph))
  }
  ok <- result$scores$status == "ok"
  stopifnot(isTRUE(all.equal(result$best_modularity,
                             max(result$scores$modularity[ok]), tolerance = 1e-12)),
            identical(result$membership, result$memberships[[result$best_algorithm]]))
}
with_algorithm_failures <- function(algorithms, expression) {
  namespace <- asNamespace("igraph")
  traced <- character()
  on.exit({
    for (name in traced) {
      invisible(capture.output(untrace(name, where = namespace)))
    }
  }, add = TRUE)
  for (name in algorithms) {
    invisible(capture.output(trace(
      name, tracer = quote(stop("Injected regression-test failure.")),
      print = FALSE, where = namespace
    )))
    traced <- c(traced, name)
  }
  force(expression)
}

g <- igraph::disjoint_union(igraph::make_full_graph(5),
                            igraph::make_full_graph(5))
g <- igraph::add_edges(g, c(5, 6))
g <- igraph::set_vertex_attr(g, "name", value = paste0("org_", seq_len(10)))

check("original three-field return contract and types", {
  result <- detect_best_community(g)
  stopifnot(identical(names(result), c("best_algorithm", "best_modularity", "num_communities")),
            is.character(result$best_algorithm), is.double(result$best_modularity),
            is.integer(result$num_communities), result$num_communities == 2L,
            isTRUE(all.equal(result$best_modularity, 19 / 42, tolerance = 1e-12)))
})

check("all six candidates, score audit, and named vertex order", {
  result <- detect_best_community(g, details = TRUE)
  stopifnot(nrow(result$scores) == 6L, all(result$scores$status == "ok"),
            identical(names(result$membership), igraph::vertex_attr(g, "name")))
  verify_scores(result)
  stopifnot(length(unique(result$membership[1:5])) == 1L,
            length(unique(result$membership[6:10])) == 1L,
            result$membership[[1]] != result$membership[[6]])
})

check("input graph and attributes are unchanged", {
  attributed <- igraph::set_edge_attr(g, "weight", value = seq_len(igraph::ecount(g)))
  attributed <- igraph::set_edge_attr(attributed, "note", value = "original")
  snapshot <- function(input) list(
    vertices = igraph::vcount(input), directed = igraph::is_directed(input),
    edges = igraph::as_edgelist(input), graph_attributes = igraph::graph_attr(input),
    vertex_attributes = igraph::vertex_attr(input),
    edge_attributes = igraph::edge_attr(input)
  )
  # igraph may populate internal caches on reads; compare graph data rather
  # than serialization of its internal mutable environment.
  before <- snapshot(attributed)
  detect_best_community(attributed, algorithms = "Louvain", details = TRUE)
  stopifnot(identical(before, snapshot(attributed)))
})

d <- igraph::make_graph(c(1, 2, 2, 1, 2, 3, 3, 1, 4, 5, 5, 4,
                          5, 6, 6, 4, 3, 4), directed = TRUE)
check("directed partitions are evaluated with directed modularity", {
  result <- detect_best_community(d, details = TRUE)
  stopifnot(igraph::is_directed(result$graph), all(result$scores$status == "ok"))
  verify_scores(result)
  m <- result$memberships[["Fast Greedy"]]
  directed_q <- igraph::modularity(d, m, directed = TRUE)
  u <- igraph::as_undirected(d, mode = "collapse")
  undirected_q <- igraph::modularity(u, m)
  stopifnot(abs(directed_q - undirected_q) > 1e-6)
})

check("explicit direction collapse uses a simple undirected graph", {
  result <- detect_best_community(d, directed = "collapse", details = TRUE)
  stopifnot(!igraph::is_directed(result$graph), igraph::is_simple(result$graph),
            result$settings$input_directed, !result$settings$analysis_directed)
  verify_scores(result)
})

check("reject-directed mode returns an explicit typed failure", {
  captured <- capture_warnings(detect_best_community(d, directed = "error", details = TRUE))
  expect_missing_summary(captured$value)
  stopifnot(length(captured$warnings) == 1L,
            all(captured$value$scores$status == "skipped"))
})

check("self-loops removed even without parallel edges", {
  loop_graph <- igraph::add_edges(g, c(1, 1))
  result <- detect_best_community(loop_graph, algorithms = "Louvain", details = TRUE)
  stopifnot(igraph::is_simple(result$graph), result$settings$loops_removed == 1L,
            igraph::ecount(result$graph) == igraph::ecount(g))
})

multi <- igraph::make_graph(c(1, 2, 1, 2, 2, 1, 2, 3, 3, 3), directed = TRUE)
multi <- igraph::set_edge_attr(multi, "weight", value = c(2, 3, 7, 11, 13))
check("parallel weighted edges sum; reciprocal edges stay directed", {
  result <- detect_best_community(multi, algorithms = "Louvain", details = TRUE)
  edges <- igraph::as_data_frame(result$graph, what = "edges")
  stopifnot(igraph::ecount(result$graph) == 3L,
            edges$weight[edges$from == 1 & edges$to == 2] == 5,
            edges$weight[edges$from == 2 & edges$to == 1] == 7,
            result$settings$loops_removed == 1L, result$settings$edges_merged == 1L)
  verify_scores(result)
})

check("weighted direction collapse sums reciprocal strengths", {
  result <- detect_best_community(multi, algorithms = "Louvain",
                                  directed = "collapse", details = TRUE)
  stopifnot(!igraph::is_directed(result$graph),
            identical(sort(igraph::edge_attr(result$graph, "weight")), c(11, 12)))
  verify_scores(result)
})

check("NA weights produces binary ties, not parallel-edge counts", {
  result <- detect_best_community(multi, algorithms = "Louvain", weights = NA,
                                  directed = "collapse", details = TRUE)
  stopifnot(!result$settings$weighted, igraph::ecount(result$graph) == 2L,
            !"weight" %in% igraph::edge_attr_names(result$graph))
  verify_scores(result)
})

weighted <- igraph::set_edge_attr(g, "weight", value = c(rep(4, 20), 0.5))
check("weighted six-method comparison uses a common strength objective", {
  result <- detect_best_community(weighted, details = TRUE)
  stopifnot(all(result$scores$status == "ok"), result$settings$weighted)
  verify_scores(result)
})

check("weighted edge-betweenness cut is selected using strength modularity", {
  result <- detect_best_community(weighted, algorithms = "Edge Betweenness", details = TRUE)
  w <- igraph::edge_attr(weighted, "weight")
  fit <- igraph::cluster_edge_betweenness(weighted, weights = 1 / w,
                                         directed = FALSE, modularity = FALSE,
                                         membership = FALSE)
  qs <- vapply(seq_len(igraph::vcount(weighted)), function(k) {
    igraph::modularity(weighted, igraph::cut_at(fit, no = k), weights = w)
  }, numeric(1))
  stopifnot(isTRUE(all.equal(result$best_modularity, max(qs), tolerance = 1e-12)))
})

check("weighted directed edge betweenness and isolates retain all vertices", {
  disconnected <- igraph::add_vertices(multi, 2)
  result <- detect_best_community(disconnected, details = TRUE)
  stopifnot(all(result$scores$status == "ok"),
            length(result$membership) == igraph::vcount(disconnected))
  verify_scores(result)
})

check("numeric weight overrides match equivalent graph attributes", {
  a <- detect_best_community(g, algorithms = "Louvain", weights = seq_len(21), details = TRUE)
  b <- detect_best_community(igraph::set_edge_attr(g, "weight", value = seq_len(21)),
                            algorithms = "Louvain", details = TRUE)
  stopifnot(identical(a$membership, b$membership),
            identical(a$best_modularity, b$best_modularity))
})

check("vertex weight attributes cannot silently change Infomap", {
  vertex_weighted <- igraph::set_vertex_attr(g, "weight", value = c(1000, rep(1, 9)))
  a <- detect_best_community(g, algorithms = "Infomap", details = TRUE)
  b <- detect_best_community(vertex_weighted, algorithms = "Infomap", details = TRUE)
  stopifnot(identical(a$membership, b$membership))
})

check("empty, edgeless, and loop-only graphs have undefined modularity", {
  for (input in list(igraph::make_empty_graph(0), igraph::make_empty_graph(4),
                     igraph::make_graph(c(1, 1), n = 3, directed = FALSE))) {
    captured <- capture_warnings(detect_best_community(input, details = TRUE))
    expect_missing_summary(captured$value)
    stopifnot(length(captured$warnings) == 1L, is.null(captured$value$membership),
              all(captured$value$scores$status == "skipped"))
  }
})

check("invalid graph data returns missing summary with a clear warning", {
  captured <- capture_warnings(detect_best_community("not a graph", details = TRUE))
  expect_missing_summary(captured$value)
  stopifnot(length(captured$warnings) == 1L)
  for (weights in list(c(-1, rep(1, 20)), c(0, rep(1, 20)), c(NA, rep(1, 20)),
                       c(Inf, rep(1, 20)), c(NaN, rep(1, 20)), "invalid", c(1, 2))) {
    captured <- capture_warnings(detect_best_community(g, weights = weights))
    expect_missing_summary(captured$value)
    stopifnot(length(captured$warnings) == 1L)
  }
})

check("invalid controls are explicit errors", {
  expect_error(detect_best_community(g, algorithms = character()))
  expect_error(detect_best_community(g, algorithms = "Louvian"))
  expect_error(detect_best_community(g, algorithms = c("Louvain", "Louvain")))
  expect_error(detect_best_community(g, details = NA))
  expect_error(detect_best_community(g, seed = -1))
  expect_error(detect_best_community(g, seed = 1.5))
  expect_error(detect_best_community(g, directed = "invalid"))
})

check("seeded calls reproduce results and restore the caller RNG state", {
  set.seed(714)
  before <- .Random.seed
  a <- detect_best_community(g, details = TRUE, seed = 9L)
  stopifnot(identical(.Random.seed, before))
  b <- detect_best_community(g, details = TRUE, seed = 9L)
  stopifnot(identical(a$scores, b$scores), identical(a$memberships, b$memberships),
            identical(.Random.seed, before))
})

check("a seeded call does not create a previously absent RNG state", {
  saved <- .Random.seed
  rm(".Random.seed", envir = .GlobalEnv)
  detect_best_community(g, algorithms = "Louvain")
  stopifnot(!exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE))
  assign(".Random.seed", saved, envir = .GlobalEnv)
})

check("NULL seed advances the caller random stream", {
  set.seed(714)
  before <- .Random.seed
  detect_best_community(g, algorithms = "Louvain", seed = NULL)
  stopifnot(!identical(before, .Random.seed))
})

check("a single algorithm failure retains other results and diagnostics", {
  captured <- with_algorithm_failures("cluster_fast_greedy", capture_warnings(
    detect_best_community(g, algorithms = c("Fast Greedy", "Louvain"), details = TRUE)
  ))
  result <- captured$value
  stopifnot(result$best_algorithm == "Louvain", result$scores$status[[1]] == "error",
            grepl("Injected", result$scores$error[[1]]), length(captured$warnings) == 1L)
  verify_scores(result)
})

check("total algorithm failure returns typed NAs without secondary errors", {
  captured <- with_algorithm_failures(c("cluster_fast_greedy", "cluster_louvain"),
    capture_warnings(detect_best_community(
      g, algorithms = c("Fast Greedy", "Louvain"), details = TRUE
    )))
  expect_missing_summary(captured$value)
  stopifnot(all(captured$value$scores$status == "error"),
            length(captured$warnings) == 1L,
            grepl("All candidate algorithms failed", captured$value$error))
})

check("an exact modularity tie follows the requested algorithm order", {
  separated <- igraph::disjoint_union(igraph::make_full_graph(4),
                                     igraph::make_full_graph(4))
  result <- detect_best_community(separated,
                                  algorithms = c("Walktrap", "Fast Greedy"), details = TRUE)
  stopifnot(result$scores$modularity[[1]] == result$scores$modularity[[2]],
            result$best_algorithm == "Walktrap")
})

check("batch summaries bind without dplyr and retain failure rows", {
  networks <- list(g, igraph::make_empty_graph(3))
  batch <- capture_warnings(do.call(rbind, lapply(seq_along(networks), function(i) {
    result <- detect_best_community(networks[[i]], algorithms = "Louvain")
    data.frame(network_id = i, best_algorithm = result$best_algorithm,
               best_modularity = result$best_modularity,
               num_communities = result$num_communities)
  })))$value
  stopifnot(nrow(batch) == 2L, is.na(batch$best_modularity[[2]]),
            is.numeric(batch$best_modularity), is.integer(batch$num_communities))
})

cat("\nR:", R.version.string, "\n")
cat("igraph:", as.character(utils::packageVersion("igraph")), "\n")
cat("Checks passed:", passed, "\n")
if (length(failed)) {
  cat("Failures:\n", paste(failed, collapse = "\n"), "\n")
  stop(length(failed), " regression check(s) failed.", call. = FALSE)
}
cat("All regression checks passed.\n")
