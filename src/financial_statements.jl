export StatementAmount, FinancialStatementContext, BalanceSheetSnapshot, FinancialFlowPeriod

"""
    StatementAmount(amount_minor; coverage)
    StatementAmount()

An observed signed Int64 amount in the context's minor currency units.
Coverage is explicitly :complete, :partial or :unknown. Unknown is missing;
partial is observable but cannot participate as a complete amount.
The no-argument constructor represents unknown, not zero.
"""
struct StatementAmount
    amount_minor::_AMOUNT
    coverage::Symbol

    function StatementAmount(amount_minor::_AMOUNT; coverage::Symbol)
        _validate_coverage(amount_minor, coverage)
        new(amount_minor, coverage)
    end
end

StatementAmount() = StatementAmount(missing; coverage=:unknown)

"""
    FinancialStatementContext(entity_id, scope_id, mapping_version;
        currency, scale, basis, receivables_basis=:unknown, payables_basis=:unknown)

A single comparable entity, reporting perimeter and classification version.
Basis must be :statutory_accrual or :management_accrual; neither a tax register
nor a revenue-only source is a financial statement. Trade bases are
:tax_inclusive, :tax_exclusive or :unknown. They declare consistent valuation
and tax treatment of current trade balances and the associated credit flows;
no tax or currency conversion is performed. Unknown disables that turnover.
The caller establishes the source, accounting policies and matched populations.
"""
struct FinancialStatementContext
    entity_id::String
    scope_id::String
    mapping_version::String
    currency::String
    scale::Int
    basis::Symbol
    receivables_basis::Symbol
    payables_basis::Symbol

    function FinancialStatementContext(entity_id::AbstractString, scope_id::AbstractString,
            mapping_version::AbstractString; currency::AbstractString, scale::Integer,
            basis::Symbol, receivables_basis::Symbol=:unknown, payables_basis::Symbol=:unknown)
        c,s = _liquidity_units(currency, scale)
        basis in (:statutory_accrual, :management_accrual) ||
            throw(ArgumentError("Expected an explicit accrual financial-statement basis"))
        all(b -> b in (:tax_inclusive, :tax_exclusive, :unknown),
            (receivables_basis, payables_basis)) ||
            throw(ArgumentError("Invalid trade balance/flow basis"))
        new(_liquidity_id(entity_id), _liquidity_id(scope_id), _liquidity_id(mapping_version),
            c, s, basis, receivables_basis, payables_basis)
    end
end

function _fin_same_context(a::FinancialStatementContext, b::FinancialStatementContext)
    _same_basis(a, b)
    (a.entity_id, a.scope_id, a.mapping_version, a.receivables_basis, a.payables_basis) ==
        (b.entity_id, b.scope_id, b.mapping_version, b.receivables_basis, b.payables_basis) ||
        throw(ArgumentError("Financial-statement entity, scope, mapping and trade bases must match"))
    return nothing
end

function _fin_status(status::Symbol)
    status in (:closed, :open, :reopened) || throw(ArgumentError("Invalid observation status"))
    return status
end

const _FIN_BALANCE_FIELDS = (:total_assets, :current_assets, :noncurrent_assets,
    :total_liabilities, :current_liabilities, :noncurrent_liabilities, :equity,
    :cash_and_equivalents, :liquid_short_term_investments, :inventories,
    :current_trade_receivables, :current_trade_payables, :interest_bearing_debt)
const _FIN_BALANCE_AMOUNTS =
    NamedTuple{_FIN_BALANCE_FIELDS, NTuple{length(_FIN_BALANCE_FIELDS), StatementAmount}}

