# Calendar seasonality (D07-A extension)

The existing monthly_seasonality(MonthlyForecastPoint[]) contract is unchanged.
The new SeasonalityPoint and calendar_seasonality API make frequency and
seasonal cycle explicit. Both use the same exact additive decomposition,
centered median profile, MAD, reconciliation and descriptive stability core.

## Supported combinations

| Frequency | Cycle | Phases | Trend window | Minimum slots |
| --- | --- | ---: | ---: | ---: |
| quarterly | calendar_year | 4 calendar quarters | 5 | 16 |
| monthly | calendar_year | 12 calendar months | 13 | 48 |
| monthly | calendar_quarter | 3 positions within each quarter | 3 | 11 |
| daily | week | 7 weekdays, Monday = 1 | 7 | 27 |
| weekly | iso_year | ISO weeks 1–52 | 53 | at least 208, plus ISO alignment |

The minimum slots are best-case counts, not guarantees. Only three or more
eligible full cycles yield a profile. Missing coverage or incomplete windows
may require more history. ISO-week fitting also needs full aligned years.

Quarterly results refer to already normalized comparable quarterly totals.
Monthly within-quarter analysis instead estimates the repeated pattern of
the first, second and third month of each calendar quarter. It is not a
quarterly aggregation. Daily weekday offsets apply to daily amounts,
including explicitly observed weekends. Weekly observations represent
Monday through Sunday, not intraweek day-of-week effects.

```julia
using Dates, LFAnalytics

quarter = [-30, 10, -20, 40]
points = [
    SeasonalityPoint(p, p+Month(3)-Day(1); frequency=:quarterly,
        metric_id="net-revenue", currency="PLN", scale=2,
        period_status=:closed, coverage=:complete,
        value_minor=Int64(1000 + 10*i + quarter[quarterofyear(p)]))
    for (i,p) in enumerate(Date(2020,1,1):Month(3):Date(2023,10,1))
]
s = calendar_seasonality(points; cycle=:calendar_year,
    shift_tolerance_minor=Int64(0))
@assert s.status == :computed
@assert [p.seasonal_minor for p in s.profile] == quarter
@assert s.peak_phases == [4]
@assert s.eligible_cycle_count == 3
```

## ISO-week handling

Dates are Monday week starts. Phases 1–52 are the ISO week numbers;
week 1 can start in December of the previous Gregorian year.
Candidates are complete aligned ranges from ISO week 1 through week 52
whose trend centers are within the observed interior. A trailing or
leading incomplete range never contributes; no realignment after gaps.

ISO week 53 is not folded into week 52, shifted or dropped from the
chronological series. It may affect nearby nominal 52-week moving averages.
It has an explicit missing phase, seasonal_reason = unmodeled_iso_week_53,
and no seasonal offset, adjusted amount or residual. Its observed/actual
amount and independently available trend/detrended value are retained.
The 52-phase profile is centered to zero. This uses a nominal 52-week trend
filter, not an exact variable-length (52/53) annual trend; extra weeks,
calendar drift and moving holidays can affect estimates around year boundaries.
It makes no holiday-alignment or week-53 extrapolation assumption.

## Inputs and outputs

SeasonalityPoint requires frequency, same metric ID/currency/scale, explicit
coverage and period status; start and cutoff must match the frequency.
Quarter starts must be January, April, July or October 1; week starts Monday.
Closed observations must extend through the end of their period.
All calendar slots must be present in sorted or unsorted input; unknown
observations are explicit. No resampling, prorating or inferred missing zero.
Caller establishes entity, accounting basis and metric comparability.

The result follows Monthly seasonality except:
- frequency and cycle identify the configuration.
- profile and stability rows use phase (1-based), peak_phases/trough_phases
  replace peak_months/trough_months, and cycle rows report usable_periods.
- Each result row includes phase and seasonal_reason (ok,
  insufficient_cycles, or unmodeled_iso_week_53).
- Cycle start/through dates identify the first and last *period starts*.

See [Monthly seasonality](SEASONALITY.md) for all shared semantics. For odd
cycles the trend is the simple centered moving average; for even cycles it
is the average of adjacent moving averages of length equal to the cycle.
The full window must be closed and complete. All derived arithmetic is exact.
Groups are disjoint, equally weighted by phase; adjustments are per period
in minor units. Different month/quarter lengths, trading days and holidays
are not normalized, and unequal exposure can appear as apparent seasonality.
Do not interpret the offset as a causal or statistically significant effect.
This API fits one cycle at a time; it does not jointly decompose multiple
seasonalities or add their offsets together. Refit on training data for any
subsequent forecasting to avoid lookahead. No engine contract changes here.
