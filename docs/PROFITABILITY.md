# Profitability summary

`profitability_summary` is a pure, exact extension of `financial_summary`.
It does not replace the earlier API or change its result fields.

For comparable revenue R and costs C, both signed integer minor units:

| Measure | Formula | Availability |
| --- | --- | --- |
| Simplified result P | R - C | Both inputs known, result fits Int64 |
| Result margin | P / R | P known and R > 0 |
| Markup | P / C | P known and C > 0 |

Ratios are `Rational{BigInt}`. Multiply by 100 for percentages; choose rounding
only for presentation. Negative results and signed corrections are retained.
A zero or negative denominator yields `missing`, not a zero ratio or infinity.
`financial_summary` retains its existing checked subtraction. No currency
conversion or rounding is performed.

```julia
using LFAnalytics
p = profitability_summary(Int64(5_500_000), Int64(4_700_000))
@assert p.result_minor == 800_000
@assert p.margin == 8//55
@assert p.markup == 8//47
```

The `MonthlyTotals` overload respects independent revenue and cost coverage.
Partial/unknown data remains observable, but does not support a derived
result, margin or markup. `markup_reason` is `:ok`, `:nonpositive_costs`,
`:incomplete_inputs` or `:revenue_only`. An open or reopened period is
provisional even with complete coverage through its cutoff.

The caller establishes the entity, comparable period, currency, scale, basis,
cost scope, and source completeness. This is not a statutory P&L, taxable
income, cash flow, allocation method or unit-economics model. Markup is not
margin. For structure, use `category_breakdown` with explicit coverage and
expected totals; do not infer a joint segmentation from unrelated categories.
