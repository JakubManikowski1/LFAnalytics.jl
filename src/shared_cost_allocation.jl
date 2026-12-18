export SharedCostPool, allocate_shared_costs, allocated_segment_profitability

"""
    SharedCostPool(pool_id, amount_minor, key_id)

One explicitly shared signed monetary amount. A positive amount is a cost;
a negative amount is a reversal. key_id identifies an independently
controlled allocation driver; nothing explicitly means no key was supplied.
"""
struct SharedCostPool
    pool_id::String
    amount_minor::BigInt
    key_id::Union{String,Nothing}

    function SharedCostPool(pool_id,amount_minor,key_id)
        id = _dimension_id(pool_id,"Pool ID")
        _dimension_integer(amount_minor) || throw(ArgumentError("Pool amount must be an integer"))
        key = key_id===nothing ? nothing : _dimension_id(key_id,"Allocation key ID")
        return new(id,BigInt(amount_minor),key)
    end
end

function _allocation_keys(pools,dimensions,key_facts,key_measures,unallocated)
    required = Set(p.key_id for p in pools if p.key_id!==nothing)
    supplied = Set(m.measure_id for m in key_measures)
    required==supplied || throw(ArgumentError("Supply exactly the referenced allocation keys"))
    for m in key_measures
        ismissing(m.expected_amount) || m.expected_amount>=0 ||
            throw(ArgumentError("Expected key weight must be nonnegative"))
    end
    for f in key_facts
        f.amount>=0 || throw(ArgumentError("Allocation weights must be nonnegative"))
        f.members==unallocated && f.amount>0 &&
            throw(ArgumentError("Reserved unallocated coordinate cannot receive allocation weight"))
    end
    if isempty(key_measures)
        isempty(key_facts) || throw(ArgumentError("Key facts require key controls"))
        return nothing,Dict{String,Vector{NamedTuple}}()
    end
    grain = [d.dimension_id=>first(d.levels) for d in sort(collect(dimensions);by=d->d.dimension_id)]
    aggregation = multidimensional_aggregate(key_facts,dimensions,key_measures;group_by=grain)
    recipients = Dict(m.measure_id=>NamedTuple[] for m in aggregation.measures)
    for g in aggregation.groups
        members = Tuple(k.dimension_id=>k.member_id for k in g.key)
        for cell in g.measures
            if !ismissing(cell.amount) && cell.amount>0
                push!(recipients[cell.measure_id],(; members,weight=cell.amount))
            end
        end
    end
    return aggregation,recipients
end

# Recipients are in canonical leaf order, independently of fact input order.
# Sign is applied only after apportioning the absolute amount.
function _allocation_lines(amount,recipients)
    total = sum((r.weight for r in recipients);init=big(0))
    shares = [divrem(abs(amount)*r.weight,total) for r in recipients]
    values = first.(shares)
    remaining = abs(amount)-sum(values;init=big(0))
    0<=remaining<length(values) || error("Allocation rounding invariant failed")
    order = sortperm(eachindex(shares);by=i->(-last(shares[i]),i))
    for i in order[1:Int(remaining)]
        values[i] += 1
    end
    return [(; r.members,r.weight,amount_minor=sign(amount)*v)
            for (r,v) in zip(recipients,values)]
end

function _allocation_pool(pool,controls,recipients,unallocated)
    key = pool.key_id
    status = if key===nothing
        :no_key
    elseif controls[key].coverage!=:complete
        :incomplete_key
    elseif isempty(recipients[key])
        :zero_weight
    else
        :allocated
    end
    lines = if status==:allocated
        _allocation_lines(pool.amount_minor,recipients[key])
    else
        [(; members=unallocated,weight=missing,amount_minor=pool.amount_minor)]
    end
    sum((l.amount_minor for l in lines);init=big(0))==pool.amount_minor ||
        error("Shared cost pool reconciliation failed")
    return (; pool.pool_id,pool.key_id,pool.amount_minor,status,lines)
end

function _allocation_component(id,shared,raw)
    total,count = raw
    coverage = shared.coverage==:complete ? :complete : count>0 ? :partial : :unknown
    return DimensionMeasure(id;unit_id=shared.unit_id,scale=shared.scale,coverage,
        expected_amount=coverage==:complete ? total : missing)
end

