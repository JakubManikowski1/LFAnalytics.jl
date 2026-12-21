# Portfolio concentration and structure (MDA-04-A)

## Purpose and domain

Measure the distribution of an additive amount (for example revenue by
customer, expense by supplier, volume by route, or hours by project).
This is descriptive concentration within a specified source, selection
and grouping grain, not a market competition assessment, credit risk
model, prediction or causal business decision.

Use the existing `DimensionHierarchy`, `DimensionMeasure`,
`DimensionFact`, `DimensionFilter` and `multidimensional_aggregate`
contracts. The caller establishes the source, period, units, basis,
coverage and attribution. A measure uses one unit and scale; different
measures have separate portfolios and are never added together. The
library checks full-source coverage and independent controls before any
selection can be returned. No unallocated member is invented.

## Method and exact denominators

For each measure, aggregate facts at the requested nonempty grouping
grain. The portfolio contains only groups with at least one selected fact
for that measure. An explicitly observed zero, including net cancellation
of offsetting corrections, remains an entry. Groups present only because
of other measures do not create portfolio members. Complete absence is
known zero in the underlying aggregation, not an observed portfolio member.
No Cartesian completion.

Rank observed groups by descending signed net amount. Break equal amounts
by lexicographic member tuple in the requested grouping order. Rank is an
ordinal observed rank, not a claim about missing groups. The ranking,
group details and observed counts remain available if shares do not.

For a complete selected measure with total S > 0 and nonnegative net
amounts x_i in every observed selected group:

- Group share: x_i / S.
- Descending cumulative share at observed rank k: sum of shares at ranks
  1 through k.
- Top-N share: cumulative share at min(N, number of observed groups).
- HHI: sum of squared shares, expressed as a ratio from 0 to 1 (not the
  0–10,000 convention).
- Effective group count: 1 / HHI, an exact descriptive equivalent number
  of equally sized groups, not a count of actual customers or suppliers.

Shares sum to one; Top-N is nondecreasing. All amounts use BigInt and
ratios use Rational{BigInt}; no float rounding or percentage scaling.
N is a unique, positive integer fitting Int. The default thresholds are
1, 3, 5 and 10; callers can explicitly supply other thresholds. An empty
threshold list or empty grouping grain is rejected. A single observed
positive group at a valid grain has HHI = 1.

The denominator is the **selected total at the declared grain**, not
the unfiltered source total, not a sum across units, and not an inferred
population. Full-source totals and expected controls remain visible in
the returned aggregation. A different filter or grouping defines a
different portfolio; concentration results across different selections
or grains are not automatically comparable.

## Coverage, signed amounts and limitations

The same reason policy as the existing flat `category_breakdown` applies
to the selected cell:

| share_reason | Condition |
|---|---|
| `:unknown_coverage` | Selected cell is unknown, including no observations for an incomplete source. |
| `:partial_coverage` | Observed selection, but source coverage is incomplete. |
| `:nonpositive_total` | Complete selected total is zero or negative. |
| `:negative_category` | Complete positive total, but a selected group has a negative net amount. |
| `:ok` | Complete positive total and all selected net groups nonnegative. |

Only `:ok` permits shares, cumulative shares, Top-N, HHI and effective
group count. Otherwise each metric is missing, never zero or an estimate.
Positive, zero and negative group counts refer only to observed groups.
A correction can net within the selected group; negative facts alone do
not disqualify an otherwise nonnegative reconciled grouping. There is no
absolute-value substitution, dropping negative groups or normalization
over only the observed portion. A filter may define a valid nonnegative
subportfolio of a signed full source; it does not make the entire source
nonnegative, and source reconciliation still cannot be bypassed.
An explicit unallocated group, when observed, remains part of the selected
portfolio unless the caller explicitly selects a different population.
Concentration does not prove complete allocation or data attribution.

## API

```julia
using LFAnalytics
dims = [DimensionHierarchy("customer", ["leaf", "segment"],
    [["A", "north"], ["B", "north"], ["C", "south"]])]
control = DimensionMeasure("revenue"; unit_id="PLN", scale=2,
    coverage=:complete, expected_amount=100)
facts = [
    DimensionFact("1", "revenue", Dict("customer"=>"A"), 60),
    DimensionFact("2", "revenue", Dict("customer"=>"B"), 30),
    DimensionFact("3", "revenue", Dict("customer"=>"C"), 10),
]
report = portfolio_concentration(facts, dims, [control];
    group_by=["customer"=>"leaf"], top_ns=[1,2,3])
portfolio = only(report.portfolios)
portfolio.hhi                   # 23//50
portfolio.effective_group_count # 50//23
portfolio.top_shares            # 3//5, 9//10, 1
```

All amounts are synthetic and use scaled integer values.

Return fields:

- `top_ns`: sorted thresholds.
- `aggregation`: unchanged MDA-01 result with source and selected controls,
  coverage, grouping reconciliation, filters and sparse grouping.
- `portfolios`: one entry per declared measure, sorted by measure ID.
  Each entry has measure_id, unit_id, scale, declared_coverage,
  denominator_scope (`:selected`), denominator (the existing selected cell),
  observed_group_count, positive_group_count, zero_group_count,
  negative_group_count, share_reason, entries, top_shares, hhi and
  effective_group_count. Each ranked entry retains the full dimension key,
  the existing measure cell, observed_rank, share and cumulative_share.
  Each top_shares item has n and share.

For one measure at a flat grain with Int64-compatible amounts, the
existing `category_breakdown` and the new portfolio method have the same
share domain, signed ordering, Top-1, Top-3 and HHI. Basic keeps its own
existing public fields, validation, coverage and Int64 overflow contract.
No change to the shape or version of an existing API.

## Reuse gate and verification

| Decision | Evidence and application |
|---|---|
| CONSOLIDATE | `src/category_breakdown.jl`, `category_breakdown`: extract its ordering, share domain, exact shares, top-N and HHI into private shared helpers. The existing Basic caller remains on exactly the same public contract; the new method calls the same helpers. |
| REUSE | `src/multidimensional.jl`, `multidimensional_aggregate`: independent full-source reconciliation, signed exact aggregation, sparse groups, hierarchies, filters and coverage cells. No independent aggregation algorithm. |
| CREATE | `src/portfolio_concentration.jl`: composition of the two canonical methods at an explicit grain, threshold validation and per-measure portfolio projection. |
| KEEP_SEPARATE | `src/shared_cost_allocation.jl`: allocation constructs explicit cost attribution; concentration describes an already supplied measure. It does not create allocation or infer missing costs. |
| KEEP_SEPARATE | Engine model envelopes and authorization, Core accounting and product integration. These are distinct runtime responsibilities and are not changed in A. |

Keep existing category, dimensional and source-size regression tests.
New synthetic tests cover signed references, multiple measures and units,
explicit zero and absence, hierarchy rollups, nonempty and empty selected
portfolios, independent source controls, deterministic ordering, BigInt
amounts and source coverage. An independent enumeration over signed small
triples compares the square-sum HHI formula and exhaustive best top-N
subsets against the new output and the existing Basic method.
No third-party dependencies, real data or production integration.
