# Fresh end-to-end validation against planted groups and random controls.
# Run from the repository root: Rscript --vanilla tests/synthetic_validation.R
source("R/detect_best_community.R")
stopifnot(requireNamespace("igraph", quietly = TRUE))
dir.create("validation", showWarnings = FALSE)

make_synthetic <- function(sizes, within, between, directed = FALSE,
                           weighted = FALSE, seed = 1L, asymmetry = FALSE) {
  set.seed(seed)
  truth <- rep(seq_along(sizes), sizes)
  n <- length(truth)
  p <- matrix(between, length(sizes), length(sizes))
  diag(p) <- within
  if (directed && asymmetry && length(sizes) >= 2L) {
    p[1, 2] <- between * 2
    p[2, 1] <- between / 2
  }
  a <- matrix(stats::runif(n * n) < p[truth, truth], n, n)
  diag(a) <- FALSE
  if (!directed) {
    a[lower.tri(a)] <- FALSE
    a <- a | t(a)
  }
  graph <- igraph::graph_from_adjacency_matrix(
    a * 1, mode = if (directed) "directed" else "undirected", diag = FALSE
  )
  if (weighted && igraph::ecount(graph)) {
    endpoints <- igraph::ends(graph, igraph::E(graph), names = FALSE)
    internal <- truth[endpoints[, 1]] == truth[endpoints[, 2]]
    strength <- stats::runif(length(internal), 0.1, 0.6)
    strength[internal] <- stats::runif(sum(internal), 2, 6)
    graph <- igraph::set_edge_attr(graph, "weight", value = strength)
  }
  graph <- igraph::set_vertex_attr(graph, "name", value = paste0("synthetic_", seq_len(n)))
  list(graph = graph, truth = truth)
}

# Independent adjacency-matrix calculation, not a call to igraph::modularity.
# For symmetric A this is ordinary undirected modularity; for asymmetric A
# it uses out-strength and in-strength and is directed modularity.
manual_modularity <- function(graph, membership, weighted) {
  a <- as.matrix(igraph::as_adjacency_matrix(
    graph, attr = if (weighted) "weight" else NULL, sparse = FALSE
  ))
  mass <- sum(a)
  stopifnot(mass > 0)
  expected <- outer(rowSums(a), colSums(a)) / mass
  same_group <- outer(unname(membership), unname(membership), "==")
  sum((a - expected) * same_group) / mass
}

audit <- function(result) {
  stopifnot(is.finite(result$best_modularity),
            length(result$membership) == igraph::vcount(result$graph))
  good <- result$scores$status == "ok"
  stopifnot(abs(result$best_modularity - max(result$scores$modularity[good])) < 1e-10)
  for (algorithm in names(result$memberships)) {
    membership <- result$memberships[[algorithm]]
    stopifnot(length(membership) == igraph::vcount(result$graph), !anyNA(membership))
    q <- manual_modularity(result$graph, membership, result$settings$weighted)
    recorded <- result$scores$modularity[result$scores$algorithm == algorithm]
    stopifnot(abs(q - recorded) < 1e-10)
  }
}

scenarios <- list(
  strong_two = list(label = "Two clear groups", sizes = c(20, 20),
                    within = 0.65, between = 0.01, directed = FALSE,
                    weighted = FALSE, strong = TRUE, repetitions = 5L),
  strong_three = list(label = "Three clear groups", sizes = c(20, 20, 20),
                      within = 0.55, between = 0.01, directed = FALSE,
                      weighted = FALSE, strong = TRUE, repetitions = 5L),
  directed_three = list(label = "Three directed groups", sizes = c(20, 20, 20),
                        within = 0.50, between = 0.02, directed = TRUE,
                        weighted = FALSE, strong = TRUE, repetitions = 5L),
  weighted_three = list(label = "Three weighted groups", sizes = c(20, 20, 20),
                        within = 0.35, between = 0.05, directed = FALSE,
                        weighted = TRUE, strong = TRUE, repetitions = 5L),
  sparse_three = list(label = "Three sparse groups", sizes = c(30, 30, 30),
                      within = 0.12, between = 0.003, directed = FALSE,
                      weighted = FALSE, strong = FALSE, repetitions = 5L),
  random_control = list(label = "Random graph control", sizes = 60,
                        within = 0.10, between = 0.10, directed = FALSE,
                        weighted = FALSE, strong = FALSE, repetitions = 5L),
  larger_four = list(label = "Four larger groups", sizes = rep(60, 4),
                     within = 0.15, between = 0.001, directed = FALSE,
                     weighted = FALSE, strong = TRUE, repetitions = 3L)
)

