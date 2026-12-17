using Dates: Date, Month, month, lastdayofmonth

@testset "Seasonality - exact additive reference, coverage and stability" begin
    start = Date(2020,1,1)
    seasonal = collect(-55:10:55)
    function point(i,v; first_period=start, period=first_period+Month(i-1),
                   through=lastdayofmonth(period), metric_id="net-revenue", currency="PLN",
                   scale=2, period_status=:closed,
                   coverage=ismissing(v) ? :unknown : :complete)
        MonthlyForecastPoint(period,through; metric_id,currency,scale,period_status,
            value_minor=ismissing(v) ? missing : Int64(v),coverage)
    end
    linear(i) = 1000+10*i
    function modelseries(n; first_period=start, factor=i->1, trend=linear)
        [point(i,trend(i)+factor(i)*seasonal[month(first_period+Month(i-1))];
               first_period) for i in 1:n]
    end

    @testset "Minimum history, linear trend and arbitrary calendar alignment" begin
        for (n,first_period) in ((48,start),(49,Date(2019,11,1)),(60,start),(72,Date(2020,2,1)))
            x = modelseries(n; first_period)
            input = reverse(x)
            original = copy(input)
            s = monthly_seasonality(input; shift_tolerance_minor=Int64(0))
            @test input == original
            @test isequal(s,monthly_seasonality(x; shift_tolerance_minor=Int64(0)))
            @test s.status == :computed
            @test (s.metric_id,s.currency,s.scale) == ("net-revenue","PLN",2)
            @test (s.history_start,s.history_end,s.history_count) == (first_period,x[end].period,n)
            @test (s.season_length,s.required_cycles) == (12,3)
            @test s.eligible_cycle_count == s.candidate_cycle_count == (n-12)÷12
            @test s.seasonal_amplitude_minor == 110
            @test s.peak_months == [12]
            @test s.trough_months == [1]
            @test all(c->c.eligible && c.usable_months==12,s.cycles)
            for (j,c) in enumerate(s.cycles)
                @test c.start == x[7+12*(j-1)].period
                @test c.through == c.start+Month(11)
            end
            @test [p.month for p in s.profile] == collect(1:12)
            @test [p.seasonal_minor for p in s.profile] == seasonal
            @test all(p->p.sample_count==s.eligible_cycle_count,s.profile)
            @test all(p->p.mad_minor==0,s.profile)
            @test sum(p.seasonal_minor for p in s.profile)==0
            @test s.stability.status == :within_tolerance
            @test s.stability.max_abs_shift_minor == s.stability.mean_abs_shift_minor == 0
            for (i,r) in enumerate(s.rows)
                @test (r.period,r.through,r.coverage,r.period_status) ==
                      (x[i].period,x[i].through,:complete,:closed)
                @test r.actual_minor == r.observed_minor == x[i].value_minor
                @test r.actual_reason == :ok
                @test r.seasonal_minor == seasonal[month(x[i].period)]
                @test r.seasonally_adjusted_minor == linear(i)
                @test r.seasonal_minor isa Rational{BigInt}
                if 7<=i<=n-6
                    @test r.trend_reason == :ok
                    @test r.trend_minor == linear(i)
                    @test r.detrended_minor == r.seasonal_minor
                    @test r.remainder_minor == 0
                else
                    @test r.trend_reason == :edge_window
                    @test all(ismissing,(r.trend_minor,r.detrended_minor,r.remainder_minor))
                end
            end
        end
        for n in (1,12,13,24,36,47)
            s = monthly_seasonality(modelseries(n))
            @test s.status == :insufficient_cycles
            @test s.eligible_cycle_count == s.candidate_cycle_count == max(0,(n-12)÷12)
            @test length(s.profile)==12
            @test all(p->p.sample_count==s.eligible_cycle_count,s.profile)
            @test all(p->all(ismissing,(p.median_detrended_minor,p.seasonal_minor,p.mad_minor)),s.profile)
            @test isempty(s.peak_months) && isempty(s.trough_months)
            @test ismissing(s.seasonal_amplitude_minor)
            @test s.stability.status==:insufficient_cycles
            @test isempty(s.stability.rows) && ismissing(s.stability.max_abs_shift_minor)
            for (i,r) in enumerate(s.rows)
                @test all(ismissing,(r.seasonal_minor,r.seasonally_adjusted_minor,r.remainder_minor))
                @test isequal(r.trend_minor,7<=i<=n-6 ? linear(i) : missing)
            end
        end
        flat = monthly_seasonality([point(i,0) for i in 1:48])
        @test flat.peak_months == flat.trough_months == collect(1:12)
        @test flat.seasonal_amplitude_minor==0
        @test flat.stability.status==:descriptive_only
    end

    @testset "Explicit unavailable observations and independent trend windows" begin
        for (v,c,p,reason) in ((missing,:unknown,:closed,:incomplete_inputs),
                              (999,:partial,:closed,:incomplete_inputs),
                              (999,:complete,:open,:not_closed),
                              (999,:complete,:reopened,:not_closed))
            x = modelseries(96)
            x[40] = point(40,v; coverage=c,period_status=p)
            s = monthly_seasonality(x)
            @test s.status==:computed
            @test s.candidate_cycle_count==7
            @test s.eligible_cycle_count==5
            @test [i for (i,c) in enumerate(s.cycles) if !c.eligible]==[3,4]
            @test [p.seasonal_minor for p in s.profile]==seasonal
            @test isequal(s.rows[40].observed_minor,v)
            @test ismissing(s.rows[40].actual_minor)
            @test s.rows[40].actual_reason==reason
            @test ismissing(s.rows[40].seasonally_adjusted_minor)
            for (i,r) in enumerate(s.rows)
                @test r.trend_reason==(i<=6 || i>90 ? :edge_window :
                    abs(i-40)<=6 ? :incomplete_trend_window : :ok)
                @test isequal(r.trend_minor,r.trend_reason==:ok ? linear(i) : missing)
                @test isequal(r.remainder_minor,r.trend_reason==:ok ? 0 : missing)
                @test isequal(r.seasonally_adjusted_minor,i==40 ? missing : linear(i))
            end
        end
        x = modelseries(48)
        x[20] = point(20,missing)
        s = monthly_seasonality(x)
        @test s.status==:insufficient_cycles
        @test s.eligible_cycle_count<3
        @test s.rows[36].trend_minor==linear(36)
        @test ismissing(s.rows[36].seasonal_minor)
    end

    @testset "Median resilience and explicit early/recent comparison" begin
        x = modelseries(96)
        x[40] = point(40,x[40].value_minor+120000)
        s = monthly_seasonality(x)
        @test s.eligible_cycle_count==7
        @test [p.seasonal_minor for p in s.profile]==seasonal
        @test all(p->p.mad_minor==0,s.profile)
        @test s.rows[40].remainder_minor!=0
        for r in s.rows
            if !ismissing(r.remainder_minor)
                @test r.trend_minor+r.seasonal_minor+r.remainder_minor==r.actual_minor
            end
        end
        x = modelseries(120; factor=i->i<=60 ? 1 : 3)
        for (tolerance,status) in ((missing,:descriptive_only),(Int64(110),:within_tolerance),
                                    (Int64(109),:exceeds_tolerance))
            s = monthly_seasonality(x; shift_tolerance_minor=tolerance).stability
            @test s.status==status
            @test isequal(s.tolerance_minor,tolerance)
            @test s.early_cycle_count==s.recent_cycle_count==4
            @test (s.early_start,s.early_through)==(x[7].period,x[54].period)
            @test (s.recent_start,s.recent_through)==(x[67].period,x[114].period)
            @test [r.early_seasonal_minor for r in s.rows]==seasonal
            @test [r.recent_seasonal_minor for r in s.rows]==3 .* seasonal
            @test [r.shift_minor for r in s.rows]==2 .* seasonal
            @test s.max_abs_shift_minor==110
            @test s.mean_abs_shift_minor==60
            @test sum(r.shift_minor for r in s.rows)==0
        end
    end

    @testset "Wide signed arithmetic and independent moving-average/median oracle" begin
        lo,hi = typemin(Int64),typemax(Int64)
        x = [point(i,isodd(i) ? hi : lo) for i in 1:48]
        s = monthly_seasonality(x)
        @test s.seasonal_amplitude_minor==BigInt(hi)-BigInt(lo)
        @test s.peak_months==collect(1:2:11)
        @test s.trough_months==collect(2:2:12)
        for (i,r) in enumerate(s.rows)
            @test r.seasonal_minor==BigInt(x[i].value_minor)+1//2
            @test r.seasonally_adjusted_minor==-1//2
            if 7<=i<=42
                @test r.trend_minor==-1//2
                @test r.remainder_minor==0
            end
        end
        for n in (60,72)
            amounts = [BigInt(mod(i^3+23*i,1377)-688) for i in 1:n]
            x = [point(i,v) for (i,v) in enumerate(amounts)]
            s = monthly_seasonality(x)
            averages = [sum(amounts[i:i+11])//12 for i in 1:n-11]
            trends = [(averages[i]+averages[i+1])/2 for i in 1:n-12]
            detrended = [amounts[i+6]-v for (i,v) in enumerate(trends)]
            function reference_median(v)
                z = sort(v)
                return (z[(length(z)+1)÷2]+z[(length(z)+2)÷2])/2
            end
            sample_count = (n-12)÷12
            samples = [[detrended[j] for j in 1:12*sample_count
                        if month(x[j+6].period)==m] for m in 1:12]
            medians = reference_median.(samples)
            centered = medians .- sum(medians)/12
            for m in 1:12
                @test s.profile[m].median_detrended_minor==medians[m]
                @test s.profile[m].seasonal_minor==centered[m]
                @test s.profile[m].mad_minor==reference_median(abs.(samples[m].-medians[m]))
            end
            @test sum(centered)==0
            for (i,r) in enumerate(s.rows)
                @test r.seasonally_adjusted_minor==amounts[i]-centered[month(x[i].period)]
                if 7<=i<=n-6
                    @test r.trend_minor==trends[i-6]
                    @test r.detrended_minor==detrended[i-6]
                    @test r.remainder_minor==amounts[i]-trends[i-6]-centered[month(x[i].period)]
                    @test r.trend_minor+r.seasonal_minor+r.remainder_minor==amounts[i]
                end
            end
        end
    end
    @testset "Reject invalid dimensions, omitted months, duplicate slots and tolerance" begin
        x = modelseries(48)
        @test_throws ArgumentError monthly_seasonality(MonthlyForecastPoint[])
        @test_throws ArgumentError monthly_seasonality(vcat(x,x[1:1]))
        @test_throws ArgumentError monthly_seasonality(x[[1:19;21:48]])
        for options in ((; metric_id="other"),(; currency="EUR"),(; scale=3))
            bad = copy(x)
            bad[20] = point(20,1; options...)
            @test_throws ArgumentError monthly_seasonality(bad)
        end
        @test_throws ArgumentError monthly_seasonality(x; shift_tolerance_minor=Int64(-1))
        @test_throws TypeError monthly_seasonality(x; shift_tolerance_minor=0.1)
    end
end
