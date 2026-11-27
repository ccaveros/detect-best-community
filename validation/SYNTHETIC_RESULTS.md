# Synthetic network validation

Run on 2026-11-27 with R version 4.6.1 (2026-06-24 ucrt) and igraph 2.3.3.

Tested **33 generated networks** plus **30 small-graph stress cases**.
All six default algorithms were requested on every network.

| Scenario | Networks | Vertices | Planted groups | Selected groups | Mean ARI | Mean seconds | Algorithm errors |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Two clear groups | 5 | 40 | 2 | 2 | 1.000 | 0.112 | 0 |
| Three clear groups | 5 | 60 | 3 | 3 | 1.000 | 0.090 | 0 |
| Three directed groups | 5 | 60 | 3 | 3 | 1.000 | 0.124 | 0 |
| Three weighted groups | 5 | 60 | 3 | 3 | 1.000 | 0.160 | 0 |
| Three sparse groups | 5 | 90 | 3 | 4-9 | 0.836 | 0.104 | 0 |
| Random graph control | 5 | 60 | None planted | 4-6 | n/a | 0.098 | 0 |
| Four larger groups | 3 | 240 | 4 | 4 | 1.000 | 2.183 | 0 |

ARI (adjusted Rand index) compares the selected partition with the known
planted groups; 1 means exact recovery up to relabeling. It is not computed
for the random control because no groups were planted.

## Implementation checks

- Independently recomputed every successful candidate's modularity from its adjacency matrix.
- Checked that the selected candidate attains the highest recorded modularity.
- Checked membership length and missing labels for every successful candidate.
- Required the correct group count and ARI above 0.95 in the clear-group scenarios.
- Stress cases: 9 expected edgeless returns, 0 unexpected total failures, 0 recorded individual algorithm failures.

## Interpretation

Clear planted groups are a useful recovery check, but sparse graphs can be
ambiguous. Inspect the sparse-case results rather than treating group-count
differences as an implementation error. The random control also illustrates
that maximizing modularity can produce multiple groups in a graph with no
planted community structure. This function is not a significance test.

Timings are elapsed times for complete six-algorithm calls on this computer.
They are a small benchmark, not a scalability guarantee. Results are reproducible
for the recorded seeds and software versions; timings will vary.

## Reproduce

```sh
Rscript --vanilla tests/synthetic_validation.R
```

The CSV files beside this report retain all per-network results, per-method
diagnostics, seeds (specified in the script), and small-graph stress outcomes.
