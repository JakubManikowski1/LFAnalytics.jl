export segment_profitability

function _segment_profitability(revenue,costs)
    r,c = revenue.amount,costs.amount
    result = ismissing(r) || ismissing(c) ? missing : r-c
    margin = ismissing(result) || r<=0 ? missing : result//r
    result_reason = ismissing(result) ? :incomplete_inputs : :ok
    margin_reason = ismissing(result) ? result_reason : ismissing(margin) ? :nonpositive_revenue : :ok
    return (; revenue_minor=r,costs_minor=c,result_minor=result,margin,
        observed_revenue_minor=revenue.observed_amount,observed_costs_minor=costs.observed_amount,
        revenue_coverage=revenue.coverage,costs_coverage=costs.coverage,result_reason,margin_reason)
end

function _segment_reconcile(selected,groups)
    if !ismissing(selected.result_minor)
        sum((g.result_minor for g in groups);init=big(0))==selected.result_minor ||
            error("Segment result reconciliation failed")
    end
    return nothing
end

function _segment_measure_currency(revenue_measure,cost_measure)
    revenue_measure.measure_id!=cost_measure.measure_id ||
        throw(ArgumentError("Revenue and cost measures must be distinct"))
    (revenue_measure.unit_id,revenue_measure.scale)==(cost_measure.unit_id,cost_measure.scale) ||
        throw(ArgumentError("Revenue and cost currency and scale must match"))
    return _dimension_currency(revenue_measure.unit_id)
end

function _dimension_currency(currency)
    ncodeunits(currency)==3 && all(c->'A'<=c<='Z',currency) ||
        throw(ArgumentError("Expected a three-letter uppercase currency"))
    return currency
end

"""
    segment_profitability(facts, dimensions, revenue_measure, cost_measure; group_by, filters=[])

Compose a reconciled two-measure multidimensional aggregate. The two
monetary measure controls must use the same three-letter currency and scale
and distinct measure IDs. Caller establishes a common entity, horizon and
basis (for example recorded or explicitly attributed costs). Signed costs
represent expenses, with negative amounts for reversals. Compute a segment
result only when both measures are complete, and margin only for positive
revenue. No inferred cost allocation, apportionment, tax or currency
conversion. The overall margin is calculated from sums, not averaged.
"""
function segment_profitability(facts::AbstractVector{DimensionFact},
                               dimensions::AbstractVector{DimensionHierarchy},
                               revenue_measure::DimensionMeasure,cost_measure::DimensionMeasure;
                               group_by::AbstractVector,
                               filters::AbstractVector{DimensionFilter}=DimensionFilter[])
    currency = _segment_measure_currency(revenue_measure,cost_measure)
    aggregation = multidimensional_aggregate(facts,dimensions,[revenue_measure,cost_measure];group_by,filters)
    ri = findfirst(m->m.measure_id==revenue_measure.measure_id,aggregation.measures)
    ci = findfirst(m->m.measure_id==cost_measure.measure_id,aggregation.measures)
    selected = _segment_profitability(aggregation.measures[ri].selected,aggregation.measures[ci].selected)
    groups = [(; g.key,_segment_profitability(g.measures[ri],g.measures[ci])...)
              for g in aggregation.groups]
    _segment_reconcile(selected,groups)
    return (; currency,scale=revenue_measure.scale,revenue_measure_id=revenue_measure.measure_id,
        cost_measure_id=cost_measure.measure_id,aggregation,selected,groups)
end
