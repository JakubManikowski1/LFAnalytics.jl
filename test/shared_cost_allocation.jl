# Synthetic sources, not tax allocation or an estimate of missing costs.
function mda03_fixture()
    dimensions = [
        DimensionHierarchy("client",["leaf","region"],[["A","north"],["B","north"],
            ["C","south"],["U","unassigned"]]),
        DimensionHierarchy("project",["leaf"],[["X"],["Y"],["U"]])]
    member(c,p) = Dict("client"=>c,"project"=>p)
    money(id,amount;coverage=:complete) =
        DimensionMeasure(id;unit_id="PLN",scale=2,coverage,expected_amount=amount)
    weight(id,amount;coverage=:complete) =
        DimensionMeasure(id;unit_id="hours",scale=0,coverage,expected_amount=amount)
    key_facts = [
        DimensionFact("1","hours",member("A","X"),1),
        DimensionFact("2","hours",member("B","Y"),1),
        DimensionFact("3","hours",member("A","X"),1),
        DimensionFact("4","hours",member("B","Y"),1),
        DimensionFact("5","hours",member("C","Y"),0)]
    keys = [weight("hours",4)]
    pools = [SharedCostPool("rent",101,"hours"),SharedCostPool("refund",-3,"hours"),
        SharedCostPool("other",20,nothing)]
    shared = money("shared",118)
    revenue = money("revenue",400)
    direct = money("direct",120)
    total = money("total",238)
    facts = [
        DimensionFact("1","revenue",member("A","X"),200),
        DimensionFact("2","revenue",member("B","Y"),200),
        DimensionFact("1","direct",member("A","X"),50),
        DimensionFact("2","direct",member("B","Y"),70)]
    options = (; unallocated_members=member("U","U"),allocated_measure_id="allocated",
        unallocated_measure_id="unallocated")
    return (; dimensions,member,money,weight,key_facts,keys,pools,shared,revenue,direct,total,facts,options)
end

function mda03_allocate(f; pools=f.pools,shared=f.shared,key_facts=f.key_facts,
                        keys=f.keys,dimensions=f.dimensions,options=f.options)
    return allocate_shared_costs(pools,dimensions,shared,key_facts,keys;options...)
end

function mda03_profit(f; facts=f.facts,revenue=f.revenue,direct=f.direct,
                      shared=f.shared,total=f.total,pools=f.pools,
                      key_facts=f.key_facts,keys=f.keys,
                      group_by=["client"=>"leaf","project"=>"leaf"],filters=DimensionFilter[])
    return allocated_segment_profitability(facts,f.dimensions,revenue,direct,shared,total,
        pools,key_facts,keys;group_by,filters,f.options...)
end

@testset "MDA-03-A / exact allocation, shared keys and attribution" begin
    f = mda03_fixture()
    result = mda03_allocate(f)
    a = result.audit
    @test a.source.amount == 118
    @test a.reconciliation == :matched
    @test a.allocated.amount == 98
    @test a.unallocated.amount == 20
    @test a.unallocated_abs_minor == 20
    @test a.residual_minor == 0
    @test a.status == :unallocated_costs
    @test [p.pool_id for p in a.pools] == ["other","refund","rent"]
    @test [p.status for p in a.pools] == [:no_key,:allocated,:allocated]
    @test [l.amount_minor for l in a.pools[2].lines] == [-2,-1]
    @test [l.amount_minor for l in a.pools[3].lines] == [51,50]
    @test [l.weight for l in a.pools[3].lines] == [2,2]
    @test [Dict(l.members) for l in a.pools[3].lines] == [f.member("A","X"),f.member("B","Y")]
    @test sum(x.amount for x in result.facts) == 118
    @test length(result.facts) == 5
    @test [m.expected_amount for m in result.measures] == [98,20]
    @test all(m->m.coverage==:complete,result.measures)
    reversed = mda03_allocate(f;pools=reverse(f.pools),key_facts=reverse(f.key_facts),
        dimensions=reverse(f.dimensions))
    @test isequal(reversed.audit,a)
    @test [(x.fact_id,x.measure_id,x.members,x.amount) for x in reversed.facts] ==
        [(x.fact_id,x.measure_id,x.members,x.amount) for x in result.facts]

    p = mda03_profit(f)
    @test p.currency == "PLN"
    @test p.scale == 2
    @test p.source.profitability_before_shared.result_minor == 280
    @test p.selected.attributed_profitability.result_minor == 162
    @test p.selected.attributed_profitability.margin == 81//200
    @test p.selected.cost_residual_minor == 0
    @test p.selected.observed_cost_residual_minor == 0
    @test [g.attributed_profitability.result_minor for g in p.groups] == [101,81,-20]
    @test [g.direct_costs.amount for g in p.groups] == [50,70,0]
    @test [g.allocated_costs.amount for g in p.groups] == [49,49,0]
    @test [g.unallocated_costs.amount for g in p.groups] == [0,0,20]
    @test all(g->g.cost_residual_minor==0,p.groups)
    @test ismissing(last(p.groups).attributed_profitability.margin)
    @test all(m->m.reconciliation==:matched,p.aggregation.measures)
    region = mda03_profit(f;group_by=["client"=>"region"])
    @test [g.key[1].member_id for g in region.groups] == ["north","unassigned"]
    @test [g.attributed_profitability.result_minor for g in region.groups] == [182,-20]
    selected = mda03_profit(f;filters=[DimensionFilter("client","leaf",["A"])])
    @test selected.selected.allocated_costs.amount == 49
    @test selected.selected.attributed_profitability.result_minor == 101
    @test selected.source.attributed_profitability.result_minor == 162
    @test isequal(selected.allocation,p.allocation)
    empty_selection = mda03_profit(f;filters=[DimensionFilter("client","leaf",String[])])
    @test isempty(empty_selection.groups)
    @test empty_selection.selected.attributed_profitability.result_minor == 0
    grand = mda03_profit(f;group_by=Pair{String,String}[])
    @test only(grand.groups).attributed_profitability == grand.selected.attributed_profitability
