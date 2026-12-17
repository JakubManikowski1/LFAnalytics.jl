export bounded_integer_maximize, evaluate_integer_allocation

# This deliberately solves a bounded packing problem, not a general MILP.
# Widen inputs before computing any products, sums or differences.
_allocation_integer(x) = x isa Integer && !(x isa Bool)

function _allocation_inputs(objective::AbstractVector, lower::AbstractVector,
                            upper::AbstractVector, usage::AbstractMatrix,
                            capacity::AbstractVector)
    n = length(objective)
    m = length(capacity)
    n > 0 || throw(ArgumentError("At least one decision variable required"))
    length(lower) == length(upper) == n ||
        throw(ArgumentError("Variable bounds must match objective dimensions"))
    size(usage) == (m, n) ||
        throw(ArgumentError("Resource matrix must have one row per capacity and one column per variable"))
    for values in (objective, lower, upper, usage, capacity)
        all(_allocation_integer, values) ||
            throw(ArgumentError("All coefficients and bounds must be explicit integers, not Bool"))
    end
    c = BigInt[v for v in objective]
    l = BigInt[v for v in lower]
    u = BigInt[v for v in upper]
    a = Matrix{BigInt}(usage)
    b = BigInt[v for v in capacity]
    all(x -> x >= 0, l) && all(l .<= u) ||
        throw(ArgumentError("Variable bounds must satisfy 0 <= lower <= upper"))
    all(x -> x >= 0, a) && all(x -> x >= 0, b) ||
        throw(ArgumentError("Resource usage and capacities must be nonnegative"))
    return (; objective=c, lower=l, upper=u, usage=a, capacity=b)
end

function _allocation_usage(p, x)
    return BigInt[sum((p.usage[i,j] * x[j] for j in eachindex(x)); init=big(0))
                  for i in eachindex(p.capacity)]
end

_allocation_objective(p, x) =
    sum((p.objective[j] * x[j] for j in eachindex(x)); init=big(0))

function _allocation_evaluate(p, x)
    used = _allocation_usage(p, x)
    slack = p.capacity .- used
    lower_slack = x .- p.lower
    upper_slack = p.upper .- x
    feasible = all(v -> v >= 0, slack) &&
               all(v -> v >= 0, lower_slack) && all(v -> v >= 0, upper_slack)
    return (; feasible, quantities=copy(x), objective_value=_allocation_objective(p,x),
            resource_usage=used, resource_slack=slack, lower_slack, upper_slack)
end

"""
    evaluate_integer_allocation(objective, lower, upper, usage, capacity, quantities)

Evaluate an explicit alternative for a bounded integer packing problem.
The matrix has resource rows and decision-variable columns. The objective
coefficients can be signed; bounds, usages, capacities and quantities are
nonnegative integers. Return exact objective, resource usages and signed
slacks (negative means a violated constraint), even for an infeasible
alternative. Reject missing, fractional or otherwise invalid inputs.
"""
function evaluate_integer_allocation(objective::AbstractVector, lower::AbstractVector,
                                     upper::AbstractVector, usage::AbstractMatrix,
                                     capacity::AbstractVector, quantities::AbstractVector)
    p = _allocation_inputs(objective,lower,upper,usage,capacity)
    length(quantities) == length(p.objective) ||
        throw(ArgumentError("Alternative must specify every variable"))
    all(x -> _allocation_integer(x) && x >= 0, quantities) ||
        throw(ArgumentError("Quantities must be explicit nonnegative integers"))
    return _allocation_evaluate(p,BigInt[v for v in quantities])
end

