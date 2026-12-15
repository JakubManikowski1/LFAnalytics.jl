using Dates: Date

@testset "Profitability - exact arithmetic and coverage" begin
    p = profitability_summary(Int64(5_500_000), Int64(4_700_000))
    @test p.result_minor == 800_000
    @test p.margin == 8//55
    @test p.markup == 8//47
    @test p.markup isa Rational{BigInt}
    @test financial_summary(Int64(5_500_000), Int64(4_700_000)) ==
        (revenue_minor=Int64(5_500_000), costs_minor=Int64(4_700_000),
         result_minor=Int64(800_000), margin=BigInt(8)//BigInt(55))

    loss = profitability_summary(Int64(100), Int64(150))
    @test loss.result_minor == -50
    @test loss.margin == -1//2
    @test loss.markup == -1//3
    reversal = profitability_summary(Int64(100), Int64(-20))
    @test reversal.result_minor == 120
    @test reversal.margin == 6//5
    @test ismissing(reversal.markup)
    zero_cost = profitability_summary(Int64(100), Int64(0))
    @test zero_cost.margin == 1
    @test ismissing(zero_cost.markup)
    zero_revenue = profitability_summary(Int64(0), Int64(100))
    @test zero_revenue.markup == -1
    @test ismissing(zero_revenue.margin)
    @test profitability_summary(Int64(-100), Int64(50)).markup == -3
    @test ismissing(profitability_summary(Int64(-100), Int64(50)).margin)
    @test profitability_summary(Int64(0), Int64(0)).result_minor == 0
    @test ismissing(profitability_summary(Int64(0), Int64(0)).markup)
    for (r,c) in ((missing, Int64(10)), (Int64(10), missing), (missing, missing))
        out = profitability_summary(r,c)
        @test all(ismissing, (out.result_minor, out.margin, out.markup))
    end
    @test profitability_summary(typemax(Int64), Int64(1)).markup ==
        (BigInt(typemax(Int64))-1)//BigInt(1)
    @test_throws OverflowError profitability_summary(typemax(Int64), Int64(-1))
    @test_throws OverflowError profitability_summary(typemin(Int64), Int64(1))
    @test_throws MethodError profitability_summary(1.0, 0.0)

    function totals(; r=Int64(100), c=Int64(80), rc=:complete, cc=:complete,
                    basis=:management_accrual, status=:closed, through=Date(2026,2,28))
        MonthlyTotals(Date(2026,2,1), through; currency="PLN", scale=2,
            basis, period_status=status, revenue_minor=r, costs_minor=c,
            revenue_coverage=rc, costs_coverage=cc)
    end
    t = totals()
    m = profitability_summary(t)
    @test m.result_minor == 20
    @test m.margin == 1//5
    @test m.markup == 1//4
    @test m.markup_reason == :ok
    @test m.currency == "PLN" && m.scale == 2 && m.basis == :management_accrual
    @test m.period_status == :closed
    @test isequal(m, profitability_summary(t))
    for x in (totals(rc=:partial), totals(cc=:partial), totals(c=missing, cc=:unknown))
        out = profitability_summary(x)
        @test all(ismissing, (out.result_minor, out.margin, out.markup))
        @test out.markup_reason == :incomplete_inputs
        @test isequal(out.revenue_minor, x.revenue_minor)
        @test isequal(out.costs_minor, x.costs_minor)
    end
    revenue_only = profitability_summary(totals(c=missing, cc=:unknown, basis=:revenue_only))
    @test revenue_only.markup_reason == :revenue_only
    @test ismissing(revenue_only.markup)
    @test profitability_summary(totals(c=Int64(0))).markup_reason == :nonpositive_costs
    @test profitability_summary(totals(c=Int64(-20))).markup_reason == :nonpositive_costs
    for status in (:open,:reopened)
        out = profitability_summary(totals(status=status, through=Date(2026,2,15)))
        @test out.period_status == status
        @test out.through == Date(2026,2,15)
        @test out.markup == 1//4
    end
end
