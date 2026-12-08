# Financial variance (development slice 4)

Public pure APIs: `result_variance(current, previous)` and
`category_variance(current_rows, previous_rows; side, current_coverage,
previous_coverage, current_expected_minor, previous_expected_minor)`.

For consecutive closed months with comparable source basis, currency, scale
and complete totals, the simplified recorded balance B = R - C satisfies

    B_current - B_previous = (R_current - R_previous) - (C_current - C_previous).

Revenue increases and cost reductions have positive effects. Differences use
BigInt minor units, with zero residual for a complete bridge. Existing monthly
balance validation and Int64 overflow rules are unchanged. Unknown or partial
sources suppress the corresponding effect; a revenue-only profile never
implies a result. Open or reopened periods are not compared. No percentage
attribution is performed; a zero or negative change is not a suitable share
of total effect. This is an arithmetic identity, not causal inference.

Category effects require complete independent reconciliation in both periods
and unchanged classification semantics (caller responsibility). The union of
category IDs is used; absent category amounts are zero only when coverage is
complete. Negative net categories/reversals remain valid for additive variance,
even when composition shares are unavailable. Entries are sorted by absolute
effect descending and category ID ascending. Category effects sum exactly to
the signed change of their side. No price/volume or causal decomposition.