"""
    BalanceSheetSnapshot(context, as_of; source_ref, period_status, amounts...)

An end-of-day stock observation. Every position is a StatementAmount; omitted
positions remain unknown. Assets and liabilities (including any classified
provisions) are nonnegative presented magnitudes; equity may be signed.
Cash, qualifying liquid short-term investments, inventories and current trade
receivables are disjoint current-asset subsets; current trade payables are a
current-liability subset. Interest-bearing debt is a separately supplied
subset of total liabilities, not inferred from them. The caller must attest
the classification and source; computations validate the supplied controls.
"""
struct BalanceSheetSnapshot
    context::FinancialStatementContext
    as_of::Date
    source_ref::String
    period_status::Symbol
    amounts::_FIN_BALANCE_AMOUNTS

    function BalanceSheetSnapshot(context::FinancialStatementContext, as_of::Date;
            source_ref::AbstractString, period_status::Symbol,
            total_assets::StatementAmount=StatementAmount(),
            current_assets::StatementAmount=StatementAmount(),
            noncurrent_assets::StatementAmount=StatementAmount(),
            total_liabilities::StatementAmount=StatementAmount(),
            current_liabilities::StatementAmount=StatementAmount(),
            noncurrent_liabilities::StatementAmount=StatementAmount(),
            equity::StatementAmount=StatementAmount(),
            cash_and_equivalents::StatementAmount=StatementAmount(),
            liquid_short_term_investments::StatementAmount=StatementAmount(),
            inventories::StatementAmount=StatementAmount(),
            current_trade_receivables::StatementAmount=StatementAmount(),
            current_trade_payables::StatementAmount=StatementAmount(),
            interest_bearing_debt::StatementAmount=StatementAmount())
        amounts = (; total_assets, current_assets, noncurrent_assets, total_liabilities,
            current_liabilities, noncurrent_liabilities, equity, cash_and_equivalents,
            liquid_short_term_investments, inventories, current_trade_receivables,
            current_trade_payables, interest_bearing_debt)
        for k in _FIN_BALANCE_FIELDS
            k == :equity && continue
            v = getproperty(amounts, k).amount_minor
            ismissing(v) || v >= 0 ||
                throw(ArgumentError("Negative normalized stock: $k"))
        end
        new(context, as_of, _liquidity_id(source_ref), _fin_status(period_status), amounts)
    end
end

const _FIN_FLOW_FIELDS = (:net_sales, :other_operating_income, :operating_income, :operating_expenses,
    :operating_profit, :nonoperating_income, :nonoperating_expenses, :profit_before_tax,
    :income_tax_expense, :net_profit, :credit_sales, :credit_sales_control,
    :credit_purchases, :credit_purchases_control, :inventory_cost_expensed,
    :inventory_cost_control)
const _FIN_FLOW_AMOUNTS =
    NamedTuple{_FIN_FLOW_FIELDS, NTuple{length(_FIN_FLOW_FIELDS), StatementAmount}}

"""
    FinancialFlowPeriod(context, period_start, through; source_ref, period_status, amounts...)

Flows over the inclusive dates, which need not be calendar-month or fiscal-year
boundaries. Income and expenses are signed, positive for their ordinary side;
negative corrections/losses are retained. The operating result, result before
tax and net result are independently supplied statement controls, not inferred
missing fields. Net sales and other operating income must reconcile to operating
income before calculating margins; net sales is the margin denominator.
Credit sales/purchases and inventory cost expensed are independently supplied
matched-population turnover denominators, with separate independently
reconciled controls on the same basis. Omitted measures stay unknown.
"""
struct FinancialFlowPeriod
    context::FinancialStatementContext
    period_start::Date
    through::Date
    source_ref::String
    period_status::Symbol
    amounts::_FIN_FLOW_AMOUNTS

    function FinancialFlowPeriod(context::FinancialStatementContext, period_start::Date,
            through::Date; source_ref::AbstractString, period_status::Symbol,
            net_sales::StatementAmount=StatementAmount(),
            other_operating_income::StatementAmount=StatementAmount(),
            operating_income::StatementAmount=StatementAmount(),
            operating_expenses::StatementAmount=StatementAmount(),
            operating_profit::StatementAmount=StatementAmount(),
            nonoperating_income::StatementAmount=StatementAmount(),
            nonoperating_expenses::StatementAmount=StatementAmount(),
            profit_before_tax::StatementAmount=StatementAmount(),
            income_tax_expense::StatementAmount=StatementAmount(),
            net_profit::StatementAmount=StatementAmount(),
            credit_sales::StatementAmount=StatementAmount(),
            credit_sales_control::StatementAmount=StatementAmount(),
            credit_purchases::StatementAmount=StatementAmount(),
            credit_purchases_control::StatementAmount=StatementAmount(),
            inventory_cost_expensed::StatementAmount=StatementAmount(),
            inventory_cost_control::StatementAmount=StatementAmount())
        period_start <= through || throw(ArgumentError("Invalid financial flow interval"))
        amounts = (; net_sales, other_operating_income, operating_income, operating_expenses, operating_profit,
            nonoperating_income, nonoperating_expenses, profit_before_tax,
            income_tax_expense, net_profit, credit_sales, credit_sales_control,
            credit_purchases, credit_purchases_control, inventory_cost_expensed,
            inventory_cost_control)
        new(context, period_start, through, _liquidity_id(source_ref),
            _fin_status(period_status), amounts)
    end
