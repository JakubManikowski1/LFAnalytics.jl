export MonthlyForecastPoint, forecast_monthly, rolling_origin_backtest

const _FORECAST_SEASON = 12
const _MONTHLY_FORECAST_MAX_HORIZON = 120
const _FORECAST_VALUE = Union{Rational{BigInt},Missing}

"""
    MonthlyForecastPoint(period, through; metric_id, currency, scale,
                         period_status, value_minor=missing, coverage=:unknown)

A normalized scalar monthly monetary observation. The period starts on day
one. Closed requires an end-of-month cutoff; it does not imply complete
coverage. Only closed, complete observations may train or score a forecast.
The caller guarantees one entity, metric definition, methodology and basis
across the series; metric_id is an opaque identifier, not classification.
Signed Int64 minor units; unknown is missing, never zero.
"""
struct MonthlyForecastPoint
    period::Date
    through::Date
    metric_id::String
    currency::String
    scale::Int
    period_status::Symbol
    value_minor::_AMOUNT
    coverage::Symbol

    function MonthlyForecastPoint(period::Date, through::Date;
                                  metric_id::AbstractString, currency::AbstractString,
                                  scale::Integer, period_status::Symbol,
                                  value_minor::_AMOUNT=missing, coverage::Symbol=:unknown)
        day(period) == 1 || throw(ArgumentError("Period must start on day 1"))
        period <= through <= lastdayofmonth(period) ||
            throw(ArgumentError("Cutoff must be within period"))
        period_status in (:open,:closed,:reopened) ||
            throw(ArgumentError("Invalid period status"))
        period_status != :closed || through == lastdayofmonth(period) ||
            throw(ArgumentError("Closed period needs a month-end cutoff"))
        _validate_coverage(value_minor, coverage)
        id = _liquidity_id(metric_id)
        c,s = _liquidity_units(currency, scale)
        return new(period, through, id, c, s, period_status, value_minor, coverage)
    end
end

function _monthly_forecast_history(points::AbstractVector{MonthlyForecastPoint})
    isempty(points) && throw(ArgumentError("At least one monthly observation required"))
    history = sort(collect(points); by=p->p.period)
    first_point = first(history)
    dimensions = (first_point.metric_id,first_point.currency,first_point.scale)
    for (i,p) in enumerate(history)
        (p.metric_id,p.currency,p.scale) == dimensions ||
            throw(ArgumentError("Metric, currency and scale must match"))
        if i > 1
            p.period == history[i-1].period + Month(1) ||
                throw(ArgumentError("History must have exactly one observation per consecutive month"))
        end
    end
    return history
end

function _monthly_forecast_config(method::Symbol, horizon::Integer, alpha)
    method in (:naive,:seasonal_naive,:exponential_smoothing) ||
        throw(ArgumentError("Unsupported forecast method"))
    !(horizon isa Bool) && 1 <= horizon <= _MONTHLY_FORECAST_MAX_HORIZON ||
        throw(ArgumentError("Horizon must be an integer from 1 to 120"))
    if method == :exponential_smoothing
        alpha isa Rational && 0 < alpha <= 1 ||
            throw(ArgumentError("Exponential smoothing requires exact rational alpha in (0,1]"))
        weight = BigInt(numerator(alpha)) // BigInt(denominator(alpha))
    else
        alpha === nothing || throw(ArgumentError("Alpha applies only to exponential smoothing"))
        weight = nothing
    end
    return (; method,horizon=Int(horizon),alpha=weight,
        season_length=method==:seasonal_naive ? _FORECAST_SEASON : nothing)
end

_forecast_point_reason(p::MonthlyForecastPoint) =
    p.period_status != :closed ? :not_closed :
    p.coverage != :complete ? :incomplete_inputs : :ok

function _forecast_point_value(p::MonthlyForecastPoint)
    reason = _forecast_point_reason(p)
    value = reason == :ok ? BigInt(p.value_minor)//BigInt(1) : missing
    return (; value,reason)
end

# One prefix state per origin; O(n) state construction for rolling backtests.
# Missing data invalidates the entire exponential-smoothing prefix, not merely
# its last level. Never skip observations or restart the level after a gap.
function _forecast_smoothing_states(history, config)
    config.method == :exponential_smoothing || return nothing
    states = Tuple{_FORECAST_VALUE,Symbol}[]
    level = missing
    reason = :ok
    for (i,p) in enumerate(history)
        observation = _forecast_point_value(p)
        if reason == :ok
            if observation.reason != :ok
                reason = observation.reason
                level = missing
            else
                level = i==1 ? observation.value :
                    config.alpha*observation.value + (1-config.alpha)*level
            end
        end
        push!(states,(level,reason))
    end
    return states
end

function _monthly_forecast_at(history, origin::Int, h::Int, config, states)
    anchor = if config.method == :naive
        origin
    elseif config.method == :seasonal_naive && origin >= _FORECAST_SEASON
        origin-_FORECAST_SEASON+1+mod(h-1,_FORECAST_SEASON)
    else
        nothing
    end
    if anchor !== nothing
        p = history[anchor]
        q = _forecast_point_value(p)
        return (; forecast_minor=q.value, reason=q.reason, reference_period=p.period)
    end
    if config.method == :exponential_smoothing && origin >= 2
        value,reason = states[origin]
        return (; forecast_minor=value, reason, reference_period=missing)
    end
    return (; forecast_minor=missing, reason=:insufficient_history, reference_period=missing)
