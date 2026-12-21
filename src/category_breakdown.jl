export CategoryAmount, category_breakdown

"""
    CategoryAmount(category, amount_minor)

A signed monetary amount in one category, in caller-defined common minor units.
Positive costs represent expenses, negative values corrections/reversals. This
is not an invoice, an accounting entry or a source identifier. The caller must
remove duplicate source records and establish currency, scale and coverage.
"""
struct CategoryAmount
    category::String
    amount_minor::Int64

    function CategoryAmount(category::AbstractString, amount_minor::Int64)
        !isempty(strip(category)) && strip(category) == category ||
            throw(ArgumentError("Category must be nonempty and trimmed"))
        new(String(category), amount_minor)
    end
end

function _structure_int64(value::BigInt)
    typemin(Int64) <= value <= typemax(Int64) ||
        throw(OverflowError("Category amount or total exceeds Int64"))
    return Int64(value)
end

# Both the flat Basic structure and multidimensional portfolios use the
# same signed-net ordering and concentration mathematics. Callers reconcile
# their own sources first; no re-aggregation or narrowing occurs here.
function _concentration_sort!(groups, amount, identity)
    return sort!(groups; lt=(a,b) -> amount(a)==amount(b) ?
        isless(identity(a),identity(b)) : amount(a)>amount(b))
end

function _concentration_profile(amounts, coverage, total, top_ns)
    reason = if coverage != :complete
        coverage == :unknown ? :unknown_coverage : :partial_coverage
    elseif total <= 0
        :nonpositive_total
    elseif any(v->v<0,amounts)
        :negative_category
    else
        :ok
    end
    if reason != :ok
        return (; share_reason=reason,shares=fill(missing,length(amounts)),
            cumulative_shares=fill(missing,length(amounts)),
            top_shares=[(; n,share=missing) for n in top_ns],hhi=missing,
            effective_group_count=missing)
    end
    denominator = BigInt(total)
    shares = [BigInt(v)//denominator for v in amounts]
    cumulative_shares = cumsum(shares)
    last(cumulative_shares)==1 || error("Concentration shares do not reconcile")
    hhi = sum((x*x for x in shares);init=big(0)//big(1))
    top_shares = [(; n,share=cumulative_shares[min(n,length(shares))]) for n in top_ns]
    return (; share_reason=reason,shares,cumulative_shares,top_shares,hhi,
        effective_group_count=inv(hhi))
end

"""
    category_breakdown(rows; coverage, expected_minor=missing)

Aggregate rows by category and sort by decreasing signed net amount, then by
category ID for ties. All arithmetic is exact. `:complete` requires a known
expected total and an exact reconciliation; a mismatch is an error. `:partial`
requires at least one observed row. `:unknown` requires no rows and has a
missing observed total (not zero).

Shares, top-1/top-3 shares and HHI (0..1) are available only for a complete,
reconciled, strictly positive total with nonnegative net category amounts.
HHI is sum of squared category shares, not a sector competition measure.
Partial or signed breakdowns still report observed amounts but no shares.
Source coverage, grouping semantics and de-duplication are caller obligations.
"""
function category_breakdown(rows::AbstractVector{CategoryAmount};
                            coverage::Symbol,
                            expected_minor::Union{Int64,Missing}=missing)
    coverage in (:unknown, :partial, :complete) ||
        throw(ArgumentError("Invalid category coverage"))
    if coverage == :unknown
        isempty(rows) || throw(ArgumentError("Unknown coverage cannot contain rows"))
    elseif coverage == :partial
        !isempty(rows) || throw(ArgumentError("Partial coverage requires observed rows"))
    else
        !ismissing(expected_minor) ||
            throw(ArgumentError("Complete breakdown requires an expected total"))
    end

    sums = Dict{String,BigInt}()
    for row in rows
        sums[row.category] = get(sums, row.category, BigInt(0)) + BigInt(row.amount_minor)
    end
    groups = [(category=k, amount_minor=_structure_int64(v)) for (k,v) in sums]
    _concentration_sort!(groups,g->g.amount_minor,g->g.category)
    total = BigInt(0)
    for group in groups
        total += BigInt(group.amount_minor)
    end
    observed_total_minor = coverage == :unknown ? missing : _structure_int64(total)
    if coverage == :complete && observed_total_minor != expected_minor
        throw(ArgumentError("Complete category amounts do not reconcile with expected total"))
    end
    profile = _concentration_profile([g.amount_minor for g in groups],coverage,total,(1,3))
    entries = [(category=g.category, amount_minor=g.amount_minor, share=share)
               for (g,share) in zip(groups,profile.shares)]
    concentration = (; top1_share=profile.top_shares[1].share,
        top3_share=profile.top_shares[2].share,hhi=profile.hhi)
    reconciliation = coverage == :complete ? :matched : :not_checked
    return (; coverage, expected_minor, observed_total_minor, reconciliation,
            share_reason=profile.share_reason, entries, concentration)
end
