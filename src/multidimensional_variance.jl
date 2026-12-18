export multidimensional_variance, segment_profitability_variance

# Comparisons use the same validated dimensions, filters and measures on both
# sides. A union of observed keys is sufficient; do not generate a cube.
_mda_variance_key(g) = Tuple(p.member_id for p in g.key)

function _mda_variance_cell(c)
    return (; c.coverage,c.observed_amount,c.amount,c.fact_count,c.reason)
end

function _mda_variance_change(current,previous)
    a,b = current.amount,previous.amount
    delta = ismissing(a) || ismissing(b) ? missing : a-b
    relative = ismissing(delta) || b<=0 ? missing : delta//b
    delta_reason = ismissing(delta) ? :incomplete_inputs : :ok
    relative_reason = ismissing(delta) ? delta_reason : ismissing(relative) ? :nonpositive_base : :ok
    return (; current=_mda_variance_cell(current),previous=_mda_variance_cell(previous),
        delta_amount=delta,relative_change=relative,delta_reason,relative_reason)
end

function _mda_variance_measures(current,previous)
    c,p = _dimension_measure_index(current),_dimension_measure_index(previous)
    Set(keys(c))==Set(keys(p)) || throw(ArgumentError("Measure IDs must match across snapshots"))
    ids = sort!(collect(keys(c)))
    for id in ids
        (c[id].unit_id,c[id].scale)==(p[id].unit_id,p[id].scale) ||
            throw(ArgumentError("Measure unit or scale differs across snapshots"))
    end
    return [c[id] for id in ids],[p[id] for id in ids]
end

function _mda_variance_group_cell(g,i,m)
    return g===nothing ? _dimension_cell(m,(big(0),0)) : g.measures[i]
end

"""
    multidimensional_variance(current_facts, previous_facts, dimensions,
        current_measures, previous_measures; group_by, filters=[])

Compare two explicitly comparable additive snapshots. One shared hierarchy
and selection define a stable classification; callers guarantee comparable
entity, periods/cutoffs, basis and mapping, including historical restatements
when needed. Controls must have identical measure IDs, units and scales.
Both full sources are validated and independently reconciled by
multidimensional_aggregate. Sparse groups are the union of observed keys
from both sides. Absent rows imply zero only with complete source coverage.

Absolute differences require complete coverage on both sides. Relative change
is an exact ratio to a strictly positive previous amount, not a percent.
Observed partial sums remain visible but are not used to invent a difference.
Groups, measures and metadata have canonical order; every complete group
difference reconciles to the selected difference, with zero residual.
No time-series estimation, causal attribution or implicit reclassification.
"""
function multidimensional_variance(current_facts::AbstractVector{DimensionFact},
                                   previous_facts::AbstractVector{DimensionFact},
                                   dimensions::AbstractVector{DimensionHierarchy},
                                   current_measures::AbstractVector{DimensionMeasure},
                                   previous_measures::AbstractVector{DimensionMeasure};
                                   group_by::AbstractVector,
                                   filters::AbstractVector{DimensionFilter}=DimensionFilter[])
    cm,pm = _mda_variance_measures(current_measures,previous_measures)
    current = multidimensional_aggregate(current_facts,dimensions,cm;group_by,filters)
    previous = multidimensional_aggregate(previous_facts,dimensions,pm;group_by,filters)
    cg = Dict{Tuple,NamedTuple}(_mda_variance_key(g)=>g for g in current.groups)
    pg = Dict{Tuple,NamedTuple}(_mda_variance_key(g)=>g for g in previous.groups)
    keys_union = sort!(collect(union(keys(cg),keys(pg))))
    groups = NamedTuple[]
    for k in keys_union
        a,b = get(cg,k,nothing),get(pg,k,nothing)
        coordinates = a===nothing ? b.key : a.key
        cells = [(; measure_id=cm[i].measure_id,_mda_variance_change(
            _mda_variance_group_cell(a,i,cm[i]),_mda_variance_group_cell(b,i,pm[i]))...)
            for i in eachindex(cm)]
        push!(groups,(; key=coordinates,measures=cells))
    end
    measures = NamedTuple[]
    for (i,c) in enumerate(current.measures)
        p = previous.measures[i]
        source = _mda_variance_change(c.source,p.source)
        selected = _mda_variance_change(c.selected,p.selected)
        residual = if ismissing(selected.delta_amount)
            missing
        else
            v = selected.delta_amount-sum((g.measures[i].delta_amount for g in groups);init=big(0))
            iszero(v) || error("Multidimensional variance reconciliation failed")
            v
        end
        push!(measures,(; c.measure_id,c.unit_id,c.scale,
            current_declared_coverage=c.declared_coverage,previous_declared_coverage=p.declared_coverage,
            current_expected_amount=c.expected_amount,previous_expected_amount=p.expected_amount,
            current_reconciliation=c.reconciliation,previous_reconciliation=p.reconciliation,
            source,selected,residual_amount=residual,
            grouping_reconciliation=ismissing(residual) ? :not_available : :matched))
    end
    return (; current.group_by,current.filters,measures,groups)
