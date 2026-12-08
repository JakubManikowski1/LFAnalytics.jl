# Period observations (development slice 6)

`period_observations(current, previous=nothing)` computes neutral facts using
`monthly_summary` and `compare_months`. Exact amounts remain in minor units;
relative changes are ratios and margin change is in percentage points.

| Observation | Predicate |
|---|---|
| negative_result | recorded balance < 0 |
| revenue_decreased | revenue delta < 0 |
| result_decreased | recorded balance delta < 0 |
| cost_growth_exceeds_revenue | cost growth > 0 AND cost growth > revenue growth |
| margin_decreased | margin change (pp) < 0 |

Each fact is true, false or missing. A missing input produces missing, not
false. Relative changes require positive previous denominators. Comparison
requires consecutive closed months with common units and accounting basis.
The current month may be open, and facts then concern the supplied cutoff only.
Source coverage is asserted by callers. These are arithmetic observations,
not causality, insolvency prediction, credit rating or industry risk thresholds.
The library intentionally contains no LF product-specific alert policy.