"""
    allocate_shared_costs(pools, dimensions, shared_measure, key_facts, key_measures;
                          unallocated_members, allocated_measure_id, unallocated_measure_id)

Allocate the full observed amount of each pool against a complete, positive
driver, using exact signed largest-remainder rounding. Weights are additive
integers at explicit leaf coordinates. Incomplete, absent or zero drivers
retain the entire pool at the explicitly supplied unallocated coordinate.
The independent shared control and all driver controls are checked before
allocation; no report filters enter this calculation. Derived component
controls are not independent source evidence. Returns component facts,
controls and an audit of every pool, with source coverage preserved.
"""
function allocate_shared_costs(pools::AbstractVector{SharedCostPool},
                               dimensions::AbstractVector{DimensionHierarchy},
                               shared_measure::DimensionMeasure,
                               key_facts::AbstractVector{DimensionFact},
                               key_measures::AbstractVector{DimensionMeasure};
                               unallocated_members::AbstractDict,
                               allocated_measure_id,unallocated_measure_id)
    domains = _dimension_domains(dimensions)
    isempty(domains) && throw(ArgumentError("Allocation requires at least one dimension"))
    aid = _dimension_id(allocated_measure_id,"Allocated measure ID")
    uid = _dimension_id(unallocated_measure_id,"Unallocated measure ID")
    length(Set((shared_measure.measure_id,aid,uid)))==3 ||
        throw(ArgumentError("Shared and derived measure IDs must be distinct"))
    marker = DimensionFact("unallocated",uid,unallocated_members,0)
    _dimension_paths(marker,domains)
    ordered = sort(collect(pools);by=p->p.pool_id)
    length(Set(p.pool_id for p in ordered))==length(ordered) ||
        throw(ArgumentError("Duplicate shared cost pool"))
    raw = (sum((p.amount_minor for p in ordered);init=big(0)),length(ordered))
    reconciliation = _dimension_source(shared_measure,raw)
    keys,recipients = _allocation_keys(ordered,dimensions,key_facts,key_measures,marker.members)
    controls = Dict(m.measure_id=>m for m in key_measures)
    rows = NamedTuple[]
    facts = DimensionFact[]
    components = Dict{String,Tuple{BigInt,Int}}()
    unresolved_abs = big(0)
    for (i,pool) in enumerate(ordered)
        row = _allocation_pool(pool,controls,recipients,marker.members)
        push!(rows,row)
        id = row.status==:allocated ? aid : uid
        if id==uid
            unresolved_abs += abs(pool.amount_minor)
        end
        for (j,line) in enumerate(row.lines)
            push!(facts,DimensionFact("pool:$i:$j",id,Dict(line.members),line.amount_minor))
            _dimension_add!(components,id,line.amount_minor)
        end
    end
    ar = get(components,aid,(big(0),0))
    ur = get(components,uid,(big(0),0))
    allocated = _allocation_component(aid,shared_measure,ar)
    unallocated = _allocation_component(uid,shared_measure,ur)
    _segment_measure_currency(shared_measure,allocated)
    ar[1]+ur[1]==raw[1] || error("Shared amount reconciliation failed")
    source = _dimension_cell(shared_measure,raw)
    residual = ismissing(source.observed_amount) ? missing : raw[1]-ar[1]-ur[1]
    absolute = ismissing(source.observed_amount) ? missing : unresolved_abs
    status = shared_measure.coverage!=:complete ? :incomplete_source :
        unresolved_abs>0 ? :unallocated_costs : :fully_allocated
    audit = (; shared_measure_id=shared_measure.measure_id,source,reconciliation,
        allocated_measure_id=aid,unallocated_measure_id=uid,
        allocated=_dimension_cell(allocated,ar),unallocated=_dimension_cell(unallocated,ur),
        observed_unallocated_abs_minor=absolute,
        unallocated_abs_minor=shared_measure.coverage==:complete ? unresolved_abs : missing,
        observed_residual_minor=residual,
        residual_minor=shared_measure.coverage==:complete ? residual : missing,
        status,unallocated_members=marker.members,keys,pools=rows)
    return (; facts,measures=[allocated,unallocated],audit)
end

