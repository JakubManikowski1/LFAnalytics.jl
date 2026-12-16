export CVPScenario, cvp_scenario_summary, compare_cvp_scenarios, cvp_sensitivity

"""
    CVPScenario(; unit_price_minor, unit_variable_cost_minor, sales_units,
                  fixed_costs_minor)

One hypothetical single-product scenario. Use nonnegative Int64 values or
`missing` for incomplete inputs. Units are indivisible. The caller establishes
one currency, minor-unit scale, product, cost scope and planning horizon
across compared scenarios. Constant unit economics and fixed costs apply
within the relevant volume range.
"""
struct CVPScenario
    unit_price_minor::_AMOUNT
    unit_variable_cost_minor::_AMOUNT
    sales_units::_AMOUNT
    fixed_costs_minor::_AMOUNT

    function CVPScenario(; unit_price_minor::_AMOUNT, unit_variable_cost_minor::_AMOUNT,
                           sales_units::_AMOUNT, fixed_costs_minor::_AMOUNT)
        for (value, label) in ((unit_price_minor, "Unit price"),
                               (unit_variable_cost_minor, "Unit variable cost"),
                               (sales_units, "Sales units"),
                               (fixed_costs_minor, "Fixed costs"))
            _cvp_nonnegative(value, label)
        end
        return new(unit_price_minor, unit_variable_cost_minor, sales_units, fixed_costs_minor)
    end
end

_cvp_wide(value) = ismissing(value) ? missing : BigInt(value)
_cvp_difference(after, before) = _cvp_wide(after) - _cvp_wide(before)

_cvp_inputs(s::CVPScenario) = (;
    s.unit_price_minor, s.unit_variable_cost_minor, s.sales_units, s.fixed_costs_minor)

"""
    cvp_scenario_summary(scenario)

Calculate revenue, variable cost, contribution and simplified operating
profit at the supplied volume. Widen before multiplication and subtraction.
Profit margin is an exact ratio to positive revenue. Missing inputs
propagate only to their dependent metrics; zero does not impute missing data.
The result is a hypothetical scenario, not a financial statement or forecast.
"""
function cvp_scenario_summary(s::CVPScenario)
    inputs = _cvp_inputs(s)
    units = _cvp_wide(s.sales_units)
    unit = contribution_margin(s.unit_price_minor, s.unit_variable_cost_minor)
    revenue_minor = _cvp_wide(s.unit_price_minor) * units
    variable_costs_minor = _cvp_wide(s.unit_variable_cost_minor) * units
    contribution_minor = _cvp_wide(unit.contribution_minor) * units
    profit_minor = contribution_minor - _cvp_wide(s.fixed_costs_minor)
    profit_margin = ismissing(profit_minor) || ismissing(revenue_minor) || revenue_minor <= 0 ?
        missing : profit_minor // revenue_minor
    profit_reason = ismissing(profit_minor) ? :incomplete_inputs : :ok
    margin_reason = ismissing(profit_minor) ? profit_reason :
                    ismissing(profit_margin) ? :nonpositive_revenue : :ok
    return (; inputs, unit_contribution=unit, revenue_minor, variable_costs_minor,
            contribution_minor, profit_minor, profit_margin, profit_reason, margin_reason)
end

