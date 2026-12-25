module FinancialStatementRatioTests

using Test
using Dates: Date, Day
using LFAnalytics

known(n) = StatementAmount(Int64(n); coverage=:complete)
partial(n) = StatementAmount(Int64(n); coverage=:partial)
unknown() = StatementAmount()

function context(; entity="entity", scope="standalone", mapping="v1",
        currency="PLN", scale=2, basis=:statutory_accrual,
        receivables_basis=:tax_inclusive, payables_basis=:tax_inclusive)
    FinancialStatementContext(entity, scope, mapping; currency, scale, basis,
        receivables_basis, payables_basis)
end

function balance(side; ctx=context(), as_of=side == :opening ? Date(2024,1,31) : Date(2024,2,29),
        status=:closed, kwargs...)
    vals = side == :opening ?
        (; total_assets=1000, current_assets=400, noncurrent_assets=600,
            total_liabilities=600, current_liabilities=250, noncurrent_liabilities=350,
            equity=400, cash_and_equivalents=60, liquid_short_term_investments=20,
            inventories=100, current_trade_receivables=120, current_trade_payables=80,
            interest_bearing_debt=300) :
        (; total_assets=1200, current_assets=500, noncurrent_assets=700,
            total_liabilities=750, current_liabilities=300, noncurrent_liabilities=450,
            equity=450, cash_and_equivalents=80, liquid_short_term_investments=40,
            inventories=120, current_trade_receivables=160, current_trade_payables=100,
            interest_bearing_debt=400)
    amounts = merge(map(known, vals), (; kwargs...))
    return BalanceSheetSnapshot(ctx, as_of; source_ref=String(side), period_status=status,
        amounts...)
end

function flow(; ctx=context(), start=Date(2024,2,1), through=Date(2024,2,29),
        status=:closed, kwargs...)
    vals = (; net_sales=480, other_operating_income=20, operating_income=500,
        operating_expenses=400, operating_profit=100, nonoperating_income=20,
        nonoperating_expenses=30, profit_before_tax=90, income_tax_expense=20,
        net_profit=70, credit_sales=420, credit_sales_control=420,
        credit_purchases=360, credit_purchases_control=360,
        inventory_cost_expensed=330, inventory_cost_control=330)
    amounts = merge(map(known, vals), (; kwargs...))
    return FinancialFlowPeriod(ctx, start, through; source_ref="pnl-1", period_status=status,
        amounts...)
end

evaluate(; opening=balance(:opening), closing=balance(:closing), flows=flow()) =
    financial_statement_ratios(closing, flows; opening)

