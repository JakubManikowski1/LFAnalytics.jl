export DimensionHierarchy, DimensionMeasure, DimensionFact, DimensionFilter,
       multidimensional_aggregate

function _dimension_id(x, description)
    x isa AbstractString && !isempty(strip(x)) && strip(x)==x ||
        throw(ArgumentError("$description must be a nonempty trimmed string"))
    return String(x)
end

_dimension_integer(x) = x isa Integer && !(x isa Bool)

"""
    DimensionHierarchy(dimension_id, levels, paths)

A strict single-parent hierarchy. Levels are ordered leaf to coarsest.
Each path specifies one leaf ID and all of its ancestors, in level order.
Every leaf occurs exactly once; a member at any non-final level has exactly
one parent at the next level. Member IDs are scoped by dimension and level.
A flat dimension has one level. Empty domains are allowed for empty data.
No implicit unallocated member, inferred parent or many-to-many mapping.
"""
struct DimensionHierarchy
    dimension_id::String
    levels::Tuple{Vararg{String}}
    paths::Tuple

    function DimensionHierarchy(dimension_id, levels::AbstractVector, paths::AbstractVector)
        id = _dimension_id(dimension_id,"Dimension ID")
        names = Tuple(_dimension_id(v,"Level ID") for v in levels)
        !isempty(names) && length(Set(names))==length(names) ||
            throw(ArgumentError("A dimension requires distinct levels"))
        seen = Set{String}()
        parents = [Dict{String,String}() for _ in 1:(length(names)-1)]
        rows = Tuple[]
        for raw in paths
            (raw isa AbstractVector || raw isa Tuple) && length(raw)==length(names) ||
                throw(ArgumentError("Hierarchy path must specify every level"))
            path = Tuple(_dimension_id(v,"Member ID") for v in raw)
            first(path) in seen && throw(ArgumentError("Duplicate hierarchy leaf"))
            push!(seen,first(path))
            for i in eachindex(parents)
                child,parent = path[i],path[i+1]
                get(parents[i],child,parent)==parent ||
                    throw(ArgumentError("Member has inconsistent parents"))
                parents[i][child] = parent
            end
            push!(rows,path)
        end
        sort!(rows;by=first)
        return new(id,names,Tuple(rows))
    end
end

"""
    DimensionMeasure(measure_id; unit_id, scale, coverage, expected_amount=missing)

Independent source control for one additive measure, in integer scaled units.
Scale (0..9) identifies the number of decimal places. Different measures
are not added together. Complete coverage requires an independent expected
total; partial may supply one but does not assert reconciliation. Unknown
coverage has no observed rows. Signed amounts and wide integers are allowed.
"""
struct DimensionMeasure
    measure_id::String
    unit_id::String
    scale::Int
    coverage::Symbol
    expected_amount::Union{BigInt,Missing}

    function DimensionMeasure(measure_id;unit_id,scale,coverage,expected_amount=missing)
        id = _dimension_id(measure_id,"Measure ID")
        unit = _dimension_id(unit_id,"Unit ID")
        _dimension_integer(scale) && 0 <= scale <= 9 ||
            throw(ArgumentError("Scale must be an integer from 0 to 9"))
        coverage isa Symbol && coverage in (:unknown,:partial,:complete) ||
            throw(ArgumentError("Invalid measure coverage"))
        ismissing(expected_amount) || _dimension_integer(expected_amount) ||
            throw(ArgumentError("Expected amount must be an explicit integer or missing"))
        coverage==:complete && ismissing(expected_amount) &&
            throw(ArgumentError("Complete measure requires an expected amount"))
        value = ismissing(expected_amount) ? missing : BigInt(expected_amount)
        return new(id,unit,Int(scale),coverage,value)
    end
end

"""
    DimensionFact(fact_id, measure_id, members, amount)

One additive fact with one leaf member ID per declared dimension.
Members is a dictionary from dimension IDs to leaf member IDs. An explicitly
defined leaf such as "unallocated" can retain unassigned amounts without
inventing an attribution. Missing or fractional amounts are rejected.
Fact IDs must be unique within each measure; distinct measures may use
the same fact ID. Callers establish allocation, source identity and scope.
"""
struct DimensionFact
    fact_id::String
    measure_id::String
    members::Tuple
    amount::BigInt

    function DimensionFact(fact_id,measure_id,members::AbstractDict,amount)
        id = _dimension_id(fact_id,"Fact ID")
        metric = _dimension_id(measure_id,"Measure ID")
        _dimension_integer(amount) || throw(ArgumentError("Fact amount must be an integer"))
        entries = Pair{String,String}[
            _dimension_id(k,"Dimension ID")=>_dimension_id(v,"Leaf member ID") for (k,v) in members]
        length(Set(first.(entries)))==length(entries) || throw(ArgumentError("Duplicate fact dimension"))
        return new(id,metric,Tuple(sort!(entries;by=first)),BigInt(amount))
    end
