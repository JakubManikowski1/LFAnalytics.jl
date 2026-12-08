using Dates: Date, lastdayofmonth

function test_month(period::Date, r, c; through=lastdayofmonth(period),
                    currency="PLN", scale=2, basis=:recorded_income_expense,
                    status=:closed, rc=ismissing(r) ? :unknown : :complete,
                    cc=ismissing(c) ? :unknown : :complete)
    MonthlyTotals(period, through; currency, scale, basis, period_status=status,
                  revenue_minor=r, costs_minor=c,
                  revenue_coverage=rc, costs_coverage=cc)
end

@testset "Monthly totals - validation and coverage" begin
    p = Date(2026, 2, 1)
    closed = test_month(p, Int64(5_500_000), Int64(4_700_000))
    s = monthly_summary(closed)
    @test s.result_minor == 800_000
    @test s.margin == 8//55
    @test s.result_reason == :ok
    @test s.period_status == :closed
    @test s.through == Date(2026, 2, 28)
    partial = monthly_summary(test_month(p, Int64(55), Int64(12); cc=:partial))
    @test partial.costs_minor == 12
    @test partial.costs_coverage == :partial
    @test ismissing(partial.result_minor)
    @test ismissing(partial.margin)
    @test partial.result_reason == :incomplete_inputs
    @test monthly_summary(test_month(p, Int64(0), Int64(0))).result_minor == 0
    @test monthly_summary(test_month(p, Int64(0), Int64(0))).margin_reason == :nonpositive_revenue
    @test monthly_summary(test_month(p, Int64(100), Int64(-20))).result_minor == 120
    open = monthly_summary(test_month(p, Int64(100), Int64(80);
                           status=:open, through=Date(2026, 2, 7)))
    @test open.period_status == :open
    @test open.result_minor == 20
    @test open.margin == 1//5
    ro = monthly_summary(test_month(p, Int64(100), missing; basis=:revenue_only))
    @test ro.revenue_minor == 100
    @test ismissing(ro.result_minor)
    @test ro.result_reason == :revenue_only
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); basis=:revenue_only)
    @test_throws ArgumentError test_month(Date(2026, 2, 2), Int64(100), Int64(0))
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); through=Date(2026, 3, 1))
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); through=p)
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); currency="pln")
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); scale=-1)
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); scale=true)
    @test_throws ArgumentError test_month(p, missing, Int64(0); rc=:complete)
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); rc=:unknown)
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); rc=:invalid)
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); status=:approved)
    @test_throws ArgumentError test_month(p, Int64(100), Int64(0); basis=:cash)
    @test_throws OverflowError monthly_summary(test_month(p, typemax(Int64), Int64(-1)))
end

