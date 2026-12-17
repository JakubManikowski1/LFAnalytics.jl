using Dates: Date, Day, Month, month, dayofweek, week, quarterofyear, lastdayofmonth

@testset "Calendar seasonality - frequency, phases, ISO alignment and compatibility" begin
    function point(p,v,f; through=nothing,metric_id="revenue",currency="PLN",scale=2,
                   period_status=:closed,coverage=ismissing(v) ? :unknown : :complete)
        cutoff = if through!==nothing
            through
        elseif f==:daily
            p
        elseif f==:weekly
            p+Day(6)
        elseif f==:monthly
            lastdayofmonth(p)
        else
            p+Month(3)-Day(1)
        end
        return SeasonalityPoint(p,cutoff;frequency=f,metric_id,currency,scale,period_status,
            coverage,value_minor=ismissing(v) ? missing : Int64(v))
    end
    linear(i)=1000+10*i

    @testset "Regular cycles, odd/even filtering and minimum history" begin
        configs = (
            (:quarterly,:calendar_year,Date(2020,4,1),Month(3),4,quarterofyear),
            (:monthly,:calendar_year,Date(2018,11,1),Month(1),12,month),
            (:monthly,:calendar_quarter,Date(2020,2,1),Month(1),3,p->mod1(month(p),3)),
            (:daily,:week,Date(2024,2,22),Day(1),7,dayofweek),
        )
        for (f,c,start,step,k,phase) in configs
            radius=k÷2
            minimum=3*k+2*radius
            offsets=[10*(2*j-k-1) for j in 1:k]
            for n in (1,minimum-1,minimum,minimum+k+1,minimum+3*k)
                dates=[start+(i-1)*step for i in 1:n]
                x=[point(p,linear(i)+offsets[phase(p)],f) for (i,p) in enumerate(dates)]
                reverse_x=reverse(x)
                s=calendar_seasonality(reverse_x;cycle=c,shift_tolerance_minor=Int64(0))
                @test reverse_x==reverse(x)
                @test isequal(s,calendar_seasonality(x;cycle=c,shift_tolerance_minor=Int64(0)))
                available=n>=minimum
                @test s.status==(available ? :computed : :insufficient_cycles)
                @test (s.frequency,s.cycle,s.season_length,s.required_cycles)==(f,c,k,3)
                @test (s.history_start,s.history_end,s.history_count)==(dates[1],dates[end],n)
                @test s.candidate_cycle_count==s.eligible_cycle_count==max(0,(n-2*radius)÷k)
                @test [r.phase for r in s.profile]==collect(1:k)
                @test all(r->r.sample_count==s.eligible_cycle_count,s.profile)
                for (j,b) in enumerate(s.cycles)
                    l=radius+1+(j-1)*k
                    @test (b.start,b.through,b.usable_periods,b.eligible)==
                          (dates[l],dates[l+k-1],k,true)
                end
                if available
                    @test [r.seasonal_minor for r in s.profile]==offsets
                    @test all(r->r.mad_minor==0,s.profile)
                    @test sum(r.seasonal_minor for r in s.profile)==0
                    @test s.peak_phases==[k] && s.trough_phases==[1]
                    @test s.seasonal_amplitude_minor==last(offsets)-first(offsets)
                    @test s.stability.status==:within_tolerance
                    @test s.stability.max_abs_shift_minor==s.stability.mean_abs_shift_minor==0
                    @test [r.phase for r in s.stability.rows]==collect(1:k)
                else
                    @test all(r->ismissing(r.seasonal_minor),s.profile)
                    @test isempty(s.peak_phases) && isempty(s.trough_phases)
                    @test ismissing(s.seasonal_amplitude_minor)
                    @test s.stability.status==:insufficient_cycles
                end
                for (i,r) in enumerate(s.rows)
                    @test r.phase==phase(dates[i])
                    @test r.period==dates[i] && r.through==x[i].through
                    @test r.actual_minor==x[i].value_minor
                    @test r.seasonal_reason==(available ? :ok : :insufficient_cycles)
                    @test isequal(r.seasonally_adjusted_minor,available ? linear(i) : missing)
                    @test isequal(r.seasonal_minor,available ? offsets[phase(dates[i])] : missing)
                    interior=radius<i<=n-radius
                    @test r.trend_reason==(interior ? :ok : :edge_window)
                    @test isequal(r.trend_minor,interior ? linear(i) : missing)
                    @test isequal(r.remainder_minor,interior && available ? 0 : missing)
                end
            end
        end
    end

    @testset "Monthly original API parity" begin
        dates=[Date(2019,11,1)+Month(i-1) for i in 1:96]
        values=[Int64(mod(i^3,2000)-1000) for i in 1:96]
        x=[point(p,v,:monthly) for (p,v) in zip(dates,values)]
        x[43]=point(dates[43],missing,:monthly)
        monthly=[MonthlyForecastPoint(p.period,p.through;metric_id=p.metric_id,currency=p.currency,
            scale=p.scale,period_status=p.period_status,value_minor=p.value_minor,coverage=p.coverage)
            for p in x]
        a=monthly_seasonality(monthly;shift_tolerance_minor=Int64(17))
        b=calendar_seasonality(x;cycle=:calendar_year,shift_tolerance_minor=Int64(17))
        for field in (:status,:metric_id,:currency,:scale,:history_start,:history_end,
                      :history_count,:season_length,:required_cycles,:candidate_cycle_count,
                      :eligible_cycle_count,:seasonal_amplitude_minor)
            @test isequal(getproperty(a,field),getproperty(b,field))
        end
        @test a.peak_months==b.peak_phases && a.trough_months==b.trough_phases
        for (r,t) in zip(a.profile,b.profile)
            @test r.month==t.phase
            @test all(k->isequal(getproperty(r,k),getproperty(t,k)),
                      (:sample_count,:median_detrended_minor,:seasonal_minor,:mad_minor))
        end
        for (r,t) in zip(a.rows,b.rows)
            @test all(k->isequal(getproperty(r,k),getproperty(t,k)),keys(r))
        end
        for (r,t) in zip(a.stability.rows,b.stability.rows)
            @test r.month==t.phase && r.shift_minor==t.shift_minor
        end
        @test a.stability.status==b.stability.status
    end

    @testset "ISO week 53 is retained, no phase folding and independent trend oracle" begin
        dates=collect(Date(2017,7,3):Day(7):Date(2024,6,24))
        offsets=[2*j-53 for j in 1:52]
        amounts=[BigInt(linear(i)+(week(p)==53 ? 0 : offsets[week(p)]))
                 for (i,p) in enumerate(dates)]
        x=[point(p,v,:weekly) for (p,v) in zip(dates,amounts)]
        s=calendar_seasonality(x;cycle=:iso_year)
        @test s.status==:computed
        @test s.eligible_cycle_count==s.candidate_cycle_count==6
        @test s.cycles[2].start==Date(2018,12,31)
        @test s.cycles[3].start==Date(2019,12,30)
        @test s.cycles[3].through==Date(2020,12,21)
        @test s.cycles[4].start==Date(2021,1,4)
        @test length(s.profile)==52
        @test all(c->week(c.start)==1 && week(c.through)==52 && c.usable_periods==52,s.cycles)
        @test [r.seasonal_minor for r in s.profile]==offsets
        @test sum(r.seasonal_minor for r in s.profile)==0
        # Independently average adjacent 52-week moving averages.
        means=[sum(amounts[i:i+51])//52 for i in 1:length(dates)-51]
        for (i,r) in enumerate(s.rows)
            interior=26<i<=length(dates)-26
            @test isequal(r.trend_minor,interior ? (means[i-26]+means[i-25])/2 : missing)
            @test r.actual_minor==amounts[i]
            if week(dates[i])==53
                @test ismissing(r.phase)
                @test r.seasonal_reason==:unmodeled_iso_week_53
                @test all(ismissing,(r.seasonal_minor,r.seasonally_adjusted_minor,r.remainder_minor))
                @test !ismissing(r.trend_minor) && !ismissing(r.detrended_minor)
            else
                @test r.phase==week(dates[i]) && r.seasonal_reason==:ok
                @test r.seasonal_minor==offsets[week(dates[i])]
                @test r.seasonally_adjusted_minor==linear(i)
                if interior
                    @test r.trend_minor+r.seasonal_minor+r.remainder_minor==r.actual_minor
                end
            end
        end
        @test count(r->ismissing(r.phase),s.rows)==1
        i53=only(findall(p->week(p)==53,dates))
        x[i53]=point(dates[i53],missing,:weekly)
        t=calendar_seasonality(x;cycle=:iso_year)
        @test t.candidate_cycle_count==6 && t.eligible_cycle_count==4
        @test [i for (i,c) in enumerate(t.cycles) if !c.eligible]==[3,4]
        @test [p.seasonal_minor for p in t.profile]==offsets
        @test ismissing(t.rows[i53].actual_minor)
        @test t.rows[i53].trend_reason==:incomplete_trend_window
        @test calendar_seasonality(x[1:100];cycle=:iso_year).status==:insufficient_cycles
        @test_throws ArgumentError calendar_seasonality(x[setdiff(eachindex(x),[i53])];cycle=:iso_year)
    end

    @testset "Coverage and explicit stability for odd cycle" begin
        dates=[Date(2020,1,1)+Month(i-1) for i in 1:29]
        offsets=[-30,10,20]
        x=[point(p,linear(i)+(i<=14 ? 1 : 3)*offsets[mod1(month(p),3)],:monthly)
           for (i,p) in enumerate(dates)]
        s=calendar_seasonality(x;cycle=:calendar_quarter,shift_tolerance_minor=Int64(59))
        @test s.eligible_cycle_count==9
        @test s.stability.early_cycle_count==s.stability.recent_cycle_count==4
        @test [p.shift_minor for p in s.stability.rows]==2 .* offsets
        @test s.stability.status==:exceeds_tolerance
        @test s.stability.max_abs_shift_minor==60
        @test calendar_seasonality(x;cycle=:calendar_quarter,
            shift_tolerance_minor=Int64(60)).stability.status==:within_tolerance
        for (v,c,status) in ((missing,:unknown,:closed),(10,:partial,:closed),
                             (10,:complete,:open),(10,:complete,:reopened))
            y=copy(x)
            y[10]=point(dates[10],v,:monthly;coverage=c,period_status=status)
            t=calendar_seasonality(y;cycle=:calendar_quarter)
            @test t.eligible_cycle_count==7
            @test isequal(t.rows[10].observed_minor,v)
            @test all(ismissing,(t.rows[10].actual_minor,t.rows[10].seasonally_adjusted_minor))
            @test all(i->t.rows[i].trend_reason==:incomplete_trend_window,9:11)
            @test t.rows[8].trend_reason==:ok
        end
    end

    @testset "Wide signed arithmetic, validation and rejection" begin
        start=Date(2020,1,1)
        x=[point(start+Month(3*(i-1)),isodd(i) ? typemax(Int64) : typemin(Int64),:quarterly)
           for i in 1:16]
        s=calendar_seasonality(x;cycle=:calendar_year)
        @test s.seasonal_amplitude_minor==BigInt(typemax(Int64))-BigInt(typemin(Int64))
        @test all(r->r.seasonally_adjusted_minor==-1//2,s.rows)
        @test_throws ArgumentError calendar_seasonality(SeasonalityPoint[];cycle=:calendar_year)
        @test_throws ArgumentError calendar_seasonality(x;cycle=:week)
        @test_throws ArgumentError calendar_seasonality(x;cycle=:calendar_year,
            shift_tolerance_minor=Int64(-1))
        @test_throws TypeError calendar_seasonality(x;cycle=:calendar_year,shift_tolerance_minor=0.5)
        @test_throws ArgumentError calendar_seasonality(vcat(x,x[1:1]);cycle=:calendar_year)
        @test_throws ArgumentError calendar_seasonality(x[[1:3;5:16]];cycle=:calendar_year)
        for kwargs in ((;metric_id="other"),(;currency="EUR"),(;scale=3))
            bad=copy(x)
            bad[3]=point(x[3].period,1,:quarterly;kwargs...)
            @test_throws ArgumentError calendar_seasonality(bad;cycle=:calendar_year)
        end
        bad=copy(x)
        bad[3]=point(x[3].period,1,:daily)
        @test_throws ArgumentError calendar_seasonality(bad;cycle=:calendar_year)
        @test_throws ArgumentError point(Date(2020,2,1),1,:quarterly)
        @test_throws ArgumentError point(Date(2020,1,2),1,:weekly)
        @test_throws ArgumentError point(Date(2020,1,2),1,:monthly)
        @test_throws ArgumentError point(start,1,:quarterly;through=start)
        @test_throws ArgumentError point(start,1,:daily;through=start+Day(1))
        @test_throws ArgumentError point(start,1,:annual)
        @test_throws ArgumentError point(start,1,:daily;coverage=:unknown)
        @test_throws ArgumentError point(start,missing,:daily;coverage=:complete)
        @test_throws ArgumentError point(start,1,:daily;period_status=:provisional)
    end
end
