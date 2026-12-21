function mda04_fixture()
    dimensions = [
        DimensionHierarchy("client",["leaf","region"],[["A","north"],["B","north"],
            ["C","south"],["U","unassigned"]]),
        DimensionHierarchy("project",["leaf"],[["X"],["Y"],["U"]])]
    member(c,p) = Dict("client"=>c,"project"=>p)
    money(id,n;coverage=:complete) =
        DimensionMeasure(id;unit_id="PLN",scale=2,coverage,expected_amount=n)
    hours(n;coverage=:complete) =
        DimensionMeasure("hours";unit_id="hours",scale=0,coverage,expected_amount=n)
    measures = [money("revenue",100),hours(4),money("unknown",missing;coverage=:unknown)]
    facts = [
        DimensionFact("1","revenue",member("A","X"),70),
        DimensionFact("2","revenue",member("A","X"),-10),
        DimensionFact("3","revenue",member("A","Y"),10),
        DimensionFact("4","revenue",member("B","X"),20),
        DimensionFact("5","revenue",member("C","Y"),10),
        DimensionFact("6","revenue",member("U","U"),0),
        DimensionFact("1","hours",member("B","X"),3),
        DimensionFact("2","hours",member("C","Y"),1),
        DimensionFact("3","hours",member("B","Y"),0)]
    return (; dimensions,member,money,hours,measures,facts)
end

function mda04_report(f; facts=f.facts,dimensions=f.dimensions,measures=f.measures,
                      group_by=["client"=>"leaf","project"=>"leaf"],
                      filters=DimensionFilter[],top_ns=[1,3,5,10])
    return portfolio_concentration(facts,dimensions,measures;group_by,filters,top_ns)
end
mda04_metric(result,id) = only(filter(p->p.measure_id==id,result.portfolios))
mda04_key(row) = Tuple(k.member_id for k in row.key)

