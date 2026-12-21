export portfolio_concentration

function _portfolio_top_ns(raw)
    isempty(raw) && throw(ArgumentError("At least one top-N threshold required"))
    ns = Int[]
    for n in raw
        _dimension_integer(n) && 1<=n<=typemax(Int) ||
            throw(ArgumentError("Top-N thresholds must be positive bounded integers"))
        push!(ns,Int(n))
    end
    length(Set(ns))==length(ns) || throw(ArgumentError("Duplicate top-N threshold"))
    return sort!(ns)
end

function _portfolio_measure(aggregation, i, top_ns)
    m = aggregation.measures[i]
    # Do not manufacture a member of this portfolio solely because another
    # measure has facts in its coordinate. Explicitly observed net zero
    # groups remain visible, including groups with offsetting corrections.
    rows = [(; g.key,cell=g.measures[i]) for g in aggregation.groups
            if g.measures[i].fact_count>0]
    _concentration_sort!(rows,g->g.cell.observed_amount,
        g->Tuple(k.member_id for k in g.key))
    amounts = [g.cell.observed_amount for g in rows]
    profile = _concentration_profile(amounts,m.selected.coverage,
        m.selected.observed_amount,top_ns)
    entries = [(; g.key,g.cell,observed_rank=j,share=profile.shares[j],
        cumulative_share=profile.cumulative_shares[j]) for (j,g) in enumerate(rows)]
    return (; m.measure_id,m.unit_id,m.scale,m.declared_coverage,
        denominator_scope=:selected,denominator=m.selected,
        observed_group_count=length(rows),positive_group_count=count(x->x>0,amounts),
        zero_group_count=count(iszero,amounts),negative_group_count=count(x->x<0,amounts),
        profile.share_reason,entries,profile.top_shares,profile.hhi,profile.effective_group_count)
end

"""
    portfolio_concentration(facts, dimensions, measures; group_by, filters=[],
                            top_ns=[1,3,5,10])

Analyze each additive measure independently at an explicit nonempty hierarchy
grain. The existing multidimensional aggregator validates and reconciles the
full source before selection. Observed groups are ranked by decreasing signed
net amount, then lexicographic member tuple in the requested grouping order.

The denominator is the selected measure total, never an unfiltered or
cross-measure total. Shares, descending cumulative shares, requested top-N
shares, HHI (sum of squared shares, 0..1) and effective group count (1/HHI)
are exact rationals only for complete selected coverage, a positive total and
nonnegative net amounts in every observed selected group. Signed source
corrections may net within a group. No absolute-value substitution, omitted
negative groups, partial normalization or implicit attribution.

Explicit net-zero groups remain observed; groups present solely for another
measure do not add portfolio entries. Sparse groups and all source controls
remain in the returned aggregation. Missing metrics are missing, not zero.
No market definition, legal threshold, causal inference or prediction.
"""
function portfolio_concentration(facts::AbstractVector{DimensionFact},
                                 dimensions::AbstractVector{DimensionHierarchy},
                                 measures::AbstractVector{DimensionMeasure};
                                 group_by::AbstractVector,
                                 filters::AbstractVector{DimensionFilter}=DimensionFilter[],
                                 top_ns::AbstractVector=[1,3,5,10])
    isempty(group_by) && throw(ArgumentError("Concentration requires an explicit grouping grain"))
    ns = _portfolio_top_ns(top_ns)
    aggregation = multidimensional_aggregate(facts,dimensions,measures;group_by,filters)
    portfolios = [_portfolio_measure(aggregation,i,ns) for i in eachindex(aggregation.measures)]
    return (; top_ns=ns,aggregation,portfolios)
end
