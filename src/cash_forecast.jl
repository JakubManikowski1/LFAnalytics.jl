using Dates: Day, value

export ExpectedCashMovement, cash_flow_forecast

const _FORECAST_WEEKS = 13

"""
    ExpectedCashMovement(id, expected_date, amount_minor; currency, scale)

One explicit expected external cash receipt (positive) or payment (negative)
for the declared consolidated cash scope, not a booked movement or invoice.
Amounts are nonzero signed Int64 minor units. The caller must determine
expected settlement dates, eliminate duplicate obligations and internal
transfers, and supply comparable currency, scale and account scope.
"""
struct ExpectedCashMovement
    id::String
    expected_date::Date
    amount_minor::Int64
    currency::String
    scale::Int

    function ExpectedCashMovement(id::AbstractString, expected_date::Date,
                                  amount_minor::Int64;
                                  currency::AbstractString, scale::Integer)
        id = _liquidity_id(id)
        c,s = _liquidity_units(currency, scale)
        amount_minor != 0 || throw(ArgumentError("Expected movement must be nonzero"))
        return new(id, expected_date, amount_minor, c, s)
    end
end

"""
    cash_flow_forecast(rows; start, currency, scale, opening_as_of,
                       opening_minor=missing, opening_coverage=:unknown,
                       weekly_coverage)

Project 13 consecutive seven-day windows from an explicit inclusive start.
Opening balance is as of the preceding day; it can be signed. Each of the 13
coverage values describes BOTH expected receipt and payment coverage for that
week (:unknown, :partial, :complete). Complete is a caller assertion about
this scenario, not certainty of future realization.

Unknown weeks cannot contain rows. Partial weeks retain observed amounts, but
do not establish full-week flows or a closing balance. After any unknown cash
balance, subsequent balances stay unknown; later complete weekly flows remain
independently available. All arithmetic uses BigInt. The negative-cash indicator
concerns week-end only, not intraday/intraweek liquidity or insolvency.
No estimation, probability, automatic settlement, or historical extrapolation.
"""
function cash_flow_forecast(rows::AbstractVector{ExpectedCashMovement};
                           start::Date, currency::AbstractString, scale::Integer,
                           opening_as_of::Date, opening_minor::_AMOUNT=missing,
                           opening_coverage::Symbol=:unknown,
                           weekly_coverage::AbstractVector{Symbol})
    c,s = _liquidity_units(currency, scale)
    opening_as_of == start - Day(1) ||
        throw(ArgumentError("Opening cutoff must immediately precede forecast start"))
    _validate_coverage(opening_minor, opening_coverage)
    length(weekly_coverage) == _FORECAST_WEEKS ||
        throw(ArgumentError("Exactly 13 weekly coverage values are required"))
    coverage = collect(weekly_coverage)
    for k in coverage
        _liquidity_coverage((), k)
    end
    through = start + Day(7 * _FORECAST_WEEKS - 1)
    incoming = zeros(BigInt, _FORECAST_WEEKS)
    outgoing = zeros(BigInt, _FORECAST_WEEKS)
    counts = zeros(Int, _FORECAST_WEEKS)
    seen = Set{String}()
    for r in rows
        r.id in seen && throw(ArgumentError("Duplicate expected movement ID"))
        push!(seen, r.id)
        (r.currency, r.scale) == (c,s) || throw(ArgumentError("Mixed cash units"))
        start <= r.expected_date <= through ||
            throw(ArgumentError("Expected movement outside forecast window"))
        i = div(value(r.expected_date - start), 7) + 1
        coverage[i] != :unknown ||
            throw(ArgumentError("Unknown coverage cannot contain expected movements"))
        amount = BigInt(r.amount_minor)
        if amount > 0
            incoming[i] += amount
        else
            outgoing[i] -= amount
        end
        counts[i] += 1
    end

    opening = opening_coverage == :complete ? BigInt(opening_minor) : missing
    balance = opening
    weeks = NamedTuple[]
    first_negative_week = missing
    for i in 1:_FORECAST_WEEKS
        k = coverage[i]
        complete = k == :complete
        observed = k != :unknown
        week_start = start + Day(7 * (i - 1))
        week_end = week_start + Day(6)
        net = complete ? incoming[i] - outgoing[i] : missing
        closing = ismissing(balance) || ismissing(net) ? missing : balance + net
        if !ismissing(closing) && closing < 0 && ismissing(first_negative_week)
            first_negative_week = i
        end
        push!(weeks, (; week=i, start=week_start, through=week_end, coverage=k,
            observed_count=observed ? counts[i] : missing,
            observed_inflows_minor=observed ? incoming[i] : missing,
            observed_outflows_minor=observed ? outgoing[i] : missing,
            observed_net_minor=observed ? incoming[i] - outgoing[i] : missing,
            inflows_minor=complete ? incoming[i] : missing,
            outflows_minor=complete ? outgoing[i] : missing, net_minor=net,
            opening_minor=balance, closing_minor=closing))
        balance = closing
    end

    complete_flows = all(==(:complete), coverage)
    total_inflows = complete_flows ? sum(incoming) : missing
    total_outflows = complete_flows ? sum(outgoing) : missing
    total_net = complete_flows ? total_inflows - total_outflows : missing
    complete_balances = !ismissing(balance)
    if complete_balances
        balance == opening + total_net || error("Cash forecast reconciliation failed")
    end
    negative_week_end_status = !ismissing(first_negative_week) ? :negative_week_end :
        complete_balances ? :no_negative_week_end : :unknown
    return (; status=complete_balances ? :complete : :incomplete_inputs,
        start, through, currency=c, scale=s, opening_as_of, opening_coverage,
        observed_opening_minor=opening_minor, opening_minor=opening, weeks,
        inflows_minor=total_inflows, outflows_minor=total_outflows, net_minor=total_net,
        closing_minor=balance,
        min_week_end_minor=complete_balances ? minimum(w.closing_minor for w in weeks) : missing,
        first_negative_week, negative_week_end_status)
end
