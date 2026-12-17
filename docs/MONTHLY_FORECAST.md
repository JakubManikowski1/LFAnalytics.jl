# Monthly forecasting and rolling-origin backtesting

D06-A adds three deterministic benchmark point-forecast methods for one
normalized monetary metric, not a fitted forecasting pipeline.

```julia
using Dates, LFAnalytics

series = [MonthlyForecastPoint(Date(2026,1,1)+Month(i-1),
          lastdayofmonth(Date(2026,1,1)+Month(i-1));
          metric_id="net-revenue", currency="PLN", scale=2,
          period_status=:closed, value_minor=Int64(v), coverage=:complete)
          for (i,v) in enumerate([100,200,300,400,500])]
p = forecast_monthly(series; method=:exponential_smoothing, alpha=1//2, horizon=2)
@assert p.rows[1].forecast_minor == 1625//4
@assert p.rows[2].forecast_minor == 1625//4
b = rolling_origin_backtest(series; method=:naive, initial_train=1, horizon=2)
@assert b.scored_count == 3
@assert b.mae_minor == 200
@assert b.mse_minor_squared == 40_000
```

## Input contract

Supply one point per consecutive calendar month. The methods sort a copy
of the input and reject duplicates, missing calendar slots, mixed metric IDs,
currency or scale. Express an unknown month explicitly with missing value and
unknown coverage. The caller guarantees identical entity, basis, metric
definition and methodology; no accounting or source inference is performed.

A closed period must reach month end. Only a closed, complete value is
eligible for training/scoring; partial, unknown, open and reopened values
are not used. Explicit zero and signed values are permitted. The final
calendar slot determines the forecast origin, including a declared open
or missing slot; that slot does not thereby become an eligible observation.

## Forecast methods

Horizon is 1–120 months after the origin. Targets are calendar month starts.
All forecasts are exact Rational{BigInt} amounts in minor units; no rounding
is performed, including for integer-valued forecasts.

| Method | Definition | Availability |
|---|---|---|
| naive | Last observed month repeated at all horizons | Last slot closed and complete |
| seasonal_naive | Repeat latest 12 monthly slots in chronological order, also beyond one year | At least 12 slots; referenced anchor must be closed and complete |
| exponential_smoothing | Simple SES, initial level = first observation; L_t = alpha*x_t + (1-alpha)*L_(t-1); future forecast flat at final level | At least two slots, all training prefix observations closed and complete |

SES requires explicit rational alpha in (0,1], never a floating-point
weight. No alpha is accepted for the other methods. Missing SES input
invalidates the entire expanding prefix: no skipping, implicit reset or
interpolation. Naive and seasonal-naive can use a valid anchor regardless
of unrelated missing months. Each row gives its forecast, availability
reason, and anchor month for naive methods. Reasons: ok, not_closed,
incomplete_inputs, insufficient_history. The overall status is complete,
partial or unavailable based on the number of available target forecasts.

## Backtest

Choose initial_train (number of initial calendar slots) and a fixed horizon
h. An expanding training prefix ending at origin i forecasts only month
i+h; the target and subsequent points cannot enter the forecast. At least
one candidate fold is required. The initial prefix may contain unavailable
observations; every candidate is retained, whether scored or not.

The result includes each origin/target, forecast, actual availability,
forecast reason and error, candidate and scored counts.

- Error = actual minus forecast, so positive means underforecast.
- MAE = mean absolute error in minor units.
- MSE = mean squared error in minor units squared.
- Mean error = mean signed error in minor units.

All metrics are exact rationals, calculated only over scored folds (both
forecast and actual available), and missing if none can be scored.
Compare models on identical target dates and eligible folds; scores with
different coverage are not directly comparable. No MAPE is supplied because
zero/negative actuals are valid. No alpha fitting, model selection, prediction
interval, uncertainty calibration, trend or seasonality estimation is included.

This backtest prevents calendar-order lookahead, not historical revision-time
leakage: the caller must supply appropriate vintage data. Do not select
parameters on the same evaluation folds and report the resulting score as
an independent out-of-sample estimate.