runs <- list()
candidates <- list()
counter <- 0L
for (scenario_id in seq_along(scenarios)) {
  scenario <- scenarios[[scenario_id]]
  scenario_name <- names(scenarios)[[scenario_id]]
  for (replicate in seq_len(scenario$repetitions)) {
    counter <- counter + 1L
    generated <- make_synthetic(
      scenario$sizes, scenario$within, scenario$between,
      directed = scenario$directed, weighted = scenario$weighted,
      asymmetry = scenario$directed, seed = scenario_id * 1000L + replicate
    )
    start <- proc.time()[["elapsed"]]
    result <- detect_best_community(generated$graph, seed = 100L + replicate, details = TRUE)
    elapsed <- proc.time()[["elapsed"]] - start
    audit(result)
    ari <- if (scenario_name == "random_control") NA_real_ else
      igraph::compare(result$membership, generated$truth, method = "adjusted.rand")
    recovered_k <- result$num_communities == length(scenario$sizes)
    if (scenario$strong) stopifnot(recovered_k, ari > 0.95)
    row <- data.frame(
      scenario = scenario_name, label = scenario$label, replicate = replicate,
      vertices = igraph::vcount(generated$graph), edges = igraph::ecount(generated$graph),
      planted_groups = if (scenario_name == "random_control") NA_integer_ else length(scenario$sizes),
      best_algorithm = result$best_algorithm, selected_groups = result$num_communities,
      modularity = result$best_modularity, adjusted_rand = ari,
      elapsed_seconds = elapsed, successful_algorithms = sum(result$scores$status == "ok"),
      failed_algorithms = sum(result$scores$status == "error"),
      algorithms_with_warnings = sum(nzchar(result$scores$warnings)),
      stringsAsFactors = FALSE
    )
    runs[[counter]] <- row
    scores <- result$scores
    scores$scenario <- scenario_name
    scores$replicate <- replicate
    scores$adjusted_rand <- vapply(scores$algorithm, function(algorithm) {
      if (scenario_name == "random_control" ||
          is.null(result$memberships[[algorithm]])) return(NA_real_)
      igraph::compare(result$memberships[[algorithm]], generated$truth, method = "adjusted.rand")
    }, numeric(1))
    candidates[[counter]] <- scores
    cat(sprintf("%s %d/%d: n=%d, k=%d, ARI=%s, %.3fs, methods=%d/6\n",
                scenario_name, replicate, scenario$repetitions, row$vertices,
                row$selected_groups, if (is.na(ari)) "n/a" else sprintf("%.3f", ari),
                elapsed, row$successful_algorithms))
    flush.console()
  }
}

