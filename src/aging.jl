using Dates: value
export OpenItem, aging_summary

"""
    OpenItem(id, as_of, outstanding_minor; currency, scale, due_date=missing)

One normalized open receivable OR payable at the stated inclusive cutoff.
Outstanding is the positive REMAINING amount, after settlements/corrections
as of that date; zero or credit balances require separate treatment upstream.
Do not net receivables against payables. Unknown due date is `missing`, never
an assumed date. IDs identify unique normalized open items, not counterparties.
"""
struct OpenItem
    id::String
    as_of::Date
    outstanding_minor::Int64
    currency::String
    scale::Int
    due_date::Union{Date,Missing}

    function OpenItem(id::AbstractString, as_of::Date, outstanding_minor::Int64;
            currency::AbstractString, scale::Integer, due_date::Union{Date,Missing}=missing)
        id = _liquidity_id(id)
        c,s = _liquidity_units(currency, scale)
        outstanding_minor > 0 || throw(ArgumentError("Outstanding amount must be positive"))
        new(id, as_of, outstanding_minor, c, s, due_date)
    end
end

function _aging_bucket(as_of::Date, due_date::Union{Date,Missing})
    ismissing(due_date) && return :unknown_due
    due_date >= as_of && return :not_due
    # BigInt subtraction of absolute day values avoids overflowing Date differences.
    days = BigInt(value(as_of)) - BigInt(value(due_date))
    days <= 30 && return :days_1_30
    days <= 60 && return :days_31_60
    days <= 90 && return :days_61_90
    return :days_over_90
end

"""
    aging_summary(rows; as_of, currency, scale, coverage)

Age ONE side of normalized open items, in calendar days from the due date.
Due today is not overdue; missing dates form a separate bucket. Complete
coverage establishes the total outstanding, even if dates are unknown. Exact
amount overdue is available only if coverage is complete AND no dates are
unknown. Observed known overdue is reported separately (not a definitive total).
Buckets report observed amounts, not estimates of omitted items. All sums use
BigInt and the overdue share is an exact ratio, missing for a zero denominator.
No implied opening cash, payment prediction, or invoice/bank reconciliation.
"""
function aging_summary(rows::AbstractVector{OpenItem}; as_of::Date,
        currency::AbstractString, scale::Integer, coverage::Symbol)
    c,s = _liquidity_units(currency, scale)
    _liquidity_coverage(rows, coverage)
    names = (:not_due,:days_1_30,:days_31_60,:days_61_90,:days_over_90,:unknown_due)
    amounts = Dict(k => BigInt(0) for k in names)
    counts = Dict(k => 0 for k in names)
    seen = Set{String}()
    for r in rows
        r.id in seen && throw(ArgumentError("Duplicate open item ID"))
        push!(seen,r.id)
        r.as_of == as_of || throw(ArgumentError("Open item from another cutoff"))
        (r.currency,r.scale) == (c,s) || throw(ArgumentError("Mixed open item units"))
        bucket = _aging_bucket(as_of,r.due_date)
        amounts[bucket] += BigInt(r.outstanding_minor)
        counts[bucket] += 1
    end
    total = sum(values(amounts))
    overdue = total-amounts[:not_due]-amounts[:unknown_due]
    status = coverage == :unknown ? :unknown : coverage == :partial ? :partial :
        counts[:unknown_due] > 0 ? :unknown_due_dates : :complete
    buckets = NamedTuple{names}(Tuple((count=counts[k],
        amount_minor=coverage == :unknown ? missing : amounts[k]) for k in names))
    return (; as_of, currency=c, scale=s, coverage, status, buckets,
        observed_total_minor=coverage == :unknown ? missing : total,
        observed_known_overdue_minor=coverage == :unknown ? missing : overdue,
        total_outstanding_minor=coverage == :complete ? total : missing,
        overdue_minor=status == :complete ? overdue : missing,
        overdue_share=status == :complete && total > 0 ? overdue // total : missing)
end