# Explicit baseline-volume decomposition. Separate the joint price/cost and
# volume interaction to keep all effects additive without arbitrary allocation.
function _cvp_driver_bridge(a, b)
    if ismissing(a.profit_minor) || ismissing(b.profit_minor)
        return (price_effect_minor=missing, variable_cost_effect_minor=missing,
            volume_effect_minor=missing, fixed_cost_effect_minor=missing,
            interaction_minor=missing, total_minor=missing, reason=:incomplete_inputs)
    end
    base, next = a.inputs, b.inputs
    dp = _cvp_difference(next.unit_price_minor, base.unit_price_minor)
    dv = _cvp_difference(next.unit_variable_cost_minor, base.unit_variable_cost_minor)
    dq = _cvp_difference(next.sales_units, base.sales_units)
    df = _cvp_difference(next.fixed_costs_minor, base.fixed_costs_minor)
    q0 = _cvp_wide(base.sales_units)
    price_effect_minor = dp * q0
    variable_cost_effect_minor = -dv * q0
    volume_effect_minor = _cvp_wide(a.unit_contribution.contribution_minor) * dq
    fixed_cost_effect_minor = -df
    interaction_minor = (dp - dv) * dq
    total_minor = price_effect_minor + variable_cost_effect_minor +
                  volume_effect_minor + fixed_cost_effect_minor + interaction_minor
    return (; price_effect_minor, variable_cost_effect_minor, volume_effect_minor,
            fixed_cost_effect_minor, interaction_minor, total_minor, reason=:ok)
end

function _cvp_comparison(a, b)
    profit_delta = _cvp_difference(b.profit_minor, a.profit_minor)
    relative_reason = ismissing(profit_delta) ? :incomplete_inputs :
                      a.profit_minor <= 0 ? :nonpositive_baseline_profit : :ok
    margin_change_pp = (b.profit_margin - a.profit_margin) * 100
    changes = (;
        revenue_minor=_cvp_difference(b.revenue_minor, a.revenue_minor),
        variable_costs_minor=_cvp_difference(b.variable_costs_minor, a.variable_costs_minor),
        fixed_costs_minor=_cvp_difference(b.inputs.fixed_costs_minor, a.inputs.fixed_costs_minor),
        contribution_minor=_cvp_difference(b.contribution_minor, a.contribution_minor),
        profit_minor=profit_delta,
        profit_relative_change=relative_reason == :ok ? profit_delta // a.profit_minor : missing,
        profit_relative_reason=relative_reason,
        profit_margin_change_pp=margin_change_pp)
    return (; changes, bridge=_cvp_driver_bridge(a, b))
end

"""
    compare_cvp_scenarios(baseline, scenario)

Compare two scenarios using scenario minus baseline. Relative profit change
is available only for positive baseline profit. Profit margin change is in
percentage points. The exact additive driver bridge uses baseline volume
and baseline unit contribution, with a separate interaction term. The
complete bridge is unavailable if either scenario profit is missing.
"""
function compare_cvp_scenarios(baseline::CVPScenario, scenario::CVPScenario)
    a, b = cvp_scenario_summary(baseline), cvp_scenario_summary(scenario)
    return (; baseline=a, scenario=b, _cvp_comparison(a, b)...)
end

"""
    cvp_sensitivity(baseline, driver, levels)

Vary one of :unit_price_minor, :unit_variable_cost_minor, :sales_units or
:fixed_costs_minor against the same immutable baseline. Levels are distinct
nonnegative Int64 values (absolute inputs, not percentage changes).
Preserve their order and return each scenario's projection and comparison.
Use `compare_cvp_scenarios` for joint changes with interactions.
"""
function cvp_sensitivity(baseline::CVPScenario, driver::Symbol, levels::AbstractVector)
    driver in fieldnames(CVPScenario) || throw(ArgumentError("Unsupported CVP driver"))
    isempty(levels) && throw(ArgumentError("At least one sensitivity level required"))
    all(x -> x isa Int64 && x >= 0, levels) ||
        throw(ArgumentError("Sensitivity levels must be nonnegative Int64 values"))
    length(unique(levels)) == length(levels) ||
        throw(ArgumentError("Duplicate sensitivity level"))
    a = cvp_scenario_summary(baseline)
    rows = map(levels) do level
        inputs = merge(a.inputs, NamedTuple{(driver,)}((level,)))
        b = cvp_scenario_summary(CVPScenario(; inputs...))
        (; level, scenario=b, _cvp_comparison(a, b)...)
    end
    return (; baseline=a, driver, rows)
end
