# LFAnalytics.jl

An independent financial and business analytics library for Julia.

Status: pre-release development. Licensed under MIT; see [LICENSE](LICENSE).
No production data or LF-specific business logic belongs here.

Development changes are merged through pull requests and CI. Versioned
releases are separate, reviewed milestones; a merge is not a release.

## Local development

Target Julia 1.10 or later in the 1.x series (initial compatibility target,
not a tested compatibility matrix). No third-party dependencies in the PoC.

```sh
julia --project=. -e 'using Pkg; Pkg.test()'
```

```julia
using LFAnalytics
financial_summary(Int64(5_500_000), Int64(4_700_000))
```

The sample amounts are synthetic PLN grosz. The result is 800,000 grosz;
the exact result margin is 8/55 (approximately 14.55%). The function assumes
comparable, already validated totals. It is not a statutory profit calculation.

For exact margin and markup, see [`profitability_summary`](docs/PROFITABILITY.md).
The monthly overload respects source coverage and retains period metadata.

See [Cost-volume-profit analysis](docs/COST_VOLUME_PROFIT.md) for contribution
margin, break-even units and revenue, margin of safety and target profit.

See [CVP scenarios and sensitivity](docs/CVP_SENSITIVITY.md) for exact scenario
comparisons, driver effects and one-factor analysis.

See [Budget vs actual](docs/BUDGET_ACTUAL.md) for versioned monthly budgets,
exact deviations and completeness-aware result reconciliation.

See [13-week cash-flow forecast](docs/CASH_FORECAST.md) for a deterministic
weekly projection from explicit opening cash and dated expected movements.

See [Monthly forecasting and backtesting](docs/MONTHLY_FORECAST.md) for
naive, seasonal-naive and exact simple exponential smoothing forecasts,
with expanding-window rolling-origin error metrics.

See [Monthly seasonality](docs/SEASONALITY.md) for retrospective additive
decomposition, median seasonal effects and descriptive profile stability.

See [Calendar seasonality](docs/CALENDAR_SEASONALITY.md) for additional daily,
weekly, monthly within-quarter and quarterly analysis with a shared exact core.

See [Exact bounded integer allocation](docs/INTEGER_ALLOCATION.md) for
resource-constrained optimization, feasible alternatives and certified objective bounds.

See [Multidimensional analytics](docs/MULTIDIMENSIONAL.md) for exact additive
aggregation across hierarchies, selection and coverage-aware segment profitability.

See [Portfolio concentration](docs/PORTFOLIO_CONCENTRATION.md) for exact
shares, top-N, HHI and effective group count at explicit hierarchical grains.

See [Shared-cost allocation](docs/SHARED_COST_ALLOCATION.md) for explicit driver
weights, exact rounding, unallocated costs and attributed profitability.

See [Multidimensional variance](docs/MULTIDIMENSIONAL_VARIANCE.md) for exact
comparison of compatible snapshots and additive result bridges.

See [Price–Volume–Mix](docs/PRICE_VOLUME_MIX.md) for exact comparable-product
revenue attribution, entry/exit activity and unattributed changes.

See [Comparable calendar reporting](docs/CALENDAR_REPORTING.md) for quarter/year/YTD
aggregation, exact year-over-year changes and multi-year reports.

See [Financial statement ratios and working capital](docs/FINANCIAL_RATIOS.md)
for exact liquidity, leverage, returns and turnover from explicit reconciled
stock and flow observations.

The [development policy](AGENTS.md) caps each Julia code file at 600 lines.

See `docs/` for the provisional charter, methodology and model specification.
