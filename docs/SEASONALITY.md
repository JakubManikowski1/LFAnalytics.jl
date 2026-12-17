# Monthly seasonality

D07-A is a deterministic retrospective additive decomposition of one comparable
monthly monetary series. It estimates seasonal offsets (minor units, not
percentages), a trend and residuals. Signed and zero values are valid.

```julia
using Dates, LFAnalytics

seasonal = collect(-55:10:55)
series = [
    MonthlyForecastPoint(p, lastdayofmonth(p); metric_id="net-revenue",
        currency="PLN", scale=2, period_status=:closed,
        value_minor=Int64(1000 + 10*i + seasonal[month(p)]), coverage=:complete)
    for (i,p) in enumerate(Date(2020,1,1):Month(1):Date(2024,12,1))
]
s = monthly_seasonality(series; shift_tolerance_minor=Int64(0))
@assert s.status == :computed
@assert s.eligible_cycle_count == 4
@assert [p.seasonal_minor for p in s.profile] == seasonal
@assert s.seasonal_amplitude_minor == 110
@assert s.stability.max_abs_shift_minor == 0
@assert s.stability.status == :within_tolerance
```

## Input and eligibility

Reuse MonthlyForecastPoint: one slot per consecutive calendar month, same
metric ID, currency and scale. The caller guarantees comparable entity, basis
and source methodology. Duplicate/gapped calendar slots are rejected; an
unknown month must be supplied explicitly. Only closed, complete values are
used. No interpolation, implicit zeros or estimated missing observations.

## Trend and seasonal profile

- Center the 12-month moving average by averaging two adjacent 12-month
  averages. The equivalent 13-month window gives half weight to each end,
  full weight to the 11 interior observations. All 13 must be usable.
  Trend is unavailable for the first/last six months and windows with gaps.
- Detrend each available observation: actual minus trend.
- Divide interior trend centers into fixed disjoint 12-month blocks,
  beginning at index 7, with no trailing partial block. Blocks are not
  shifted or filled after encountering missing data. Only a block with all
  12 detrended values is eligible. Every block contributes exactly one
  sample per calendar month.
- Require at least three eligible full cycles: at least 48 calendar slots
  in the best case, more if coverage is missing. Otherwise status is
  insufficient_cycles; retain independently available trend/detrended data
  while suppressing all seasonal estimates.
- Take each calendar month's median detrended amount across eligible blocks.
  Subtract the mean of the 12 medians from each to center the seasonal
  effects exactly to zero sum. Report the median absolute deviation (MAD)
  of each month's detrended samples around its uncentered median.
- For every month with available actual and fitted profile, report actual
  minus seasonal effect as the seasonally adjusted amount; remainder is
  actual - trend - seasonal when all three are known. Every complete
  decomposition reconciles exactly.

Status computed refers to the seasonal profile, not availability of every
row. The profile always has 12 rows, with sample counts and missing estimates
if insufficient cycles. A fitted offset may be shown for a missing actual,
but no adjusted value or remainder is derived without an eligible actual.
Peak and trough months include ties; an all-zero flat profile has all months
tied. The additive seasonal amplitude is max minus min seasonal effect.

## Stability diagnostic

Use equal-sized groups of earliest and latest eligible blocks (omit the
middle block if odd). Fit the same centered median profile to each group.
Report late minus early effects by calendar month, mean absolute shift and
maximum absolute shift. An optional nonnegative shift_tolerance_minor is
compared with the maximum shift. Without tolerance status is descriptive_only;
with tolerance it is within_tolerance or exceeds_tolerance. If the full
profile is unavailable the stability diagnostic is insufficient_cycles.

These are descriptive estimates, not a calibrated change-point test or
statistical evidence that seasonality exists. Small groups may contain only
one eligible cycle each. The median resists isolated abnormal detrended
observations, but the centered moving-average trend is not robust to outliers.
There is no STL, multiplicative decomposition, hypothesis test or automatic
threshold calibration. The retrospective trend uses later observations;
for forecasting/backtests refit using only the training prefix (no lookahead).

## Additional calendar frequencies

For quarterly, weekly, daily or within-quarter monthly seasonality, use
[calendar_seasonality](CALENDAR_SEASONALITY.md). The original monthly method
and its return contract remain unchanged.
