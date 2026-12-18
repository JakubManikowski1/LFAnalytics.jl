# Multidimensional variance

Compare two comparable snapshots under a shared classification. These
methods extend [multidimensional additive aggregation](MULTIDIMENSIONAL.md)
without changing the original single-snapshot API. They implement arithmetic
differences, not estimates of counterfactual or causal effects.

## Generic comparison

```julia
using LFAnalytics
dims = [DimensionHierarchy("customer", ["customer"], [["A"], ["B"], ["C"]])]
row(id, m, c, a) = DimensionFact(id, m, Dict("customer"=>c), a)
control(m,a) = DimensionMeasure(m; unit_id="PLN", scale=2,
    coverage=:complete, expected_amount=a)
prev = [row("r1","revenue","A",100),row("r2","revenue","B",200),
        row("k1","costs","A",60),row("k2","costs","B",100)]
curr = [row("r1","revenue","A",150),row("r3","revenue","C",200),
        row("k1","costs","A",70),row("k3","costs","C",120)]
cr, ck = control("revenue",350), control("costs",190)
pr, pk = control("revenue",300), control("costs",160)
grain = ["customer"=>"customer"]
a = multidimensional_variance(curr, prev, dims, [cr,ck], [pr,pk]; group_by=grain)
p = segment_profitability_variance(curr, prev, dims, cr, ck, pr, pk; group_by=grain)
p.selected.result_delta_minor  # 20
p.selected.margin_delta        # -1//105 (ratio difference)
```

All amounts are synthetic scaled integers. Each snapshot supplies its own
facts and independent measure controls. Measure IDs must match, as must
unit and scale for every paired measure. Fact identity is scoped to the
snapshot and measure: reusing an ID in another snapshot is allowed. Both
snapshots use the same domain and hierarchy, including historical members.
The caller guarantees comparable entity, dates/cutoffs, economic basis,
mapping and attribution; restate inconsistent historical classifications
before calling. The method does not receive or infer dates, compare period
lengths, or normalize for different observation windows.

Each full snapshot is independently validated and reconciled with
`multidimensional_aggregate`, including excluded facts. The same
`group_by` and `filters` apply on both sides. The union of observed keys
(in either snapshot, any measure) is returned in canonical order, not a
Cartesian product. No grouping requests one grand-total group even for
empty observations. An absent group is represented by coverage-aware
cells, not by an invented row or business classification.

### Output

The result contains canonical `group_by`, `filters`, `measures` and
`groups`. Each measure summary retains both declared coverages, expected
amounts, independent reconciliations, unit and scale, full `source` and
filtered `selected` comparisons, `residual_amount` and
`grouping_reconciliation`. Each group has a stable coordinate key and one
comparison cell per measure, sorted by measure ID. Each comparison has
`current` and `previous` cells (coverage, observed_amount, amount,
fact_count, reason), `delta_amount`, `relative_change`, `delta_reason`
and `relative_reason`.

- Delta = current amount - previous amount; available only when both
  measures are complete and independently reconciled.
- Relative change = delta / previous amount, exact rational, available
  only when the previous amount is strictly positive.
- Absent facts under complete coverage are zero; absent observations
  under partial/unknown coverage are missing. Observed partial amounts
  remain visible but are not used to calculate complete differences.
- Group deltas sum to the selected delta whenever available. A matching
  residual is exactly zero; otherwise residual is missing and group
  reconciliation is not_available. Selected values need not equal
  full-source values under filters.

## Segment result bridge

`segment_profitability_variance` accepts four controls: current revenue,
current costs, previous revenue, previous costs, in that order. Both sides
must use matching distinct revenue and cost roles, same three-letter currency
and scale. The full generic comparison is preserved in `comparison`.

At each scope (source, selected, groups), current and previous profitability
include complete/observed amounts, individual coverage, result and margin.
The bridge returns revenue_effect_minor, cost_effect_minor,
result_delta_minor, residual_minor, margin_delta, result_reason and
margin_reason. Revenue effect is current revenue minus previous revenue;
cost effect is previous costs minus current costs. Negative expenses
represent reversals. Independently complete revenue or cost effects
remain available if the other side is incomplete, but the result and
residual are missing. Complete results reconcile exactly to the sum of
effects. Margin difference is current result/revenue minus previous
result/revenue, undefined unless both results are available and both
revenues are positive. Multiply the ratio difference by 100 to express
percentage points; never add or average segment margins.

The selected result change reconciles to the sum of group result changes
(`grouping_residual_minor`, `grouping_reconciliation`). When complete,
`drivers` lists the group key and exact result change in descending
absolute magnitude, breaking ties by canonical key. Otherwise it is empty.
A group newly observed or no longer observed is not evidence of customer
acquisition/churn: classification, timing and data availability matter.

All sums/differences use BigInt and ratios use Rational{BigInt}. There is
no implicit cost allocation, cross-currency conversion, relative change on
negative bases, statistical inference, causal interpretation or time-series
forecasting. Inputs are not mutated.
