# Validation

Validated on November 25, 2026, with R 4.6.1 and igraph 2.3.3 on Windows.
Earlier R/igraph combinations have not been validated.

## Executed checks

`Rscript --vanilla tests/run_tests.R` passes 25 regression checks:

- Original three-field summary contract and typed return values.
- Recovery of the known two-clique partition, with analytical modularity
  `19/42 = 0.4523809524`.
- Independent recomputation of every returned score on the common graph.
- Preservation of input topology, edge/vertex attributes, and vertex order.
- Directed scoring, explicit undirected collapse, and reject-directed mode.
- Loop removal, parallel edges, reciprocal ties, and explicit binary analysis.
- Weighted scoring, numeric overrides, and uniform Infomap vertex weights.
- Weighted Edge Betweenness cut selection under strength-based modularity.
- Disconnected graphs and isolated vertices.
- Empty, edgeless, loop-only, invalid, and invalid-weight inputs.
- Argument validation, seed reproducibility, and caller RNG preservation.
- Injected single-method and total failures with retained diagnostics.
- Deterministic handling of exact ties and batch processing with failure rows.

The failure tests temporarily trace igraph functions inside a disposable R
process and restore them afterward. They do not modify installed package files.

`Rscript --vanilla examples/example.R` also runs successfully. All six
algorithms recover the two-clique example and have the same modularity.
The reported winner follows the documented tie rule, which is why the label
alone should not be interpreted as evidence that one method is superior.

## Additional synthetic validation: November 27, 2026

`Rscript --vanilla tests/synthetic_validation.R` passes end-to-end audits
on 33 generated networks and 30 small-graph stress cases. All six default
algorithms were requested for every graph. There were no unexpected total
failures or recorded individual algorithm failures; nine edgeless stress
graphs returned the documented NA summary.

- Clear two-, three-, and four-group scenarios recovered the known groups
  exactly across all 23 repetitions, including directed and weighted cases
  and three 240-vertex networks.
- Sparse three-group networks returned 4-9 groups, with mean adjusted Rand
  index 0.836 across five repetitions.
- Random controls without planted groups still returned 4-6 groups, showing
  that the function does not test whether meaningful communities exist.
- Every successful candidate's modularity was independently recomputed
  directly from its adjacency matrix, including the directed null model.
- Complete six-method calls on the 240-vertex examples averaged 2.18 seconds
  on this computer; this is a small timing check rather than a large-network
  scalability benchmark.

The [full report](validation/SYNTHETIC_RESULTS.md), per-network results,
per-method diagnostics, and stress-case outcomes are in `validation/`.

## Scope

These are implementation and recovery checks on synthetic graphs and a
runnable example. They do not establish scientific validity for a particular
dataset, quantify partition stability on a fixed graph across algorithm seeds,
or establish that maximizing modularity is the right criterion for a research
question. Timing checks cover graphs up to 240 vertices, not large networks.
No research data or email contents are included.
