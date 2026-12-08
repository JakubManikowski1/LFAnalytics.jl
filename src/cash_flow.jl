export CashMovement, cash_flow_summary

function _liquidity_id(id::AbstractString)
    !isempty(strip(id)) && strip(id) == id ||
        throw(ArgumentError("Identifier must be nonempty and trimmed"))
    return String(id)
end

function _liquidity_units(currency::AbstractString, scale::Integer)
    ncodeunits(currency) == 3 && all(c -> 'A' <= c <= 'Z', currency) ||
        throw(ArgumentError("Currency must be a three-letter uppercase code"))
    !(scale isa Bool) && 0 <= scale <= 9 || throw(ArgumentError("Invalid scale"))
    return (String(currency), Int(scale))
end

function _liquidity_coverage(rows, coverage::Symbol)
    coverage in (:unknown, :partial, :complete) || throw(ArgumentError("Invalid coverage"))
    coverage == :unknown && !isempty(rows) &&
        throw(ArgumentError("Unknown coverage cannot contain rows"))
    return nothing
end

"""
    CashMovement(id, booking_date, amount_minor; currency, scale, classification)

A normalized, booked cash movement (not an invoice). Positive amounts increase
cash, negative amounts decrease cash. `:external` includes payments to/from
third parties, financing, taxes etc.; `:internal` is a VERIFIED transfer within
one declared consolidated account scope; `:unclassified` has not been resolved.
Caller must normalize and de-duplicate the source, classify BOTH transfer legs,
and supply the same currency/scale. No matching, FX or accounting logic here.
"""
struct CashMovement
    id::String
    booking_date::Date
    amount_minor::Int64
    currency::String
    scale::Int
    classification::Symbol

    function CashMovement(id::AbstractString, booking_date::Date, amount_minor::Int64;
            currency::AbstractString, scale::Integer, classification::Symbol)
        id = _liquidity_id(id)
        c,s = _liquidity_units(currency, scale)
        amount_minor != 0 || throw(ArgumentError("Cash movement must be nonzero"))
        classification in (:external, :internal, :unclassified) ||
            throw(ArgumentError("Invalid cash classification"))
        new(id, booking_date, amount_minor, c, s, classification)
    end
end

"""
    cash_flow_summary(rows; period, through, currency, scale, coverage)

Compute booked cash flows through an inclusive monthly cutoff. Inflows and
outflows are nonnegative magnitudes; net = inflows - outflows. All sums use
BigInt, including typemin(Int64) outflows. Complete coverage requires a known
complete declared cash-account scope through the cutoff, asserted by caller.
Only complete coverage AND no unclassified rows yields definitive external
flows. Observed external/internal/unclassified movements remain separate;
unknown coverage returns missing amounts, not zero. Duplicate IDs, mixed units
and out-of-window records are rejected. This is not an indirect/statutory cash
flow statement, available cash balance, or forecast. No opening/closing balances
are inferred; internal transfers in transit may have asymmetric legs in a period.
"""
function cash_flow_summary(rows::AbstractVector{CashMovement}; period::Date,
        through::Date, currency::AbstractString, scale::Integer, coverage::Symbol)
    c,s = _liquidity_units(currency, scale)
    day(period) == 1 && period <= through <= lastdayofmonth(period) ||
        throw(ArgumentError("Invalid monthly cash window"))
    _liquidity_coverage(rows, coverage)
    seen = Set{String}()
    incoming = Dict(k => BigInt(0) for k in (:external,:internal,:unclassified))
    outgoing = Dict(k => BigInt(0) for k in (:external,:internal,:unclassified))
    counts = Dict(k => 0 for k in (:external,:internal,:unclassified))
    for r in rows
        r.id in seen && throw(ArgumentError("Duplicate cash movement ID"))
        push!(seen, r.id)
        (r.currency,r.scale) == (c,s) || throw(ArgumentError("Mixed cash units"))
        period <= r.booking_date <= through || throw(ArgumentError("Cash movement outside window"))
        a = BigInt(r.amount_minor)
        if a > 0
            incoming[r.classification] += a
        else
            outgoing[r.classification] -= a
        end
        counts[r.classification] += 1
    end
    status = coverage == :unknown ? :unknown : coverage == :partial ? :partial :
        counts[:unclassified] > 0 ? :unclassified : :complete
    function observed(k)
        (; count=counts[k],
           inflows_minor=coverage == :unknown ? missing : incoming[k],
           outflows_minor=coverage == :unknown ? missing : outgoing[k],
           net_minor=coverage == :unknown ? missing : incoming[k]-outgoing[k])
    end
    external, internal, unclassified = observed(:external), observed(:internal), observed(:unclassified)
    booked_net_minor = coverage == :unknown ? missing :
        external.net_minor + internal.net_minor + unclassified.net_minor
    return (; period, through, currency=c, scale=s, coverage, status,
        inflows_minor=status == :complete ? external.inflows_minor : missing,
        outflows_minor=status == :complete ? external.outflows_minor : missing,
        net_minor=status == :complete ? external.net_minor : missing,
        observed_external=external, observed_internal=internal,
        observed_unclassified=unclassified, observed_booked_net_minor=booked_net_minor)
end
