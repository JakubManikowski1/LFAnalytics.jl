using Dates: value

export financial_position, financial_statement_ratios

_fin_unavailable(reason) = (; value=missing, reason)
_fin_metric(v) = ismissing(v) ? _fin_unavailable(:incomplete_inputs) : (; value=v, reason=:ok)

function _fin_ratio(numerator, denominator)
    (ismissing(numerator) || ismissing(denominator)) &&
        return _fin_unavailable(:incomplete_inputs)
    denominator > 0 || return _fin_unavailable(:nonpositive_denominator)
    # Force rational division even for integral operands. Inputs have been widened.
    n = numerator isa Rational ? numerator : numerator // big(1)
    return _fin_metric(n / denominator)
end

_fin_gate(metric, reason) = reason == :ok ? metric : _fin_unavailable(reason)

function _fin_position_metrics(v, controls)
    metrics = (;
        current_ratio=_fin_ratio(v.current_assets, v.current_liabilities),
        quick_ratio=_fin_ratio(_fin_sum((v.cash_and_equivalents,
            v.liquid_short_term_investments, v.current_trade_receivables)), v.current_liabilities),
        cash_ratio=_fin_ratio(v.cash_and_equivalents, v.current_liabilities),
        liabilities_to_assets=_fin_ratio(v.total_liabilities, v.total_assets),
        liabilities_to_equity=_fin_ratio(v.total_liabilities, v.equity),
        debt_to_assets=_fin_ratio(v.interest_bearing_debt, v.total_assets),
        debt_to_equity=_fin_ratio(v.interest_bearing_debt, v.equity),
        net_working_capital_minor=_fin_metric(v.current_assets - v.current_liabilities),
        operating_working_capital_minor=_fin_metric(
            v.inventories + v.current_trade_receivables - v.current_trade_payables),
        capital_employed_minor=_fin_metric(v.total_assets - v.current_liabilities))
    reason = _fin_balance_ready(controls) ? :ok : :incomplete_balance_controls
    return map(m -> _fin_gate(m, reason), metrics)
end

"""
    financial_position(snapshot::BalanceSheetSnapshot)

Return exact liquidity, leverage and working-capital metrics at one observation
date, plus observed inputs/coverage and independent reconciliation results.
All three core balance identities must be matched before deriving any stock
metric. Known contradictions throw ArgumentError even if another field is
incomplete. Optional components have independent coverage. Values are BigInt
minor units or Rational{BigInt} ratios, with a reason for unavailable measures.
A complete open/reopened observation is provisional, not approved.
"""
function financial_position(snapshot::BalanceSheetSnapshot)
    v = _fin_values(snapshot.amounts)
    controls = _fin_balance_controls(v)
    return (; snapshot, controls,
        status=_fin_balance_ready(controls) ? :reconciled : :incomplete_controls,
        provisional=snapshot.period_status != :closed,
        metrics=_fin_position_metrics(v, controls))
end

function _fin_stock_scope(closing, flows, opening)
    _fin_same_context(closing.context, flows.context)
    closing.as_of == flows.through ||
        throw(ArgumentError("Closing stock date must equal inclusive flow cutoff"))
    if !isnothing(opening)
        _fin_same_context(opening.context, flows.context)
        BigInt(value(flows.period_start)) - BigInt(value(opening.as_of)) == 1 ||
            throw(ArgumentError("Opening stock date must immediately precede flow start"))
    end
    return nothing
end