end

@testset "MDA-03-A / independent keys and zero-value pools" begin
    f = mda03_fixture()
    units = DimensionMeasure("units";unit_id="pieces",scale=0,coverage=:complete,expected_amount=5)
    drivers = vcat(f.key_facts,[DimensionFact("1","units",f.member("C","X"),5)])
    pools = [SharedCostPool("hours-pool",5,"hours"),SharedCostPool("units-pool",7,"units"),
        SharedCostPool("zero-no-key",0,nothing)]
    x = mda03_allocate(f;pools,shared=f.money("shared",12),keys=vcat(f.keys,[units]),key_facts=drivers)
    @test x.audit.allocated.amount == 12
    @test x.audit.unallocated.amount == 0
    @test x.audit.status == :fully_allocated
    @test [l.amount_minor for l in x.audit.pools[1].lines] == [3,2]
    @test only(x.audit.pools[2].lines).amount_minor == 7
    @test Dict(only(x.audit.pools[2].lines).members) == f.member("C","X")
    @test x.audit.pools[3].status == :no_key
    @test only(x.audit.pools[3].lines).amount_minor == 0
end

@testset "MDA-03-A / incomplete coverage, absence and signed unresolved pools" begin
    f = mda03_fixture()
    incomplete = mda03_allocate(f;keys=[f.weight("hours",5;coverage=:partial)])
    @test incomplete.audit.status == :unallocated_costs
    @test incomplete.audit.allocated.amount == 0
    @test incomplete.audit.unallocated.amount == 118
    @test incomplete.audit.unallocated_abs_minor == 124
    @test count(p->p.status==:incomplete_key,incomplete.audit.pools) == 2
    unknown = mda03_allocate(f;keys=[f.weight("hours",missing;coverage=:unknown)],
        key_facts=DimensionFact[])
    @test unknown.audit.unallocated.amount == 118
    @test unknown.audit.allocated.fact_count == 0
    zeros = [DimensionFact("z","hours",f.member("A","X"),0)]
    zero_key = mda03_allocate(f;keys=[f.weight("hours",0)],key_facts=zeros)
    @test count(p->p.status==:zero_weight,zero_key.audit.pools) == 2
    @test zero_key.audit.unallocated.amount == 118
    @test zero_key.audit.unallocated_abs_minor == 124
    cancel = mda03_allocate(f;pools=[SharedCostPool("plus",10,nothing),
        SharedCostPool("minus",-10,nothing)],shared=f.money("shared",0),
        key_facts=DimensionFact[],keys=DimensionMeasure[])
    @test cancel.audit.unallocated.amount == 0
    @test cancel.audit.unallocated_abs_minor == 20
    @test cancel.audit.status == :unallocated_costs
    partial = mda03_allocate(f;pools=f.pools[1:1],shared=f.money("shared",118;coverage=:partial))
    @test partial.audit.source.coverage == :partial
    @test partial.audit.source.observed_amount == 101
    @test ismissing(partial.audit.source.amount)
    @test partial.audit.allocated.observed_amount == 101
    @test ismissing(partial.audit.allocated.amount)
    @test partial.audit.unallocated.coverage == :unknown
    @test ismissing(partial.audit.unallocated.observed_amount)
    @test partial.audit.observed_residual_minor == 0
    @test ismissing(partial.audit.residual_minor)
    @test ismissing(partial.audit.unallocated_abs_minor)
    @test partial.audit.status == :incomplete_source
    empty_unknown = mda03_allocate(f;pools=SharedCostPool[],
        shared=f.money("shared",missing;coverage=:unknown),
        keys=DimensionMeasure[],key_facts=DimensionFact[])
    @test ismissing(empty_unknown.audit.source.amount)
    @test ismissing(empty_unknown.audit.observed_residual_minor)
    @test isempty(empty_unknown.facts)
    @test all(m->m.coverage==:unknown,empty_unknown.measures)
    empty_known = mda03_allocate(f;pools=SharedCostPool[],shared=f.money("shared",0),
        keys=DimensionMeasure[],key_facts=DimensionFact[])
    @test empty_known.audit.status == :fully_allocated
    @test empty_known.audit.source.amount == 0
    @test empty_known.audit.unallocated.amount == 0
    @test empty_known.audit.allocated.amount == 0
    @test empty_known.audit.residual_minor == 0
    @test isempty(empty_known.facts)
    p = mda03_profit(f;shared=f.money("shared",118;coverage=:partial),
        total=f.money("total",238;coverage=:partial))
    @test p.selected.profitability_before_shared.result_minor == 280
    @test ismissing(p.selected.attributed_profitability.result_minor)
    @test p.selected.attributed_profitability.observed_costs_minor == 238
    @test p.selected.attributed_profitability.result_reason == :incomplete_inputs
    @test ismissing(p.selected.cost_residual_minor)
    @test p.selected.observed_cost_residual_minor == 0
    @test all(g->ismissing(g.attributed_profitability.result_minor),p.groups)
    unknown_shared = mda03_profit(f;shared=f.money("shared",missing;coverage=:unknown),
        total=f.money("total",missing;coverage=:partial),pools=SharedCostPool[],
        keys=DimensionMeasure[],key_facts=DimensionFact[])
    @test unknown_shared.selected.attributed_profitability.observed_costs_minor == 120
    @test ismissing(unknown_shared.selected.attributed_profitability.result_minor)
