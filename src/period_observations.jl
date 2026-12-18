export period_observations

# Three-valued comparisons retain the distinction between false and unknown.
_observe(predicate, values...) = any(ismissing, values) ? missing : predicate(values...)

"""
    period_observations(current, previous=nothing)

Neutral arithmetic facts for one entity, using the existing monthly summary and
comparison contracts. Current observations refer to the supplied inclusive
cutoff; comparisons require consecutive closed months and compatible units and
basis. Missing observations are not false. Cost growth exceeds revenue growth
only when costs actually grow and both relative rates are defined. No risk
classification, threshold policy, forecast or causal claim is made here.
"""
function period_observations(current::MonthlyTotals,
        previous::Union{Nothing,MonthlyTotals}=nothing)
    s = monthly_summary(current)
    c = previous === nothing ? _unavailable_financial_changes() : compare_months(current, previous)
    return (; period=s.period, through=s.through, currency=s.currency, scale=s.scale,
        basis=s.basis, period_status=s.period_status,
        comparison_status=previous === nothing ? :missing_previous : c.status,
        recorded_result_minor=s.result_minor, revenue_delta_minor=c.revenue.delta_minor,
        result_delta_minor=c.result.delta_minor, revenue_growth=c.revenue.relative_change,
        cost_growth=c.costs.relative_change, c.margin_change_pp,
        _financial_observation_flags(s.result_minor, c)...)
end

# Neutral three-valued facts, also valid for explicitly comparable longer windows.
function _financial_observation_flags(result_minor, c)
    return (; negative_result=_observe(x -> x < 0, result_minor),
        revenue_decreased=_observe(x -> x < 0, c.revenue.delta_minor),
        result_decreased=_observe(x -> x < 0, c.result.delta_minor),
        cost_growth_exceeds_revenue=_observe((k,r) -> k > 0 && k > r,
            c.costs.relative_change, c.revenue.relative_change),
        margin_decreased=_observe(x -> x < 0, c.margin_change_pp))
end