@testset "MDA-04-A / exact multidimensional shares and independent units" begin
    f = mda04_fixture()
    r = mda04_report(f)
    @test r.top_ns == [1,3,5,10]
    @test [p.measure_id for p in r.portfolios] == ["hours","revenue","unknown"]
    rev = mda04_metric(r,"revenue")
    @test rev.unit_id == "PLN"
    @test rev.scale == 2
    @test rev.declared_coverage == :complete
    @test rev.denominator_scope == :selected
    @test rev.denominator.amount == 100
    @test rev.denominator.fact_count == 6
    @test rev.share_reason == :ok
    @test rev.observed_group_count == 5
    @test rev.positive_group_count == 4
    @test rev.zero_group_count == 1
    @test rev.negative_group_count == 0
    @test mda04_key.(rev.entries) == [("A","X"),("B","X"),("A","Y"),("C","Y"),("U","U")]
    @test [e.observed_rank for e in rev.entries] == collect(1:5)
    @test [e.cell.amount for e in rev.entries] == [60,20,10,10,0]
    @test [e.cell.fact_count for e in rev.entries] == [2,1,1,1,1]
    @test [e.share for e in rev.entries] == [3//5,1//5,1//10,1//10,0//1]
    @test [e.cumulative_share for e in rev.entries] == [3//5,4//5,9//10,1//1,1//1]
    @test [t.n for t in rev.top_shares] == [1,3,5,10]
    @test [t.share for t in rev.top_shares] == [3//5,9//10,1//1,1//1]
    @test rev.hhi == 21//50
    @test rev.effective_group_count == 50//21
    @test rev.hhi isa Rational{BigInt}
    @test all(e->e.share isa Rational{BigInt},rev.entries)
    h = mda04_metric(r,"hours")
    @test h.denominator.amount == 4
    @test h.unit_id == "hours"
    @test h.scale == 0
    @test h.observed_group_count == 3
    @test h.zero_group_count == 1
    @test mda04_key.(h.entries) == [("B","X"),("C","Y"),("B","Y")]
    @test h.hhi == 5//8
    @test h.effective_group_count == 8//5
    @test length(r.aggregation.groups) == 6
    @test :matched == only(filter(m->m.measure_id=="revenue",r.aggregation.measures)).reconciliation
    u = mda04_metric(r,"unknown")
    @test isempty(u.entries)
    @test u.observed_group_count == 0
    @test u.share_reason == :unknown_coverage
    @test ismissing(u.denominator.amount)
    @test ismissing(u.hhi)
    @test all(t->ismissing(t.share),u.top_shares)
    @test isequal(mda04_report(f;facts=reverse(f.facts),dimensions=reverse(f.dimensions),
        measures=reverse(f.measures),top_ns=[10,5,3,1]),r)
    @test length(f.facts)==9
end

@testset "MDA-04-A / explicit grain, filters and denominator" begin
    f = mda04_fixture()
    clients = mda04_metric(mda04_report(f;group_by=["client"=>"leaf"]),"revenue")
    @test [e.cell.amount for e in clients.entries] == [70,20,10,0]
    @test clients.hhi == 27//50
    regions = mda04_metric(mda04_report(f;group_by=["client"=>"region"]),"revenue")
    @test [e.cell.amount for e in regions.entries] == [90,10,0]
    @test regions.hhi == 41//50
    @test regions.top_shares[1].share == 9//10
    selected = mda04_report(f;filters=[DimensionFilter("client","leaf",["A","B"])],
        top_ns=[2,1,typemax(Int)])
    rev = mda04_metric(selected,"revenue")
    @test rev.denominator.amount == 90
    @test selected.top_ns == [1,2,typemax(Int)]
    @test [t.share for t in rev.top_shares] == [2//3,8//9,1//1]
    @test rev.hhi == 41//81
    source = only(filter(m->m.measure_id=="revenue",selected.aggregation.measures))
    @test source.source.amount == 100
    @test source.selected.amount == 90
    @test source.expected_amount == 100
    @test source.reconciliation == :matched
    @test source.grouping_reconciliation == :matched
    single = mda04_metric(mda04_report(f;filters=[DimensionFilter("project","leaf",["U"]),
        DimensionFilter("client","leaf",["C","U"])]),"revenue")
    @test single.observed_group_count == 1
    @test single.denominator.amount == 0
    @test single.share_reason == :nonpositive_total
    @test ismissing(only(single.entries).share)
    empty_result = mda04_report(f;filters=[DimensionFilter("client","leaf",String[])])
    empty_rev = mda04_metric(empty_result,"revenue")
    @test isempty(empty_rev.entries)
    @test empty_rev.denominator.amount == 0
    @test empty_rev.share_reason == :nonpositive_total
    @test ismissing(empty_rev.hhi)
    @test isempty(empty_result.aggregation.groups)
end

@testset "MDA-04-A / signed bases and incomplete coverage" begin
    f = mda04_fixture()
    facts = [x.fact_id=="4" && x.measure_id=="revenue" ?
        DimensionFact(x.fact_id,x.measure_id,Dict(x.members),-20) : x for x in f.facts]
    measures = [f.money("revenue",60),f.hours(4),f.measures[3]]
    r = mda04_report(f;facts,measures)
    rev = mda04_metric(r,"revenue")
    @test rev.denominator.amount == 60
    @test rev.negative_group_count == 1
    @test rev.share_reason == :negative_category
    @test last(rev.entries).cell.amount == -20
    @test all(e->ismissing(e.share) && ismissing(e.cumulative_share),rev.entries)
    @test all(t->ismissing(t.share),rev.top_shares)
    @test ismissing(rev.hhi)
    @test ismissing(rev.effective_group_count)
    @test mda04_metric(r,"hours").hhi == 5//8
    # Explicit selection can have a valid base, even though the broader
    # source contains a negative group. The source remains reconciled.
    sub = mda04_report(f;facts,measures,filters=[DimensionFilter("client","leaf",["A","C"])])
    rev = mda04_metric(sub,"revenue")
    @test rev.denominator.amount == 80
    @test rev.share_reason == :ok
    @test rev.hhi == 19//32
    @test only(filter(m->m.measure_id=="revenue",sub.aggregation.measures)).source.amount==60

    partial_controls = [f.money("revenue",100;coverage=:partial),f.hours(4),f.measures[3]]
    partial = mda04_metric(mda04_report(f;measures=partial_controls),"revenue")
    @test partial.denominator.coverage == :partial
    @test partial.denominator.observed_amount == 100
    @test ismissing(partial.denominator.amount)
    @test partial.share_reason == :partial_coverage
    @test partial.observed_group_count == 5
    @test all(e->ismissing(e.share),partial.entries)
    @test ismissing(partial.hhi)
    observed_none = mda04_metric(mda04_report(f;measures=partial_controls,
        filters=[DimensionFilter("client","leaf",String[])]),"revenue")
    @test observed_none.declared_coverage == :partial
    @test observed_none.denominator.coverage == :unknown
    @test ismissing(observed_none.denominator.observed_amount)
    @test observed_none.share_reason == :unknown_coverage
    @test isempty(observed_none.entries)
    zero = portfolio_concentration(DimensionFact[],f.dimensions,[f.money("revenue",0)];
        group_by=["client"=>"leaf"])
    @test only(zero.portfolios).share_reason == :nonpositive_total
    @test only(zero.portfolios).denominator.amount == 0
    negative = portfolio_concentration([DimensionFact("x","revenue",f.member("A","X"),-3)],
        f.dimensions,[f.money("revenue",-3)];group_by=["client"=>"leaf"])
    @test only(negative.portfolios).share_reason == :nonpositive_total
    @test ismissing(only(negative.portfolios).hhi)
    huge = big(10)^80+3
    wide = portfolio_concentration([DimensionFact("x","revenue",f.member("A","X"),2huge),
        DimensionFact("y","revenue",f.member("B","X"),huge)],f.dimensions,
        [f.money("revenue",3huge)];group_by=["client"=>"leaf"])
    @test only(wide.portfolios).denominator.amount == 3huge
    @test [e.share for e in only(wide.portfolios).entries] == [2//3,1//3]
    @test only(wide.portfolios).hhi == 5//9
    @test only(wide.portfolios).effective_group_count == 9//5
end

@testset "MDA-04-A / independent exact oracle and Basic parity" begin
    dims = [DimensionHierarchy("category",["leaf"],[["a"],["b"],["c"]])]
    for a in -2:4,b in -2:4,c in -2:4
        values = Int64[a,b,c]
        ids = ["a","b","c"]
        # Reference HHI is sum of squares divided by total squared; the
        # prefix oracle enumerates each subset independently of the helper.
        t = sum(values)
        measure = DimensionMeasure("amount";unit_id="PLN",scale=2,
            coverage=:complete,expected_amount=t)
        facts = [DimensionFact(id,"amount",Dict("category"=>id),v) for (id,v) in zip(ids,values)]
        result = only(portfolio_concentration(facts,dims,[measure];group_by=["category"=>"leaf"],
            top_ns=[1,2,3,4]).portfolios)
        basic = category_breakdown([CategoryAmount(id,v) for (id,v) in zip(ids,values)];
            coverage=:complete,expected_minor=t)
        order = sortperm(eachindex(values);by=i->(-values[i],ids[i]))
        reason = t<=0 ? :nonpositive_total : any(v->v<0,values) ? :negative_category : :ok
        @test result.share_reason == basic.share_reason == reason
        @test [e.key[1].member_id for e in result.entries] == ids[order]
        @test isequal([e.share for e in result.entries],[e.share for e in basic.entries])
        @test isequal(result.hhi,basic.concentration.hhi)
        @test isequal(result.top_shares[1].share,basic.concentration.top1_share)
        @test isequal(result.top_shares[3].share,basic.concentration.top3_share)
        if reason==:ok
            @test result.hhi == sum(v^2 for v in values)//(t^2)
            @test result.effective_group_count == t^2//sum(v^2 for v in values)
            @test sum(e.share for e in result.entries)==1
            for n in 1:4
                k=min(3,n)
                largest = maximum(sum(values[j] for j in 1:3 if (mask & (1<<(j-1)))!=0)
                    for mask in 1:7 if count_ones(mask)==k)
                @test result.top_shares[n].share == largest//t
            end
        else
            @test ismissing(result.hhi)
            @test all(e->ismissing(e.share),result.entries)
            @test all(t->ismissing(t.share),result.top_shares)
        end
    end
end

@testset "MDA-04-A / validation and full-source reconciliation" begin
    f = mda04_fixture()
    @test_throws ArgumentError mda04_report(f;group_by=Pair{String,String}[])
    @test_throws ArgumentError mda04_report(f;group_by=["client"=>"missing"])
    @test_throws ArgumentError mda04_report(f;group_by=["client"=>"leaf","client"=>"region"])
    for thresholds in (Int[],[0],[1,-1],[1,1],[true],[1.0],["1"],[big(typemax(Int))+1])
        @test_throws ArgumentError mda04_report(f;top_ns=thresholds)
    end
    @test_throws ArgumentError mda04_report(f;measures=DimensionMeasure[])
    @test_throws ArgumentError mda04_report(f;measures=vcat(f.measures,f.measures[1:1]))
    @test_throws ArgumentError mda04_report(f;facts=vcat(f.facts,f.facts[1:1]))
    @test_throws ArgumentError mda04_report(f;facts=vcat(f.facts,
        [DimensionFact("extra","revenue",f.member("missing","X"),0)]),
        filters=[DimensionFilter("client","leaf",String[])])
    @test_throws ArgumentError mda04_report(f;measures=[f.money("revenue",101),f.hours(4),f.measures[3]],
        filters=[DimensionFilter("client","leaf",String[])])
    @test_throws ArgumentError mda04_report(f;measures=[f.money("revenue",100),f.hours(5),f.measures[3]],
        filters=[DimensionFilter("client","leaf",["A"])])
    @test_throws ArgumentError mda04_report(f;facts=vcat(f.facts,
        [DimensionFact("x","unknown",f.member("A","X"),0)]))
    @test_throws ArgumentError mda04_report(f;filters=[DimensionFilter("client","leaf",["not-declared"])])
end
