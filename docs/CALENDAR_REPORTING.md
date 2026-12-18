# Comparable calendar reporting

Methodology card for calendar-period aggregation, year-over-year (Y/Y)
comparison and multi-year trends. The methods consume the existing
`MonthlyTotals` contract for **one entity**. They extend calendar YTD and
month-on-month arithmetic without changing those APIs.

## API and selection

```julia
using Dates: Date, lastdayofmonth
using LFAnalytics

function observed_month(y, m, revenue, costs)
    p = Date(y, m, 1)
    MonthlyTotals(p, lastdayofmonth(p); currency="PLN", scale=2,
        basis=:recorded_income_expense, period_status=:closed,
        revenue_minor=Int64(revenue), costs_minor=Int64(costs),
        revenue_coverage=:complete, costs_coverage=:complete)
end
months = [observed_month(2025, 1, 100, 60),
          observed_month(2025, 2, 200, 150),
          observed_month(2026, 1, 120, 70),
          observed_month(2026, 2, 240, 160)]

s = calendar_period_summary(months, Date(2026, 1, 1), Date(2026, 2, 1))
s.revenue_minor                           # 360
s.result_minor                            # 130
s.margin                                  # 13//36

v = year_over_year(months, Date(2026, 2, 1); window=:ytd)
v.previous.result_minor                   # 90
v.comparison.revenue.relative_change      # 1//5
v.comparison.bridge.revenue_effect_minor  # 60
v.comparison.bridge.cost_effect_minor     # -20
v.comparison.bridge.result_delta_minor    # 40
v.comparison.bridge.residual_minor        # 0

series = multi_year_report(months, 2025, Date(2026, 2, 1); window=:ytd)
series.rows[end].comparison.result.delta_minor # 40
```

All amounts are synthetic minor-unit integers.

| Function | Selection |
|---|---|
| `calendar_period_summary(months, start_month, end_month)` | Any contiguous inclusive calendar-month window, including across years |
| `year_over_year(months, period; window=:month)` | This year's selected window and exactly the same nominal months in the preceding year |
| `multi_year_report(months, first_year, end_period; window=:year)` | Same selected calendar window in each calendar year, inclusive of both endpoints |

Dates used to select month slots are always first-of-month. For Y/Y and
multi-year, the terminal month selects one of four windows:

| Window | Months selected in each year |
|---|---|
| `:month` | Terminal month only |
| `:quarter` | The three calendar-quarter months (terminal month must be March, June, September or December) |
| `:year` | January–December (terminal month must be December) |
| `:ytd` | January through terminal month |

Quarter/year terminal months may be provisional; no future-month projection
is made. There is one monthly total per selected month, never a cumulative
source snapshot. Input order does not matter; duplicate selected months are
rejected. Unselected months are ignored. The multi-year result has a sorted
`rows` vector (`year`, `summary`, `comparison`); the first comparison is
`nothing` and every later comparison is with the immediately preceding year,
including if that year is missing. No skipped-year substitution.

## Comparable periods and coverage

The caller is responsible for a common entity, consistent measurement
methodology and historical classification/attribution, including any necessary
restatement. Currency, scale and basis must match across selected observations
and across the available years; incompatible histories are rejected even
across a missing year. This library does not own company IDs, classification
versions, source verification or accounting rules.

Summary fields include `start_month`, `end_month` (first day of the terminal
month), `period_status` (terminal month status or missing), `through` (its actual
inclusive cutoff or missing), `status`, `missing_periods`, currency/scale/basis,
`revenue_coverage`, `costs_coverage`, complete revenue/cost/result minor-unit
totals and margin. A gap prevents complete totals; all earlier months must
be closed. Summary statuses are the existing YTD statuses:

| Status | Meaning |
|---|---|
| `:missing_periods` | At least one requested month absent |
| `:prior_period_not_closed` | All slots present, but a nonterminal month is open/reopened |
| `:closed_periods` | All selected months closed |
| `:provisional_period` | All prior months closed, terminal open/reopened |