end

@testset "MDA-03-A / independent exact apportionment oracle" begin
    f = mda03_fixture()
    coords = [f.member("A","X"),f.member("B","Y"),f.member("C","X")]
    # Independent rational method: find the minimum squared distance to
    # quotas among all nonnegative integer triples of the required sum,
    # breaking equal objective values toward earlier canonical coordinates.
    for a in 1:3,b in 1:3,c in 1:3,n in 0:9
        weights = [a,b,c]
        quotas = big(n).*weights .// sum(weights)
        candidates = [(i,j,n-i-j) for i in 0:n for j in 0:n-i]
        objective = t -> (sum((t[i]-quotas[i])^2 for i in 1:3),-t[1],-t[2],-t[3])
        expected = first(sort(candidates;by=objective))
        key_facts = [DimensionFact(string(i),"hours",coords[i],weights[i]) for i in 1:3]
        for sign_ in (-1,1)
            pool = SharedCostPool("p",sign_*n,"hours")
            x = mda03_allocate(f;pools=[pool],shared=f.money("shared",sign_*n),
                keys=[f.weight("hours",sum(weights))],key_facts)
            actual = [l.amount_minor for l in only(x.audit.pools).lines]
            @test actual == sign_.*collect(expected)
            @test x.audit.residual_minor == 0
            @test x.audit.status == :fully_allocated
        end
    end
    huge = big(10)^80+1
    x = mda03_allocate(f;pools=[SharedCostPool("p",-huge,"hours")],
        shared=f.money("shared",-huge))
    @test [l.amount_minor for l in only(x.audit.pools).lines] == [-cld(huge,2),-fld(huge,2)]
    @test x.audit.allocated.amount == -huge