function _fin_average(a, b)
    (ismissing(a) || ismissing(b)) && return _fin_unavailable(:incomplete_inputs)
    return _fin_metric((a + b) // big(2))
end

function _fin_stock_averages(opening, closing, opening_controls, closing_controls)
    names = (:total_assets_minor, :equity_minor, :capital_employed_minor,
        :inventories_minor, :trade_receivables_minor, :trade_payables_minor)
    if isnothing(opening)
        return NamedTuple{names}(ntuple(_ -> _fin_unavailable(:opening_unavailable), length(names)))
    end
    if !_fin_balance_ready(opening_controls) || !_fin_balance_ready(closing_controls)
        return NamedTuple{names}(ntuple(_ -> _fin_unavailable(:incomplete_balance_controls), length(names)))
    end
    a, b = opening, closing
    return (;
        total_assets_minor=_fin_average(a.total_assets, b.total_assets),
        equity_minor=_fin_average(a.equity, b.equity),
        capital_employed_minor=_fin_average(a.total_assets - a.current_liabilities,
            b.total_assets - b.current_liabilities),
        inventories_minor=_fin_average(a.inventories, b.inventories),
        trade_receivables_minor=_fin_average(a.current_trade_receivables, b.current_trade_receivables),
        trade_payables_minor=_fin_average(a.current_trade_payables, b.current_trade_payables))
end

# Equity and capital employed returns are not meaningful across nonpositive
# endpoint capital even if their two-point average happens to be positive.
function _fin_capital_return(profit, average, controls_ready, endpoints)
    controls_ready || return _fin_unavailable(:incomplete_profit_controls)
    average.reason == :ok || return _fin_unavailable(average.reason)
    ismissing(profit) && return _fin_unavailable(:incomplete_inputs)
    if !isnothing(endpoints) && any(x -> x <= 0, endpoints)
        return _fin_unavailable(:nonpositive_capital_endpoint)
    end
    return _fin_ratio(profit, average.value)
end

function _fin_profitability(v, controls, averages, opening, closing)
    operating_ready = controls.operating_result == :matched
    net_ready = _fin_net_result_ready(controls)
    sales_ready = controls.sales_partition == :matched
    equity_endpoints = isnothing(opening) ? nothing : (opening.equity, closing.equity)
    capital_endpoints = isnothing(opening) ? nothing :
        (opening.total_assets - opening.current_liabilities,
         closing.total_assets - closing.current_liabilities)
    return (;
        operating_margin=_fin_gate(_fin_ratio(v.operating_profit, v.net_sales),
            operating_ready && sales_ready ? :ok : :incomplete_profit_controls),
        net_margin=_fin_gate(_fin_ratio(v.net_profit, v.net_sales),
            net_ready && sales_ready ? :ok : :incomplete_profit_controls),
        roa=_fin_capital_return(v.net_profit, averages.total_assets_minor, net_ready, nothing),
        roe=_fin_capital_return(v.net_profit, averages.equity_minor, net_ready, equity_endpoints),
        roce=_fin_capital_return(v.operating_profit, averages.capital_employed_minor,
            operating_ready, capital_endpoints))
end

function _fin_turnover(flow, control, average, days; basis_declared=true)
    reason = !basis_declared ? :undeclared_trade_basis :
        control != :matched ? :incomplete_flow_control :
        average.reason != :ok ? average.reason :
        ismissing(flow) ? :incomplete_inputs :
        flow <= 0 ? :nonpositive_flow : :ok
    if reason != :ok
        return (; turnover=_fin_unavailable(reason), days=_fin_unavailable(reason))
    end
    return (; turnover=_fin_ratio(flow, average.value),
        days=_fin_ratio(average.value * days, flow))
end

function _fin_turnovers(flows, v, controls, averages, days)
    receivables = _fin_turnover(v.credit_sales, controls.credit_sales,
        averages.trade_receivables_minor, days;
        basis_declared=flows.context.receivables_basis != :unknown)
    inventory = _fin_turnover(v.inventory_cost_expensed, controls.inventory_cost,
        averages.inventories_minor, days)
    payables = _fin_turnover(v.credit_purchases, controls.credit_purchases,
        averages.trade_payables_minor, days;
        basis_declared=flows.context.payables_basis != :unknown)
    cycle = receivables.days.value + inventory.days.value - payables.days.value
    return (;
        receivables_turnover=receivables.turnover, dso=receivables.days,
        inventory_turnover=inventory.turnover, dio=inventory.days,
        payables_turnover=payables.turnover, dpo=payables.days,
        cash_conversion_cycle_days=ismissing(cycle) ?
            _fin_unavailable(:incomplete_components) : _fin_metric(cycle))
end

"""
    financial_statement_ratios(closing::BalanceSheetSnapshot, flows::FinancialFlowPeriod;
                               opening::Union{BalanceSheetSnapshot,Nothing}=nothing)

Compose stock metrics with period profitability and working-capital turnover.
Closing stock date equals the inclusive flow cutoff; opening is the prior
day to flow start. All contexts must agree. Two-point arithmetic means of
opening and closing stocks are exact (including half minor units); no
annualization, interpolation or substitution of a closing balance for opening.
Days are actual inclusive calendar days. ROA and ROE use independently
reconciled net profit; ROCE uses operating profit and average assets less
current liabilities. DSO/DIO/DPO require explicitly matched credit sales,
inventory cost expensed and credit purchases plus independent controls.
Missing opening stock suppresses only stock-to-flow metrics. A provisional
source is retained as provisional. No source authorization, accounting
classification, tax, balance reconstruction or credit-risk prediction.
"""
function financial_statement_ratios(closing::BalanceSheetSnapshot, flows::FinancialFlowPeriod;
        opening::Union{BalanceSheetSnapshot,Nothing}=nothing)
    _fin_stock_scope(closing, flows, opening)
    position = financial_position(closing)
    opening_position = isnothing(opening) ? nothing : financial_position(opening)
    a = isnothing(opening) ? nothing : _fin_values(opening.amounts)
    b = _fin_values(closing.amounts)
    v = _fin_values(flows.amounts)
    controls = _fin_flow_controls(v)
    opening_controls = isnothing(opening_position) ? nothing : opening_position.controls
    averages = _fin_stock_averages(a, b, opening_controls, position.controls)
    days = BigInt(value(flows.through)) - BigInt(value(flows.period_start)) + 1
    profitability = _fin_profitability(v, controls, averages, a, b)
    turnover = _fin_turnovers(flows, v, controls, averages, days)
    provisional = position.provisional || flows.period_status != :closed ||
        (!isnothing(opening_position) && opening_position.provisional)
    return (; position, opening=opening_position, flows, flow_controls=controls,
        period_days=days, averaging=:opening_closing_arithmetic, day_count=:actual_inclusive,
        annualized=false, provisional, averages, profitability, turnover)
end