@testset "Month-on-month - exact changes and comparison guards" begin
    p = Date(2026, 1, 1)
    q = Date(2026, 2, 1)
    jan = test_month(p, Int64(5_000_000), Int64(4_000_000))
    feb = test_month(q, Int64(5_500_000), Int64(4_700_000))
    c = compare_months(feb, jan)
    @test c.status == :closed_periods
    @test c.revenue.delta_minor == 500_000
    @test c.revenue.relative_change == 1//10
    @test c.costs.delta_minor == 700_000
    @test c.costs.relative_change == 7//40
    @test c.result.delta_minor == -200_000
    @test c.result.relative_change == -1//5
    @test c.margin_change_pp == -60//11
    @test ismissing(compare_months(test_month(q, Int64(100), Int64(80); status=:open), jan).revenue.delta_minor)
    @test compare_months(feb, test_month(p, Int64(100), Int64(80); status=:reopened)).status == :not_closed
    cp = compare_months(test_month(q, Int64(100), Int64(80); cc=:partial), jan)
    @test cp.revenue.delta_minor == -4_999_900
    @test ismissing(cp.costs.delta_minor)
    @test ismissing(cp.result.relative_change)
    zero = compare_months(feb, test_month(p, Int64(0), Int64(0)))
    @test zero.revenue.delta_minor == 5_500_000
    @test ismissing(zero.revenue.relative_change)
    @test ismissing(zero.margin_change_pp)
    loss = compare_months(test_month(q, Int64(100), Int64(50)), test_month(p, Int64(100), Int64(150)))
    @test loss.result.delta_minor == 100
    @test ismissing(loss.result.relative_change)
    wide = compare_months(test_month(q, typemax(Int64), missing; basis=:revenue_only),
                          test_month(p, typemin(Int64), missing; basis=:revenue_only))
    @test wide.revenue.delta_minor == big(2)^64 - 1
    @test ismissing(wide.revenue.relative_change)
    @test_throws ArgumentError compare_months(jan, feb)
    @test_throws ArgumentError compare_months(test_month(Date(2026, 3, 1), Int64(100), Int64(0)), jan)
    @test_throws ArgumentError compare_months(test_month(q, Int64(100), Int64(0); currency="EUR"), jan)
    @test_throws ArgumentError compare_months(test_month(q, Int64(100), Int64(0); scale=3), jan)
    @test_throws ArgumentError compare_months(test_month(q, Int64(100), missing; basis=:revenue_only), jan)
    dec = test_month(Date(2025, 12, 1), Int64(100), Int64(80))
    @test compare_months(jan, dec).status == :closed_periods
end

@testset "Calendar YTD - gaps, provisional data and aggregation" begin
    p, q = Date(2026, 1, 1), Date(2026, 2, 1)
    jan = test_month(p, Int64(5_000_000), Int64(4_000_000))
    feb = test_month(q, Int64(5_500_000), Int64(4_700_000))
    s = year_to_date([feb, jan], q)
    @test s.status == :closed_periods
    @test s.revenue_minor == 10_500_000
    @test s.costs_minor == 8_700_000
    @test s.result_minor == 1_800_000
    @test s.margin == 6//35
    @test s.missing_periods == ()
    @test year_to_date([jan, feb], p).revenue_minor == 5_000_000
    gap = year_to_date([feb], q)
    @test gap.status == :missing_periods
    @test gap.missing_periods == (p,)
    @test ismissing(gap.revenue_minor)
    empty = year_to_date(MonthlyTotals[], q)
    @test empty.missing_periods == (p, q)
    @test ismissing(empty.through)
    @test ismissing(empty.result_minor)
    partial = year_to_date([jan, test_month(q, Int64(100), Int64(50); cc=:partial)], q)
    @test partial.revenue_minor == 5_000_100
    @test ismissing(partial.costs_minor)
    @test ismissing(partial.result_minor)
    provisional = year_to_date([jan, test_month(q, Int64(100), Int64(50);
                                                status=:open, through=q)], q)
    @test provisional.status == :provisional_period
    @test provisional.through == q
    @test provisional.result_minor == 1_000_050
    blocked = year_to_date([test_month(p, Int64(100), Int64(50); status=:reopened), feb], q)
    @test blocked.status == :prior_period_not_closed
    @test ismissing(blocked.revenue_minor)
    ro = year_to_date([test_month(p, Int64(100), missing; basis=:revenue_only),
                       test_month(q, Int64(200), missing; basis=:revenue_only)], q)
    @test ro.revenue_minor == 300
    @test ismissing(ro.result_minor)
    @test_throws ArgumentError year_to_date([jan, jan, feb], q)
    @test_throws ArgumentError year_to_date([jan, test_month(q, Int64(100), Int64(50); currency="EUR")], q)
    @test_throws ArgumentError year_to_date([jan], Date(2026, 1, 2))
    @test_throws OverflowError year_to_date([test_month(p, typemax(Int64), missing; basis=:revenue_only),
                                             test_month(q, Int64(1), missing; basis=:revenue_only)], q)
end
