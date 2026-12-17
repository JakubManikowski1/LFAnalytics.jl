export monthly_seasonality

const _SEASONALITY_PERIOD = 12
const _SEASONALITY_MIN_CYCLES = 3

function _seasonality_median(values)
    sorted = sort(values)
    n = length(sorted)
    isodd(n) && return sorted[(n+1)÷2]
    return (sorted[n÷2]+sorted[n÷2+1])/2
end

# Centered moving average: odd cycles have equal weights; even cycles
# have half-weighted endpoints (average of two adjacent moving averages).
# Retrospective only, not a causal filter.
function _seasonality_trend(values,period)
    n = length(values)
    trends = _FORECAST_VALUE[missing for _ in 1:n]
    reasons = fill(:edge_window,n)
    radius = period÷2
    for i in (radius+1):(n-radius)
        window = @view values[i-radius:i+radius]
        if any(ismissing,window)
            reasons[i] = :incomplete_trend_window
            continue
        end
        trends[i] = isodd(period) ? sum(window)/period :
            (window[1]+2*sum(@view window[2:end-1])+window[end])/(2*period)
        reasons[i] = :ok
    end
    return trends,reasons
end

# Candidate blocks depend only on calendar positions, not coverage. For
# regular cycles use consecutive blocks; ISO-year fitting supplies complete
# week-1-to-52 blocks separately.
function _seasonality_blocks(n,period)
    radius = period÷2
    return [i:i+period-1 for i in (radius+1):period:(n-radius-period+1)]
end

function _seasonality_cycles(history,detrended,blocks,period)
    cycles = NamedTuple[]
    eligible_ranges = UnitRange{Int}[]
    for block in blocks
        usable = count(j->!ismissing(detrended[j]),block)
        eligible = usable==period
        push!(cycles,(; start=history[first(block)].period,through=history[last(block)].period,
            usable_months=usable,eligible))
        eligible && push!(eligible_ranges,block)
    end
    return cycles,eligible_ranges
end

function _seasonality_profile(phases,detrended,ranges,period)
    samples = [Rational{BigInt}[] for _ in 1:period]
    for block in ranges, i in block
        push!(samples[phases[i]],detrended[i])
    end
    medians = _seasonality_median.(samples)
    center = sum(medians)/period
    seasonal = [m-center for m in medians]
    mads = [_seasonality_median([abs(v-medians[i]) for v in samples[i]])
            for i in 1:period]
    iszero(sum(seasonal)) || error("Seasonal centering invariant violated")
    return (; medians,seasonal,mads)
end

function _seasonality_stability(history,phases,detrended,ranges,period,tolerance,available,phase_key)
    half = length(ranges)÷2
    if !available
        return (; status=:insufficient_cycles,tolerance_minor=tolerance,
            early_cycle_count=0,recent_cycle_count=0,
            early_start=missing,early_through=missing,recent_start=missing,recent_through=missing,
            mean_abs_shift_minor=missing,max_abs_shift_minor=missing,rows=NamedTuple[])
    end
    # Equal-sized early/recent groups; omit the middle cycle if the count is
    # odd. This is an effect-size comparison, not a statistical break test.
    early = ranges[1:half]
    recent = ranges[end-half+1:end]
    a = _seasonality_profile(phases,detrended,early,period).seasonal
    b = _seasonality_profile(phases,detrended,recent,period).seasonal
    differences = b.-a
    maximum_shift = maximum(abs,differences)
    average_shift = sum(abs,differences)/period
    status = ismissing(tolerance) ? :descriptive_only :
        maximum_shift>tolerance ? :exceeds_tolerance : :within_tolerance
    rows = [(; NamedTuple{(phase_key,)}((i,))...,early_seasonal_minor=a[i],
                recent_seasonal_minor=b[i],shift_minor=differences[i]) for i in 1:period]
    return (; status,tolerance_minor=tolerance,early_cycle_count=half,recent_cycle_count=half,
        early_start=history[first(first(early))].period,
        early_through=history[last(last(early))].period,
        recent_start=history[first(first(recent))].period,
        recent_through=history[last(last(recent))].period,
        mean_abs_shift_minor=average_shift,max_abs_shift_minor=maximum_shift,rows)
end

