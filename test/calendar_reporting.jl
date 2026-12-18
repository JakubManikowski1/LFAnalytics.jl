using Dates: Date, lastdayofmonth

@testset "Calendar reporting - independent exact reference" begin
    # Raw synthetic monthly amounts vary by both year and month. The reference
    # below sums explicit source values and never calls a production aggregator.
    raw_revenue(y, m) = Int64(10000 + 437 * (y - 2023) + 71 * m)
    raw_costs(y, m) = Int64(8000 - 97 * (y - 2023) + 53 * m)
    months = [test_month(Date(y, m, 1), raw_revenue(y, m), raw_costs(y, m))
              for y in 2023:2026 for m in 1:12]
    for (window, last_months) in ((:month, 1:12), (:quarter, 3:3:12),
                                  (:year, 12:12), (:ytd, 1:12))
        for m in last_months
            start = window == :month ? m : window == :quarter ? m-2 : 1
            r = year_over_year(reverse(months), Date(2026, m, 1); window)
            a = sum(raw_revenue(2026, i) for i in start:m)
            b = sum(raw_revenue(2025, i) for i in start:m)
            k = sum(raw_costs(2026, i) for i in start:m)
            l = sum(raw_costs(2025, i) for i in start:m)
            c = r.comparison
            @test r.window == window
            @test r.current.start_month == Date(2026, start, 1)
            @test r.current.end_month == Date(2026, m, 1)
            @test r.previous.start_month == Date(2025, start, 1)
            @test r.previous.end_month == Date(2025, m, 1)
            @test r.current.status == r.previous.status == :closed_periods
            @test r.current.period_status == :closed
            @test r.current.revenue_coverage == r.current.costs_coverage == :complete
            @test r.current.missing_periods == ()
            @test r.current.through == lastdayofmonth(Date(2026, m, 1))
            @test (r.current.revenue_minor, r.current.costs_minor, r.current.result_minor) == (a,k,a-k)
            @test (r.previous.revenue_minor, r.previous.costs_minor, r.previous.result_minor) == (b,l,b-l)
            @test r.current.margin == (a-k)//a
            @test r.previous.margin == (b-l)//b
            @test c.status == :closed_periods
            @test c.revenue.delta_minor == a-b
            @test c.costs.delta_minor == k-l
            @test c.result.delta_minor == (a-k)-(b-l)
            @test c.revenue.relative_change == (a-b)//b
            @test c.costs.relative_change == (k-l)//l
            @test c.result.relative_change == ((a-k)-(b-l))//(b-l)
            @test c.margin_change_pp == 100*((a-k)//a-(b-l)//b)
            @test c.bridge.revenue_effect_minor == a-b
            @test c.bridge.cost_effect_minor == l-k
            @test c.bridge.result_delta_minor == (a-k)-(b-l)
            @test c.bridge.residual_minor == 0
            @test c.result.delta_minor isa BigInt
            @test c.observations.negative_result === false
            @test c.observations.result_decreased === false
            @test c.observations.revenue_decreased === false
            @test c.observations.cost_growth_exceeds_revenue === false
            @test c.observations.margin_decreased === false
            @test isequal(r, year_over_year(months, Date(2026, m, 1); window))
            if window == :ytd
                legacy = year_to_date(months, Date(2026, m, 1))
                @test r.current.revenue_minor == legacy.revenue_minor
                @test r.current.costs_minor == legacy.costs_minor
                @test r.current.result_minor == legacy.result_minor
                @test r.current.margin == legacy.margin
            end
        end
    end
    report = multi_year_report(reverse(months), 2023, Date(2026,12,1))
    @test report.window == :year
    @test report.first_year == 2023
    @test report.end_period == Date(2026,12,1)
    @test [row.year for row in report.rows] == [2023,2024,2025,2026]
    @test report.rows[1].comparison === nothing
    for (i,y) in enumerate(2023:2026)
        row = report.rows[i]
        @test row.summary.revenue_minor == sum(raw_revenue(y,m) for m in 1:12)
        @test row.summary.costs_minor == sum(raw_costs(y,m) for m in 1:12)
        if i > 1
            @test row.comparison.revenue.delta_minor == 12*437
            @test row.comparison.costs.delta_minor == -12*97
            @test row.comparison.bridge.result_delta_minor == 12*(437+97)
        end
    end
    @test isequal(report, multi_year_report(months, 2023, Date(2026,12,1)))
    @test isequal(report.rows[end].comparison,
        year_over_year(months,Date(2026,12,1);window=:year).comparison)
    @test length(multi_year_report(months,2026,Date(2026,12,1)).rows) == 1

    # A general contiguous window can cross a calendar-year boundary.
    s = calendar_period_summary(months, Date(2025,12,1), Date(2026,2,1))
    @test s.revenue_minor == raw_revenue(2025,12)+raw_revenue(2026,1)+raw_revenue(2026,2)
    @test s.result_minor == s.revenue_minor-s.costs_minor
    @test s.period_status == :closed
    @test s.currency == "PLN" && s.scale == 2 && s.basis == :recorded_income_expense
    legacy = year_to_date(months,Date(2026,1,1))
    @test keys(legacy) == (:period,:status,:missing_periods,:through,:currency,:scale,
                          :basis,:revenue_minor,:costs_minor,:result_minor,:margin)
end

@testset "Calendar reporting - gaps, pre-activity and independent coverage" begin
    p,q = Date(2025,1,1),Date(2026,1,1)
    a = test_month(p,Int64(100),Int64(60))
    b = test_month(q,Int64(150),Int64(90))
    gap = year_over_year([b],q)
    @test gap.previous.status == :missing_periods
    @test gap.previous.missing_periods == (p,)
    @test ismissing(gap.previous.period_status)
    @test ismissing(gap.previous.through)
    @test gap.previous.revenue_coverage == gap.previous.costs_coverage == :unknown
    @test gap.comparison.status == :missing_periods
    @test ismissing(gap.comparison.revenue.delta_minor)
    @test ismissing(gap.comparison.bridge.residual_minor)
    @test ismissing(gap.comparison.observations.revenue_decreased)
    @test gap.comparison.observations.negative_result === false
    @test gap.current.revenue_minor == 150
    empty = year_over_year(MonthlyTotals[],q)
    @test empty.current.missing_periods == (q,)
    @test ismissing(empty.current.currency)
    @test ismissing(empty.comparison.result.relative_change)

    # A whole missing middle year remains in the sequence; no skipping it.
    distant = test_month(Date(2027,1,1),Int64(250),Int64(140))
    report = multi_year_report([a,distant],2025,Date(2027,1,1);window=:month)
    @test [x.year for x in report.rows] == [2025,2026,2027]
    @test report.rows[2].summary.status == :missing_periods
    @test report.rows[3].comparison.status == :missing_periods
    @test ismissing(report.rows[3].comparison.revenue.delta_minor)

    feb = test_month(Date(2026,2,1),Int64(200),Int64(100))
    g = calendar_period_summary([feb],q,Date(2026,2,1))
    @test g.status == :missing_periods
    @test g.missing_periods == (q,)
    @test g.revenue_coverage == :partial
    @test g.costs_coverage == :partial
    @test ismissing(g.revenue_minor)
    @test ismissing(g.costs_minor)
    # Only the caller's explicit complete zero may represent verified pre-activity.
    zero = test_month(q,Int64(0),Int64(0))
    z = calendar_period_summary([zero,feb],q,Date(2026,2,1))
    @test z.status == :closed_periods
    @test z.revenue_minor == 200
    @test z.costs_minor == 100
    @test z.margin == 1//2

    partial = test_month(q,Int64(150),Int64(90);cc=:partial)
    r = year_over_year([partial,a],q)
    @test r.current.costs_coverage == :partial
    @test ismissing(r.current.costs_minor)
    @test ismissing(r.current.result_minor)
    @test r.comparison.revenue.delta_minor == 50
    @test r.comparison.revenue.relative_change == 1//2
    @test ismissing(r.comparison.costs.delta_minor)
    @test ismissing(r.comparison.bridge.cost_effect_minor)
    @test r.comparison.bridge.revenue_effect_minor == 50
    @test ismissing(r.comparison.bridge.result_delta_minor)
    @test ismissing(r.comparison.bridge.residual_minor)
    @test ismissing(r.comparison.observations.negative_result)
    @test ismissing(r.comparison.observations.cost_growth_exceeds_revenue)
    only_costs = year_over_year([a,test_month(q,missing,Int64(50))],q)
    @test only_costs.current.revenue_coverage == :unknown
    @test only_costs.comparison.costs.delta_minor == -10
    @test only_costs.comparison.bridge.cost_effect_minor == 10
    @test ismissing(only_costs.comparison.revenue.delta_minor)
    ro = year_over_year([test_month(p,Int64(90),missing;basis=:revenue_only),
                         test_month(q,Int64(120),missing;basis=:revenue_only)],q)
    @test ro.current.basis == :revenue_only
    @test ro.current.costs_coverage == :unknown
    @test ro.comparison.revenue.delta_minor == 30
    @test ro.comparison.revenue.relative_change == 1//3
    @test ismissing(ro.comparison.result.delta_minor)
    @test ismissing(ro.comparison.margin_change_pp)
end

@testset "Calendar reporting - comparable provisional and leap windows" begin
    p,q = Date(2023,2,1),Date(2024,2,1)
    a,b = test_month(p,Int64(100),Int64(60)),test_month(q,Int64(200),Int64(150))
    leap = year_over_year([a,b],q)
    @test leap.previous.through == Date(2023,2,28)
    @test leap.current.through == Date(2024,2,29)
    @test leap.comparison.status == :closed_periods
    @test leap.comparison.revenue.delta_minor == 100
    @test leap.comparison.margin_change_pp == -15

    for status in (:open,:reopened)
        before = test_month(p,Int64(100),Int64(60);status,through=Date(2023,2,10))
        after = test_month(q,Int64(120),Int64(80);status,through=Date(2024,2,10))
        provisional = year_over_year([before,after],q)
        @test provisional.current.status == provisional.previous.status == :provisional_period
        @test provisional.current.period_status == status
        @test provisional.comparison.status == :provisional_periods
        @test provisional.comparison.revenue.delta_minor == 20
        @test provisional.comparison.result.delta_minor == 0
        @test provisional.comparison.bridge.residual_minor == 0
        @test provisional.comparison.observations.cost_growth_exceeds_revenue === true
        @test provisional.comparison.observations.margin_decreased === true
        # The existing MoM contract remains closed-only.
        previous_jan = test_month(Date(2024,1,1),Int64(100),Int64(60))
        @test compare_months(after,previous_jan).status == :not_closed
        different = test_month(q,Int64(120),Int64(80);status,through=Date(2024,2,11))
        mismatch = year_over_year([before,different],q)
        @test mismatch.comparison.status == :cutoff_mismatch
        @test ismissing(mismatch.comparison.revenue.delta_minor)
        @test ismissing(mismatch.comparison.observations.margin_decreased)
        @test mismatch.current.revenue_minor == 120
        @test year_over_year([a,after],q).comparison.status == :period_status_mismatch
    end
    open_p = test_month(p,Int64(100),Int64(60);status=:open,through=Date(2023,2,28))
    open_q = test_month(q,Int64(120),Int64(80);status=:open,through=Date(2024,2,29))
    @test year_over_year([open_p,open_q],q).comparison.status == :cutoff_mismatch
    reopened_q = test_month(q,Int64(120),Int64(80);status=:reopened,through=Date(2024,2,28))
    @test year_over_year([open_p,reopened_q],q).comparison.status == :period_status_mismatch

    # All prior nominal months have closed, and both terminal March cutoffs
    # are the 15th; a leap day in a completed February does not shift YTD.
    jan = [test_month(Date(y,1,1),Int64(100),Int64(70)) for y in (2023,2024)]
    mar = [test_month(Date(y,3,1),Int64(300),Int64(100);
                      status=:open,through=Date(y,3,15)) for y in (2023,2024)]
    months = vcat(jan,[a,b],mar)
    ytd = year_over_year(months,Date(2024,3,1);window=:ytd)
    @test ytd.comparison.status == :provisional_periods
    @test ytd.current.revenue_minor == 600
    @test ytd.previous.revenue_minor == 500
    @test ytd.comparison.revenue.delta_minor == 100
    @test ytd.comparison.bridge.residual_minor == 0
    @test isequal(year_over_year(months,Date(2024,3,1);window=:quarter).comparison,ytd.comparison)
    blocked = year_over_year(vcat(jan,[a,open_q],mar),Date(2024,3,1);window=:ytd)
    @test blocked.current.status == :prior_period_not_closed
    @test blocked.comparison.status == :prior_period_not_closed
    @test ismissing(blocked.current.revenue_minor)
    @test ismissing(blocked.comparison.revenue.delta_minor)
    @test ismissing(blocked.comparison.bridge.residual_minor)
end

@testset "Calendar reporting - exact signed arithmetic and contract guards" begin
    p,q = Date(2025,1,1),Date(2026,1,1)
    a,b = test_month(p,Int64(100),Int64(150)),test_month(q,Int64(120),Int64(-20))
    r = year_over_year([a,b],q)
    @test r.comparison.bridge.revenue_effect_minor == 20
    @test r.comparison.bridge.cost_effect_minor == 170
    @test r.comparison.result.delta_minor == 190
    @test ismissing(r.comparison.result.relative_change)
    @test r.comparison.bridge.residual_minor == 0
    @test r.comparison.margin_change_pp == 500//3
    @test r.comparison.observations.result_decreased === false
    @test r.comparison.observations.cost_growth_exceeds_revenue === false
    z = year_over_year([test_month(p,Int64(0),Int64(0)),b],q)
    @test z.comparison.revenue.delta_minor == 120
    @test ismissing(z.comparison.revenue.relative_change)
    @test ismissing(z.comparison.margin_change_pp)
    @test z.comparison.bridge.residual_minor == 0
    wide = year_over_year([test_month(p,typemin(Int64),Int64(0)),
                           test_month(q,typemax(Int64),Int64(0))],q)
    @test wide.comparison.revenue.delta_minor == big(2)^64-1
    @test wide.comparison.result.delta_minor == big(2)^64-1
    @test wide.comparison.bridge.residual_minor == 0
    @test ismissing(wide.comparison.revenue.relative_change)
    feb = Date(2026,2,1)
    @test_throws OverflowError calendar_period_summary(
        [test_month(q,typemax(Int64),Int64(0)),test_month(feb,Int64(1),Int64(0))],q,feb)
    @test_throws OverflowError year_over_year([a,test_month(q,typemax(Int64),Int64(-1))],q)
    @test_throws ArgumentError year_over_year([a,b,b],q)
    @test_throws ArgumentError calendar_period_summary([a,b],q,p)
    @test_throws ArgumentError calendar_period_summary([a,b],q,Date(2026,1,2))
    @test_throws ArgumentError year_over_year([a,b],Date(2026,1,2))
    @test_throws ArgumentError year_over_year([a,b],q;window=:year)
    @test_throws ArgumentError year_over_year([a,b],q;window=:quarter)
    @test_throws ArgumentError year_over_year([a,b],q;window=:fiscal)
    @test_throws ArgumentError multi_year_report([a,b],2027,q;window=:month)
    @test_throws ArgumentError multi_year_report([a,b],true,q;window=:month)
    for wrong in (test_month(q,Int64(120),Int64(90);currency="EUR"),
                  test_month(q,Int64(120),Int64(90);scale=3),
                  test_month(q,Int64(120),Int64(90);basis=:management_accrual))
        @test_throws ArgumentError year_over_year([a,wrong],q)
    end
    # Reject incompatible histories even across an entirely missing year.
    wrong = test_month(Date(2027,1,1),Int64(120),Int64(90);currency="EUR")
    @test_throws ArgumentError multi_year_report([a,wrong],2025,Date(2027,1,1);window=:month)
    # Out-of-window rows do not participate or create false duplicates.
    unused = test_month(feb,Int64(1),Int64(1);currency="USD")
    @test isequal(year_over_year([a,b,unused,unused],q),year_over_year([a,b],q))
end