# Small-graph stress checks also exercise loops, multiedges, isolates,
# direction, varying density, binary edges, and positive strengths.
fuzz <- list()
for (replicate in seq_len(30)) {
  set.seed(9000L + replicate)
  n <- sample(0:25, 1)
  directed <- replicate %% 2L == 0L
  g <- igraph::sample_gnp(n, p = sample(c(0, 0.05, 0.2, 0.8, 1), 1),
                          directed = directed, loops = FALSE)
  if (n > 0 && replicate %% 3L == 0L) g <- igraph::add_edges(g, c(1, 1))
  if (igraph::ecount(g) > 0 && replicate %% 5L == 0L) {
    endpoints <- igraph::ends(g, igraph::E(g)[1], names = FALSE)
    g <- igraph::add_edges(g, as.vector(t(endpoints)))
  }
  if (igraph::ecount(g) > 0 && replicate %% 2L == 0L) {
    g <- igraph::set_edge_attr(g, "weight", value = exp(stats::rnorm(igraph::ecount(g))))
  }
  warnings <- character()
  result <- withCallingHandlers(detect_best_community(g, details = TRUE),
    warning = function(w) {
      warnings <<- c(warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    })
  edgeless <- igraph::ecount(result$graph) == 0L
  if (edgeless) {
    stopifnot(is.na(result$best_modularity), is.null(result$membership),
              all(result$scores$status == "skipped"))
  } else {
    audit(result)
  }
  fuzz[[replicate]] <- data.frame(
    replicate = replicate, vertices = n, original_edges = igraph::ecount(g),
    directed = directed, edgeless_after_cleaning = edgeless,
    expected_failure = edgeless, unexpected_failure = !edgeless && is.na(result$best_modularity),
    successful_algorithms = sum(result$scores$status == "ok"),
    failed_algorithms = sum(result$scores$status == "error"),
    warnings = paste(warnings, collapse = " | ")
  )
}

runs <- do.call(rbind, runs)
candidates <- do.call(rbind, candidates)
fuzz <- do.call(rbind, fuzz)
utils::write.csv(runs, "validation/synthetic_runs.csv", row.names = FALSE, na = "")
utils::write.csv(candidates, "validation/synthetic_candidates.csv", row.names = FALSE, na = "")
utils::write.csv(fuzz, "validation/synthetic_stress.csv", row.names = FALSE, na = "")

summary <- do.call(rbind, lapply(names(scenarios), function(name) {
  rows <- runs[runs$scenario == name, ]
  data.frame(
    scenario = rows$label[[1]], networks = nrow(rows), vertices = rows$vertices[[1]],
    planted_groups = rows$planted_groups[[1]],
    selected_groups_min = min(rows$selected_groups), selected_groups_max = max(rows$selected_groups),
    mean_adjusted_rand = if (all(is.na(rows$adjusted_rand))) NA_real_ else mean(rows$adjusted_rand),
    min_adjusted_rand = if (all(is.na(rows$adjusted_rand))) NA_real_ else min(rows$adjusted_rand),
    mean_seconds = mean(rows$elapsed_seconds), max_seconds = max(rows$elapsed_seconds),
    failed_algorithms = sum(rows$failed_algorithms),
    stringsAsFactors = FALSE
  )
}))
utils::write.csv(summary, "validation/synthetic_summary.csv", row.names = FALSE, na = "")

md <- c(
  "# Synthetic network validation", "",
  paste0("Run on ", Sys.Date(), " with ", R.version.string,
         " and igraph ", utils::packageVersion("igraph"), "."), "",
  sprintf("Tested **%d generated networks** plus **%d small-graph stress cases**.",
          nrow(runs), nrow(fuzz)),
  "All six default algorithms were requested on every network.", "",
  "| Scenario | Networks | Vertices | Planted groups | Selected groups | Mean ARI | Mean seconds | Algorithm errors |",
  "| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"
)
for (i in seq_len(nrow(summary))) {
  row <- summary[i, ]
  md <- c(md, sprintf("| %s | %d | %d | %s | %s | %s | %.3f | %d |",
    row$scenario, row$networks, row$vertices,
    if (is.na(row$planted_groups)) "None planted" else row$planted_groups,
    if (row$selected_groups_min == row$selected_groups_max) row$selected_groups_min else
      paste0(row$selected_groups_min, "-", row$selected_groups_max),
    if (is.na(row$mean_adjusted_rand)) "n/a" else sprintf("%.3f", row$mean_adjusted_rand),
    row$mean_seconds, row$failed_algorithms))
}
md <- c(md, "", "ARI (adjusted Rand index) compares the selected partition with the known",
  "planted groups; 1 means exact recovery up to relabeling. It is not computed",
  "for the random control because no groups were planted.", "",
  "## Implementation checks", "",
  "- Independently recomputed every successful candidate's modularity from its adjacency matrix.",
  "- Checked that the selected candidate attains the highest recorded modularity.",
  "- Checked membership length and missing labels for every successful candidate.",
  "- Required the correct group count and ARI above 0.95 in the clear-group scenarios.",
  sprintf("- Stress cases: %d expected edgeless returns, %d unexpected total failures, %d recorded individual algorithm failures.",
          sum(fuzz$expected_failure), sum(fuzz$unexpected_failure), sum(fuzz$failed_algorithms)),
  "", "## Interpretation", "",
  "Clear planted groups are a useful recovery check, but sparse graphs can be",
  "ambiguous. Inspect the sparse-case results rather than treating group-count",
  "differences as an implementation error. The random control also illustrates",
  "that maximizing modularity can produce multiple groups in a graph with no",
  "planted community structure. This function is not a significance test.", "",
  "Timings are elapsed times for complete six-algorithm calls on this computer.",
  "They are a small benchmark, not a scalability guarantee. Results are reproducible",
  "for the recorded seeds and software versions; timings will vary.", "",
  "## Reproduce", "", "```sh", "Rscript --vanilla tests/synthetic_validation.R", "```", "",
  "The CSV files beside this report retain all per-network results, per-method",
  "diagnostics, seeds (specified in the script), and small-graph stress outcomes."
)
writeLines(md, "validation/SYNTHETIC_RESULTS.md")
cat("\n")
print(summary, row.names = FALSE)
cat(sprintf("\nAll audits passed: %d generated networks + %d stress cases.\n",
            nrow(runs), nrow(fuzz)))