end

"""
    DimensionFilter(dimension_id, level_id, members)

Select members at a declared hierarchy level. OR within one filter;
AND across distinct filters. An empty member list deliberately selects
nothing. Each filter's member IDs are unique and must exist in the domain.
"""
struct DimensionFilter
    dimension_id::String
    level_id::String
    members::Tuple{Vararg{String}}

    function DimensionFilter(dimension_id,level_id,members::AbstractVector)
        dim = _dimension_id(dimension_id,"Dimension ID")
        level = _dimension_id(level_id,"Level ID")
        values = String[_dimension_id(v,"Filter member ID") for v in members]
        length(Set(values))==length(values) || throw(ArgumentError("Duplicate filter member"))
        return new(dim,level,Tuple(sort!(values)))
    end
end

function _dimension_domains(dimensions)
    domains = Dict{String,NamedTuple}()
    for d in dimensions
        haskey(domains,d.dimension_id) && throw(ArgumentError("Duplicate dimension"))
        lookup = Dict{String,Tuple}(first(p)=>p for p in d.paths)
        domains[d.dimension_id] = (; hierarchy=d,lookup,
            members=[Set{String}(p[i] for p in d.paths) for i in eachindex(d.levels)])
    end
    return domains
end

function _dimension_level(domains,dim,level)
    dim = _dimension_id(dim,"Dimension ID")
    level = _dimension_id(level,"Level ID")
    haskey(domains,dim) || throw(ArgumentError("Unknown dimension"))
    i = findfirst(==(level),domains[dim].hierarchy.levels)
    i===nothing && throw(ArgumentError("Unknown dimension level"))
    return (; dimension_id=dim,level_id=level,index=i)
end

function _dimension_grouping(domains,group_by)
    groups = NamedTuple[]
    seen = Set{String}()
    for item in group_by
        item isa Pair || throw(ArgumentError("group_by entries must be dimension=>level pairs"))
        spec = _dimension_level(domains,item.first,item.second)
        spec.dimension_id in seen && throw(ArgumentError("Group by at most one level per dimension"))
        push!(seen,spec.dimension_id)
        push!(groups,spec)
    end
    return groups
end

function _dimension_filters(domains,filters)
    specs = NamedTuple[]
    seen = Set{Tuple{String,String}}()
    for f in filters
        spec = _dimension_level(domains,f.dimension_id,f.level_id)
        key = (spec.dimension_id,spec.level_id)
        key in seen && throw(ArgumentError("Duplicate filter level"))
        push!(seen,key)
        allowed = Set{String}(f.members)
        issubset(allowed,domains[spec.dimension_id].members[spec.index]) ||
            throw(ArgumentError("Unknown filter member"))
        push!(specs,(; spec...,allowed))
    end
    return sort!(specs;by=s->(s.dimension_id,s.level_id))
end

function _dimension_paths(f,domains)
    length(f.members)==length(domains) ||
        throw(ArgumentError("Every fact must specify every dimension"))
    paths = Dict{String,Tuple}()
    for (dim,leaf) in f.members
        haskey(domains,dim) || throw(ArgumentError("Unknown fact dimension"))
        lookup = domains[dim].lookup
        haskey(lookup,leaf) || throw(ArgumentError("Unknown fact leaf"))
        paths[dim] = lookup[leaf]
    end
    return paths
end

# Cell coverage is not the same as source coverage. A complete source
# covers even absent facts within the declared selection. A noncomplete
# source cannot turn an absent fact into a measured zero.
function _dimension_cell(m,raw)
    total,count = raw
    complete = m.coverage==:complete
    observed = complete || count>0 ? total : missing
    coverage = complete ? :complete : count>0 ? :partial : :unknown
    reason = complete ? :ok : count>0 ? :partial_source_coverage :
        m.coverage==:unknown ? :unknown_source_coverage : :no_observed_rows
    return (; coverage,observed_amount=observed,amount=complete ? total : missing,
        fact_count=count,reason)
end

function _dimension_add!(dict,id,amount)
    total,count = get(dict,id,(big(0),0))
    dict[id] = (total+amount,count+1)
end

function _dimension_source(m,raw)
    total,count = raw
    if m.coverage==:unknown
        count==0 || throw(ArgumentError("Unknown measure coverage cannot contain facts"))
    elseif m.coverage==:partial
        count>0 || throw(ArgumentError("Partial measure coverage requires observed facts"))
    else
        total==m.expected_amount ||
            throw(ArgumentError("Complete measure $(m.measure_id) does not reconcile with expected amount"))
    end
    return m.coverage==:complete ? :matched : :not_checked
