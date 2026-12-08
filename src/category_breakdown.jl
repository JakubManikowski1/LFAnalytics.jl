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
    sort!(groups; lt=(a,b) -> a.amount_minor == b.amount_minor ?
          isless(a.category, b.category) : a.amount_minor > b.amount_minor)
    total = BigInt(0)
    for group in groups
        total += BigInt(group.amount_minor)
    end
    observed_total_minor = coverage == :unknown ? missing : _structure_int64(total)
    if coverage == :complete && observed_total_minor != expected_minor
        throw(ArgumentError("Complete category amounts do not reconcile with expected total"))
    end
    reason = if coverage != :complete
        coverage == :unknown ? :unknown_coverage : :partial_coverage
    elseif total <= 0
        :nonpositive_total
    elseif any(g -> g.amount_minor < 0, groups)
        :negative_category
    else
        :ok
    end
    entries = [(category=g.category, amount_minor=g.amount_minor,
                share=reason == :ok ? BigInt(g.amount_minor) // total : missing)
               for g in groups]
    concentration = if reason == :ok
        top3 = BigInt(0)
        hhi = BigInt(0) // BigInt(1)
        for (i,e) in enumerate(entries)
            if i <= 3
                top3 += BigInt(e.amount_minor)
            end
            hhi += e.share * e.share
        end
        (; top1_share=first(entries).share, top3_share=top3 // total, hhi)
    else
        (; top1_share=missing, top3_share=missing, hhi=missing)
    end
    reconciliation = coverage == :complete ? :matched : :not_checked
    return (; coverage, expected_minor, observed_total_minor, reconciliation,
            share_reason=reason, entries, concentration)
end
