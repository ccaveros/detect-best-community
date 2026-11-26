# Run from the repository root: Rscript --vanilla examples/example.R
source("R/detect_best_community.R")

# Two dense communities connected by one edge; no private research data.
g <- igraph::disjoint_union(igraph::make_full_graph(5),
                            igraph::make_full_graph(5))
g <- igraph::add_edges(g, c(5, 6))
g <- igraph::set_vertex_attr(g, "name", value = paste0("org_", seq_len(10)))

result <- detect_best_community(g, details = TRUE)
print(result[c("best_algorithm", "best_modularity", "num_communities")])
print(result$scores)
print(result$membership)

# Adapted version of the original Sudan batch example. The default return
# still has exactly the three original summary fields; no dplyr is required.
networks <- list(g, igraph::make_ring(8))
batch_results <- do.call(rbind, lapply(seq_along(networks), function(i) {
  result <- detect_best_community(networks[[i]])
  data.frame(network_id = i,
             best_algorithm = result$best_algorithm,
             best_modularity = result$best_modularity,
             num_communities = result$num_communities)
}))
print(batch_results)
