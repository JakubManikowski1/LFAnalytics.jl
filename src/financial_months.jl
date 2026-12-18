using Dates: Date, Month, year, month, day, lastdayofmonth

export MonthlyTotals, monthly_summary, compare_months, year_to_date

const _AMOUNT = Union{Int64,Missing}

function _validate_coverage(value::_AMOUNT, coverage::Symbol)
    coverage in (:unknown, :partial, :complete) ||
        throw(ArgumentError("Invalid coverage"))
    ismissing(value) == (coverage == :unknown) ||
        throw(ArgumentError("Unknown coverage must have a missing total, and vice versa"))
    return nothing
end

# Shared dimensions for actual totals and calendar-month plans.
function _validate_monthly_dimensions(period::Date, currency::AbstractString,
                                      scale::Integer, basis::Symbol)
    day(period) == 1 || throw(ArgumentError("Period must start on day 1"))
    ncodeunits(currency) == 3 && all(c -> 'A' <= c <= 'Z', currency) ||
        throw(ArgumentError("Currency must be a three-letter uppercase code"))
    !(scale isa Bool) && 0 <= scale <= 9 || throw(ArgumentError("Invalid scale"))
    basis in (:recorded_income_expense, :revenue_only, :management_accrual) ||
        throw(ArgumentError("Unsupported basis"))
    return nothing
end

"""
    MonthlyTotals(period, through; currency, scale, basis, period_status,
                  revenue_minor=missing, costs_minor=missing,
                  revenue_coverage=:unknown, costs_coverage=:unknown)

Comparable monthly totals for ONE entity. `period` is the first day of a month;
`through` is the inclusive data cutoff in that month, not the execution date.
Coverage describes the source's known completeness THROUGH that cutoff. A
closed period requires an end-of-month cutoff but does not imply completeness.
Amounts are signed Int64 minor units; positive costs reduce the result.
`basis` is :recorded_income_expense, :revenue_only, or :management_accrual.
For :revenue_only, costs must be missing. Currency is an uppercase three-letter
code (syntax only, not a currency registry lookup); scale is explicit (0..9).
No accounting classification, tax calculation, FX conversion, or source
verification is performed. Callers must establish scope and comparable methods.
"""
struct MonthlyTotals
    period::Date
    through::Date
    currency::String
    scale::Int
    basis::Symbol
    period_status::Symbol
    revenue_minor::_AMOUNT
    costs_minor::_AMOUNT
    revenue_coverage::Symbol
    costs_coverage::Symbol

    function MonthlyTotals(period::Date, through::Date;
                           currency::AbstractString, scale::Integer,
                           basis::Symbol, period_status::Symbol,
                           revenue_minor::_AMOUNT=missing,
                           costs_minor::_AMOUNT=missing,
                           revenue_coverage::Symbol=:unknown,
                           costs_coverage::Symbol=:unknown)
        _validate_monthly_dimensions(period, currency, scale, basis)
        period <= through <= lastdayofmonth(period) ||
            throw(ArgumentError("Cutoff must be within period"))
        period_status in (:open, :closed, :reopened) ||
            throw(ArgumentError("Invalid period status"))
        period_status != :closed || through == lastdayofmonth(period) ||
            throw(ArgumentError("Closed period needs a month-end cutoff"))
        _validate_coverage(revenue_minor, revenue_coverage)
        _validate_coverage(costs_minor, costs_coverage)
        basis != :revenue_only || ismissing(costs_minor) ||
            throw(ArgumentError("Revenue-only basis cannot imply cost coverage"))
        return new(period, through, String(currency), Int(scale), basis,
                   period_status, revenue_minor, costs_minor,
                   revenue_coverage, costs_coverage)
    end
end

_complete(value, coverage) = coverage == :complete ? value : missing

function _same_basis(a, b)
    (a.currency, a.scale, a.basis) == (b.currency, b.scale, b.basis) ||
        throw(ArgumentError("Currency, scale and basis must match"))
    return nothing
end

"""
    monthly_summary(t::MonthlyTotals)

Return observed totals and their coverage. Derive a simplified balance and
exact margin ONLY when both totals are complete through the stated cutoff.
The balance is not statutory profit or taxable income. An open or reopened
period remains provisional even if the supplied totals have complete coverage.
"""
function monthly_summary(t::MonthlyTotals)
    r = _complete(t.revenue_minor, t.revenue_coverage)
    c = _complete(t.costs_minor, t.costs_coverage)
    s = financial_summary(r, c)
    result_reason = ismissing(s.result_minor) ?
        (t.basis == :revenue_only ? :revenue_only : :incomplete_inputs) : :ok
    margin_reason = ismissing(s.result_minor) ? result_reason :
        (ismissing(s.margin) ? :nonpositive_revenue : :ok)
    return (; period=t.period, through=t.through, currency=t.currency,
            scale=t.scale, basis=t.basis, period_status=t.period_status,
            revenue_minor=t.revenue_minor, costs_minor=t.costs_minor,
            revenue_coverage=t.revenue_coverage, costs_coverage=t.costs_coverage,
            result_minor=s.result_minor, margin=s.margin,
            result_reason, margin_reason)
end

