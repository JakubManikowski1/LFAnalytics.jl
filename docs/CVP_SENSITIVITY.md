# CVP scenarios and sensitivity

Evaluate hypothetical single-product scenarios with explicit whole sales
units, unit price, unit variable cost and fixed costs over one horizon.
Use the same currency, minor-unit scale, product, cost scope and horizon
in each comparison. The model assumes constant per-unit economics and
fixed costs throughout the relevant volume range. It does not infer cost
behavior, demand, capacity, tax, forecasts or accounting classifications.

## Example

```julia
using LFAnalytics

base = CVPScenario(unit_price_minor=10_000, unit_variable_cost_minor=7_000,
                   sales_units=400, fixed_costs_minor=1_000_000)
plan = CVPScenario(unit_price_minor=11_000, unit_variable_cost_minor=7_200,
                   sales_units=450, fixed_costs_minor=1_100_000)
@assert cvp_scenario_summary(base).profit_minor == 200_000

comparison = compare_cvp_scenarios(base, plan)
@assert comparison.scenario.profit_minor == 610_000
@assert comparison.changes.profit_minor == 410_000
@assert comparison.bridge.interaction_minor == 40_000
@assert comparison.bridge.total_minor == comparison.changes.profit_minor

sweep = cvp_sensitivity(base, :unit_price_minor, [9_000, 10_000, 11_000])
@assert [row.scenario.profit_minor for row in sweep.rows] == [-200_000, 200_000, 600_000]
```

All amounts in the example are hundredths of the currency unit. The
baseline makes 2,000.00 of profit, and the joint plan makes 6,100.00.

## Exact scenario arithmetic

Let p denote unit price, v unit variable cost, q volume, and F fixed costs.

| Metric | Definition |
| --- | --- |
| Revenue | p × q |
| Variable costs | v × q |
| Contribution | (p − v) × q |
| Simplified operating profit | (p − v) × q − F |
| Profit margin | Profit / revenue, when revenue is positive |

Inputs accept nonnegative Int64 values or `missing`. All monetary totals
and differences are widened to BigInt before arithmetic. Ratios preserve
exact fractions. The per-unit calculation reuses `contribution_margin`.
Unknown inputs propagate to dependent metrics, even at zero volume. Zero
and negative profit are legitimate scenarios. With zero revenue the
profit margin is unavailable. The comparison calculates scenario minus
baseline. Relative profit change requires positive baseline profit.
Profit margin change is expressed in percentage points.

## Driver effects

The driver bridge decomposes the total profit change between two fully
specified scenarios. With baseline subscript 0 and scenario changes
denoted by Δ, the effects are:

| Output | Definition |
| --- | --- |
| `price_effect_minor` | Δp × q₀ |
| `variable_cost_effect_minor` | −Δv × q₀ |
| `volume_effect_minor` | (p₀ − v₀) × Δq |
| `fixed_cost_effect_minor` | −ΔF |
| `interaction_minor` | (Δp − Δv) × Δq |
| `total_minor` | Sum of all effects, exactly equal to change in profit |

The convention keeps interactions separate. It does not arbitrarily
allocate joint effects to individual drivers, estimate causality or
assign a forecast probability. The whole bridge is missing with reason
`:incomplete_inputs` when either scenario profit is missing.

## Sensitivity

`cvp_sensitivity` takes exactly one driver and a vector of distinct
nonnegative Int64 absolute levels. The original baseline stays unchanged.
The output preserves level order and includes each scenario projection,
changes and driver bridge. A driver may be one of:

- `:unit_price_minor`
- `:unit_variable_cost_minor`
- `:sales_units`
- `:fixed_costs_minor`

The level list must contain at least one entry. Resolve any desired
percentage input change into an explicit level before calling the API.
Choose and document rounding outside this function. Do not add independent
one-factor results to estimate a joint scenario. Use the comparison
function for simultaneous changes, including their interaction.
