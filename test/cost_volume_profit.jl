using Test
using LFAnalytics

@testset "Cost-volume-profit" begin
    @testset "Contribution, break-even and target in one horizon" begin
        # 400 units sold at 100.00 each, variable cost 70.00, fixed costs 10,000.00.
        terms = (; unit_price_minor=10_000, unit_variable_cost_minor=7_000)
        cm = contribution_margin(4_000_000, 2_800_000)
        @test cm.contribution_minor == 1_200_000
        @test cm.ratio == 3//10
        @test cm.percent == 30
        @test cm.ratio isa Rational{BigInt}
        @test cm.contribution_reason == cm.ratio_reason == :ok

        units = break_even_units(1_000_000; terms...)
        sales = break_even_sales(1_000_000; contribution_ratio=cm.ratio)
        @test units.reason == sales.reason == :ok
        @test units.unit_contribution_minor == 3_000
        @test units.exact_units == 1000//3
        @test units.minimum_units == 334
        @test sales.exact_sales_minor == 10_000_000//3
        @test sales.minimum_sales_minor == 3_333_334
        @test units.minimum_units * terms.unit_price_minor == 3_340_000
        @test sales.exact_sales_minor == units.exact_units * terms.unit_price_minor

        exact = margin_of_safety(400, units.exact_units)
        discrete = margin_of_safety(400, units.minimum_units)
        value = margin_of_safety(4_000_000, sales.exact_sales_minor)
        @test exact.absolute == 200//3
        @test value.absolute == 2_000_000//3
        @test exact.ratio == value.ratio == 1//6
        @test exact.percent == 50//3
        @test discrete.absolute == 66
        @test discrete.ratio == 33//200
        @test discrete.percent == 33//2
        @test discrete.absolute_reason == discrete.ratio_reason == :ok

        q = target_profit_units(1_000_000, 200_000; terms...)
        s = target_profit_sales(1_000_000, 200_000; contribution_ratio=cm.ratio)
        @test q.exact_units == q.minimum_units == 400
        @test s.exact_sales_minor == s.minimum_sales_minor == 4_000_000
        @test units == target_profit_units(1_000_000, 0; terms...)
        @test sales == target_profit_sales(1_000_000, 0; contribution_ratio=cm.ratio)
    end

    @testset "Observed corrections, shortfalls and zero denominators" begin
        for revenue in (0, -10)
            cm = contribution_margin(revenue, 5)
            @test cm.contribution_minor == revenue - 5
            @test cm.contribution_reason == :ok
            @test cm.ratio_reason == :nonpositive_revenue
            @test ismissing(cm.ratio) && ismissing(cm.percent)
        end
        @test contribution_margin(100, 150).ratio == -1//2
        reversal = contribution_margin(100, -20)
        @test reversal.ratio == 6//5
        @test_throws DomainError break_even_sales(200; contribution_ratio=reversal.ratio)
        @test break_even_sales(20; contribution_ratio=1//1).exact_sales_minor == 20
        @test break_even_units(0; unit_price_minor=2, unit_variable_cost_minor=1).minimum_units == 0
        @test break_even_sales(0; contribution_ratio=1//3).minimum_sales_minor == 0
        for fixed in (0, 100), variable in (10, 11)
            q = break_even_units(fixed; unit_price_minor=10, unit_variable_cost_minor=variable)
            s = target_profit_sales(fixed, 20; contribution_ratio=(10-variable)//10)
            @test q.reason == s.reason == :nonpositive_contribution
            @test ismissing(q.exact_units) && ismissing(q.minimum_units)
            @test ismissing(s.exact_sales_minor) && ismissing(s.minimum_sales_minor)
        end
        low = margin_of_safety(3, 5)
        @test low.absolute == -2
        @test low.ratio == -2//3
        @test margin_of_safety(3, 3).percent == 0
        @test margin_of_safety(3, 0).percent == 100
        zero = margin_of_safety(0, 5)
        @test zero.absolute == -5
        @test zero.absolute_reason == :ok && zero.ratio_reason == :zero_actual
        @test ismissing(zero.ratio) && ismissing(zero.percent)
    end

    @testset "Missing inputs never become zero" begin
        for (x, y) in ((missing, 10), (10, missing), (missing, missing))
            cm = contribution_margin(x, y)
            @test all(ismissing, (cm.contribution_minor, cm.ratio, cm.percent))
            @test cm.contribution_reason == cm.ratio_reason == :incomplete_inputs
            mos = margin_of_safety(x, y)
            @test all(ismissing, (mos.absolute, mos.ratio, mos.percent))
            @test mos.absolute_reason == mos.ratio_reason == :incomplete_inputs
        end
        for (f, t, p, v) in ((missing, 0, 8, 3), (10, missing, 8, 3),
                              (10, 0, missing, 3), (10, 0, 8, missing))
            q = target_profit_units(f, t; unit_price_minor=p, unit_variable_cost_minor=v)
            @test q.reason == :incomplete_inputs
            @test ismissing(q.exact_units) && ismissing(q.minimum_units)
            @test isequal(q.unit_contribution_minor, ismissing(p) || ismissing(v) ? missing : 5)
        end
        for (f, t, c) in ((missing, 0, 1//2), (10, missing, 1//2), (10, 5, missing))
            s = target_profit_sales(f, t; contribution_ratio=c)
            @test s.reason == :incomplete_inputs
            @test ismissing(s.exact_sales_minor) && ismissing(s.minimum_sales_minor)
        end
    end

    @testset "Exact arithmetic and invalid planning assumptions" begin
        hi = typemax(Int64)
        @test_throws OverflowError contribution_margin(hi, -1)
        @test_throws OverflowError contribution_margin(typemin(Int64), 1)
        u = target_profit_units(hi, hi; unit_price_minor=2, unit_variable_cost_minor=1)
        @test u.minimum_units isa BigInt
        @test u.minimum_units == 2 * BigInt(hi)
        s = target_profit_sales(hi, hi; contribution_ratio=1//hi)
        @test s.exact_sales_minor isa Rational{BigInt}
        @test s.minimum_sales_minor == 2 * BigInt(hi)^2
        @test margin_of_safety(hi, s.minimum_sales_minor).absolute == BigInt(hi) - 2 * BigInt(hi)^2
        @test margin_of_safety(3//2, 1//3).ratio == 7//9
        @test_throws DomainError break_even_sales(-1; contribution_ratio=1//2)
        @test_throws DomainError target_profit_sales(10, -1; contribution_ratio=1//2)
        @test_throws DomainError target_profit_units(10, -1; unit_price_minor=2, unit_variable_cost_minor=1)
        @test_throws DomainError break_even_units(0; unit_price_minor=-1, unit_variable_cost_minor=0)
        @test_throws DomainError break_even_units(0; unit_price_minor=1, unit_variable_cost_minor=-1)
        @test_throws DomainError break_even_sales(0; contribution_ratio=1//0)
        @test_throws DomainError margin_of_safety(4, 1//0)
        @test_throws DomainError margin_of_safety(-1, 0)
        @test_throws DomainError margin_of_safety(0, -1)
        @test_throws MethodError contribution_margin(1.0, 0)
        @test_throws MethodError contribution_margin(true, 0)
        @test_throws MethodError margin_of_safety(1.5, 1)
        @test_throws TypeError break_even_sales(10; contribution_ratio=0.5)
        @test_throws TypeError break_even_units(10; unit_price_minor=true, unit_variable_cost_minor=0)
    end

    @testset "Minimum sales by independent enumeration" begin
        # Search the profit inequality directly. No use of the threshold formulas
        # or rounding helpers to generate expected answers.
        for (fixed, target) in ((0, 0), (0, 3), (1, 0), (7, 0), (7, 4), (13, 6))
            for (price, cost) in ((1, 0), (5, 2), (6, 5), (11, 4), (20, 17))
                terms = (; unit_price_minor=price, unit_variable_cost_minor=cost)
                c = contribution_margin(price, cost).ratio
                q = target_profit_units(fixed, target; terms...)
                s = target_profit_sales(fixed, target; contribution_ratio=c)
                first_units = first(n for n in 0:200 if n*price - n*cost - fixed >= target)
                first_sales = first(r for r in 0:200 if r - r*(cost//price) - fixed >= target)
                @test q.minimum_units == first_units
                @test s.minimum_sales_minor == first_sales
                @test q.exact_units * price == s.exact_sales_minor
            end
        end
    end
end
