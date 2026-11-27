# Compare community detection algorithms in R

`detect_best_community()` runs up to six igraph community detection methods
and selects the returned partition with the highest modularity **on the same
cleaned graph**. It preserves the three summary fields in Cecilia
Cavero-Sanchez's original 2025 function, while adding reproducibility and
optional diagnostics.

This is a comparison of candidate partitions under one criterion. A higher
modularity score does not establish that an algorithm is generally better,
recover the true groups, select the number of blocks in an SBM, or measure
structural equivalence. Infomap, for example, optimizes the map equation;
this function evaluates its resulting partition using modularity.

## Quick start

Download or clone this repository, open R in its root directory, and run:

```r
install.packages("igraph") # once, if needed
source("R/detect_best_community.R")

g <- igraph::make_graph("Zachary")
detect_best_community(g)

result <- detect_best_community(g, details = TRUE)
result$scores       # every requested algorithm, including failures/warnings
result$membership   # selected partition, in input vertex order
result$memberships  # every successful candidate partition
```

Only igraph is required. It does not need to be attached with `library()`.
The function uses qualified calls and the current `as_undirected()` name.
See [VALIDATION.md](VALIDATION.md) for the versions actually tested.
See the [synthetic network results](validation/SYNTHETIC_RESULTS.md) for a
further 33 generated networks and 30 small-graph stress cases. The selected
partitions recovered all clear planted groups exactly; sparse and random
controls illustrate the limits of ranking by modularity.

## Arguments

| Argument | Default | Meaning |
| --- | --- | --- |
| `graph` | required | An igraph object. |
| `algorithms` | all six below | An ordered vector of algorithm names. |
| `weights` | `NULL` | Use the graph's `weight` edge attribute if present; otherwise binary analysis. Supply a positive numeric vector to override weights, or `NA` to ignore them. |
| `directed` | `"preserve"` | Retain directions for evaluation; `"collapse"` explicitly requests undirected analysis; `"error"` rejects directed input. |
| `seed` | `1L` | Reproduce stochastic runs without changing the caller's random stream. `NULL` uses and advances that stream. |
| `details` | `FALSE` | Return the original summary only, or also partitions, scores, analysis graph, and settings. |

Candidate names, in the default tie-breaking order:

1. `"Edge Betweenness"`
2. `"Fast Greedy"`
3. `"Infomap"`
4. `"Louvain"`
5. `"Leading Eigenvector"`
6. `"Walktrap"`

Each algorithm is run once per call; Infomap uses igraph's default internal
trials. A seed makes that call reproducible, not an assessment of stability
across seeds or graphs. Exact ties go to the first requested algorithm;
inspect all scores before attributing meaning to that label. Near-equal
floating-point scores are not treated as exact ties.

## Graph and weight handling

Self-loops are always removed. Isolated vertices and input vertex order are
retained. Parallel edges are collapsed: binary analysis retains a single
tie, while weighted analysis sums positive strengths. Under
`directed = "collapse"`, reciprocal directed edges are combined in the same
way. The function does not modify the input graph.

Weights must be finite, strictly positive connection strengths. Missing,
zero, negative, or nonnumeric weights produce an explicit warning and an
NA summary. To analyze the corresponding binary graph, request
`weights = NA`; signed-weight community detection is outside this function's
scope. Non-weight edge attributes are omitted from the analysis copy.
Vertex attributes are preserved, but Infomap receives uniform vertex
weights so a vertex attribute called `weight` cannot silently change its
teleportation probabilities.

With directed input and the default `directed = "preserve"`:

| Method | Graph used to obtain its partition |
| --- | --- |
| Edge Betweenness, Infomap | Cleaned directed graph |
| Fast Greedy, Louvain, Leading Eigenvector, Walktrap | Collapsed undirected projection |

**All resulting partitions are rescored on the cleaned directed graph using
directed modularity, the same edge strengths, and resolution 1.** An
undirected-only algorithm therefore supplies a candidate partition; it is
not being represented as a directed optimizer. With undirected input or
`directed = "collapse"`, all candidates use undirected modularity instead.

For weighted Edge Betweenness, reciprocal strengths are used as distances
to build the hierarchy. All admissible cuts of that hierarchy are then
evaluated with the common strength-based modularity, and its highest-scoring
cut is retained. This avoids using inverse-strength modularity to choose
the partition. Edge Betweenness, particularly this cut search, can be
expensive on large graphs; choose a subset when appropriate:

```r
detect_best_community(g, algorithms = c("Louvain", "Infomap", "Walktrap"))
```

## Return values and failures

The default result remains:

```r
list(best_algorithm = "...", best_modularity = 0.0, num_communities = 1L)
```

`details = TRUE` also returns:

- `membership`: selected partition, named if the input vertices are named.
- `memberships`: a named list of all successful partitions.
- `scores`: algorithm, status, modularity, number of communities, warnings,
  and error text for each requested method.
- `graph`: the cleaned graph on which every modularity score is calculated.
- `settings`: preprocessing counts, direction/weight choices, seed, and
  igraph version.
- `error`: a graph-level or total-failure message; `NULL` on a usable result.

An individual algorithm failure is recorded and does not discard other
results. Invalid graph data, empty/edgeless cleaned graphs, or failure of all
algorithms produce typed NA summary fields and a warning. Modularity on an
edgeless graph is undefined; the function does not invent a best partition.
Invalid control arguments (such as a misspelled algorithm) raise an error.
Warnings from successful fits remain in `scores$warnings` when detailed
output is requested.

## Apply it to your own list of networks

Replace `inet_list_sudan` with your list. This avoids the unused initialization
and mixed vector/list construction in the original email example:

```r
sdn_results_d <- do.call(rbind, lapply(seq_along(inet_list_sudan), function(i) {
  result <- detect_best_community(inet_list_sudan[[i]])
  data.frame(network_id = i,
             best_algorithm = result$best_algorithm,
             best_modularity = result$best_modularity,
             num_communities = result$num_communities)
}))
```

For diagnostics, keep full results separately:

```r
full_results <- lapply(inet_list_sudan, detect_best_community, details = TRUE)
full_results[[1]]$scores
```

## Reproduce the checks

From the repository root:

```sh
Rscript --vanilla tests/run_tests.R
Rscript --vanilla examples/example.R
Rscript --vanilla tests/synthetic_validation.R
```

The examples and tests use synthetic graphs and igraph's public example
network. They contain no research data or email contents.

## Changes from the original function

- Replaced duplicated error handlers and out-of-scope logging variables.
- Isolated errors by algorithm instead of abandoning the entire comparison.
- Removed loops even when there are no parallel edges.
- Made edge aggregation and direction handling explicit.
- Recomputed comparable modularity scores instead of mixing cached scores
  from directed and undirected fits.
- Made strength/distance conventions explicit for weighted methods.
- Added a reproducible seed, typed failure results, and optional partitions
  and diagnostics.

## Documentation used

- [igraph modularity](https://r.igraph.org/reference/modularity.igraph.html)
- [igraph Edge Betweenness](https://r.igraph.org/reference/cluster_edge_betweenness.html)
- [igraph Infomap](https://r.igraph.org/reference/cluster_infomap.html)
- [igraph Louvain](https://r.igraph.org/reference/cluster_louvain.html)
- [igraph Leading Eigenvector](https://r.igraph.org/reference/cluster_leading_eigen.html)
- [igraph Walktrap](https://r.igraph.org/reference/cluster_walktrap.html)
- [igraph simplify](https://r.igraph.org/reference/simplify.html)
