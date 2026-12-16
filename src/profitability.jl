export profitability_summary

# Same sign convention and exact arithmetic as financial_summary. A positive
# denominator is necessary for an economically interpretable markup ratio.
function _profitability_markup(result_minor::_AMOUNT, costs_minor::_AMOUNT)
    if ismissing(result_minor) || ismissing(costs_minor) || costs_minor <= 0
        return missing
    end
    return BigInt(result_minor) // BigInt(costs_minor)
end

"""
    profitability_summary(revenue_minor, costs_minor)
    profitability_summary(totals::MonthlyTotals)

Return the simplified result (revenue minus costs), result margin relative to
revenue and markup relative to costs. Amounts are comparable signed Int64
minor units; ratios are exact rationals, not percentages. Positive costs are
expenses. Margin requires positive revenue; markup requires positive costs.
Unknown amounts or incomplete monthly coverage do not imply zero. The monthly
method also returns the existing coverage/status metadata and a markup reason.
A complete open or reopened month is still provisional. No cost allocation,
classification, tax, inventory adjustment or statutory profit calculation is
performed. Checked subtraction rejects Int64 overflow.
"""
function profitability_summary(revenue_minor::_AMOUNT, costs_minor::_AMOUNT)
    base = financial_summary(revenue_minor, costs_minor)
    markup = _profitability_markup(base.result_minor, costs_minor)
    return merge(base, (; markup))
end

function profitability_summary(totals::MonthlyTotals)
    base = monthly_summary(totals)
    markup = _profitability_markup(base.result_minor,
        _complete(totals.costs_minor, totals.costs_coverage))
    markup_reason = ismissing(base.result_minor) ? base.result_reason :
        ismissing(markup) ? :nonpositive_costs : :ok
    return merge(base, (; markup, markup_reason))
end