"""
    monthly_seasonality(points; shift_tolerance_minor=missing)

Retrospective additive decomposition of one comparable monthly monetary
series. Sort a copy and reject duplicate/gapped slots or mixed dimensions.
Only closed, complete values are usable. The trend is the exact centered
2x12 moving average, available only with all 13 window observations.

Partition interior trend centers into disjoint 12-month blocks anchored
at the first possible trend center. A block is eligible only when every
detrended value is available. At least three eligible blocks (48 calendar
slots in the best case) are needed to estimate a seasonal profile. Each
calendar month's seasonal effect is its median detrended value, centered
so the 12 effects sum to zero. Median absolute deviations describe spread.
The median is robust to isolated abnormal detrended values; the moving
average trend itself is not robust. No interpolation or extrapolation.

Compare equal-sized early and recent groups of eligible cycles, omitting
the middle cycle for odd counts. Report the exact maximum and mean
absolute profile shift; an optional nonnegative tolerance in minor units
classifies the maximum shift as within/exceeding tolerance. This is a
descriptive stability check, not a calibrated structural-break test.
All derived amounts use Rational{BigInt}; no multiplicative indices,
statistical significance, causal explanation or forecast is implied.
Centered trend uses later months: never use this retrospective profile
as a causal signal without separately fitting it inside each training fold.
"""
function monthly_seasonality(points::AbstractVector{MonthlyForecastPoint};
                             shift_tolerance_minor::_AMOUNT=missing)
    ismissing(shift_tolerance_minor) || shift_tolerance_minor>=0 ||
        throw(ArgumentError("Shift tolerance must be nonnegative"))
    history = _monthly_forecast_history(points)
    phases = [month(p.period) for p in history]
    blocks = _seasonality_blocks(length(history),_SEASONALITY_PERIOD)
    return _seasonality_decompose(history,_forecast_point_value.(history),phases,blocks,
        _SEASONALITY_PERIOD,shift_tolerance_minor; phase_key=:month)
end

function _seasonality_decompose(history,observations,phases,blocks,period,tolerance;
                                phase_key=:phase)
    values = [o.value for o in observations]
    trends,trend_reasons = _seasonality_trend(values,period)
    detrended = [ismissing(trends[i]) ? missing : values[i]-trends[i]
                 for i in eachindex(history)]
    cycles,ranges = _seasonality_cycles(history,detrended,blocks,period)
    count_cycles = length(ranges)
    available = count_cycles>=_SEASONALITY_MIN_CYCLES
    fit = available ? _seasonality_profile(phases,detrended,ranges,period) : nothing
    profile = [(; NamedTuple{(phase_key,)}((i,))...,sample_count=count_cycles,
        median_detrended_minor=available ? fit.medians[i] : missing,
        seasonal_minor=available ? fit.seasonal[i] : missing,
        mad_minor=available ? fit.mads[i] : missing) for i in 1:period]
    stability = _seasonality_stability(history,phases,detrended,ranges,period,tolerance,available,phase_key)
    rows = NamedTuple[]
    for (i,p) in enumerate(history)
        actual = observations[i].reason==:ok ? p.value_minor : missing
        seasonal = available && phases[i]!=0 ? fit.seasonal[phases[i]] : missing
        adjusted = ismissing(actual) || ismissing(seasonal) ? missing : BigInt(actual)-seasonal
        remainder = ismissing(detrended[i]) || ismissing(seasonal) ? missing : detrended[i]-seasonal
        if !ismissing(remainder)
            trends[i]+seasonal+remainder==actual || error("Seasonality reconciliation failed")
        end
        push!(rows,(; period=p.period,through=p.through,coverage=p.coverage,
            period_status=p.period_status,observed_minor=p.value_minor,actual_minor=actual,
            actual_reason=observations[i].reason,trend_minor=trends[i],trend_reason=trend_reasons[i],
            detrended_minor=detrended[i],seasonal_minor=seasonal,
            seasonally_adjusted_minor=adjusted,remainder_minor=remainder))
    end
    amplitude = available ? maximum(fit.seasonal)-minimum(fit.seasonal) : missing
    peaks = available ? findall(==(maximum(fit.seasonal)),fit.seasonal) : Int[]
    troughs = available ? findall(==(minimum(fit.seasonal)),fit.seasonal) : Int[]
    extrema_keys = phase_key==:month ? (:peak_months,:trough_months) : (:peak_phases,:trough_phases)
    extrema = NamedTuple{extrema_keys}((peaks,troughs))
    p = first(history)
    return (; status=available ? :computed : :insufficient_cycles,
        metric_id=p.metric_id,currency=p.currency,scale=p.scale,
        history_start=p.period,history_end=last(history).period,history_count=length(history),
        season_length=period,required_cycles=_SEASONALITY_MIN_CYCLES,
        candidate_cycle_count=length(cycles),eligible_cycle_count=count_cycles,
        cycles,profile,seasonal_amplitude_minor=amplitude,extrema...,stability,rows)
end
