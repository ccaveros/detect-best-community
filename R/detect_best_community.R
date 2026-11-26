# Compare candidate igraph partitions using modularity on one common graph.
# Original function: Cecilia Cavero-Sanchez (2025).
# Requires igraph; it does not need to be attached with library().

detect_best_community <- function(
    graph,
    algorithms = c("Edge Betweenness", "Fast Greedy", "Infomap", "Louvain",
                   "Leading Eigenvector", "Walktrap"),
    weights = NULL,
    directed = c("preserve", "collapse", "error"),
    seed = 1L,
    details = FALSE) {
  if (!requireNamespace("igraph", quietly = TRUE)) {
    stop("Package 'igraph' is required. Install it with install.packages('igraph').",
         call. = FALSE)
  }
  available <- c("Edge Betweenness", "Fast Greedy", "Infomap", "Louvain",
                 "Leading Eigenvector", "Walktrap")
  if (!is.character(algorithms) || !length(algorithms) ||
      anyNA(algorithms) || anyDuplicated(algorithms) ||
      any(!algorithms %in% available)) {
    stop("'algorithms' must contain unique names from: ",
         paste(available, collapse = ", "), call. = FALSE)
  }
  directed <- match.arg(directed)
  if (!is.logical(details) || length(details) != 1L || is.na(details)) {
    stop("'details' must be TRUE or FALSE.", call. = FALSE)
  }
  if (!is.null(seed) &&
      (!is.numeric(seed) || length(seed) != 1L || !is.finite(seed) ||
       seed < 0 || seed > .Machine$integer.max || seed != floor(seed))) {
    stop("'seed' must be NULL or one non-negative integer.", call. = FALSE)
  }

  scores <- data.frame(
    algorithm = algorithms, status = "skipped", modularity = NA_real_,
    num_communities = NA_integer_, warnings = "", error = "",
    stringsAsFactors = FALSE
  )
  memberships <- list()
  settings <- list(seed = seed, directed = directed,
                   igraph_version = as.character(utils::packageVersion("igraph")))
  evaluation_graph <- NULL
  finish <- function(best = NULL, problem = NULL) {
    result <- list(best_algorithm = NA_character_, best_modularity = NA_real_,
                   num_communities = NA_integer_)
    if (!is.null(best)) {
      result$best_algorithm <- scores$algorithm[[best]]
      result$best_modularity <- scores$modularity[[best]]
      result$num_communities <- scores$num_communities[[best]]
    }
    if (details) {
      result <- c(result, list(
        membership = if (is.null(best)) NULL else
          memberships[[result$best_algorithm]],
        memberships = memberships, scores = scores, graph = evaluation_graph,
        settings = settings, error = problem
      ))
    }
    result
  }
  fail_input <- function(problem) {
    scores$error[] <<- problem
    warning(problem, call. = FALSE)
    finish(problem = problem)
  }
  if (!igraph::is_igraph(graph)) {
    return(fail_input("Input is not an igraph object."))
  }
  settings$input_vertices <- igraph::vcount(graph)
  settings$input_edges <- igraph::ecount(graph)
  settings$input_directed <- igraph::is_directed(graph)
  if (settings$input_directed && directed == "error") {
    return(fail_input("Directed input is not allowed when directed = 'error'."))
  }

  # NULL uses the input weight attribute if present; scalar NA ignores it.
  unweighted <- is.numeric(weights) && length(weights) == 1L &&
    is.na(weights) && !is.nan(weights)
  # NA is logical in R, so accept the usual weights = NA spelling too.
  unweighted <- unweighted || identical(weights, NA)
  if (is.null(weights)) {
    weights <- if ("weight" %in% igraph::edge_attr_names(graph))
      igraph::edge_attr(graph, "weight") else NULL
    unweighted <- is.null(weights)
  }
  if (!unweighted &&
      (!is.numeric(weights) || length(weights) != igraph::ecount(graph) ||
       any(!is.finite(weights)) || any(weights <= 0))) {
    return(fail_input(
      "Weights must be finite positive strengths, one per original edge; use weights = NA for binary analysis."
    ))
  }

  # Discard other edge attributes rather than applying global aggregation rules.
  # Vertex attributes and vertex order are preserved; the input is not mutated.
  g <- graph
  for (attribute in igraph::edge_attr_names(g)) {
    g <- igraph::delete_edge_attr(g, attribute)
  }
  if (!unweighted) g <- igraph::set_edge_attr(g, "weight", value = weights)
  settings$weighted <- !unweighted
  settings$loops_removed <- sum(igraph::which_loop(g))
  g <- igraph::simplify(g, remove.multiple = TRUE, remove.loops = TRUE,
                        edge.attr.comb = list(weight = "sum", "ignore"))
  if (igraph::is_directed(g) && directed == "collapse") {
    g <- igraph::as_undirected(g, mode = "collapse",
                              edge.attr.comb = list(weight = "sum", "ignore"))
  }
  evaluation_graph <- g
  settings$analysis_vertices <- igraph::vcount(g)
  settings$analysis_edges <- igraph::ecount(g)
  settings$analysis_directed <- igraph::is_directed(g)
  settings$edges_merged <- settings$input_edges - settings$loops_removed -
    settings$analysis_edges
  if (igraph::vcount(g) == 0L || igraph::ecount(g) == 0L) {
    return(fail_input(
      "The cleaned graph has no edges; modularity and a best partition are undefined."
    ))
  }
  strength <- if (unweighted) rep(1, igraph::ecount(g)) else
    igraph::edge_attr(g, "weight")
  if (any(!is.finite(strength)) || !is.finite(sum(strength))) {
    return(fail_input("Aggregated edge strengths overflow; rescale the input weights."))
  }
  # Four candidate methods require an undirected representation. Their
  # partitions are still evaluated on g using the SAME modularity definition.
  undirected_graph <- if (igraph::is_directed(g))
    igraph::as_undirected(g, mode = "collapse",
                          edge.attr.comb = list(weight = "sum", "ignore")) else g
  undirected_strength <- if (unweighted)
    rep(1, igraph::ecount(undirected_graph)) else
      igraph::edge_attr(undirected_graph, "weight")
  if (any(!is.finite(undirected_strength)) ||
      !is.finite(sum(undirected_strength))) {
    return(fail_input("Projected edge strengths overflow; rescale the input weights."))
  }
  score_partition <- function(membership) {
    igraph::modularity(g, membership, weights = strength, resolution = 1,
                       directed = igraph::is_directed(g))
  }

  # Make seeded calls reproducible without changing the caller's random stream.
  if (!is.null(seed)) {
    had_seed <- exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)
    old_seed <- if (had_seed) get(".Random.seed", envir = .GlobalEnv) else NULL
    on.exit({
      if (had_seed) {
        assign(".Random.seed", old_seed, envir = .GlobalEnv)
      } else if (exists(".Random.seed", envir = .GlobalEnv, inherits = FALSE)) {
        rm(".Random.seed", envir = .GlobalEnv)
      }
    }, add = TRUE)
    set.seed(as.integer(seed))
  }

  run_algorithm <- function(algorithm) {
    if (algorithm == "Edge Betweenness" && !unweighted) {
      # Betweenness uses distances; the other algorithms use strengths.
      # Build the hierarchy with reciprocal strengths, then choose its cut
      # using strength-based modularity on g, NOT inverse-weight modularity.
      distance <- 1 / strength
      if (any(!is.finite(distance))) {
        stop("Reciprocal strengths overflow; rescale weights for edge betweenness.")
      }
      fit <- igraph::cluster_edge_betweenness(
        g, weights = distance, directed = igraph::is_directed(g),
        modularity = FALSE, membership = FALSE
      )
      minimum_k <- igraph::components(g, mode = "weak")$no
      best_q <- -Inf
      best_membership <- NULL
      for (k in seq.int(minimum_k, igraph::vcount(g))) {
        candidate <- igraph::cut_at(fit, no = k)
        q <- score_partition(candidate)
        if (is.finite(q) && q > best_q) {
          best_q <- q
          best_membership <- candidate
        }
      }
      if (is.null(best_membership)) stop("No finite-modularity cut was found.")
      return(best_membership)
    }
    fit <- switch(
      algorithm,
      "Edge Betweenness" = igraph::cluster_edge_betweenness(
        g, weights = NA, directed = igraph::is_directed(g)),
      "Fast Greedy" = igraph::cluster_fast_greedy(
        undirected_graph, weights = undirected_strength),
      "Infomap" = igraph::cluster_infomap(
        g, e.weights = strength, v.weights = rep(1, igraph::vcount(g))),
      "Louvain" = igraph::cluster_louvain(
        undirected_graph, weights = undirected_strength),
      "Leading Eigenvector" = igraph::cluster_leading_eigen(
        undirected_graph, weights = undirected_strength),
      "Walktrap" = igraph::cluster_walktrap(
        undirected_graph, weights = undirected_strength)
    )
    igraph::membership(fit)
  }

  for (i in seq_along(algorithms)) {
    captured_warnings <- character()
    outcome <- tryCatch(withCallingHandlers({
      membership <- run_algorithm(algorithms[[i]])
      if (length(membership) != igraph::vcount(g) ||
          anyNA(membership) || any(!is.finite(membership)) ||
          any(membership < 1) || any(membership != floor(membership))) {
        stop("Algorithm returned an invalid membership vector.")
      }
      membership <- as.integer(membership)
      if ("name" %in% igraph::vertex_attr_names(g)) {
        names(membership) <- igraph::vertex_attr(g, "name")
      }
      q <- score_partition(membership)
      if (length(q) != 1L || !is.finite(q)) stop("Modularity is not finite.")
      list(membership = membership, modularity = q)
    }, warning = function(w) {
      captured_warnings <<- c(captured_warnings, conditionMessage(w))
      invokeRestart("muffleWarning")
    }), error = function(e) e)
    scores$warnings[[i]] <- paste(unique(captured_warnings), collapse = " | ")
    if (inherits(outcome, "error")) {
      scores$status[[i]] <- "error"
      scores$error[[i]] <- conditionMessage(outcome)
    } else {
      scores$status[[i]] <- "ok"
      scores$modularity[[i]] <- outcome$modularity
      scores$num_communities[[i]] <- length(unique(outcome$membership))
      memberships[[algorithms[[i]]]] <- outcome$membership
    }
  }
  usable <- which(scores$status == "ok" & is.finite(scores$modularity))
  if (!length(usable)) {
    problem <- paste0("All candidate algorithms failed: ",
                      paste(paste0(scores$algorithm, ": ", scores$error), collapse = "; "))
    warning(problem, call. = FALSE)
    return(finish(problem = problem))
  }
  if (any(scores$status == "error")) {
    warning("Failed algorithms: ",
            paste(scores$algorithm[scores$status == "error"], collapse = ", "),
            ". Other results were retained; use details = TRUE to inspect errors.",
            call. = FALSE)
  }
  # Exact ties are resolved in the user-supplied algorithm order.
  finish(best = usable[[which.max(scores$modularity[usable])]])
}
