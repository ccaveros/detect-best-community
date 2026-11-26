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

## Scope

These are implementation checks on synthetic graphs and a runnable example.
They do not benchmark large networks, establish scientific validity for a
particular dataset, quantify stability across random seeds, or establish
that maximizing modularity is the right criterion for a research question.
No research data or email contents are included.
