export calendar_period_summary, year_over_year, multi_year_report

"""
    calendar_period_summary(months, start_month, end_month)

Summarize an inclusive contiguous calendar-month window for ONE entity.
Both endpoints are first-of-month dates. Months before the terminal month
must be closed; the terminal month can be open or reopened with an explicit
cutoff. Missing months are not zero, and no partial sum is a complete total.
Coverage is independent per measure: partial indicates some observed input
without a complete window total. Use signed Int64 minor units and the existing
checked sum and result arithmetic; margins are exact ratios of aggregate
amounts, not averages. The caller establishes common source methodology,
including historical restatement, before supplying totals.
"""
function calendar_period_summary(months::AbstractVector{MonthlyTotals},
                                 start_month::Date, end_month::Date)
    w = _monthly_window(months, start_month, end_month)
    return (; start_month, end_month, w.period_status, w.revenue_coverage,
              w.costs_coverage, w.summary...)
end

function _report_start_month(period::Date, window::Symbol)
    day(period) == 1 || throw(ArgumentError("Period must start on day 1"))
    if window == :month
        return period
    elseif window == :quarter
        month(period) % 3 == 0 || throw(ArgumentError("Quarter must end in Mar, Jun, Sep or Dec"))
        return period - Month(2)
    elseif window == :year
        month(period) == 12 || throw(ArgumentError("Year must end in December"))
        return Date(year(period), 1, 1)
    elseif window == :ytd
        return Date(year(period), 1, 1)
    end
    throw(ArgumentError("Unsupported calendar report window"))
end

# The window planner guarantees the same nominal calendar months in each year.
# Complete February windows are comparable despite leap-year length; partial
# comparisons instead require equal terminal calendar days and status.
function _calendar_comparison_status(a, b)
    if a.status == :missing_periods || b.status == :missing_periods
        return :missing_periods
    elseif a.status == :prior_period_not_closed || b.status == :prior_period_not_closed
        return :prior_period_not_closed
    elseif a.period_status != b.period_status
        return :period_status_mismatch
    elseif a.period_status == :closed
        return :closed_periods
    elseif day(a.through) != day(b.through)
        return :cutoff_mismatch
    end
    return :provisional_periods
end

function _calendar_comparison(a, b)
    status = _calendar_comparison_status(a, b)
    c = status in (:closed_periods, :provisional_periods) ?
        _financial_changes(a, b) : _unavailable_financial_changes()
    bridge = _financial_bridge(c.revenue.delta_minor, c.costs.delta_minor, c.result.delta_minor)
    observations = _financial_observation_flags(a.result_minor, c)
    return (; status, c..., bridge, observations)
end

"""
    multi_year_report(months, first_year, end_period; window=:year)

Return one chronological row per calendar year from `first_year` through the
year of `end_period` (first day of the terminal month). `window` selects the same
nominal calendar months in every year: :month, :quarter (terminal quarter
month), :year (December), or :ytd (January through terminal month). Each row
holds a calendar_period_summary and, except the first, the comparison to
the immediately preceding year. A completely missing year remains a row;
never skip it to compare against an older available year.

All available selected observations must use common currency, scale and basis.
Duplicates within a selected window are rejected. Rows outside the requested
windows are ignored. The underlying caller establishes consistent entity and
classification, with independently known source coverage. No fiscal year,
normalization, interpolation, annualization, forecast or causal claim.
"""
function multi_year_report(months::AbstractVector{MonthlyTotals}, first_year::Integer,
                           end_period::Date; window::Symbol=:year)
    _report_start_month(end_period, window)
    !(first_year isa Bool) && first_year <= year(end_period) ||
        throw(ArgumentError("Invalid first report year"))
    by_year = Dict{Int,Vector{MonthlyTotals}}()
    for t in months
        y = year(t.period)
        first_year <= y <= year(end_period) || continue
        push!(get!(() -> MonthlyTotals[], by_year, y), t)
    end
    rows = NamedTuple[]
    basis_reference = nothing
    previous = nothing
    for y in Int(first_year):year(end_period)
        end_month = Date(y, month(end_period), 1)
        start_month = _report_start_month(end_month, window)
        s = calendar_period_summary(get(by_year, y, MonthlyTotals[]), start_month, end_month)
        if !ismissing(s.currency)
            if basis_reference === nothing
                basis_reference = s
            else
                _same_basis(basis_reference, s)
            end
        end
        comparison = previous === nothing ? nothing : _calendar_comparison(s, previous)
        push!(rows, (; year=y, summary=s, comparison))
        previous = s
    end
    return (; window, first_year=Int(first_year), end_period, rows)
end

"""
    year_over_year(months, period; window=:month)

Compare the requested calendar window with the same window exactly one year
earlier, using multi_year_report. Closed windows compare by calendar month
even in leap years. Provisional windows compare only if terminal statuses
and terminal cutoff days match, with all earlier months closed. A gap,
incompatible status or mismatched cutoff suppresses every delta but retains
both summaries. An available metric additionally requires complete coverage
on both sides. Relative changes are exact ratios to positive prior amounts;
margin change is in percentage points. The result bridge has independent
revenue and cost effects with zero residual when complete, and observations
are neutral three-valued facts.
"""
function year_over_year(months::AbstractVector{MonthlyTotals}, period::Date;
                       window::Symbol=:month)
    report = multi_year_report(months, year(period)-1, period; window)
    previous, current = report.rows
    return (; window, current=current.summary, previous=previous.summary,
              comparison=current.comparison)
end