# One fractional-knapsack relaxation per resource, ordered by exact
# objective / resource consumption (zero consumption first). Positive
# objective variables only: decreasing a nonpositive variable to its
# lower bound cannot hurt a feasible solution.
function _allocation_orders(p)
    positive = findall(c -> c > 0, p.objective)
    greedy = sort(positive; by=j -> (-p.objective[j], j))
    resource = [
        sort(positive; by=j -> iszero(p.usage[i,j]) ?
            (0, big(0)//big(1), j) :
            (1, -p.objective[j]//p.usage[i,j], j))
        for i in eachindex(p.capacity)
    ]
    return greedy, resource
end

# Tightening never removes a feasible point in the reduced search space.
function _allocation_tighten!(p, lo, hi, slack)
    for j in eachindex(lo)
        for i in eachindex(slack)
            a = p.usage[i,j]
            iszero(a) && continue
            hi[j] = min(hi[j], lo[j] + fld(slack[i],a))
        end
    end
end

function _allocation_bound(p, lo, hi, slack, order)
    base = _allocation_objective(p,lo)
    bound = _allocation_objective(p,hi)
    for i in eachindex(slack)
        remain = slack[i]
        relaxed = base
        for j in order[i]
            extra = hi[j] - lo[j]
            iszero(extra) && continue
            a = p.usage[i,j]
            c = p.objective[j]
            if iszero(a)
                relaxed += c * extra
            else
                whole = min(extra,fld(remain,a))
                relaxed += c * whole
                remain -= a * whole
                if whole < extra
                    # Floor the fractional objective: every feasible
                    # integral allocation has an integer objective.
                    relaxed += fld(c * remain,a)
                    break
                end
            end
        end
        bound = min(bound,relaxed)
    end
    return bound
end

# Construct a feasible incumbent; never claim that the greedy allocation
# is optimal unless the exact bound proves it.
function _allocation_greedy(p, lo, hi, slack, order)
    x = copy(lo)
    remain = copy(slack)
    for j in order
        extra = hi[j] - lo[j]
        for i in eachindex(remain)
            a = p.usage[i,j]
            iszero(a) || (extra = min(extra,fld(remain[i],a)))
        end
        x[j] += extra
        for i in eachindex(remain)
            remain[i] -= p.usage[i,j] * extra
        end
    end
    return x
end

"""
    bounded_integer_maximize(objective, lower, upper, usage, capacity;
                             max_nodes=100_000)

Maximize c'x subject to lower <= x <= upper, A*x <= capacity and integer x.
All coefficients are explicit integers; usages, capacities and bounds are
nonnegative, objective coefficients may be signed. Zero resource rows are
allowed. This dependency-free exact branch-and-bound method uses independent
fractional-knapsack upper bounds and feasible greedy incumbents.

Return status :optimal, :infeasible or :node_limit. Every non-infeasible
result includes a feasible solution, its objective, a valid global upper
bound and absolute objective gap. Only :optimal certifies a global optimum.
The deterministic search returns one optimum, not all ties or a secondary
objective. max_nodes counts processed search boxes, not elapsed time.
All arithmetic for coefficients, allocation and bounds uses BigInt.
"""
function bounded_integer_maximize(objective::AbstractVector, lower::AbstractVector,
                                  upper::AbstractVector, usage::AbstractMatrix,
                                  capacity::AbstractVector; max_nodes::Integer=100_000)
    _allocation_integer(max_nodes) && 1 <= max_nodes <= typemax(Int) ||
        throw(ArgumentError("max_nodes must be a positive machine-sized integer"))
    p = _allocation_inputs(objective,lower,upper,usage,capacity)
    lo = copy(p.lower)
    hi = copy(p.upper)
    if any(v -> v < 0,p.capacity .- _allocation_usage(p,lo))
        # Nonnegative usage implies no feasible allocation above lower.
        return (; status=:infeasible, solution=missing, objective_value=missing,
                best_upper_bound=missing, absolute_gap=missing, nodes_processed=0,
                max_nodes=Int(max_nodes))
    end
    for j in eachindex(lo)
        p.objective[j] <= 0 && (hi[j] = lo[j])
    end
    greedy_order, resource_order = _allocation_orders(p)
    best = copy(lo)
    best_value = _allocation_objective(p,best)
    stack = Tuple{Vector{BigInt},Vector{BigInt},BigInt}[]
    push!(stack,(lo,hi,_allocation_objective(p,hi)))
    nodes = 0
    while !isempty(stack) && nodes < max_nodes
        lo,hi,inherited_bound = pop!(stack)
        nodes += 1
        inherited_bound <= best_value && continue
        slack = p.capacity .- _allocation_usage(p,lo)
        any(v -> v < 0,slack) && continue
        _allocation_tighten!(p,lo,hi,slack)
        bound = min(inherited_bound,_allocation_bound(p,lo,hi,slack,resource_order))
        bound <= best_value && continue
        candidate = _allocation_greedy(p,lo,hi,slack,greedy_order)
        value = _allocation_objective(p,candidate)
        if value > best_value
            best,best_value = candidate,value
        end
        bound <= best_value && continue

        # Bisect the widest interval. High child first (LIFO); ties are
        # resolved by variable index. Splits partition the remaining box.
        j = argmax(hi .- lo)
        hi[j] > lo[j] || error("Allocation bound invariant violated")
        mid = fld(lo[j] + hi[j],2)
        low_hi = copy(hi)
        low_hi[j] = mid
        high_lo = copy(lo)
        high_lo[j] = mid + 1
        push!(stack,(copy(lo),low_hi,bound))
        push!(stack,(high_lo,copy(hi),bound))
    end
    remaining_bound = best_value
    for (_,_,bound) in stack
        remaining_bound = max(remaining_bound,bound)
    end
    gap = remaining_bound - best_value
    return (; status=iszero(gap) ? :optimal : :node_limit,
            solution=_allocation_evaluate(p,best), objective_value=best_value,
            best_upper_bound=remaining_bound, absolute_gap=gap,
            nodes_processed=nodes,max_nodes=Int(max_nodes))
end