The latter two permit aggregation but do **not** certify the source coverage.
Each metric is complete only when every required month has complete coverage
through its eligible cutoff. `:partial` window coverage means some observed
input exists but a complete aggregate is unavailable; `:unknown` means no
observed input for that metric. Missing totals stay missing even when partial
inputs exist. No partial sum is presented as a complete result. Verified
pre-activity periods may be supplied as explicit complete zeros only if the
caller has independent source evidence; absent months are never converted
to zeros. Revenue-only basis does not infer costs or profit.

A comparison has its own status:

| Status | Meaning |
|---|---|
| `:closed_periods` | Both windows fully closed; differing lengths of complete calendar months, including February in leap years, are valid |
| `:provisional_periods` | Both terminal months share the exact same open/reopened status and calendar day of cutoff; all earlier months closed |
| `:missing_periods` | A window has missing months |
| `:prior_period_not_closed` | An earlier month in either window is not closed |
| `:period_status_mismatch` | Terminal statuses differ (including closed versus open, or open versus reopened) |
| `:cutoff_mismatch` | Same provisional status but different terminal cutoff day |

Calendar alignment is by corresponding calendar months and terminal day,
not equal total elapsed days across a year. For example, both March 15 YTD
cutoffs are comparable after closed February, including in a leap year;
February 29 versus February 28 provisional cutoffs are not. Comparing an
open current period to a historical closed full month requires a separately
supplied comparable historical cutoff observation; there is no proration,
day-count normalization, interpolation, or presumed historical data.
The multidimensional variance API instead works with explicitly compatible
hierarchical additive snapshots and its own declared period policy.

Both summaries remain available when comparison status blocks deltas.
Independent coverage can suppress only the affected metric when periods
are comparable. Neither a closed nor a provisional comparison implies
complete financial inputs.

## Arithmetic and invariants

For eligible windows, aggregate each complete measure using the existing
checked sum; the simplified result is aggregate revenue minus aggregate
costs. A ratio is calculated from aggregate amounts, never by averaging
monthly ratios. Amounts/results retain the monthly API's checked Int64
range; sums or results outside that range throw OverflowError. Differences
use widened BigInt; the relative change is an exact ratio to a strictly
positive previous value, not a percent. An absolute change remains defined
for a zero or negative baseline. Margin requires positive revenue and
complete costs; `margin_change_pp` is 100 times the difference of the
two exact margins (percentage points), not their relative growth.

The `comparison` contains `status`, revenue/costs/result objects with
`delta_minor` and `relative_change`, `margin_change_pp`, `bridge` and
`observations`. Independent revenue effect equals the revenue change;
the cost effect is the negative of the costs change. Both effects must
reconcile exactly to the result change with a zero residual when all are
available. Missing inputs or incompatible windows never generate a false
zero residual. For compatible periods a missing delta indicates insufficient
data; a known delta with missing relative change indicates a nonpositive
baseline. Missing margin change indicates an unavailable margin on at
least one side.

Neutral observation flags use the existing three-valued predicates:
negative current result, revenue decreased, result decreased, positive cost
growth exceeding revenue growth, and margin decreased. The current-only
negative-result flag can be known even when comparison is unavailable.
Unknown is missing, not false. These are arithmetic facts, not diagnoses,
causal explanations, forecasts, accounting profit, tax advice or risk ratings.

## Reuse and verification

- The existing monthly constructor and validators establish month/cutoff,
  units, signed amounts and source coverage.
- The accumulator in `src/financial_months.jl` is shared with `year_to_date`;
  the exact change arithmetic and coverage-aware comparison is shared with
  `compare_months`. Its existing consecutive closed-month policy is unchanged.
- `src/variance_analysis.jl` supplies the common additive bridge, also used
  by `src/multidimensional_variance.jl`. Multidimensional grouping, independent
  source reconciliation and BigInt aggregates retain their separate contracts.
- `src/period_observations.jl` supplies the shared neutral observation flags.
- `src/calendar_reporting.jl` adds only calendar selection, pair compatibility,
  window metadata and multi-year composition. No new dependency.

The regression suite keeps existing monthly, YTD, variance, observation and
multidimensional tests, and includes independent synthetic sum/difference
oracles across all four calendar windows, including mixed coverage,
missing years, leap years, provisional periods, signed values, overflow and
incompatible metadata. Source-file size is checked by the existing suite.
