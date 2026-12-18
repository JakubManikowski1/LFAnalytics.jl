export result_variance, category_variance

"""
    result_variance(current::MonthlyTotals, previous::MonthlyTotals)

Exact additive bridge for the simplified recorded balance, not statutory profit.
Revenue effect = current revenue - previous revenue. Cost effect = previous
costs - current costs. Positive effects improve the balance. Differences use
BigInt (a difference of two Int64 amounts need not fit in Int64).

Only consecutive closed months of the same basis/currency/scale are comparable.
Each effect requires complete coverage of that metric in both periods. A
partial bridge never implies a total change or residual. Revenue-only data can
still support a revenue effect. This is an arithmetic attribution, not proof
of causality. Caller guarantees common entity and source methodology.
"""
function result_variance(current::MonthlyTotals, previous::MonthlyTotals)
    changes = compare_months(current, previous)
    bridge = _financial_bridge(changes.revenue.delta_minor, changes.costs.delta_minor,
                               changes.result.delta_minor)
    status = changes.status == :not_closed ? :not_closed :
        ismissing(bridge.residual_minor) ? :incomplete_inputs : :complete
    return (; status, current_period=current.period, previous_period=previous.period,
            currency=current.currency, scale=current.scale, basis=current.basis, bridge...)
end

# Shared additive reconciliation for temporal and multidimensional comparisons.
function _financial_bridge(revenue_delta, cost_delta, result_delta)
    revenue_effect_minor = revenue_delta
    cost_effect_minor = ismissing(cost_delta) ? missing : -cost_delta
    result_delta_minor = result_delta
    residual_minor = if any(ismissing, (revenue_effect_minor, cost_effect_minor, result_delta_minor))
        missing
    else
        result_delta_minor - (revenue_effect_minor + cost_effect_minor)
    end
    ismissing(residual_minor) || iszero(residual_minor) || error("Financial variance invariant violated")
    return (; revenue_effect_minor, cost_effect_minor, result_delta_minor, residual_minor)
end

"""
    category_variance(current_rows, previous_rows; side, current_coverage,
                      previous_coverage, current_expected_minor=missing,
                      previous_expected_minor=missing)

Compare net amounts by stable category ID. `side` is :revenue or :costs.
Both breakdowns must be complete and reconcile independently to their totals.
Absent categories are treated as zero ONLY in complete reconciled breakdowns.
Signed category amounts are supported; no shares or relative rates are derived.
Effects use BigInt and are sorted by descending absolute effect, then category
ID ascending. Positive effects improve the simplified balance. Caller must
ensure common entity, currency, scale, period methodology and grouping version;
this generic function cannot verify those semantics. Partial or unknown data
produces no category effects, even if some individual rows are available.
"""
function category_variance(current_rows::AbstractVector{CategoryAmount},
                           previous_rows::AbstractVector{CategoryAmount};
                           side::Symbol,
                           current_coverage::Symbol, previous_coverage::Symbol,
                           current_expected_minor::Union{Int64,Missing}=missing,
                           previous_expected_minor::Union{Int64,Missing}=missing)
    side in (:revenue, :costs) || throw(ArgumentError("Invalid variance side"))
    current = category_breakdown(current_rows; coverage=current_coverage,
                                 expected_minor=current_expected_minor)
    previous = category_breakdown(previous_rows; coverage=previous_coverage,
                                  expected_minor=previous_expected_minor)
    if current.reconciliation != :matched || previous.reconciliation != :matched
        return (; status=:incomplete_coverage, side, entries=NamedTuple[],
                total_change_minor=missing, total_effect_minor=missing,
                residual_minor=missing)
    end
    a = Dict(e.category => e.amount_minor for e in current.entries)
    b = Dict(e.category => e.amount_minor for e in previous.entries)
    entries = NamedTuple[]
    for category in union(keys(a), keys(b))
        current_minor = get(a, category, Int64(0))
        previous_minor = get(b, category, Int64(0))
        change_minor = BigInt(current_minor) - BigInt(previous_minor)
        effect_minor = side == :revenue ? change_minor : -change_minor
        push!(entries, (; category, previous_minor, current_minor, change_minor, effect_minor))
    end
    sort!(entries; lt=(a,b) -> abs(a.effect_minor) == abs(b.effect_minor) ?
          isless(a.category, b.category) : abs(a.effect_minor) > abs(b.effect_minor))
    total_change_minor = BigInt(current.observed_total_minor) - BigInt(previous.observed_total_minor)
    total_effect_minor = side == :revenue ? total_change_minor : -total_change_minor
    residual_minor = total_effect_minor - sum((e.effect_minor for e in entries); init=BigInt(0))
    iszero(residual_minor) || error("Category variance invariant violated")
    return (; status=:complete, side, entries, total_change_minor, total_effect_minor,
            residual_minor)
end
