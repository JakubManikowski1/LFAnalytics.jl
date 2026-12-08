using Dates: Date, Day

@testset "Cash flow - booked movements, coverage and scope" begin
    p = Date(2026,2,1)
    t = Date(2026,2,28)
    function movement(id, amount; date=t, classification=:external, currency="PLN", scale=2)
        CashMovement(id,date,Int64(amount);currency,scale,classification)
    end
    function summarize(rows; coverage=:complete, period=p, through=t, currency="PLN", scale=2)
        cash_flow_summary(rows;period,through,currency,scale,coverage)
    end
    rows = [movement("a",4_500_000),movement("b",-4_800_000),
        movement("c",1_000_000;classification=:internal),
        movement("d",-1_000_000;classification=:internal)]
    s = summarize(rows)
    @test s.status == :complete
    @test s.coverage == :complete
    @test s.period == p
    @test s.through == t
    @test s.currency == "PLN"
    @test s.scale == 2
    @test s.inflows_minor == 4_500_000
    @test s.outflows_minor == 4_800_000
    @test s.net_minor == -300_000
    @test s.net_minor isa BigInt
    @test s.observed_external.count == 2
    @test s.observed_internal.count == 2
    @test s.observed_internal.inflows_minor == 1_000_000
    @test s.observed_internal.outflows_minor == 1_000_000
    @test s.observed_internal.net_minor == 0
    @test s.observed_unclassified.count == 0
    @test s.observed_booked_net_minor == -300_000
    @test isequal(s,summarize(reverse(rows)))
    # Transfer in transit: excluded external, booked account net differs.
    transfer = summarize([rows[1],rows[3]])
    @test transfer.net_minor == 4_500_000
    @test transfer.observed_booked_net_minor == 5_500_000
    unresolved = summarize(vcat(rows,[movement("e",-1000;classification=:unclassified)]))
    @test unresolved.status == :unclassified
    @test ismissing(unresolved.net_minor)
    @test ismissing(unresolved.inflows_minor)
    @test ismissing(unresolved.outflows_minor)
    @test unresolved.observed_external.net_minor == -300_000
    @test unresolved.observed_unclassified.outflows_minor == 1000
    @test unresolved.observed_booked_net_minor == -301_000
    partial = summarize(rows;coverage=:partial)
    @test partial.status == :partial
    @test ismissing(partial.net_minor)
    @test partial.observed_external.inflows_minor == 4_500_000
    unknown = summarize(CashMovement[];coverage=:unknown)
    @test unknown.status == :unknown
    @test ismissing(unknown.net_minor)
    @test ismissing(unknown.observed_external.inflows_minor)
    @test ismissing(unknown.observed_booked_net_minor)
    @test summarize(CashMovement[]).net_minor == 0
    @test summarize(CashMovement[];coverage=:partial).observed_external.net_minor == 0
    @test ismissing(summarize(CashMovement[];coverage=:partial).net_minor)
    @test summarize([movement("lo",typemin(Int64))]).outflows_minor == BigInt(typemax(Int64))+1
    @test summarize([movement("hi1",typemax(Int64)),movement("hi2",typemax(Int64))]).net_minor == 2*BigInt(typemax(Int64))
    @test summarize([movement("first",100;date=p)];through=p).net_minor == 100
    @test_throws ArgumentError summarize([rows[1],rows[1]])
    @test_throws ArgumentError summarize(rows;coverage=:unknown)
    @test_throws ArgumentError summarize(rows;coverage=:invalid)
    @test_throws ArgumentError summarize(rows;period=p+Day(1))
    @test_throws ArgumentError summarize(rows;through=t+Day(1))
    @test_throws ArgumentError summarize(rows;through=p)
    @test_throws ArgumentError summarize([movement("old",1;date=p-Day(1))])
    @test_throws ArgumentError summarize([movement("future",1;date=t+Day(1))])
    @test_throws ArgumentError summarize([movement("fx",1;currency="EUR")])
    @test_throws ArgumentError summarize([movement("scale",1;scale=3)])
    @test_throws ArgumentError summarize(CashMovement[];currency="pln")
    @test_throws ArgumentError summarize(CashMovement[];scale=true)
    @test_throws ArgumentError movement("",1)
    @test_throws ArgumentError movement(" a",1)
    @test_throws ArgumentError movement("zero",0)
    @test_throws ArgumentError movement("bad",1;classification=:pending)
    @test_throws MethodError CashMovement("float",t,1.0;currency="PLN",scale=2,classification=:external)
end