function _change(current::Union{Integer,Missing}, previous::Union{Integer,Missing})
    if ismissing(current) || ismissing(previous)
        return (delta_minor=missing, relative_change=missing)
    end
    # Widen differences before subtraction, including already-wide dimension amounts.
    delta_minor = BigInt(current) - BigInt(previous)
    relative_change = previous > 0 ? delta_minor // BigInt(previous) : missing
    return (; delta_minor, relative_change)
end

"""
    compare_months(current, previous)

Month-on-month comparison for consecutive months, same entity and basis.
Only two closed months are comparable; each metric additionally requires
complete source coverage for both months. Changes in money use exact BigInt;
relative changes are ratios, unavailable for non-positive baselines. Margin
change is expressed in percentage points, not percent relative change.
"""
function compare_months(current::MonthlyTotals, previous::MonthlyTotals)
    _same_basis(current, previous)
    previous.period + Month(1) == current.period ||
        throw(ArgumentError("Comparison requires consecutive months"))
    if current.period_status != :closed || previous.period_status != :closed
        return (; status=:not_closed, _unavailable_financial_changes()...)
    end
    a, b = _complete_month_summary(current), _complete_month_summary(previous)
    return (; status=:closed_periods, _financial_changes(a, b)...)
end

# Comparisons consume complete totals only. Keep the public monthly summary's
# observed partial amounts unchanged for existing callers.
function _complete_month_summary(t::MonthlyTotals)
    s = monthly_summary(t)
    return (; revenue_minor=_complete(s.revenue_minor, s.revenue_coverage),
        costs_minor=_complete(s.costs_minor, s.costs_coverage), s.result_minor, s.margin)
end

function _financial_changes(a, b)
    revenue = _change(a.revenue_minor, b.revenue_minor)
    costs = _change(a.costs_minor, b.costs_minor)
    result = _change(a.result_minor, b.result_minor)
    margin_change_pp = ismissing(a.margin) || ismissing(b.margin) ? missing :
        (a.margin - b.margin) * 100
    return (; revenue, costs, result, margin_change_pp)
end

function _unavailable_financial_changes()
    unavailable = _change(missing, missing)
    return (; revenue=unavailable, costs=unavailable, result=unavailable,
              margin_change_pp=missing)
end

function _checked_total(values)
    any(ismissing, values) && return missing
    total = sum((BigInt(v) for v in values); init=BigInt(0))
    typemin(Int64) <= total <= typemax(Int64) ||
        throw(OverflowError("Aggregate exceeds Int64 minor units"))
    return Int64(total)
end

"""
    year_to_date(months, period)

Aggregate January through the given month (first day), using one total per
month, not accumulated source snapshots. All earlier months must be closed;
current month may be open/reopened and is then provisional. Never fill gaps
with zero. Completeness is independent per metric. Margin is the ratio of
aggregate amounts, not the arithmetic mean of monthly margins.
This intentionally implements calendar years only, with no fiscal-year logic.
"""
function year_to_date(months::AbstractVector{MonthlyTotals}, period::Date)
    window = _monthly_window(months, Date(year(period), 1, 1), period)
    return (; period, window.summary...)
end

# The common calendar-window accumulator is also used for quarters and years.
function _monthly_window(months::AbstractVector{MonthlyTotals}, start_month::Date, period::Date)
    day(start_month) == 1 && day(period) == 1 ||
        throw(ArgumentError("Period must start on day 1"))
    start_month <= period || throw(ArgumentError("Invalid month window"))
    expected = collect(start_month:Month(1):period)
    selected = Dict{Date,MonthlyTotals}()
    for t in months
        start_month <= t.period <= period || continue
        haskey(selected, t.period) && throw(ArgumentError("Duplicate month"))
        selected[t.period] = t
    end
    available = [selected[p] for p in expected if haskey(selected, p)]
    if !isempty(available)
        for t in available
            _same_basis(first(available), t)
        end
    end
    missing_periods = Tuple(p for p in expected if !haskey(selected, p))
    status = if !isempty(missing_periods)
        :missing_periods
    elseif any(p -> selected[p].period_status != :closed, expected[1:end-1])
        :prior_period_not_closed
    elseif selected[period].period_status == :closed
        :closed_periods
    else
        :provisional_period
    end
    can_sum = status in (:closed_periods, :provisional_period)
    r = can_sum ? _checked_total([_complete(t.revenue_minor, t.revenue_coverage)
                                  for t in available]) : missing
    c = can_sum ? _checked_total([_complete(t.costs_minor, t.costs_coverage)
                                  for t in available]) : missing
    s = financial_summary(r, c)
    summary = (; status, missing_periods,
            through=haskey(selected, period) ? selected[period].through : missing,
            currency=isempty(available) ? missing : first(available).currency,
            scale=isempty(available) ? missing : first(available).scale,
            basis=isempty(available) ? missing : first(available).basis,
            revenue_minor=r, costs_minor=c, result_minor=s.result_minor,
            margin=s.margin)
    period_status = haskey(selected, period) ? selected[period].period_status : missing
    revenue_coverage = _window_coverage(r, available, :revenue_minor)
    costs_coverage = _window_coverage(c, available, :costs_minor)
    return (; summary, period_status, revenue_coverage, costs_coverage)
end

# A partial window is evidence of observations, not a complete monetary total.
_window_coverage(total, available, field) = !ismissing(total) ? :complete :
    any(t -> !ismissing(getproperty(t, field)), available) ? :partial : :unknown