@testset "FIN-01-A / exact statement reference" begin
    o, c, f = balance(:opening), balance(:closing), flow()
    r = evaluate(opening=o, closing=c, flows=f)
    @test r.position.snapshot === c
    @test r.opening.snapshot === o
    @test r.flows === f
    @test r.position.status == :reconciled
    @test all(==(:matched), values(r.flow_controls))
    @test r.position.controls.current_asset_subsets == :within_bound
    @test r.position.controls.current_trade_payables == :within_bound
    @test r.position.controls.interest_bearing_debt == :within_bound
    @test !r.provisional
    @test r.period_days == 29 && r.period_days isa BigInt
    @test r.averaging == :opening_closing_arithmetic
    @test r.day_count == :actual_inclusive && !r.annualized
    expected = (; current_ratio=5//3, quick_ratio=14//15, cash_ratio=4//15,
        liabilities_to_assets=5//8, liabilities_to_equity=5//3,
        debt_to_assets=1//3, debt_to_equity=8//9,
        net_working_capital_minor=200, operating_working_capital_minor=180,
        capital_employed_minor=900)
    for (field, val) in pairs(expected)
        m = getproperty(r.position.metrics, field)
        @test m.value == val && m.reason == :ok
        expected_type = val isa Rational ? Rational{BigInt} : BigInt
        @test isa(m.value, expected_type)
    end
    for (key, v) in pairs((; total_assets_minor=1100, equity_minor=425,
            capital_employed_minor=825, inventories_minor=110,
            trade_receivables_minor=140, trade_payables_minor=90))
        m = getproperty(r.averages, key)
        @test m.value == v && m.value isa Rational{BigInt} && m.reason == :ok
    end
    for (key, v) in pairs((; operating_margin=5//24, net_margin=7//48,
            roa=7//110, roe=14//85, roce=4//33))
        m = getproperty(r.profitability, key)
        @test m.value == v && m.reason == :ok && m.value isa Rational{BigInt}
    end
    for (key, v) in pairs((; receivables_turnover=3, dso=29//3, inventory_turnover=3,
            dio=29//3, payables_turnover=4, dpo=29//4, cash_conversion_cycle_days=145//12))
        m = getproperty(r.turnover, key)
        @test m.value == v && m.reason == :ok && m.value isa Rational{BigInt}
    end
    @test r.position.metrics.operating_working_capital_minor.value !=
        r.position.metrics.net_working_capital_minor.value
    @test isequal(r.position, financial_position(c))
    @test isequal(r.position.metrics, evaluate().position.metrics)
    @test c.amounts.current_assets.amount_minor == 500
end

@testset "FIN-01-A / independent coverage and reconciliation" begin
    r = evaluate(closing=balance(:closing; inventories=partial(60)))
    @test r.position.snapshot.amounts.inventories.amount_minor == 60
    @test r.position.snapshot.amounts.inventories.coverage == :partial
    @test r.position.metrics.net_working_capital_minor.value == 200
    @test r.position.metrics.operating_working_capital_minor.reason == :incomplete_inputs
    @test ismissing(r.turnover.dio.value) && ismissing(r.turnover.cash_conversion_cycle_days.value)
    @test r.turnover.dso.value == 29//3 && r.turnover.dpo.value == 29//4
    @test r.position.metrics.quick_ratio.value == 14//15
    @test r.profitability.roa.value == 7//110
    r = evaluate(closing=balance(:closing; liquid_short_term_investments=unknown()))
    @test ismissing(r.position.metrics.quick_ratio.value)
    @test r.position.metrics.cash_ratio.value == 4//15
    r = evaluate(closing=balance(:closing; interest_bearing_debt=unknown()))
    @test r.position.metrics.debt_to_assets.reason == :incomplete_inputs
    @test r.position.metrics.liabilities_to_assets.value == 5//8
    for k in (:total_assets, :current_assets, :noncurrent_assets, :total_liabilities,
            :current_liabilities, :noncurrent_liabilities, :equity)
        r = evaluate(closing=balance(:closing; NamedTuple{(k,)}((unknown(),))...))
        @test r.position.status == :incomplete_controls
        @test all(m -> m.reason == :incomplete_balance_controls, values(r.position.metrics))
        @test ismissing(r.profitability.roa.value)
        @test r.profitability.net_margin.value == 7//48
        @test ismissing(r.turnover.dso.value)
    end
    r = evaluate(opening=balance(:opening; current_assets=partial(400)))
    @test r.position.metrics.current_ratio.value == 5//3
    @test r.profitability.roa.reason == :incomplete_balance_controls
    @test r.profitability.net_margin.value == 7//48
    @test r.turnover.dso.reason == :incomplete_balance_controls
    r = evaluate(opening=nothing)
    @test r.position.metrics.current_ratio.value == 5//3
    @test r.profitability.net_margin.value == 7//48
    @test r.profitability.roe.reason == :opening_unavailable
    @test r.turnover.dso.reason == :opening_unavailable
    @test r.turnover.dio.reason == :opening_unavailable
    @test ismissing(r.turnover.cash_conversion_cycle_days.value)

    r = evaluate(flows=flow(operating_income=partial(500)))
    @test all(m -> ismissing(m.value), values(r.profitability))
    @test r.turnover.dso.value == 29//3
    r = evaluate(flows=flow(net_profit=partial(70)))
    @test ismissing(r.profitability.roa.value) && ismissing(r.profitability.net_margin.value)
    @test r.profitability.roce.value == 4//33
    @test r.turnover.dso.value == 29//3
    r = evaluate(flows=flow(other_operating_income=unknown()))
    @test ismissing(r.profitability.operating_margin.value)
    @test ismissing(r.profitability.net_margin.value)
    @test r.profitability.roa.value == 7//110
    for key in (:credit_sales_control, :credit_sales, :credit_purchases_control,
            :inventory_cost_control)
        r = evaluate(flows=flow(; NamedTuple{(key,)}((partial(1),))...))
        @test ismissing(r.turnover.cash_conversion_cycle_days.value)
        @test r.profitability.roa.value == 7//110
    end
    r = evaluate(flows=flow(credit_sales_control=unknown()))
    @test r.turnover.dso.reason == :incomplete_flow_control
    @test r.turnover.dio.value == 29//3
    @test r.turnover.dpo.value == 29//4

    for (key, bad) in ((:total_assets, 1201), (:noncurrent_liabilities, 449),
            (:equity, 451), (:inventories, 300), (:current_trade_payables, 301),
            (:interest_bearing_debt, 751))
        @test_throws ArgumentError financial_position(balance(:closing;
            NamedTuple{(key,)}((known(bad),))...))
    end
    # A complete subset cannot exceed a complete parent even if other subsets are missing.
    @test_throws ArgumentError financial_position(balance(:closing;
        cash_and_equivalents=known(501), inventories=unknown(),
        liquid_short_term_investments=unknown(), current_trade_receivables=unknown()))
    for (key, bad) in ((:other_operating_income, 21), (:operating_expenses, 399),
            (:nonoperating_income, 21), (:income_tax_expense, 19),
            (:credit_sales_control, 419), (:credit_purchases_control, 361),
            (:inventory_cost_control, 331))
        @test_throws ArgumentError evaluate(flows=flow(; NamedTuple{(key,)}((known(bad),))...))
    end
    # A known conflict in another control cannot be suppressed by unrelated missing data.
    @test_throws ArgumentError evaluate(closing=balance(:closing;
        total_assets=unknown(), noncurrent_liabilities=known(451)))
    @test_throws ArgumentError evaluate(flows=flow(credit_sales_control=known(1), net_sales=unknown()))
end

@testset "FIN-01-A / date, context and measurement discipline" begin
    @test_throws ArgumentError evaluate(closing=balance(:closing; as_of=Date(2024,2,28)))
    @test_throws ArgumentError evaluate(opening=balance(:opening; as_of=Date(2024,2,1)))
    @test_throws ArgumentError evaluate(opening=balance(:opening; as_of=Date(2024,1,30)))
    @test_throws ArgumentError flow(start=Date(2024,3,1))
    for other in (context(entity="other"), context(scope="group"), context(mapping="v2"),
            context(currency="EUR"), context(scale=3), context(basis=:management_accrual),
            context(receivables_basis=:tax_exclusive), context(payables_basis=:tax_exclusive))
        @test_throws ArgumentError evaluate(opening=balance(:opening; ctx=other))
        @test_throws ArgumentError evaluate(closing=balance(:closing; ctx=other))
        @test_throws ArgumentError evaluate(flows=flow(ctx=other))
    end
    for other in (context(receivables_basis=:unknown), context(payables_basis=:unknown))
        r = evaluate(opening=balance(:opening; ctx=other), closing=balance(:closing; ctx=other),
            flows=flow(ctx=other))
        if other.receivables_basis == :unknown
            @test r.turnover.dso.reason == :undeclared_trade_basis
            @test r.turnover.dpo.value == 29//4
        else
            @test r.turnover.dpo.reason == :undeclared_trade_basis
            @test r.turnover.dso.value == 29//3
        end
        @test r.turnover.dio.value == 29//3
        @test ismissing(r.turnover.cash_conversion_cycle_days.value)
    end
    for state in (:open, :reopened)
        @test evaluate(opening=balance(:opening; status=state)).provisional
        @test evaluate(closing=balance(:closing; status=state)).provisional
        @test evaluate(flows=flow(status=state)).provisional
    end
    # Non-calendar, cross-year and one-day observations use inclusive days only.
    for (start, finish, expected_days) in ((Date(2024,12,15), Date(2025,2,2), 50),
            (Date(2025,7,17), Date(2025,7,17), 1),
            (Date(2025,2,1), Date(2025,2,28), 28))
        r = evaluate(opening=balance(:opening; as_of=start-Day(1)),
            closing=balance(:closing; as_of=finish), flows=flow(; start, through=finish))
        @test r.period_days == expected_days
        @test r.turnover.dso.value == expected_days//3
        @test r.profitability.roa.value == 7//110
    end
    @test_throws ArgumentError context(basis=:recorded_income_expense)
    @test_throws ArgumentError context(basis=:revenue_only)
    @test_throws ArgumentError context(currency="pln")
    @test_throws ArgumentError context(scale=true)
    @test_throws ArgumentError context(scale=10)
    @test_throws ArgumentError context(entity="")
    @test_throws ArgumentError context(scope=" scope")
    @test_throws ArgumentError context(mapping="")
    @test_throws ArgumentError context(receivables_basis=:nominal)
    @test_throws ArgumentError balance(:closing; status=:approved)
    @test_throws ArgumentError BalanceSheetSnapshot(context(), Date(2024,2,29);
        source_ref=" ", period_status=:closed)
    @test_throws ArgumentError FinancialFlowPeriod(context(), Date(2024,2,1), Date(2024,2,29);
        source_ref="", period_status=:closed)
    @test_throws ArgumentError StatementAmount(missing; coverage=:complete)
    @test_throws ArgumentError StatementAmount(Int64(0); coverage=:unknown)
    @test_throws ArgumentError StatementAmount(Int64(1); coverage=:other)
    @test_throws MethodError StatementAmount(1.0; coverage=:complete)
    @test_throws MethodError StatementAmount(true; coverage=:complete)
    @test_throws ArgumentError balance(:closing; inventories=known(-1))
end

@testset "FIN-01-A / signed outcomes, denominator domains and wide exact arithmetic" begin
    # Negative equity and NWC are valid observed/derived quantities, but not a
    # meaningful positive equity denominator. Never infer debt from liabilities.
    c = balance(:closing; total_liabilities=known(1300), current_liabilities=known(550),
        noncurrent_liabilities=known(750), equity=known(-100), current_trade_payables=known(350))
    r = evaluate(closing=c)
    @test r.position.metrics.net_working_capital_minor.value == -50
    @test r.position.metrics.operating_working_capital_minor.value == -70
    @test r.position.metrics.debt_to_equity.reason == :nonpositive_denominator
    @test r.averages.equity_minor.value == 150
    @test r.profitability.roe.reason == :nonpositive_capital_endpoint
    @test r.profitability.roa.value == 7//110
    c = balance(:closing; total_liabilities=known(1450), current_liabilities=known(1250),
        noncurrent_liabilities=known(200), equity=known(-250))
    @test evaluate(closing=c).profitability.roce.reason == :nonpositive_capital_endpoint
    r = evaluate(closing=balance(:closing; current_liabilities=known(0),
        noncurrent_liabilities=known(750), current_trade_payables=known(0)))
    for k in (:current_ratio, :quick_ratio, :cash_ratio)
        @test getproperty(r.position.metrics,k).reason == :nonpositive_denominator
    end
    @test r.position.metrics.net_working_capital_minor.value == 500
    r = evaluate(flows=flow(operating_expenses=known(600), operating_profit=known(-100),
        profit_before_tax=known(-110), income_tax_expense=known(-20), net_profit=known(-90)))
    @test r.profitability.operating_margin.value == -5//24
    @test r.profitability.net_margin.value == -3//16
    @test r.profitability.roe.value == -18//85
    for denom in (0,-1)
        r = evaluate(flows=flow(credit_sales=known(denom), credit_sales_control=known(denom),
            net_sales=known(denom), other_operating_income=known(500-denom)))
        @test r.turnover.dso.reason == :nonpositive_flow
        @test r.turnover.receivables_turnover.reason == :nonpositive_flow
        @test r.profitability.net_margin.reason == :nonpositive_denominator
        @test r.profitability.roa.value == 7//110
    end
    for denom in (0,-1)
        r = evaluate(flows=flow(credit_purchases=known(denom), credit_purchases_control=known(denom),
            inventory_cost_expensed=known(denom), inventory_cost_control=known(denom)))
        @test r.turnover.dpo.reason == :nonpositive_flow
        @test r.turnover.dio.reason == :nonpositive_flow
        @test r.turnover.payables_turnover.reason == :nonpositive_flow
        @test r.turnover.inventory_turnover.reason == :nonpositive_flow
        @test r.turnover.dso.value == 29//3
        @test ismissing(r.turnover.cash_conversion_cycle_days.value)
    end
    r = evaluate(closing=balance(:closing; equity=known(0),
        total_liabilities=known(1200), noncurrent_liabilities=known(900)))
    @test r.position.metrics.liabilities_to_equity.reason == :nonpositive_denominator
    @test r.profitability.roe.reason == :nonpositive_capital_endpoint
    r = evaluate(opening=balance(:opening; inventories=known(0)),
        closing=balance(:closing; inventories=known(0)))
    @test r.turnover.dio.value == 0
    @test r.turnover.inventory_turnover.reason == :nonpositive_denominator
    @test r.turnover.cash_conversion_cycle_days.value == 29//12
    r = evaluate(flows=flow(credit_purchases=known(30), credit_purchases_control=known(30)))
    @test r.turnover.cash_conversion_cycle_days.value == -203//3

    # A half minor unit is retained; not rounded by either turnover or working capital.
    r = evaluate(opening=balance(:opening; inventories=known(0)),
        closing=balance(:closing; inventories=known(1)))
    @test r.averages.inventories_minor.value == 1//2
    @test r.turnover.dio.value == 29//660
    @test r.turnover.inventory_turnover.value == 660//1

    # Positive large values whose sums/products exceed Int64.
    m = typemax(Int64)
    function wide(as_of)
        BalanceSheetSnapshot(context(), as_of; source_ref="wide", period_status=:closed,
            total_assets=known(m), current_assets=known(m), noncurrent_assets=known(0),
            total_liabilities=known(0), current_liabilities=known(0),
            noncurrent_liabilities=known(0), equity=known(m),
            inventories=known(m), cash_and_equivalents=known(0),
            liquid_short_term_investments=known(0), current_trade_receivables=known(0),
            current_trade_payables=known(0), interest_bearing_debt=known(0))
    end
    r = evaluate(opening=wide(Date(2024,1,31)), closing=wide(Date(2024,2,29)),
        flows=flow(inventory_cost_expensed=known(m-1), inventory_cost_control=known(m-1)))
    @test r.averages.total_assets_minor.value == big(m)
    @test r.position.metrics.net_working_capital_minor.value == big(m)
    @test r.turnover.dio.value == (big(m)*29)//(big(m)-1)
    @test r.profitability.roa.value == big(70)//big(m)
    # Inconsistent wide identity must reject rather than wrap or round.
    @test_throws ArgumentError financial_position(balance(:closing; current_assets=known(m),
        noncurrent_assets=known(m), total_assets=known(m)))
    @test_throws ArgumentError evaluate(flows=flow(operating_income=known(m),
        net_sales=known(m), other_operating_income=known(0), operating_expenses=known(-1),
        operating_profit=known(m)))
end

@testset "FIN-01-A / independent small exact oracle" begin
    # Vary inventory, trade receivables and payables across both endpoints.
    # The reference uses the integer sum of endpoint balances, not the library
    # average, or its ratio/status functions.
    for i0 in (0,1,101), i1 in (0,2,99), r0 in (0,1,91), r1 in (0,2,107),
            p0 in (0,3,81), p1 in (0,4,103)
        opening = balance(:opening; inventories=known(i0), current_trade_receivables=known(r0),
            current_trade_payables=known(p0))
        closing = balance(:closing; inventories=known(i1), current_trade_receivables=known(r1),
            current_trade_payables=known(p1))
        out = evaluate(; opening, closing)
        dso = (big(29)*(r0+r1))//840
        dio = (big(29)*(i0+i1))//660
        dpo = (big(29)*(p0+p1))//720
        @test out.turnover.dso.value == dso
        @test out.turnover.dio.value == dio
        @test out.turnover.dpo.value == dpo
        @test out.turnover.cash_conversion_cycle_days.value == dso+dio-dpo
        @test out.position.metrics.operating_working_capital_minor.value == i1+r1-p1
        @test out.position.metrics.quick_ratio.value == (big(120)+r1)//300
        @test isequal(out.turnover.receivables_turnover.value,
            r0+r1 == 0 ? missing : big(840)//(r0+r1))
        @test isequal(out.turnover.inventory_turnover.value,
            i0+i1 == 0 ? missing : big(660)//(i0+i1))
        @test isequal(out.turnover.payables_turnover.value,
            p0+p1 == 0 ? missing : big(720)//(p0+p1))
    end
end

end # module
