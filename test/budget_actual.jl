using Dates: Date, lastdayofmonth

@testset "Budget vs actual - exact monthly comparison" begin
    p = Date(2026, 1, 1)
    function actual(r, c; period=p, through=lastdayofmonth(period), currency="PLN",
                    scale=2, basis=:management_accrual, period_status=:closed,
                    revenue_coverage=ismissing(r) ? :unknown : :complete,
                    costs_coverage=ismissing(c) ? :unknown : :complete)
        MonthlyTotals(period, through; currency, scale, basis, period_status,
                      revenue_minor=r, costs_minor=c, revenue_coverage, costs_coverage)
    end
    function budget(r, c; period=p, budget_version="v1", currency="PLN",
                    scale=2, basis=:management_accrual)
        MonthlyBudget(period; budget_version, currency, scale, basis,
                      revenue_minor=r, costs_minor=c)
    end
    a = actual(Int64(110_000), Int64(85_000))
    b = budget(Int64(100_000), Int64(80_000))
    v = budget_variance(a, b)
    @test v.status == :complete
    @test v.budget_version == "v1"
    @test v.period == p
    @test v.through == lastdayofmonth(p)
    @test v.currency == "PLN"
    @test v.scale == 2
    @test v.basis == :management_accrual
    @test v.period_status == :closed
    @test v.revenue_coverage == v.costs_coverage == :complete
    @test v.revenue == (actual_minor=110_000, budget_minor=100_000, reason=:ok,
                        delta_minor=10_000, relative_change=1//10,
                        result_effect_minor=10_000)
    @test v.costs.delta_minor == 5_000
    @test v.costs.relative_change == 1//16
    @test v.costs.result_effect_minor == -5_000
    @test v.result.actual_minor == 25_000
    @test v.result.budget_minor == 20_000
    @test v.result.delta_minor == 5_000
    @test v.result.relative_change == 1//4
    @test v.result.result_effect_minor == 5_000
    @test v.residual_minor == 0
    @test v.result.delta_minor isa BigInt
    @test v.revenue.relative_change isa Rational{BigInt}
    revised = budget_variance(a, budget(Int64(120_000), Int64(85_000); budget_version="v2"))
    @test revised.budget_version == "v2"
    @test revised.result.delta_minor == -10_000
    @test v.budget_version == "v1"

    @testset "Validation and coverage" begin
        for bad in (budget(Int64(1), Int64(2); period=Date(2026, 2, 1)),
                    budget(Int64(1), Int64(2); currency="EUR"),
                    budget(Int64(1), Int64(2); scale=0),
                    budget(Int64(1), Int64(2); basis=:recorded_income_expense))
            @test_throws ArgumentError budget_variance(a, bad)
        end
        @test_throws ArgumentError budget(Int64(1), Int64(2); period=Date(2026, 1, 2))
        @test_throws ArgumentError budget(Int64(1), Int64(2); budget_version=" \t")
        @test_throws ArgumentError budget(Int64(1), Int64(2); currency="pln")
        @test_throws ArgumentError budget(Int64(1), Int64(2); scale=true)
        @test_throws ArgumentError budget(Int64(1), Int64(2); scale=10)
        @test_throws ArgumentError budget(Int64(1), Int64(2); basis=:unknown)
        @test_throws ArgumentError budget(Int64(1), Int64(0); basis=:revenue_only)
        for status in (:open, :reopened)
            for cutoff in (Date(2026, 1, 15), lastdayofmonth(p))
                out = budget_variance(actual(Int64(100), Int64(50);
                                             period_status=status, through=cutoff), b)
                @test out.status == :not_closed
                @test out.through == cutoff
                @test out.result.actual_minor == 50
                @test out.result.budget_minor == 20_000
                for m in (out.revenue, out.costs, out.result)
                    @test m.reason == :not_closed
                    @test ismissing(m.delta_minor)
                    @test ismissing(m.relative_change)
                    @test ismissing(m.result_effect_minor)
                end
                @test ismissing(out.residual_minor)
            end
        end
        for coverage in (:unknown, :partial), side in (:revenue, :costs)
            observed = coverage == :unknown ? missing : Int64(10)
            ac = side == :revenue ?
                actual(observed, Int64(5); revenue_coverage=coverage) :
                actual(Int64(5), observed; costs_coverage=coverage)
            out = budget_variance(ac, b)
            unavailable, available = side == :revenue ?
                (out.revenue, out.costs) : (out.costs, out.revenue)
            @test out.status == :incomplete_inputs
            @test isequal(unavailable.actual_minor, observed)
            @test unavailable.reason == :incomplete_inputs
            @test ismissing(unavailable.delta_minor)
            @test available.reason == :ok
            @test ismissing(out.result.actual_minor)
            @test ismissing(out.result.delta_minor)
            @test ismissing(out.residual_minor)
        end
        for plan in (budget(missing, Int64(0)), budget(Int64(0), missing))
            out = budget_variance(a, plan)
            @test out.status == :incomplete_inputs
            @test ismissing(out.result.budget_minor)
            @test ismissing(out.result.delta_minor)
            @test ismissing(out.residual_minor)
            @test count(m -> m.reason == :ok, (out.revenue, out.costs)) == 1
        end
        only = budget_variance(actual(Int64(100), missing; basis=:revenue_only),
                               budget(Int64(80), missing; basis=:revenue_only))
        @test only.status == :revenue_only
        @test only.revenue.delta_minor == 20
        @test only.costs.reason == :revenue_only
        @test only.result.reason == :revenue_only
        @test ismissing(only.result.delta_minor)
        @test ismissing(only.residual_minor)
        @test budget_variance(actual(Int64(0), Int64(0)),
                              budget(Int64(0), Int64(0))).status == :complete
    end

    @testset "Signed amounts, wide arithmetic and independent reconciliation" begin
        for ar in Int64[-10, 0, 20], ac in Int64[-5, 0, 30],
            br in Int64[-10, 0, 20], bc in Int64[-5, 0, 30]
            out = budget_variance(actual(ar, ac), budget(br, bc))
            @test out.status == :complete
            @test out.revenue.result_effect_minor == ar - br
            @test out.costs.result_effect_minor == bc - ac
            @test out.result.delta_minor == (ar - ac) - (br - bc)
            @test out.residual_minor == 0
            @test isequal(out.revenue.relative_change, br > 0 ? (ar-br)//br : missing)
            @test isequal(out.costs.relative_change, bc > 0 ? (ac-bc)//bc : missing)
            @test isequal(out.result.relative_change,
                          br-bc > 0 ? ((ar-ac)-(br-bc))//(br-bc) : missing)
        end
        hi, lo = typemax(Int64), typemin(Int64)
        out = budget_variance(actual(hi, lo), budget(lo, hi))
        width = BigInt(hi) - BigInt(lo)
        @test out.result.actual_minor == width
        @test out.result.budget_minor == -width
        @test out.result.delta_minor == 2 * width
        @test out.revenue.result_effect_minor == width
        @test out.costs.result_effect_minor == width
        @test out.residual_minor == 0
        @test ismissing(out.result.relative_change)
    end
end
