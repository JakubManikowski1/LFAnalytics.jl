module LFAnalytics

export financial_summary

"""
    financial_summary(revenue_minor, costs_minor)

Unreleased proof of concept: compute a simplified result and exact result margin
from two comparable totals in the same currency, scale, period and accounting
basis. Amounts are signed Int64 minor units; `missing` denotes unknown data.
Costs are positive for expenses, negative for net reversals. No currency
conversion or tax calculation is performed. This is not a statutory P&L.
Return `missing` for the result when either total is missing, and for the margin
when the result is missing or revenue is non-positive. Margin is a ratio, not
percent. Checked subtraction rejects integer overflow.
"""
function financial_summary(revenue_minor::Union{Int64,Missing},
                           costs_minor::Union{Int64,Missing})
    result_minor = if ismissing(revenue_minor) || ismissing(costs_minor)
        missing
    else
        Base.Checked.checked_sub(revenue_minor, costs_minor)
    end
    margin = if ismissing(result_minor) || ismissing(revenue_minor) || revenue_minor <= 0
        missing
    else
        BigInt(result_minor) // BigInt(revenue_minor)
    end
    return (; revenue_minor, costs_minor, result_minor, margin)
end

include("financial_months.jl")
include("profitability.jl")
include("cost_volume_profit.jl")
include("cvp_sensitivity.jl")
include("integer_allocation.jl")

include("category_breakdown.jl")
include("multidimensional.jl")
include("portfolio_concentration.jl")
include("segment_profitability.jl")
include("shared_cost_allocation.jl")
include("multidimensional_variance.jl")
include("price_volume_mix.jl")

include("variance_analysis.jl")
include("budget_actual.jl")

include("cash_flow.jl")
include("cash_forecast.jl")
include("monthly_forecast.jl")
include("seasonality.jl")
include("calendar_seasonality.jl")
include("aging.jl")

include("period_observations.jl")
include("calendar_reporting.jl")

include("financial_statements.jl")
include("financial_ratios.jl")

end
