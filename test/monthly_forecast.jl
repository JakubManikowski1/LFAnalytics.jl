using Dates: Date, Month, Day, lastdayofmonth

@testset "Monthly forecasting - exact benchmarks and rolling-origin backtest" begin
    start = Date(2024,1,1)
    function point(i,v; period=start+Month(i-1), through=lastdayofmonth(period),
                   metric_id="net-revenue", currency="PLN", scale=2,
                   period_status=:closed, coverage=ismissing(v) ? :unknown : :complete)
        MonthlyForecastPoint(period,through;metric_id,currency,scale,period_status,
                             value_minor=ismissing(v) ? missing : Int64(v),coverage)
    end
    series(values) = [point(i,v) for (i,v) in enumerate(values)]
    forecast(x,m; kwargs...) = forecast_monthly(x;method=m,kwargs...)
    backtest(x,m; kwargs...) = rolling_origin_backtest(x;method=m,kwargs...)
    x=series([100,200,300,400,500])
    before=copy(x)
    naive=forecast(x,:naive;horizon=3)
    @test naive.status==:complete
    @test naive.metric_id=="net-revenue"
    @test naive.currency=="PLN"
    @test naive.scale==2
    @test naive.history_start==start
    @test naive.history_end==naive.origin==Date(2024,5,1)
    @test naive.history_count==5
    @test naive.horizon==3
    @test naive.method==:naive
    @test naive.alpha===nothing
    @test naive.season_length===nothing
    @test [r.forecast_minor for r in naive.rows]==fill(500//1,3)
    @test all(r->r.forecast_minor isa Rational{BigInt},naive.rows)
    @test all(r->r.reference_period==naive.origin && r.reason==:ok,naive.rows)
    @test [r.target_period for r in naive.rows]==[Date(2024,6,1),Date(2024,7,1),Date(2024,8,1)]
    @test x==before
    @test isequal(forecast(reverse(x),:naive;horizon=3),naive)
    @test forecast(series([0]),:naive).rows[1].forecast_minor==0
    @test forecast(series([-10]),:naive).rows[1].forecast_minor==-10
    q=forecast(x,:exponential_smoothing;alpha=1//2,horizon=2)
    @test q.status==:complete
    @test q.alpha==1//2
    @test q.alpha isa Rational{BigInt}
    @test q.season_length===nothing
    @test [r.forecast_minor for r in q.rows]==[1625//4,1625//4]
    @test all(r->ismissing(r.reference_period),q.rows)
    @test forecast(series([100,200,300]),:exponential_smoothing;
                   alpha=1//3).rows[1].forecast_minor==1700//9
    @test forecast(x,:exponential_smoothing;alpha=1//1).rows[1].forecast_minor==500
    @test forecast(series([10]),:exponential_smoothing;alpha=1//2).rows[1].reason==:insufficient_history

    @testset "Seasonal anchors, multiple cycles and calendar continuity" begin
        for n in (12,13,24,25), horizon in (1,12,13,25,120)
            y=series(collect(1:n))
            p=forecast(y,:seasonal_naive;horizon)
            @test p.status==:complete
            @test p.season_length==12
            @test length(p.rows)==horizon
            for (h,r) in enumerate(p.rows)
                anchor=n-11+mod(h-1,12)
                @test r.forecast_minor==anchor
                @test r.reference_period==y[anchor].period
                @test r.target_period==y[n].period+Month(h)
                @test r.reason==:ok
            end
        end
        for n in (1,11)
            p=forecast(series(collect(1:n)),:seasonal_naive;horizon=13)
            @test p.status==:unavailable
            @test all(r->r.reason==:insufficient_history && ismissing(r.forecast_minor) &&
                        ismissing(r.reference_period),p.rows)
        end
        y=series(collect(1:24))
        y[15]=point(15,missing)
        y[16]=point(16,123;coverage=:partial)
        y[17]=point(17,456;period_status=:open)
        y[18]=point(18,789;period_status=:reopened)
        p=forecast(y,:seasonal_naive;horizon=25)
        @test p.status==:partial
        for h in eachindex(p.rows)
            anchor=13+mod(h-1,12)
            r=p.rows[h]
            @test r.reference_period==y[anchor].period
            reason=anchor in (15,16) ? :incomplete_inputs :
                anchor in (17,18) ? :not_closed : :ok
            @test r.reason==reason
            @test isequal(r.forecast_minor,reason==:ok ? anchor : missing)
        end
        @test forecast(y,:naive).rows[1].forecast_minor==24
        @test forecast(y,:exponential_smoothing;alpha=1//2).status==:unavailable
    end

    @testset "Missing, partial, open and reopened values" begin
        invalid=(point(3,missing),point(3,30;coverage=:partial),
                 point(3,30;period_status=:open,through=Date(2024,3,15)),
                 point(3,30;period_status=:reopened))
        for bad in invalid
            y=[point(1,10),point(2,20),bad]
            reason=bad.period_status==:closed ? :incomplete_inputs : :not_closed
            p=forecast(y,:naive;horizon=2)
            @test p.status==:unavailable
            @test all(r->ismissing(r.forecast_minor) && r.reason==reason,p.rows)
            p=forecast(y,:exponential_smoothing;alpha=1//2,horizon=2)
            @test p.status==:unavailable
            @test all(r->ismissing(r.forecast_minor) && r.reason==reason,p.rows)
            push!(y,point(4,40))
            @test forecast(y,:naive).rows[1].forecast_minor==40
            @test forecast(y,:exponential_smoothing;alpha=1//2).rows[1].reason==reason
            @test forecast(y,:exponential_smoothing;alpha=1//1).status==:unavailable
            b=backtest(y,:naive;initial_train=1)
            @test b.candidate_count==3
            @test b.scored_count==1
            @test b.status==:partial
            @test b.rows[2].actual_reason==reason
            @test b.rows[2].actual_coverage==bad.coverage
            @test b.rows[2].actual_period_status==bad.period_status
            @test ismissing(b.rows[2].actual_minor)
            @test ismissing(b.rows[2].error_minor)
            @test b.rows[3].forecast_reason==reason
            @test b.mae_minor==10
            @test b.mean_error_minor==10
            @test b.mse_minor_squared==100
        end
        b=backtest(series([missing,missing,missing]),:naive;initial_train=1)
        @test b.status==:unavailable
        @test b.candidate_count==2
        @test b.scored_count==0
        @test all(ismissing,(b.mae_minor,b.mse_minor_squared,b.mean_error_minor))
        @test all(r->ismissing(r.error_minor),b.rows)
    end

    @testset "Exact rolling-origin scores and no target leakage" begin
        y=series([10,20,30,40,50])
        p=backtest(y,:naive;initial_train=1,horizon=2)
        @test p.status==:complete
        @test p.initial_train==1
        @test p.horizon==2
        @test p.candidate_count==p.scored_count==3
        @test p.mean_error_minor==20
        @test p.mae_minor==20
        @test p.mse_minor_squared==400
        @test p.mae_minor isa Rational{BigInt}
        @test [r.origin for r in p.rows]==[o.period for o in y[1:3]]
        @test [r.target_period for r in p.rows]==[o.period for o in y[3:5]]
        @test [r.forecast_minor for r in p.rows]==[10,20,30]
        @test [r.actual_minor for r in p.rows]==[30,40,50]
        @test [r.error_minor for r in p.rows]==[20,20,20]
        @test all(r->r.forecast_reason==r.actual_reason==:ok,p.rows)
        @test isequal(backtest(reverse(y),:naive;initial_train=1,horizon=2),p)
        z=backtest(y,:exponential_smoothing;initial_train=2,alpha=1//2)
        @test z.scored_count==3
        @test [r.forecast_minor for r in z.rows]==[15,45//2,125//4]
        @test [r.error_minor for r in z.rows]==[15,35//2,75//4]
        @test z.mae_minor==205//12
        @test z.mean_error_minor==205//12
        @test z.mse_minor_squared==(15^2+(35//2)^2+(75//4)^2)/3
        p=backtest(series([10,0,-10,10]),:naive;initial_train=1)
        @test [r.error_minor for r in p.rows]==[-10,-10,20]
        @test p.mean_error_minor==0
        @test p.mae_minor==40//3
        @test p.mse_minor_squared==200
        # Independently call the public forecast for every chronological prefix.
        values=[mod(i*17,23)-11 for i in 1:35]
        y=series(values)
        for (m,alpha) in ((:naive,nothing),(:seasonal_naive,nothing),
                          (:exponential_smoothing,2//5)), h in (1,3,13)
            b=backtest(y,m;initial_train=1,horizon=h,alpha)
            @test b.candidate_count==length(y)-h
            for (i,r) in enumerate(b.rows)
                f=forecast(y[1:i],m;horizon=h,alpha).rows[h]
                @test r.origin==y[i].period
                @test r.target_period==y[i+h].period
                @test isequal(r.forecast_minor,f.forecast_minor)
                @test r.forecast_reason==f.reason
                @test isequal(r.reference_period,f.reference_period)
                @test r.actual_minor==values[i+h]
                err=ismissing(f.forecast_minor) ? missing : values[i+h]-f.forecast_minor
                @test isequal(r.error_minor,err)
            end
            errors=[r.error_minor for r in b.rows if !ismissing(r.error_minor)]
            @test b.scored_count==length(errors)
            @test b.mae_minor==sum(abs,errors)/length(errors)
            @test b.mean_error_minor==sum(errors)/length(errors)
            @test b.mse_minor_squared==sum(e->e^2,errors)/length(errors)
            changed=copy(y)
            changed[end]=point(length(y),99999)
            later=backtest(changed,m;initial_train=1,horizon=h,alpha)
            @test isequal([r.forecast_minor for r in b.rows],
                          [r.forecast_minor for r in later.rows])
        end
        for alpha in (1//7,2//3,1//1), n in 2:20
            y=series(values[1:n])
            a=big(numerator(alpha))//big(denominator(alpha))
            # Closed-form SES weights, independent of the recurrence.
            v=values[1]*(1-a)^(n-1)+sum(a*values[i]*(1-a)^(n-i) for i in 2:n)
            p=forecast(y,:exponential_smoothing;alpha,horizon=3)
            @test all(r->r.forecast_minor==v,p.rows)
        end
    end

    @testset "Validation and arbitrary precision" begin
        @test_throws ArgumentError point(1,1;period=Date(2024,1,2))
        @test_throws ArgumentError point(1,1;through=Date(2024,1,30))
        @test_throws ArgumentError point(1,1;through=Date(2024,2,1))
        @test_throws ArgumentError point(1,1;through=Date(2023,12,31))
        @test_throws ArgumentError point(1,1;currency="pln")
        @test_throws ArgumentError point(1,1;scale=true)
        @test_throws ArgumentError point(1,1;scale=10)
        @test_throws ArgumentError point(1,1;metric_id="")
        @test_throws ArgumentError point(1,1;metric_id=" bad")
        @test_throws ArgumentError point(1,1;period_status=:unknown)
        @test_throws ArgumentError point(1,missing;coverage=:complete)
        @test_throws ArgumentError point(1,0;coverage=:unknown)
        @test_throws ArgumentError point(1,1;coverage=:estimated)
        @test_throws TypeError MonthlyForecastPoint(start,lastdayofmonth(start);
            metric_id="test",currency="PLN",scale=2,period_status=:closed,value_minor=1.5,coverage=:complete)
        @test_throws ArgumentError forecast(MonthlyForecastPoint[],:naive)
        @test_throws ArgumentError forecast([point(1,1),point(1,2)],:naive)
        @test_throws ArgumentError forecast([point(1,1),point(3,3)],:naive)
        @test_throws ArgumentError forecast([point(1,1),point(2,2;currency="USD")],:naive)
        @test_throws ArgumentError forecast([point(1,1),point(2,2;scale=3)],:naive)
        @test_throws ArgumentError forecast([point(1,1),point(2,2;metric_id="costs")],:naive)
        for h in (0,-1,true,121)
            @test_throws ArgumentError forecast(x,:naive;horizon=h)
            @test_throws ArgumentError backtest(x,:naive;initial_train=1,horizon=h)
        end
        @test_throws ArgumentError forecast(x,:other)
        for a in (nothing,0//1,2//1,-1//2,0.5,1)
            @test_throws ArgumentError forecast(x,:exponential_smoothing;alpha=a)
        end
        @test_throws ArgumentError forecast(x,:naive;alpha=1//2)
        @test_throws ArgumentError forecast(x,:seasonal_naive;alpha=1//2)
        for initial in (0,-1,true,5,6)
            @test_throws ArgumentError backtest(x,:naive;initial_train=initial)
        end
        @test_throws ArgumentError backtest(x,:naive;initial_train=3,horizon=3)
        hi,lo=typemax(Int64),typemin(Int64)
        y=series([hi,lo,hi])
        b=backtest(y,:naive;initial_train=1)
        width=big(hi)-big(lo)
        @test b.rows[1].error_minor==-width
        @test b.rows[2].error_minor==width
        @test b.mean_error_minor==0
        @test b.mae_minor==width
        @test b.mse_minor_squared==width^2
        p=forecast(y[1:2],:exponential_smoothing;alpha=1//2)
        @test p.rows[1].forecast_minor==-1//2
        b=backtest(y,:exponential_smoothing;alpha=1//2,initial_train=2)
        @test b.rows[1].error_minor==big(hi)+1//2
        @test b.mse_minor_squared==(big(hi)+1//2)^2
    end
end