end

function _mda_profit_variance(revenue,costs)
    current = _segment_profitability(revenue.current,costs.current)
    previous = _segment_profitability(revenue.previous,costs.previous)
    revenue_effect = revenue.delta_amount
    cost_effect = ismissing(costs.delta_amount) ? missing : -costs.delta_amount
    result_delta = ismissing(current.result_minor) || ismissing(previous.result_minor) ?
        missing : current.result_minor-previous.result_minor
    residual = ismissing(result_delta) ? missing : result_delta-revenue_effect-cost_effect
    ismissing(residual) || iszero(residual) || error("Segment result bridge failed")
    margin_delta = ismissing(current.margin) || ismissing(previous.margin) ?
        missing : current.margin-previous.margin
    margin_reason = ismissing(result_delta) ? :incomplete_inputs :
        ismissing(margin_delta) ? :nonpositive_revenue : :ok
    return (; current,previous,revenue_effect_minor=revenue_effect,cost_effect_minor=cost_effect,
        result_delta_minor=result_delta,residual_minor=residual,margin_delta,
        result_reason=ismissing(result_delta) ? :incomplete_inputs : :ok,margin_reason)
end

"""
    segment_profitability_variance(current_facts, previous_facts, dimensions,
        current_revenue, current_costs, previous_revenue, previous_costs;
        group_by, filters=[])

Exact revenue and cost effects for comparable monetary snapshots. Both
periods use the same currency, scale, distinct revenue/cost IDs and declared
economic basis; the last is a caller responsibility. Positive cost effects
mean costs decreased. Result change and margin change use independently
complete totals; margin additionally requires positive revenue in each
snapshot. Margin change is the difference of two ratios, not their relative
percentage change. The selected bridge reconciles to group effects. Rank
complete group result changes by absolute magnitude, then stable key.
No causal claim or inferred allocation; margin changes are non-additive.
"""
function segment_profitability_variance(current_facts::AbstractVector{DimensionFact},
                                        previous_facts::AbstractVector{DimensionFact},
                                        dimensions::AbstractVector{DimensionHierarchy},
                                        current_revenue::DimensionMeasure,current_costs::DimensionMeasure,
                                        previous_revenue::DimensionMeasure,previous_costs::DimensionMeasure;
                                        group_by::AbstractVector,
                                        filters::AbstractVector{DimensionFilter}=DimensionFilter[])
    currency = _segment_measure_currency(current_revenue,current_costs)
    _segment_measure_currency(previous_revenue,previous_costs)
    (current_revenue.measure_id,current_costs.measure_id)==
        (previous_revenue.measure_id,previous_costs.measure_id) ||
        throw(ArgumentError("Revenue and cost roles must match across snapshots"))
    comparison = multidimensional_variance(current_facts,previous_facts,dimensions,
        [current_revenue,current_costs],[previous_revenue,previous_costs];group_by,filters)
    ri = findfirst(m->m.measure_id==current_revenue.measure_id,comparison.measures)
    ci = findfirst(m->m.measure_id==current_costs.measure_id,comparison.measures)
    r,c = comparison.measures[ri],comparison.measures[ci]
    source = _mda_profit_variance(r.source,c.source)
    selected = _mda_profit_variance(r.selected,c.selected)
    groups = [(; g.key,_mda_profit_variance(g.measures[ri],g.measures[ci])...) for g in comparison.groups]
    residual = if ismissing(selected.result_delta_minor)
        missing
    else
        v = selected.result_delta_minor-sum((g.result_delta_minor for g in groups);init=big(0))
        iszero(v) || error("Segment variance reconciliation failed")
        v
    end
    drivers = ismissing(residual) ? NamedTuple[] :
        [(; g.key,g.result_delta_minor) for g in sort(groups;by=g->(-abs(g.result_delta_minor),_mda_variance_key(g)))]
    return (; currency,scale=current_revenue.scale,revenue_measure_id=current_revenue.measure_id,
        cost_measure_id=current_costs.measure_id,comparison,source,selected,groups,drivers,
        grouping_residual_minor=residual,
        grouping_reconciliation=ismissing(residual) ? :not_available : :matched)
end
