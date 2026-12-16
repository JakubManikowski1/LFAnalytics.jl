export contribution_margin, break_even_units, break_even_sales,
       target_profit_units, target_profit_sales, margin_of_safety

const _CVP_RATIO = Union{Rational{Int64},Rational{BigInt},Missing}
const _CVP_LEVEL = Union{Int64,BigInt,_CVP_RATIO}

"""
    contribution_margin(revenue_minor, variable_costs_minor)

Return signed contribution in minor units, its exact ratio to positive revenue
and its percentage. Supply comparable Int64 amounts or `missing`. Only variable
costs enter this calculation. Checked subtraction rejects Int64 overflow.
"""
function contribution_margin(revenue_minor::_AMOUNT, variable_costs_minor::_AMOUNT)
    base = financial_summary(revenue_minor, variable_costs_minor)
    contribution_minor = base.result_minor
    ratio = base.margin
    contribution_reason = ismissing(contribution_minor) ? :incomplete_inputs : :ok
    ratio_reason = ismissing(contribution_minor) ? contribution_reason :
                   ismissing(ratio) ? :nonpositive_revenue : :ok
    return (; contribution_minor, ratio, percent=100 * ratio,
            contribution_reason, ratio_reason)
end

function _cvp_nonnegative(value, name)
    if !ismissing(value) && (!isfinite(value) || value < 0)
        throw(DomainError(value, "$name must be finite and nonnegative"))
    end
end

# One calculation for both scales. Widen before adding the target and before
# multiplying by the denominator. Preserve the fraction alongside its ceiling.
function _cvp_threshold(fixed, target, contribution)
    _cvp_nonnegative(fixed, "Fixed costs")
    _cvp_nonnegative(target, "Target profit")
    if ismissing(fixed) || ismissing(target) || ismissing(contribution)
        return missing, missing, :incomplete_inputs
    elseif contribution <= 0
        return missing, missing, :nonpositive_contribution
    end
    required = BigInt(fixed) + BigInt(target)
    exact = (required * BigInt(denominator(contribution))) // BigInt(numerator(contribution))
    return exact, cld(numerator(exact), denominator(exact)), :ok
end

"""
    target_profit_units(fixed_costs_minor, target_profit_minor;
                        unit_price_minor, unit_variable_cost_minor)

For one constant price and variable cost per unit, calculate the exact sales
volume and minimum whole units needed to earn the target over one horizon.
Inputs are nonnegative Int64 minor units or `missing`. Nonpositive contribution
leaves both thresholds undefined. The result also reports unit contribution.
"""
function target_profit_units(fixed_costs_minor::_AMOUNT, target_profit_minor::_AMOUNT;
                             unit_price_minor::_AMOUNT, unit_variable_cost_minor::_AMOUNT)
    _cvp_nonnegative(unit_price_minor, "Unit price")
    _cvp_nonnegative(unit_variable_cost_minor, "Unit variable cost")
    unit_contribution_minor = unit_price_minor - unit_variable_cost_minor
    exact_units, minimum_units, reason =
        _cvp_threshold(fixed_costs_minor, target_profit_minor, unit_contribution_minor)
    return (; unit_contribution_minor, exact_units, minimum_units, reason)
end

"""
    break_even_units(fixed_costs_minor; unit_price_minor, unit_variable_cost_minor)

Return the zero-profit threshold in units. See [`target_profit_units`](@ref).
"""
function break_even_units(fixed_costs_minor::_AMOUNT;
                          unit_price_minor::_AMOUNT, unit_variable_cost_minor::_AMOUNT)
    return target_profit_units(fixed_costs_minor, Int64(0); unit_price_minor, unit_variable_cost_minor)
end

"""
    target_profit_sales(fixed_costs_minor, target_profit_minor; contribution_ratio)

Return the exact revenue threshold and its ceiling in minor units. Supply
nonnegative Int64 costs and target, and a constant exact contribution ratio
such as `3//10` for 30%. Each input accepts `missing`. Planning assumes
nonnegative variable costs and a stable mix, so only ratios in (0, 1] apply.
"""
function target_profit_sales(fixed_costs_minor::_AMOUNT, target_profit_minor::_AMOUNT;
                             contribution_ratio::_CVP_RATIO)
    if !ismissing(contribution_ratio)
        isfinite(contribution_ratio) || throw(DomainError(contribution_ratio, "Ratio must be finite"))
        contribution_ratio <= 1 || throw(DomainError(contribution_ratio, "Ratio exceeds one"))
    end
    exact_sales_minor, minimum_sales_minor, reason =
        _cvp_threshold(fixed_costs_minor, target_profit_minor, contribution_ratio)
    return (; exact_sales_minor, minimum_sales_minor, reason)
end

"""
    break_even_sales(fixed_costs_minor; contribution_ratio)

Return the zero-profit revenue threshold. See [`target_profit_sales`](@ref).
"""
function break_even_sales(fixed_costs_minor::_AMOUNT; contribution_ratio::_CVP_RATIO)
    return target_profit_sales(fixed_costs_minor, Int64(0); contribution_ratio)
end

"""
    margin_of_safety(actual, break_even)

Subtract a chosen break-even threshold from actual sales in the same unit.
Both inputs must be finite and nonnegative. Select the exact threshold for
continuous sales or its ceiling for discrete sales. A negative margin is a
shortfall. Zero sales allow the absolute amount only. Missing inputs propagate.
"""
function margin_of_safety(actual::_CVP_LEVEL, break_even::_CVP_LEVEL)
    _cvp_nonnegative(actual, "Actual sales")
    _cvp_nonnegative(break_even, "Break-even threshold")
    if ismissing(actual) || ismissing(break_even)
        return (; absolute=missing, ratio=missing, percent=missing,
                absolute_reason=:incomplete_inputs, ratio_reason=:incomplete_inputs)
    end
    sales = Rational{BigInt}(actual)
    absolute = sales - Rational{BigInt}(break_even)
    ratio = iszero(sales) ? missing : absolute / sales
    return (; absolute, ratio, percent=100 * ratio, absolute_reason=:ok,
            ratio_reason=iszero(sales) ? :zero_actual : :ok)
end