end

@testset "MDA-03-A / strict independent source controls" begin
    f = mda03_fixture()
    @test_throws ArgumentError SharedCostPool("",1,nothing)
    @test_throws ArgumentError SharedCostPool("x",true,nothing)
    @test_throws ArgumentError SharedCostPool("x",1.5,nothing)
    @test_throws ArgumentError SharedCostPool("x",1,missing)
    @test_throws ArgumentError mda03_allocate(f;pools=vcat(f.pools,f.pools[1:1]))
    @test_throws ArgumentError mda03_allocate(f;shared=f.money("shared",119))
    @test_throws ArgumentError mda03_allocate(f;shared=f.money("shared",missing;coverage=:unknown))
    @test_throws ArgumentError mda03_allocate(f;pools=SharedCostPool[],
        shared=f.money("shared",missing;coverage=:partial),keys=DimensionMeasure[],key_facts=DimensionFact[])
    @test_throws ArgumentError mda03_allocate(f;keys=DimensionMeasure[])
    @test_throws ArgumentError mda03_allocate(f;keys=vcat(f.keys,f.keys))
    @test_throws ArgumentError mda03_allocate(f;keys=vcat(f.keys,[f.weight("extra",0)]))
    @test_throws ArgumentError mda03_allocate(f;keys=[f.weight("hours",3)])
    @test_throws ArgumentError mda03_allocate(f;keys=[f.weight("hours",-1;coverage=:partial)])
    @test_throws ArgumentError mda03_allocate(f;keys=[f.weight("hours",missing;coverage=:unknown)])
    @test_throws ArgumentError mda03_allocate(f;key_facts=vcat(f.key_facts,f.key_facts[1:1]))
    @test_throws ArgumentError mda03_allocate(f;key_facts=vcat(f.key_facts,
        [DimensionFact("neg","hours",f.member("A","X"),-1),
         DimensionFact("pos","hours",f.member("A","X"),1)]))
    @test_throws ArgumentError mda03_allocate(f;key_facts=vcat(f.key_facts,
        [DimensionFact("u","hours",f.member("U","U"),1)]),keys=[f.weight("hours",5)])
    @test_throws ArgumentError mda03_allocate(f;key_facts=vcat(f.key_facts,
        [DimensionFact("bad","hours",f.member("bad","X"),0)]))
    @test_throws ArgumentError mda03_allocate(f;options=merge(f.options,(;unallocated_members=f.member("Z","U"))))
    @test_throws ArgumentError mda03_allocate(f;options=merge(f.options,(;unallocated_members=Dict("client"=>"U"))))
    @test_throws ArgumentError mda03_allocate(f;options=merge(f.options,(;allocated_measure_id="shared")))
    @test_throws ArgumentError mda03_allocate(f;options=merge(f.options,(;unallocated_measure_id="allocated")))
    @test_throws ArgumentError mda03_allocate(f;dimensions=DimensionHierarchy[])
    @test_throws ArgumentError mda03_allocate(f;dimensions=vcat(f.dimensions,f.dimensions))
    @test_throws ArgumentError mda03_profit(f;total=f.money("total",239),
        filters=[DimensionFilter("client","leaf",String[])])
    @test_throws ArgumentError mda03_profit(f;direct=f.money("direct",121),
        filters=[DimensionFilter("client","leaf",["U"])])
    @test_throws ArgumentError mda03_profit(f;keys=[f.weight("hours",5)],
        filters=[DimensionFilter("client","leaf",String[])])
    @test_throws ArgumentError mda03_profit(f;shared=f.money("shared",118;coverage=:partial))
    @test_throws ArgumentError mda03_profit(f;direct=f.money("direct",120;coverage=:partial))
    @test_throws ArgumentError mda03_profit(f;total=f.money("direct",238))
    @test_throws ArgumentError mda03_profit(f;total=DimensionMeasure("total";unit_id="EUR",
        scale=2,coverage=:complete,expected_amount=238))
    @test_throws ArgumentError mda03_profit(f;total=DimensionMeasure("total";unit_id="PLN",
        scale=3,coverage=:complete,expected_amount=238))
    @test_throws ArgumentError mda03_profit(f;facts=vcat(f.facts,
        [DimensionFact("x","shared",f.member("A","X"),118)]))
    @test_throws ArgumentError mda03_profit(f;facts=vcat(f.facts,f.facts[1:1]))
end
