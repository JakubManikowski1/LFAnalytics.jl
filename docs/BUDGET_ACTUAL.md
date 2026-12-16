# Budget vs actual

D04-A introduces a pure, calendar-month comparison with an explicitly selected
budget version. It does not create, revise, persist or automatically select a
budget. The caller guarantees common entity and accounting methodology.

```julia
using Dates, LFAnalytics

actual = MonthlyTotals(Date(2026, 1, 1), Date(2026, 1, 31);
    currency="PLN", scale=2, basis=:management_accrual, period_status=:closed,
    revenue_minor=Int64(110_000), costs_minor=Int64(85_000),
    revenue_coverage=:complete, costs_coverage=:complete)
budget = MonthlyBudget(Date(2026, 1, 1);
    budget_version="original-v1", currency="PLN", scale=2,
    basis=:management_accrual,
    revenue_minor=Int64(100_000), costs_minor=Int64(80_000))
v = budget_variance(actual, budget)
@assert v.revenue.delta_minor == 10_000
@assert v.revenue.relative_change == 1//10
@assert v.costs.delta_minor == 5_000
@assert v.costs.result_effect_minor == -5_000
@assert v.result.delta_minor == 5_000
@assert v.residual_minor == 0
```

All amounts are synthetic signed Int64 minor units. Positive costs reduce the
simplified balance. Derived balances, deviations and effects use BigInt;
relative changes are exact Rational{BigInt} ratios, not percentages.

## Definitions

- Deviation = actual minus budget, for revenue, costs and simplified result.
- Revenue effect = revenue deviation; cost effect = negative cost deviation.
- Result deviation = (actual revenue - actual costs) minus
  (budget revenue - budget costs).
- Residual = result deviation minus the sum of revenue and cost effects.
  A complete bridge must reconcile to zero.
- Relative deviation = deviation divided by the budget value, available only
  for strictly positive budget values. Zero and negative baselines do not
  suppress the absolute deviation.

## Availability and validation

- Actual and budget periods, currency, scale and basis must match exactly;
  mismatches are rejected. Budget periods start on day one and span the
  full calendar month. Actual comparisons require a closed month.
- Missing budget amounts are unspecified, not zero. Explicit zero is valid.
- Each revenue/cost comparison requires complete actual coverage and a supplied
  budget amount. Partial observed actual amounts are returned for transparency
  but never used for deviations. The other metric can remain available.
- The result comparison and residual require both sides to be comparable.
  Observed complete actual balances and specified budget balances may still be
  returned when a comparison is unavailable; actual cutoff and status identify
  provisional observations. No provisional comparison is calculated.
- Revenue-only data never supports cost or result comparison.
- Status/reason values are `:complete` (overall), `:ok` (metric),
  `:not_closed`, `:revenue_only` and `:incomplete_inputs`. A missing relative
  deviation on an otherwise available metric denotes a nonpositive baseline.

No partial-month prorating, annual budget allocation, forecasting, category
mapping, tax, FX conversion, or statutory profit calculations are performed.