end

_forecast_availability(available, total) =
    available==total ? :complete : available==0 ? :unavailable : :partial

function _forecast_metadata(history,config)
    p = first(history)
    return (; metric_id=p.metric_id,currency=p.currency,scale=p.scale,
        history_start=p.period,history_end=last(history).period,history_count=length(history),
        method=config.method,horizon=config.horizon,alpha=config.alpha,
        season_length=config.season_length)
end

"""
    forecast_monthly(points; method, horizon=1, alpha=nothing)

Deterministic point forecasts of a monetary metric for 1..120 months after
the last supplied month (the origin). Sort a copy; reject duplicates, gaps,
and mixed dimensions. A missing calendar month must be represented explicitly
with unknown coverage. An open/reopened origin is a declared calendar slot,
not a usable observation.

Methods: naive uses the last observation; seasonal_naive repeats the last
12 calendar months, requiring a full cycle of slots and checking each
referenced observation individually. exponential_smoothing requires at least
two observations and an explicit exact rational alpha in (0,1]. Its initial
level is the first observation; later levels are alpha*x + (1-alpha)*level.
All prefix observations must be closed and complete. Its forecast is constant
at the last level for every horizon. Missing anchors never imply zero.

All forecast amounts are exact Rational{BigInt} minor units, including
integer-valued forecasts. There is no rounding, fitted alpha, trend,
prediction interval, probability estimate, or causal interpretation.
"""
function forecast_monthly(points::AbstractVector{MonthlyForecastPoint};
                          method::Symbol, horizon::Integer=1, alpha=nothing)
    config = _monthly_forecast_config(method,horizon,alpha)
    history = _monthly_forecast_history(points)
    states = _forecast_smoothing_states(history,config)
    origin = length(history)
    rows = NamedTuple[]
    for h in 1:config.horizon
        estimate = _monthly_forecast_at(history,origin,h,config,states)
        push!(rows,(; horizon=h,target_period=history[origin].period+Month(h),estimate...))
    end
    available = count(r->r.reason==:ok,rows)
    return (; _forecast_metadata(history,config)...,
        origin=history[origin].period,status=_forecast_availability(available,length(rows)),rows)
end

"""
    rolling_origin_backtest(points; method, initial_train, horizon=1, alpha=nothing)

Evaluate a fixed horizon using expanding chronological prefixes. Origins
range from initial_train to length(history)-horizon, each target exactly
horizon months later. No target/later observation may enter its own forecast.
A fold is scored only when both the forecast and the target's closed,
complete actual are available. Error is actual - forecast (positive means
underforecast). Exact MAE, MSE and mean signed error use only scored folds;
all are missing when none are scored. Report candidate and scored counts
and each fold's availability; do not compare scores on different folds as
if they were directly comparable. Supply historical data vintages if
revision-time leakage matters; this function checks calendar order only.
No parameter fitting or model selection is performed.
"""
function rolling_origin_backtest(points::AbstractVector{MonthlyForecastPoint};
                                 method::Symbol, initial_train::Integer,
                                 horizon::Integer=1, alpha=nothing)
    config = _monthly_forecast_config(method,horizon,alpha)
    history = _monthly_forecast_history(points)
    n = length(history)
    !(initial_train isa Bool) && 1 <= initial_train <= n-config.horizon ||
        throw(ArgumentError("Initial training window and horizon must leave at least one target"))
    initial = Int(initial_train)
    states = _forecast_smoothing_states(history,config)
    rows = NamedTuple[]
    errors = Rational{BigInt}[]
    for i in initial:n-config.horizon
        estimate = _monthly_forecast_at(history,i,config.horizon,config,states)
        actual = history[i+config.horizon]
        actual_reason = _forecast_point_reason(actual)
        actual_minor = actual_reason==:ok ? actual.value_minor : missing
        error_minor = ismissing(actual_minor) || ismissing(estimate.forecast_minor) ?
            missing : BigInt(actual_minor)-estimate.forecast_minor
        if !ismissing(error_minor)
            push!(errors,error_minor)
        end
        push!(rows,(; origin=history[i].period,target_period=actual.period,
            forecast_minor=estimate.forecast_minor,forecast_reason=estimate.reason,
            reference_period=estimate.reference_period,actual_minor,
            actual_reason,actual_coverage=actual.coverage,
            actual_period_status=actual.period_status,error_minor))
    end
    candidate_count = length(rows)
    scored_count = length(errors)
    mean_error_minor = scored_count==0 ? missing : sum(errors)/scored_count
    mae_minor = scored_count==0 ? missing : sum(abs,errors)/scored_count
    mse_minor_squared = scored_count==0 ? missing : sum(e->e^2,errors)/scored_count
    return (; _forecast_metadata(history,config)...,initial_train=initial,
        status=_forecast_availability(scored_count,candidate_count),candidate_count,
        scored_count,mean_error_minor,mae_minor,mse_minor_squared,rows)
end
