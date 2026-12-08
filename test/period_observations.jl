using Dates: Date, lastdayofmonth
using LFAnalytics: MonthlyTotals, period_observations

@testset "Period observations - three-valued arithmetic facts" begin
    p,q = Date(2026,1,1),Date(2026,2,1)
    function mon(d,r,c; through=lastdayofmonth(d),status=:closed,
            rc=:complete,cc=ismissing(c) ? :unknown : :complete,basis=:recorded_income_expense,currency="PLN")
        MonthlyTotals(d,through;currency,scale=2,basis,period_status=status,
            revenue_minor=ismissing(r) ? missing : Int64(r),costs_minor=ismissing(c) ? missing : Int64(c),
            revenue_coverage=rc,costs_coverage=cc)
    end
    a,b = mon(p,5_000_000,4_000_000),mon(q,5_500_000,4_700_000)
    o=period_observations(b,a)
    @test o.period==q
    @test o.comparison_status==:closed_periods
    @test o.negative_result===false
    @test o.revenue_decreased===false
    @test o.result_decreased===true
    @test o.cost_growth_exceeds_revenue===true
    @test o.margin_decreased===true
    @test o.margin_change_pp==-60//11
    @test o.revenue_growth==1//10
    @test o.cost_growth==7//40
    @test o.result_delta_minor==-200_000
    @test o.recorded_result_minor==800_000
    @test period_observations(mon(q,100,150)).negative_result===true
    @test period_observations(mon(q,0,0)).negative_result===false
    @test ismissing(period_observations(mon(q,100,missing)).negative_result)
    @test ismissing(period_observations(mon(q,100,150;cc=:partial)).negative_result)
    @test ismissing(period_observations(b).result_decreased)
    @test period_observations(b).comparison_status==:missing_previous
    @test period_observations(mon(q,90,90),mon(p,100,100)).revenue_decreased===true
    @test period_observations(mon(q,80,90),mon(p,100,100)).cost_growth_exceeds_revenue===false
    @test period_observations(mon(q,120,110),mon(p,100,100)).cost_growth_exceeds_revenue===false
    @test ismissing(period_observations(mon(q,100,100),mon(p,0,100)).cost_growth_exceeds_revenue)
    @test ismissing(period_observations(mon(q,100,100),mon(p,100,-10)).cost_growth_exceeds_revenue)
    @test ismissing(period_observations(mon(q,0,100),mon(p,100,100)).margin_decreased)
    live=period_observations(mon(q,10,20;status=:open,through=q),a)
    @test live.negative_result===true
    @test live.period_status==:open
    @test live.comparison_status==:not_closed
    @test ismissing(live.result_decreased)
    @test ismissing(live.margin_decreased)
    @test period_observations(mon(q,10,20;status=:reopened),a).comparison_status==:not_closed
    ry=period_observations(mon(q,80,missing;basis=:revenue_only),mon(p,100,missing;basis=:revenue_only))
    @test ry.revenue_decreased===true
    @test ismissing(ry.negative_result)
    @test ismissing(ry.cost_growth_exceeds_revenue)
    @test ismissing(ry.result_decreased)
    @test_throws ArgumentError period_observations(b,b)
    @test_throws ArgumentError period_observations(mon(q,100,10;currency="EUR"),a)
    @test_throws ArgumentError period_observations(mon(q,100,missing;basis=:revenue_only),a)
end
