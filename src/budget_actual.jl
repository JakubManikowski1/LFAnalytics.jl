export MonthlyBudget, budget_variance

"""
    MonthlyBudget(period; budget_version, currency, scale, basis,
                  revenue_minor=missing, costs_minor=missing)

A full calendar-month budget for one entity and an explicit budget version.
Amounts are signed Int64 minor units; positive costs reduce the balance.
Missing denotes an unspecified amount, never zero. A revenue-only budget
cannot specify costs. The caller establishes the entity, budget version and
comparable methodology; the library does not store or select budget versions.
"""
struct MonthlyBudget
    period::Date
    budget_version::String
    currency::String
    scale::Int
    basis::Symbol
    revenue_minor::_AMOUNT
    costs_minor::_AMOUNT

    function MonthlyBudget(period::Date; budget_version::AbstractString,
                           currency::AbstractString, scale::Integer, basis::Symbol,
                           revenue_minor::_AMOUNT=missing, costs_minor::_AMOUNT=missing)
        _validate_monthly_dimensions(period, currency, scale, basis)
        !isempty(strip(budget_version)) ||
            throw(ArgumentError("Budget version must not be blank"))
        basis != :revenue_only || ismissing(costs_minor) ||
            throw(ArgumentError("Revenue-only budget cannot specify costs"))
        return new(period, String(budget_version), String(currency), Int(scale),
                   basis, revenue_minor, costs_minor)
    end
end

_budget_result(revenue, costs) =
    ismissing(revenue) || ismissing(costs) ? missing : BigInt(revenue) - BigInt(costs)

function _budget_metric(actual, planned, reason, direction)
    if reason != :ok
        return (; actual_minor=actual, budget_minor=planned, reason,
                delta_minor=missing, relative_change=missing,
                result_effect_minor=missing)
    end
    delta = BigInt(actual) - BigInt(planned)
    return (; actual_minor=actual, budget_minor=planned, reason,
            delta_minor=delta,
            relative_change=planned > 0 ? delta // BigInt(planned) : missing,
            result_effect_minor=direction * delta)
end

function _budget_reason(actual, coverage, planned, closed)
    !closed && return :not_closed
    (ismissing(actual) || coverage != :complete || ismissing(planned)) &&
        return :incomplete_inputs
    return :ok
end

"""
    budget_variance(actual::MonthlyTotals, budget::MonthlyBudget)

Compare matching full calendar months of the same currency, scale and basis.
No comparison is available for open or reopened actual periods. Each metric
requires complete actual coverage and an explicit budget amount. Deviations
are actual minus budget; result effects reverse the sign for costs. Relative
changes require positive budget baselines. All derived money uses BigInt.
A complete additive bridge reconciles independent actual and budget balances.
Observed partial totals remain visible but are not used in derived values.
This is a simplified arithmetic balance, not statutory profit.
"""
function budget_variance(actual::MonthlyTotals, budget::MonthlyBudget)
    actual.period == budget.period ||
        throw(ArgumentError("Actual and budget periods must match"))
    (actual.currency, actual.scale, actual.basis) ==
        (budget.currency, budget.scale, budget.basis) ||
        throw(ArgumentError("Currency, scale and basis must match"))

    closed = actual.period_status == :closed
    rr = _budget_reason(actual.revenue_minor, actual.revenue_coverage,
                        budget.revenue_minor, closed)
    cr = actual.basis == :revenue_only ? :revenue_only :
        _budget_reason(actual.costs_minor, actual.costs_coverage, budget.costs_minor, closed)
    revenue = _budget_metric(actual.revenue_minor, budget.revenue_minor, rr, 1)
    costs = _budget_metric(actual.costs_minor, budget.costs_minor, cr, -1)

    actual_result = _budget_result(_complete(actual.revenue_minor, actual.revenue_coverage),
                                   _complete(actual.costs_minor, actual.costs_coverage))
    planned_result = _budget_result(budget.revenue_minor, budget.costs_minor)
    result_reason = !closed ? :not_closed :
        actual.basis == :revenue_only ? :revenue_only :
        rr == :ok && cr == :ok ? :ok : :incomplete_inputs
    result = _budget_metric(actual_result, planned_result, result_reason, 1)
    residual = result_reason == :ok ?
        result.delta_minor - (revenue.result_effect_minor + costs.result_effect_minor) :
        missing
    ismissing(residual) || iszero(residual) ||
        error("Budget variance invariant violated")
    status = !closed ? :not_closed : result_reason == :ok ? :complete : result_reason
    return (; status, period=actual.period, through=actual.through,
            period_status=actual.period_status, currency=actual.currency,
            scale=actual.scale, basis=actual.basis, budget_version=budget.budget_version,
            revenue_coverage=actual.revenue_coverage, costs_coverage=actual.costs_coverage,
            revenue, costs, result, residual_minor=residual)
end