end

function _dimension_measure_index(measures)
    isempty(measures) && throw(ArgumentError("At least one measure required"))
    metric = Dict{String,DimensionMeasure}()
    for m in measures
        haskey(metric,m.measure_id) && throw(ArgumentError("Duplicate measure"))
        metric[m.measure_id] = m
    end
    return metric
end

"""
    multidimensional_aggregate(facts, dimensions, measures; group_by, filters=[])

Aggregate additive measures across explicit hierarchy levels and filters.
The full input is validated and complete measures reconciled to their
independent controls BEFORE a selected result is accepted, even when
facts are filtered out. Each fact belongs to one group in the selected
grain; no Cartesian completion or arbitrary allocation is performed.
Empty group_by produces one grand-total group even for empty data.
All amounts use BigInt. Complete measures can supply known zero in a
group present in another measure. Partial/unknown measures cannot.
Output is deterministic; group_by determines the order of the key fields,
while member keys and measure IDs are sorted. No conversion or mixed-unit
addition across measures. Inputs are not mutated.
"""
function multidimensional_aggregate(facts::AbstractVector{DimensionFact},
                                    dimensions::AbstractVector{DimensionHierarchy},
                                    measures::AbstractVector{DimensionMeasure};
                                    group_by::AbstractVector,
                                    filters::AbstractVector{DimensionFilter}=DimensionFilter[])
    metric = _dimension_measure_index(measures)
    ordered = sort(collect(measures);by=m->m.measure_id)
    domains = _dimension_domains(dimensions)
    groupspec = _dimension_grouping(domains,group_by)
    filterspec = _dimension_filters(domains,filters)
    seen = Set{Tuple{String,String}}()
    source = Dict{String,Tuple{BigInt,Int}}()
    selected = Dict{String,Tuple{BigInt,Int}}()
    buckets = Dict{Tuple,Dict{String,Tuple{BigInt,Int}}}()
    for f in facts
        haskey(metric,f.measure_id) || throw(ArgumentError("Unknown fact measure"))
        identity = (f.measure_id,f.fact_id)
        identity in seen && throw(ArgumentError("Duplicate fact within measure"))
        push!(seen,identity)
        paths = _dimension_paths(f,domains)
        _dimension_add!(source,f.measure_id,f.amount)
        all(s->paths[s.dimension_id][s.index] in s.allowed,filterspec) || continue
        _dimension_add!(selected,f.measure_id,f.amount)
        key = Tuple(paths[s.dimension_id][s.index] for s in groupspec)
        bucket = get!(buckets,key) do
            Dict{String,Tuple{BigInt,Int}}()
        end
        _dimension_add!(bucket,f.measure_id,f.amount)
    end
    empty_cell = (big(0),0)
    checks = Dict(m.measure_id=>_dimension_source(m,get(source,m.measure_id,empty_cell))
                  for m in ordered)
    if isempty(groupspec) && isempty(buckets)
        buckets[()] = Dict{String,Tuple{BigInt,Int}}()
    end
    group_rows = NamedTuple[]
    for key in sort!(collect(keys(buckets)))
        bucket = buckets[key]
        cells = [(; m.measure_id,_dimension_cell(m,get(bucket,m.measure_id,empty_cell))...)
                 for m in ordered]
        coordinates = [(; s.dimension_id,s.level_id,member_id=key[i]) for (i,s) in enumerate(groupspec)]
        push!(group_rows,(; key=coordinates,measures=cells))
    end
    totals = NamedTuple[]
    for (i,m) in enumerate(ordered)
        source_cell = _dimension_cell(m,get(source,m.measure_id,empty_cell))
        selected_cell = _dimension_cell(m,get(selected,m.measure_id,empty_cell))
        count = sum((g.measures[i].fact_count for g in group_rows);init=0)
        observed = sum((g.measures[i].observed_amount for g in group_rows
                        if !ismissing(g.measures[i].observed_amount));init=big(0))
        count==selected_cell.fact_count || error("Group fact-count reconciliation failed")
        if !ismissing(selected_cell.observed_amount)
            observed==selected_cell.observed_amount || error("Group amount reconciliation failed")
        end
        push!(totals,(; m.measure_id,m.unit_id,m.scale,declared_coverage=m.coverage,
            m.expected_amount,source=source_cell,reconciliation=checks[m.measure_id],
            selected=selected_cell,grouping_reconciliation=ismissing(selected_cell.observed_amount) ?
                :not_available : :matched))
    end
    return (; group_by=[(; s.dimension_id,s.level_id) for s in groupspec],
        filters=[(; s.dimension_id,s.level_id,members=sort!(collect(s.allowed))) for s in filterspec],
        measures=totals,groups=group_rows)
end