function _allocated_profitability(cells,indices)
    r,d,a,u,t = (cells[i] for i in indices)
    before = _segment_profitability(r,d)
    after = _segment_profitability(r,t)
    residual = if any(c->ismissing(c.amount),(d,a,u,t))
        missing
    else
        t.amount-d.amount-a.amount-u.amount
    end
    ismissing(residual) || residual==0 || error("Attributed cost reconciliation failed")
    # Only reconcile the amounts actually observed, not an estimate of
    # missing components. A missing total observation remains unavailable.
    observed_residual = if ismissing(t.observed_amount)
        missing
    else
        t.observed_amount-sum((c.observed_amount for c in (d,a,u)
            if !ismissing(c.observed_amount));init=big(0))
    end
    ismissing(observed_residual) || observed_residual==0 ||
        error("Observed attributed cost reconciliation failed")
    return (; direct_costs=d,allocated_costs=a,unallocated_costs=u,total_costs=t,
        profitability_before_shared=before,attributed_profitability=after,
        cost_residual_minor=residual,observed_cost_residual_minor=observed_residual)
end

"""
    allocated_segment_profitability(facts, dimensions, revenue_measure,
        direct_cost_measure, shared_measure, total_cost_measure, pools, key_facts,
        key_measures; group_by, filters=[], unallocated_members,
        allocated_measure_id, unallocated_measure_id)

Compose allocation with the existing additive aggregation and profitability
methods. Input monetary facts are revenue and direct cost only. A complete
total-cost control must be independently supplied and requires complete
direct and shared controls. Allocation is computed over the full scope
before any selection or roll-up; unresolved amounts remain in the explicit
unallocated coordinate. Attributed profitability reflects the specified
allocation policy, not causal or fully attributed economic profitability.
"""
function allocated_segment_profitability(facts::AbstractVector{DimensionFact},
                                         dimensions::AbstractVector{DimensionHierarchy},
                                         revenue_measure::DimensionMeasure,
                                         direct_cost_measure::DimensionMeasure,
                                         shared_measure::DimensionMeasure,
                                         total_cost_measure::DimensionMeasure,
                                         pools::AbstractVector{SharedCostPool},
                                         key_facts::AbstractVector{DimensionFact},
                                         key_measures::AbstractVector{DimensionMeasure};
                                         group_by::AbstractVector,
                                         filters::AbstractVector{DimensionFilter}=DimensionFilter[],
                                         unallocated_members::AbstractDict,
                                         allocated_measure_id,unallocated_measure_id)
    input_measures = [revenue_measure,direct_cost_measure,shared_measure,total_cost_measure]
    ids = [m.measure_id for m in input_measures]
    append!(ids,[_dimension_id(allocated_measure_id,"Allocated measure ID"),
                 _dimension_id(unallocated_measure_id,"Unallocated measure ID")])
    length(Set(ids))==length(ids) || throw(ArgumentError("Monetary measure IDs must be distinct"))
    for m in input_measures[2:end]
        _segment_measure_currency(revenue_measure,m)
    end
    total_cost_measure.coverage==:complete &&
        (direct_cost_measure.coverage!=:complete || shared_measure.coverage!=:complete) &&
        throw(ArgumentError("Complete total costs require complete direct and shared costs"))
    all(f->f.measure_id in (ids[1],ids[2]),facts) ||
        throw(ArgumentError("Monetary facts must contain only revenue and direct costs"))
    allocation = allocate_shared_costs(pools,dimensions,shared_measure,key_facts,key_measures;
        unallocated_members,allocated_measure_id,unallocated_measure_id)
    combined = vcat(facts,allocation.facts)
    # Separate measure identity: generated total facts are projections of the
    # direct and allocated components, not additional independent source facts.
    totals = DimensionFact[]
    for f in combined
        f.measure_id==ids[1] && continue
        push!(totals,DimensionFact("total:$(length(totals)+1)",ids[4],Dict(f.members),f.amount))
    end
    aggregation = multidimensional_aggregate(vcat(combined,totals),dimensions,
        [revenue_measure,direct_cost_measure,allocation.measures...,total_cost_measure];group_by,filters)
    metrics = [ids[1],ids[2],ids[5],ids[6],ids[4]]
    indices = [findfirst(m->m.measure_id==id,aggregation.measures) for id in metrics]
    source = _allocated_profitability([m.source for m in aggregation.measures],indices)
    selected = _allocated_profitability([m.selected for m in aggregation.measures],indices)
    groups = [(; g.key,_allocated_profitability(g.measures,indices)...) for g in aggregation.groups]
    _segment_reconcile(selected.profitability_before_shared,
        (g.profitability_before_shared for g in groups))
    _segment_reconcile(selected.attributed_profitability,(g.attributed_profitability for g in groups))
    return (; currency=revenue_measure.unit_id,scale=revenue_measure.scale,
        allocation=allocation.audit,aggregation,source,selected,groups)
end
