using Dates: Date, Day

@testset "Open items - exact aging and missing due dates" begin
    t = Date(2026,2,28)
    function item(id, amount; due=missing, cutoff=t, currency="PLN", scale=2)
        OpenItem(id,cutoff,Int64(amount);currency,scale,due_date=due)
    end
    function summarize(rows; coverage=:complete, as_of=t, currency="PLN", scale=2)
        aging_summary(rows;as_of,currency,scale,coverage)
    end
    # 0,1,30,31,60,61,90,91 days past due, plus a future due date.
    rows = [item("today",100;due=t),item("future",200;due=t+Day(1)),
        item("d1",10;due=t-Day(1)),item("d30",20;due=t-Day(30)),
        item("d31",30;due=t-Day(31)),item("d60",40;due=t-Day(60)),
        item("d61",50;due=t-Day(61)),item("d90",60;due=t-Day(90)),
        item("d91",70;due=t-Day(91))]
    s = summarize(rows)
    @test s.status == :complete
    @test s.coverage == :complete
    @test s.as_of == t
    @test s.currency == "PLN"
    @test s.scale == 2
    @test s.total_outstanding_minor == 580
    @test s.observed_total_minor == 580
    @test s.overdue_minor == 280
    @test s.observed_known_overdue_minor == 280
    @test s.overdue_share == 14//29
    @test s.buckets.not_due == (count=2,amount_minor=300)
    @test s.buckets.days_1_30 == (count=2,amount_minor=30)
    @test s.buckets.days_31_60 == (count=2,amount_minor=70)
    @test s.buckets.days_61_90 == (count=2,amount_minor=110)
    @test s.buckets.days_over_90 == (count=1,amount_minor=70)
    @test s.buckets.unknown_due == (count=0,amount_minor=0)
    @test sum(b.amount_minor for b in values(s.buckets)) == s.total_outstanding_minor
    @test isequal(s,summarize(reverse(rows)))
    missing_due = summarize(vcat(rows,[item("undated",420)]))
    @test missing_due.status == :unknown_due_dates
    @test missing_due.total_outstanding_minor == 1000
    @test missing_due.buckets.unknown_due == (count=1,amount_minor=420)
    @test missing_due.observed_known_overdue_minor == 280
    @test ismissing(missing_due.overdue_minor)
    @test ismissing(missing_due.overdue_share)
    partial = summarize(rows;coverage=:partial)
    @test partial.status == :partial
    @test ismissing(partial.total_outstanding_minor)
    @test ismissing(partial.overdue_minor)
    @test partial.observed_known_overdue_minor == 280
    unknown = summarize(OpenItem[];coverage=:unknown)
    @test unknown.status == :unknown
    @test ismissing(unknown.observed_total_minor)
    @test ismissing(unknown.buckets.not_due.amount_minor)
    @test ismissing(unknown.total_outstanding_minor)
    @test ismissing(unknown.observed_known_overdue_minor)
    zero = summarize(OpenItem[])
    @test zero.status == :complete
    @test zero.total_outstanding_minor == 0
    @test zero.overdue_minor == 0
    @test ismissing(zero.overdue_share)
    @test ismissing(summarize(OpenItem[];coverage=:partial).total_outstanding_minor)
    big = summarize([item("large1",typemax(Int64);due=t-Day(1)),item("large2",typemax(Int64);due=t-Day(1))])
    @test big.overdue_minor == 2*BigInt(typemax(Int64))
    @test big.overdue_share == 1//1
    @test_throws ArgumentError summarize([rows[1],rows[1]])
    @test_throws ArgumentError summarize(rows;coverage=:unknown)
    @test_throws ArgumentError summarize(rows;coverage=:invalid)
    @test_throws ArgumentError summarize(rows;as_of=t+Day(1))
    @test_throws ArgumentError summarize([item("fx",1;currency="EUR")])
    @test_throws ArgumentError summarize([item("scale",1;scale=3)])
    @test_throws ArgumentError summarize(OpenItem[];currency="PL")
    @test_throws ArgumentError summarize(OpenItem[];scale=-1)
    @test_throws ArgumentError item(" ",1)
    @test_throws ArgumentError item("zero",0)
    @test_throws ArgumentError item("credit",-1)
    @test_throws MethodError OpenItem("float",t,1.0;currency="PLN",scale=2)
end