end

# Reuse coverage semantics; widen before every arithmetic operation.
function _fin_complete(a::StatementAmount)
    v = _complete(a.amount_minor, a.coverage)
    return ismissing(v) ? missing : BigInt(v)
end

_fin_values(amounts::NamedTuple) = map(_fin_complete, amounts)

function _fin_sum(xs)
    any(ismissing, xs) && return missing
    return sum(xs; init=big(0))
end

function _fin_identity(values, label::Symbol, actual::Symbol, adds::Tuple, subtracts::Tuple=())
    lhs = getproperty(values, actual)
    rhs = _fin_sum(map(k -> getproperty(values, k), adds)) -
        _fin_sum(map(k -> getproperty(values, k), subtracts))
    (ismissing(lhs) || ismissing(rhs)) && return :incomplete_inputs
    lhs == rhs || throw(ArgumentError("Financial reconciliation failed: $label"))
    return :matched
end

# Complete disjoint nonnegative subsets cannot exceed a complete parent even
# if other subsets are unknown. Partial observations are never used as totals.
function _fin_bound(values, label::Symbol, parent::Symbol, children::Tuple)
    total = getproperty(values, parent)
    ismissing(total) && return :incomplete_inputs
    parts = map(k -> getproperty(values, k), children)
    known = sum((p for p in parts if !ismissing(p)); init=big(0))
    known <= total || throw(ArgumentError("Financial subset exceeds parent: $label"))
    return any(ismissing, parts) ? :incomplete_inputs : :within_bound
end

function _fin_balance_controls(v)
    return (;
        asset_partition=_fin_identity(v, :asset_partition, :total_assets,
            (:current_assets, :noncurrent_assets)),
        liability_partition=_fin_identity(v, :liability_partition, :total_liabilities,
            (:current_liabilities, :noncurrent_liabilities)),
        balance_equation=_fin_identity(v, :balance_equation, :total_assets,
            (:total_liabilities, :equity)),
        current_asset_subsets=_fin_bound(v, :current_asset_subsets, :current_assets,
            (:cash_and_equivalents, :liquid_short_term_investments, :inventories,
             :current_trade_receivables)),
        current_trade_payables=_fin_bound(v, :current_trade_payables, :current_liabilities,
            (:current_trade_payables,)),
        interest_bearing_debt=_fin_bound(v, :interest_bearing_debt, :total_liabilities,
            (:interest_bearing_debt,)))
end

_fin_balance_ready(c) = all(==(:matched),
    (c.asset_partition, c.liability_partition, c.balance_equation))

function _fin_flow_controls(v)
    return (;
        sales_partition=_fin_identity(v, :sales_partition, :operating_income,
            (:net_sales, :other_operating_income)),
        operating_result=_fin_identity(v, :operating_result, :operating_profit,
            (:operating_income,), (:operating_expenses,)),
        pretax_result=_fin_identity(v, :pretax_result, :profit_before_tax,
            (:operating_profit, :nonoperating_income), (:nonoperating_expenses,)),
        net_result=_fin_identity(v, :net_result, :net_profit,
            (:profit_before_tax,), (:income_tax_expense,)),
        credit_sales=_fin_identity(v, :credit_sales, :credit_sales, (:credit_sales_control,)),
        credit_purchases=_fin_identity(v, :credit_purchases, :credit_purchases,
            (:credit_purchases_control,)),
        inventory_cost=_fin_identity(v, :inventory_cost, :inventory_cost_expensed,
            (:inventory_cost_control,)))
end

_fin_net_result_ready(c) = all(==(:matched),
    (c.operating_result, c.pretax_result, c.net_result))
