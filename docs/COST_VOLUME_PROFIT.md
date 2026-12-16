# Cost-volume-profit analysis

Use one currency, minor-unit scale, planning horizon and sales unit throughout
a calculation. The caller supplies complete inputs and separates variable from
fixed costs. Pass `missing` for unknown or incomplete amounts. The model
assumes constant unit prices and variable costs, fixed costs over the relevant
range, and a constant sales mix for a combined contribution ratio. The caller
must check capacity and whether a proposed mix can actually be sold.

## Example with indivisible units

An item sells for 100.00 and costs 70.00 per unit in variable expenses. Fixed
costs are 10,000.00 for the period. The business sells 400 units. All amounts
in the example use hundredths of the currency unit.

```julia
using LFAnalytics

terms = (; unit_price_minor=10_000, unit_variable_cost_minor=7_000)
fixed = 1_000_000
cm = contribution_margin(4_000_000, 2_800_000)
@assert cm.contribution_minor == 1_200_000
@assert cm.ratio == 3//10 && cm.percent == 30

units = break_even_units(fixed; terms...)
sales = break_even_sales(fixed; contribution_ratio=cm.ratio)
@assert units.exact_units == 1000//3 && units.minimum_units == 334
@assert sales.exact_sales_minor == 10_000_000//3
@assert sales.minimum_sales_minor == 3_333_334
@assert units.minimum_units * terms.unit_price_minor == 3_340_000

continuous = margin_of_safety(400, units.exact_units)
discrete = margin_of_safety(400, units.minimum_units)
@assert continuous.ratio == 1//6
@assert discrete.absolute == 66 && discrete.percent == 33//2

goal = 200_000
@assert target_profit_units(fixed, goal; terms...).minimum_units == 400
@assert target_profit_sales(fixed, goal; contribution_ratio=cm.ratio).minimum_sales_minor == 4_000_000
```

The contribution of 12,000.00 covers fixed costs and leaves 2,000.00 of
operating profit. The continuous revenue threshold rounds up to 33,333.34 at
this currency scale. Whole units require 334 sales worth 33,400.00. At 333
sales the business would still be short by 10.00. For an indivisible product,
use the whole-unit threshold to assess how many sales can be lost.

## Definitions

Let R denote revenue, V variable costs, F fixed costs, T the desired operating
profit and p and v the unit price and variable cost. Supply a ratio such as
`3//10` to represent 30%. The `percent` output already includes the factor 100.

| Function | Calculation | Output |
| --- | --- | --- |
| `contribution_margin` | CM = R − V, c = CM / R | `contribution_minor`, `ratio`, `percent` |
| `break_even_units` | F / (p − v) | `unit_contribution_minor`, `exact_units`, `minimum_units` |
| `break_even_sales` | F / c | `exact_sales_minor`, `minimum_sales_minor` |
| `target_profit_units` | (F + T) / (p − v) | Same fields as the unit threshold |
| `target_profit_sales` | (F + T) / c | Same fields as the revenue threshold |
| `margin_of_safety` | A − B and (A − B) / A, for actual sales A and threshold B in the same unit | `absolute`, `ratio`, `percent` |

## Arithmetic and availability

- Money inputs use `Int64` minor units. Observed revenue and variable costs
  can include signed corrections. Contribution uses checked subtraction and
  throws `OverflowError` on overflow. When R ≤ 0 the contribution is still
  observable, but `ratio_reason` is `:nonpositive_revenue`.
- Plans require nonnegative fixed costs, unit prices, unit variable costs
  and profit targets. Ratios use `Rational{Int64}` or `Rational{BigInt}`.
  A signed correction can produce an observed ratio above one. The planning
  functions reject such a ratio, nonfinite ratios and negative planning
  amounts with `DomainError`.
- A positive contribution and zero fixed costs give a zero break-even
  threshold. Nonpositive contribution gives `missing` and
  `:nonpositive_contribution`, even at zero fixed costs. This convention
  reserves thresholds for increasing profit as sales grow.
- Thresholds preserve the exact `Rational{BigInt}` and the `BigInt` ceiling.
  The sum F + T and intermediate products use arbitrary precision. Round
  only once, after division. A ceiling can exceed the Int64 range.
- Safety accepts finite nonnegative sales and thresholds as `Int64`, `BigInt`
  or the exact rational types above. A shortfall is negative. At zero sales,
  the absolute difference remains available and `ratio_reason` is `:zero_actual`.
- Thresholds have a `reason` field. Contribution and safety report separate
  `contribution_reason` or `absolute_reason` and `ratio_reason` fields.
  Successful measures use `:ok`. Missing inputs yield `:incomplete_inputs`
  on dependent measures. Preserve the original ratio reason when passing
  an unavailable contribution ratio into a second calculation.
