using Dates: dayofweek, week, quarterofyear

export SeasonalityPoint, calendar_seasonality

function _seasonality_period_end(p::Date,frequency::Symbol)
    if frequency==:daily
        return p
    elseif frequency==:weekly
        dayofweek(p)==1 || throw(ArgumentError("Weekly periods must start on Monday"))
        return p+Day(6)
    elseif frequency==:monthly
        day(p)==1 || throw(ArgumentError("Monthly periods must start on day 1"))
        return lastdayofmonth(p)
    elseif frequency==:quarterly
        day(p)==1 && month(p) in (1,4,7,10) ||
            throw(ArgumentError("Quarterly periods must start on a calendar quarter boundary"))
        return p+Month(3)-Day(1)
    end
    throw(ArgumentError("Unsupported seasonality frequency"))
end

"""
    SeasonalityPoint(period, through; frequency, metric_id, currency, scale,
                     period_status, value_minor=missing, coverage=:unknown)

A normalized daily, ISO-weekly, calendar-monthly or calendar-quarterly
monetary observation. The caller guarantees comparable entity, metric,
accounting basis and measurement across all observations. All monetary
amounts are signed Int64 minor units; unknown is missing, never zero.
A closed period requires its full period-end cutoff.
"""
struct SeasonalityPoint
    period::Date
    through::Date
    frequency::Symbol
    metric_id::String
    currency::String
    scale::Int
    period_status::Symbol
    value_minor::_AMOUNT
    coverage::Symbol

    function SeasonalityPoint(period::Date,through::Date; frequency::Symbol,
                              metric_id::AbstractString,currency::AbstractString,
                              scale::Integer,period_status::Symbol,
                              value_minor::_AMOUNT=missing,coverage::Symbol=:unknown)
        period_end = _seasonality_period_end(period,frequency)
        period<=through<=period_end ||
            throw(ArgumentError("Cutoff must be within period"))
        period_status in (:open,:closed,:reopened) ||
            throw(ArgumentError("Invalid period status"))
        period_status!=:closed || through==period_end ||
            throw(ArgumentError("Closed period needs a period-end cutoff"))
        _validate_coverage(value_minor,coverage)
        id = _liquidity_id(metric_id)
        c,s = _liquidity_units(currency,scale)
        return new(period,through,frequency,id,c,s,period_status,value_minor,coverage)
    end
end

function _calendar_seasonality_history(points)
    isempty(points) && throw(ArgumentError("At least one observation required"))
    history = sort(collect(points);by=p->p.period)
    first_point = first(history)
    dimensions = (first_point.frequency,first_point.metric_id,first_point.currency,first_point.scale)
    for (i,p) in enumerate(history)
        (p.frequency,p.metric_id,p.currency,p.scale)==dimensions ||
            throw(ArgumentError("Frequency, metric, currency and scale must match"))
        if i>1
            prev = history[i-1]
            p.period==_seasonality_period_end(prev.period,prev.frequency)+Day(1) ||
                throw(ArgumentError("History must have exactly one observation per consecutive period"))
        end
    end
    return history
end

function _calendar_seasonality_observation(p)
    reason = p.period_status!=:closed ? :not_closed :
        p.coverage!=:complete ? :incomplete_inputs : :ok
    return (; value=reason==:ok ? BigInt(p.value_minor)//BigInt(1) : missing,reason)
end

function _calendar_seasonality_config(frequency,cycle)
    if frequency==:quarterly && cycle==:calendar_year
        return 4,quarterofyear
    elseif frequency==:monthly && cycle==:calendar_year
        return 12,month
    elseif frequency==:monthly && cycle==:calendar_quarter
        return 3,p->mod1(month(p),3)
    elseif frequency==:daily && cycle==:week
        return 7,dayofweek
    elseif frequency==:weekly && cycle==:iso_year
        # Week 53 has no corresponding phase in ordinary ISO years.
        return 52,p->week(p)==53 ? 0 : week(p)
    end
    throw(ArgumentError("Unsupported frequency/cycle combination"))
end

# ISO annual profiles are based on complete week-1-to-52 blocks, not
# rolling 52-week blocks. Week 53 remains on the original timeline, can
# affect trend windows, and never enters seasonal estimates.
function _iso_seasonality_blocks(phases)
    radius = 26
    blocks = UnitRange{Int}[]
    for i in (radius+1):(length(phases)-radius-51)
        if phases[i]==1 && phases[i:i+51]==1:52
            push!(blocks,i:i+51)
        end
    end
    return blocks
end

"""
    calendar_seasonality(points; cycle, shift_tolerance_minor=missing)

Retrospective additive decomposition using a shared exact median seasonal
profile and centered trend. Supported frequency/cycle pairs:
- quarterly / calendar_year (4 phases)
- monthly / calendar_year (12 phases)
- monthly / calendar_quarter (3 phases)
- daily / week (7 phases, Monday=1)
- weekly / iso_year (52 phases, ISO Monday weeks)

Require at least three eligible complete cycles. ISO-year candidates start
at week 1 and end at week 52. The nominal 52-week trend uses all successive
weekly observations, including week 53; week 53 itself has no fitted offset,
adjustment or residual (phase missing). Regular cycles use disjoint blocks
anchored to the first possible trend center. No resampling, imputation,
holiday alignment, trading-day correction or simultaneous multiple cycles.
"""
function calendar_seasonality(points::AbstractVector{SeasonalityPoint};
                              cycle::Symbol,shift_tolerance_minor::_AMOUNT=missing)
    ismissing(shift_tolerance_minor) || shift_tolerance_minor>=0 ||
        throw(ArgumentError("Shift tolerance must be nonnegative"))
    history = _calendar_seasonality_history(points)
    frequency = first(history).frequency
    period,phase_fn = _calendar_seasonality_config(frequency,cycle)
    phases = [phase_fn(p.period) for p in history]
    blocks = cycle==:iso_year ? _iso_seasonality_blocks(phases) :
        _seasonality_blocks(length(history),period)
    observations = _calendar_seasonality_observation.(history)
    result = _seasonality_decompose(history,observations,phases,blocks,period,shift_tolerance_minor)
    rows = [(; row...,phase=phases[i]==0 ? missing : phases[i],
        seasonal_reason=phases[i]==0 ? :unmodeled_iso_week_53 :
            result.status==:computed ? :ok : :insufficient_cycles)
        for (i,row) in enumerate(result.rows)]
    cycles = [(; c.start,c.through,usable_periods=c.usable_months,c.eligible)
              for c in result.cycles]
    return (; frequency,cycle,result...,cycles,rows)
end
