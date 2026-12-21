# Multidimensional additive analytics

This method aggregates explicit additive facts within a single comparable
source scope. It supports cross-sections, roll-ups, drill-downs (by requesting
a finer grain), and selections across several independently declared
dimensions. It does not infer a fact's attribution, create allocation rules,
join raw data sources or estimate missing amounts.

## Inputs

- `DimensionHierarchy(dimension_id, levels, paths)`: levels are ordered from
  leaf to coarsest. Each path declares one leaf and all its ancestors.
  Each non-final member has exactly one parent in the next level. A flat
  dimension uses one level. Member identifiers are scoped by dimension and
  level. An empty hierarchy is permitted for an empty dataset.
- `DimensionMeasure(measure_id; unit_id, scale, coverage, expected_amount)`:
  an additive measure with one unit and integer scale (0 through 9).
  `:complete` requires an independent expected total, including explicit zero.
  `:partial` requires observed rows and may carry an expected total.
  `:unknown` permits no observed rows. Neither partial nor unknown coverage
  asserts source reconciliation, even when the observed and expected sums
  happen to agree.
- `DimensionFact(fact_id, measure_id, members, amount)`: one signed integer
  amount and a dictionary specifying exactly one declared leaf for every
  dimension. A fact identifier is unique within its measure. It may be
  reused across different measures. Missing or fractional amounts, duplicate
  measure/fact identities and unknown dimension members are rejected.
- `group_by`: an ordered vector of dimension => level pairs; at most one
  level per dimension. Empty grouping requests a grand total.
- `DimensionFilter(dimension_id, level_id, members)`: an explicit member
  selection. OR within one filter, AND across different dimension/level
  pairs. Empty member selection matches nothing. Duplicate filters at the
  same level and unknown members are rejected.

All IDs must be nonempty trimmed strings. An unattributed fact can retain
its amount under an explicit unallocated leaf with a declared path. There
is no implicit unallocated member or many-to-many attribution.

## Example

```julia
using LFAnalytics

dims = [
    DimensionHierarchy("customer", ["customer", "segment"],
        [["c1", "retail"], ["c2", "business"],
         ["unallocated", "unallocated"]]),
    DimensionHierarchy("location", ["site"],
        [["north"], ["south"], ["unallocated"]]),
]
revenue = DimensionMeasure("revenue"; unit_id="PLN", scale=2,
    coverage=:complete, expected_amount=340)
costs = DimensionMeasure("costs"; unit_id="PLN", scale=2,
    coverage=:complete, expected_amount=150)
facts = [
    DimensionFact("r1", "revenue", Dict("customer"=>"c1", "location"=>"north"), 100),
    DimensionFact("r2", "revenue", Dict("customer"=>"c1", "location"=>"south"), 50),
    DimensionFact("r3", "revenue", Dict("customer"=>"c2", "location"=>"north"), 190),
    DimensionFact("k1", "costs", Dict("customer"=>"c1", "location"=>"north"), 40),
    DimensionFact("k2", "costs", Dict("customer"=>"c2", "location"=>"north"), 80),
    DimensionFact("k3", "costs", Dict("customer"=>"unallocated",
        "location"=>"unallocated"), 30),
]
grain = ["customer"=>"segment", "location"=>"site"]
a = multidimensional_aggregate(facts, dims, [revenue, costs]; group_by=grain)
p = segment_profitability(facts, dims, revenue, costs; group_by=grain)
p.selected.result_minor # 190
p.selected.margin       # 19//34
```

All amounts are synthetic. Request another grain, or use a filter such as
`DimensionFilter("location", "site", ["north"])` to select north.

## Output and controls

The aggregate returns `group_by`, canonical `filters`, `measures` and
`groups`. Each group has a `key` vector of dimension, level and member
identities and its measure cells. Keys are sorted lexicographically in
the requested grouping order; measures are sorted by ID. The method is
sparse: it returns groups with observed facts in at least one measure,
not the Cartesian product of every dimension member. An empty grouping
always returns one grand-total group, even without observed facts.

Each measure summary retains its unit, scale, declared coverage, expected
amount, full `source` cell and filtered `selected` cell. Each cell has
`coverage`, `observed_amount`, `amount`, `fact_count` and `reason`.

| Source coverage | Observed rows in cell | Observed amount | Complete amount |
| --- | --- | --- | --- |
| Complete | Yes | Exact sum | Exact sum |
| Complete | No | 0 | 0 |
| Partial | Yes | Exact observed sum | Missing |
| Partial | No | Missing | Missing |
| Unknown | No | Missing | Missing |

Every input fact is validated even if it is not selected. Complete measures
must reconcile to their independent full-source controls before a grouped
result is returned. Source reconciliation is `:matched` or `:not_checked`.
Selected fact counts and observed amounts are reconciled to their groups;
`grouping_reconciliation` is `:matched` when an observed sum is available
and `:not_available` otherwise. Equality of sums alone is not proof of
source completeness or correct classification.

Amounts use arbitrary-precision integers. Measures with distinct units
remain separate; no mixed-unit addition or currency conversion occurs.

## Segment profitability

`segment_profitability` accepts distinct revenue and cost controls in the
same three-letter uppercase currency and scale. The full source and selected
aggregate remain available in `aggregation`. Each group and the selected
total return revenue, costs, simplified result and exact rational margin,
observed amounts, individual coverage and reasons for unavailable metrics.

Result = revenue - costs, with costs positive for expenses and negative for
reversals. Result requires two complete measures; margin additionally requires
positive revenue. Total margin is computed from totals, never the average
of segment margins. All complete segment results reconcile to the selected
result. No taxes, statutory profit definitions or inferred cost allocation
are implemented.

The caller is responsible for a common entity, period, accounting basis,
independent measure controls and attribution. In particular, observed
direct costs are not a complete total-cost basis unless explicitly declared
and reconciled as such. Profitability must be interpreted according to that
basis. This API does not compare time snapshots, perform historical
restatement, assign shared costs or compute non-additive measures.

For explicit shared-cost drivers and reconciled attributed profitability, see
[Shared-cost allocation](SHARED_COST_ALLOCATION.md). Allocation precedes report
selection; the base additive aggregation method does not infer allocation.

For concentration at an explicit grouping grain, see
[Portfolio concentration](PORTFOLIO_CONCENTRATION.md). It composes this
aggregation with the same exact share mathematics used by category_breakdown.
