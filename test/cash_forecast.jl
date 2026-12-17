using Dates: Date, Day

@testset "13-week cash forecast - explicit scenario and complete reconciliation" begin
    start = Date(2026, 1, 5)
    movement(id, offset, amount; currency="PLN", scale=2) =
        ExpectedCashMovement(id, start + Day(offset), Int64(amount); currency, scale)
    function forecast(rows; start=start, opening_as_of=start-Day(1),
                      opening_minor=Int64(100_000), opening_coverage=:complete,
                      weekly_coverage=fill(:complete, 13), currency="PLN", scale=2)
        cash_flow_forecast(rows; start, currency, scale, opening_as_of,
                           opening_minor, opening_coverage, weekly_coverage)
    end
    rows = [movement("receipt-1", 0, 80_000),
            movement("payment-1", 6, -120_000),
            movement("payment-2", 7, -75_000),
            movement("receipt-last", 90, 20_000)]
    before = copy(rows)
    p = forecast(rows)
    @test p.status == :complete
    @test p.start == start
    @test p.through == start + Day(90)
    @test p.opening_as_of == start - Day(1)
    @test p.opening_coverage == :complete
    @test p.observed_opening_minor == p.opening_minor == 100_000
    @test p.currency == "PLN"
    @test p.scale == 2
    @test length(p.weeks) == 13
    @test p.weeks[1] == (week=1, start=start, through=start+Day(6), coverage=:complete,
        observed_count=2, observed_inflows_minor=80_000, observed_outflows_minor=120_000,
        observed_net_minor=-40_000, inflows_minor=80_000, outflows_minor=120_000,
        net_minor=-40_000, opening_minor=100_000, closing_minor=60_000)
    @test p.weeks[2].opening_minor == 60_000
    @test p.weeks[2].closing_minor == -15_000
    @test p.weeks[2].net_minor == -75_000
    @test p.weeks[3].observed_count == 0
    @test p.weeks[3].net_minor == 0
    @test p.weeks[3].closing_minor == -15_000
    @test p.weeks[13].opening_minor == -15_000
    @test p.weeks[13].closing_minor == 5_000
    @test p.inflows_minor == 100_000
    @test p.outflows_minor == 195_000
    @test p.net_minor == -95_000
    @test p.closing_minor == 5_000
    @test p.min_week_end_minor == -15_000
    @test p.first_negative_week == 2
    @test p.negative_week_end_status == :negative_week_end
    @test p.closing_minor isa BigInt
    @test all(w -> w.inflows_minor isa BigInt && w.outflows_minor isa BigInt, p.weeks)
    @test rows == before
    @test isequal(forecast(reverse(rows)), p)
    for (i,w) in enumerate(p.weeks)
        @test w.week == i
        @test w.start == start + Day(7*(i-1))
        @test w.through == w.start + Day(6)
        @test w.closing_minor == w.opening_minor + w.net_minor
        @test w.net_minor == w.inflows_minor - w.outflows_minor
        i > 1 && @test w.opening_minor == p.weeks[i-1].closing_minor
    end

    @testset "Explicit zero, negative opening and no intraweek inference" begin
        for opening in Int64[-10,0,10]
            q = forecast(ExpectedCashMovement[]; opening_minor=opening)
            @test q.status == :complete
            @test q.closing_minor == q.min_week_end_minor == opening
            @test q.inflows_minor == q.outflows_minor == q.net_minor == 0
            @test isequal(q.first_negative_week, opening < 0 ? 1 : missing)
            @test q.negative_week_end_status ==
                (opening < 0 ? :negative_week_end : :no_negative_week_end)
        end
        q = forecast([movement("early",0,-200),movement("late",6,200)];
                     opening_minor=Int64(0))
        @test q.closing_minor == 0
        @test ismissing(q.first_negative_week)
        @test q.negative_week_end_status == :no_negative_week_end
        q = forecast([movement("recover",0,10)]; opening_minor=Int64(-10))
        @test q.min_week_end_minor == 0
        @test q.negative_week_end_status == :no_negative_week_end
        q = forecast([movement("recover",0,15)]; opening_minor=Int64(-10))
        @test q.min_week_end_minor == 5
    end

    @testset "Missing coverage and conservative propagation" begin
        empty = ExpectedCashMovement[]
        for opening in ((missing,:unknown),(Int64(100),:partial))
            q = forecast(rows; opening_minor=opening[1], opening_coverage=opening[2])
            @test q.status == :incomplete_inputs
            @test isequal(q.observed_opening_minor, opening[1])
            @test q.opening_coverage == opening[2]
            @test ismissing(q.opening_minor)
            @test q.net_minor == -95_000
            @test q.inflows_minor == 100_000
            @test q.outflows_minor == 195_000
            @test all(w -> ismissing(w.opening_minor) && ismissing(w.closing_minor), q.weeks)
            @test ismissing(q.closing_minor)
            @test ismissing(q.min_week_end_minor)
            @test ismissing(q.first_negative_week)
            @test q.negative_week_end_status == :unknown
        end
        for gap in 1:13, incomplete in (:partial,:unknown)
            coverage = fill(:complete,13)
            coverage[gap] = incomplete
            before = copy(coverage)
            sample = incomplete == :partial ?
                [movement("observed",7*(gap-1),20)] : empty
            q = forecast(sample; weekly_coverage=coverage)
            @test coverage == before
            @test q.status == :incomplete_inputs
            @test ismissing(q.inflows_minor)
            @test ismissing(q.outflows_minor)
            @test ismissing(q.net_minor)
            @test ismissing(q.closing_minor)
            @test ismissing(q.min_week_end_minor)
            @test ismissing(q.first_negative_week)
            @test q.negative_week_end_status == :unknown
            for (i,w) in enumerate(q.weeks)
                @test isequal(w.opening_minor, i <= gap ? 100_000 : missing)
                @test isequal(w.closing_minor, i < gap ? 100_000 : missing)
                @test isequal(w.net_minor, i == gap ? missing : 0)
                @test isequal(w.inflows_minor, i == gap ? missing : 0)
                @test isequal(w.outflows_minor, i == gap ? missing : 0)
                @test w.coverage == coverage[i]
            end
            g = q.weeks[gap]
            @test isequal(g.observed_count, incomplete == :partial ? 1 : missing)
            @test isequal(g.observed_inflows_minor, incomplete == :partial ? 20 : missing)
            @test isequal(g.observed_outflows_minor, incomplete == :partial ? 0 : missing)
            @test isequal(g.observed_net_minor, incomplete == :partial ? 20 : missing)
        end
        coverage = fill(:complete,13); coverage[3] = :unknown
        q = forecast([movement("loss",0,-100_001),movement("later",21,999_999)];
                     weekly_coverage=coverage)
        @test q.weeks[1].closing_minor == -1
        @test q.first_negative_week == 1
        @test q.negative_week_end_status == :negative_week_end
        @test q.weeks[4].net_minor == 999_999
        @test ismissing(q.weeks[4].closing_minor)
        @test ismissing(q.min_week_end_minor)
        coverage = fill(:complete,13); coverage[1] = :partial
        q = forecast(empty; weekly_coverage=coverage)
        @test q.weeks[1].observed_count == 0
        @test q.weeks[1].observed_net_minor == 0
        @test ismissing(q.weeks[1].net_minor)
    end

    @testset "Date, amount, unit and coverage validation" begin
        @test_throws ArgumentError movement("",0,1)
        @test_throws ArgumentError movement(" untrimmed",0,1)
        @test_throws ArgumentError movement("zero",0,0)
        @test_throws ArgumentError movement("units",0,1; currency="pln")
        @test_throws ArgumentError movement("units",0,1; scale=true)
        @test_throws ArgumentError movement("units",0,1; scale=10)
        @test_throws MethodError ExpectedCashMovement("float",start,1.0; currency="PLN",scale=2)
        for offset in (-1,91)
            @test_throws ArgumentError forecast([movement("outside",offset,1)])
        end
        @test_throws ArgumentError forecast([movement("same",0,1),movement("same",90,-1)])
        @test_throws ArgumentError forecast([movement("fx",0,1; currency="USD")])
        @test_throws ArgumentError forecast([movement("scale",0,1; scale=3)])
        @test_throws ArgumentError forecast(rows; currency="pln")
        @test_throws ArgumentError forecast(rows; scale=false)
        @test_throws ArgumentError forecast(rows; opening_as_of=start)
        @test_throws ArgumentError forecast(rows; opening_as_of=start-Day(2))
        @test_throws ArgumentError forecast(rows; opening_minor=missing)
        @test_throws ArgumentError forecast(rows; opening_coverage=:unknown)
        @test_throws ArgumentError forecast(rows; opening_coverage=:invalid)
        @test_throws ArgumentError forecast(rows; opening_minor=missing,opening_coverage=:partial)
        for n in (0,12,14)
            @test_throws ArgumentError forecast(rows; weekly_coverage=fill(:complete,n))
        end
        coverage=fill(:complete,13); coverage[7]=:invalid
        @test_throws ArgumentError forecast(rows; weekly_coverage=coverage)
        coverage=fill(:complete,13); coverage[1]=:unknown
        @test_throws ArgumentError forecast(rows; weekly_coverage=coverage)
        # Booked observations are not implicitly forecast inputs.
        booked = CashMovement("booked",start,Int64(10); currency="PLN",scale=2,
                              classification=:external)
        @test_throws MethodError forecast([booked])

        for s in (Date(2024,2,28), Date(2026,12,30))
            samples = [ExpectedCashMovement("first",s,Int64(1);currency="PLN",scale=2),
                       ExpectedCashMovement("last",s+Day(90),Int64(-2);currency="PLN",scale=2)]
            q = forecast(samples; start=s, opening_as_of=s-Day(1))
            @test q.weeks[1].net_minor == 1
            @test q.weeks[13].net_minor == -2
            @test q.through == s+Day(90)
            @test q.closing_minor == 99_999
        end
    end

    @testset "Wide amounts, independent reference and date buckets" begin
        hi, lo = typemax(Int64), typemin(Int64)
        wide = [movement("in-1",0,hi),movement("in-2",0,hi),
                movement("out-1",0,lo),movement("out-2",90,lo)]
        q = forecast(wide; opening_minor=hi)
        @test q.inflows_minor == 2*big(hi)
        @test q.outflows_minor == -2*big(lo)
        @test q.net_minor == -2
        @test q.weeks[1].closing_minor == 3*big(hi)+big(lo)
        @test q.closing_minor == big(hi)-2
        # Independently partition by inclusive date comparisons, not div().
        dense = ExpectedCashMovement[movement("day-$d",d,
            d%4==0 ? -d-1 : 2*d+1) for d in 0:90]
        for opening in (Int64(-100),Int64(0),Int64(100))
            q = forecast(reverse(dense);opening_minor=opening)
            expected = big(opening)
            endings = BigInt[]
            for w in q.weeks
                inside = filter(r -> w.start <= r.expected_date <= w.through, dense)
                inc = sum((big(r.amount_minor) for r in inside if r.amount_minor>0);init=big(0))
                out = sum((-big(r.amount_minor) for r in inside if r.amount_minor<0);init=big(0))
                @test w.observed_count == length(inside)
                @test w.inflows_minor == inc
                @test w.outflows_minor == out
                @test w.opening_minor == expected
                expected += inc-out
                push!(endings,expected)
                @test w.closing_minor == expected
            end
            @test q.net_minor == sum(big(r.amount_minor) for r in dense)
            @test q.closing_minor == expected
            @test q.min_week_end_minor == minimum(endings)
            first_negative=findfirst(<(0),endings)
            @test isequal(q.first_negative_week, first_negative===nothing ? missing : first_negative)
        end
    end
end
