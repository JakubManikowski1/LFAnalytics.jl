module MultidimensionalIntegration
using Test, LFAnalytics

function dimensions_fixture()
    return [
        DimensionHierarchy("customer",["customer","segment","country"],
            [["c1","retail","PL"],["c2","business","PL"],["c3","business","PL"],
             ["unallocated","unallocated","unallocated"]]),
        DimensionHierarchy("vehicle",["vehicle","fleet"],
            [["v1","north"],["v2","south"],["unallocated","unallocated"]])]
end

fact(id,metric,c,v,amount) = DimensionFact(id,metric,Dict("customer"=>c,"vehicle"=>v),amount)
control(id,amount;coverage=:complete,unit="PLN",scale=2) =
    DimensionMeasure(id;unit_id=unit,scale,coverage,expected_amount=amount)

function facts_fixture()
    return [
        fact("r1","revenue","c1","v1",100),fact("r2","revenue","c1","v2",50),
        fact("r3","revenue","c2","v1",200),fact("r4","revenue","c3","v1",-10),
        fact("k1","costs","c1","v1",40),fact("k2","costs","c2","v1",80),
        fact("k3","costs","unallocated","unallocated",30)]
end

const GRAIN = ["customer"=>"customer","vehicle"=>"vehicle"]
key(g) = Tuple(p.member_id for p in g.key)
metric(a,id) = only(filter(m->m.measure_id==id,a.measures))
group(a,k) = only(filter(g->key(g)==k,a.groups))
function amount(g,id)
    return metric(g,id).amount
end

@testset "Multidimensional - exact sparse aggregation, hierarchy and filters" begin
    dims,facts=dimensions_fixture(),facts_fixture()
    revenue,costs=control("revenue",340),control("costs",150)
    controls=[revenue,costs]
    a=multidimensional_aggregate(facts,dims,controls;group_by=GRAIN)
    @test length(a.groups)==5
    @test key.(a.groups)==[("c1","v1"),("c1","v2"),("c2","v1"),("c3","v1"),("unallocated","unallocated")]
    @test [m.measure_id for m in a.measures]==["costs","revenue"]
    @test metric(a,"revenue").source.amount==340
    @test metric(a,"costs").source.amount==150
    @test metric(a,"revenue").source.fact_count==4
    @test metric(a,"costs").source.fact_count==3
    @test all(m->m.reconciliation==m.grouping_reconciliation==:matched,a.measures)
    @test metric(group(a,("c1","v2")),"costs").coverage==:complete
    @test metric(group(a,("c1","v2")),"costs").fact_count==0
    @test amount(group(a,("c1","v2")),"costs")==0
    @test amount(group(a,("c3","v1")),"revenue")==-10
    @test amount(group(a,("unallocated","unallocated")),"revenue")==0
    @test amount(group(a,("unallocated","unallocated")),"costs")==30
    @test isequal(a,multidimensional_aggregate(reverse(facts),reverse(dims),reverse(controls);group_by=GRAIN))
    @test length(facts)==7

    roll=multidimensional_aggregate(facts,dims,controls;group_by=["customer"=>"segment","vehicle"=>"fleet"])
    @test key.(roll.groups)==[("business","north"),("retail","north"),("retail","south"),("unallocated","unallocated")]
    @test amount(group(roll,("business","north")),"revenue")==190
    @test amount(group(roll,("business","north")),"costs")==80
    @test metric(group(roll,("business","north")),"revenue").fact_count==2

    filter_pl=DimensionFilter("customer","country",["PL"])
    filter_north=DimensionFilter("vehicle","fleet",["north"])
    a=multidimensional_aggregate(facts,dims,controls;group_by=["customer"=>"segment"],filters=[filter_pl])
    @test metric(a,"revenue").source.amount==340
    @test metric(a,"costs").source.amount==150
    @test metric(a,"revenue").selected.amount==340
    @test metric(a,"costs").selected.amount==120
    @test metric(a,"costs").selected.fact_count==2
    @test key.(a.groups)==[("business",),("retail",)]
    @test amount(group(a,("retail",)),"revenue")==150
    @test amount(group(a,("retail",)),"costs")==40
    a=multidimensional_aggregate(facts,dims,controls;group_by=GRAIN,filters=[filter_north,filter_pl])
    @test metric(a,"revenue").selected.amount==290
    @test metric(a,"costs").selected.amount==120
    @test length(a.groups)==3
    @test isequal(a,multidimensional_aggregate(facts,dims,controls;group_by=GRAIN,filters=[filter_pl,filter_north]))
    a=multidimensional_aggregate(facts,dims,controls;group_by=Pair{String,String}[],filters=[filter_pl])
    @test length(a.groups)==1
    @test isempty(only(a.groups).key)
    @test amount(only(a.groups),"costs")==120

    # OR within one filter, AND across levels, with a known empty selection.
    f=DimensionFilter("customer","customer",["c2","c1"])
    a=multidimensional_aggregate(facts,dims,controls;group_by=GRAIN,filters=[f])
    @test metric(a,"revenue").selected.amount==350
    @test only(a.filters).members==["c1","c2"]
    contradiction=DimensionFilter("customer","segment",["unallocated"])
    a=multidimensional_aggregate(facts,dims,controls;group_by=GRAIN,filters=[f,contradiction])
    @test isempty(a.groups)
    @test all(m->m.selected.amount==0 && m.selected.fact_count==0,a.measures)
    @test all(m->m.grouping_reconciliation==:matched,a.measures)
    a=multidimensional_aggregate(facts,dims,controls;group_by=Pair{String,String}[],
        filters=[DimensionFilter("customer","country",String[])])
    @test length(a.groups)==1
    @test all(m->m.amount==0,only(a.groups).measures)
end

@testset "Multidimensional - independent coverage and explicit unknown" begin
    dims,facts=dimensions_fixture(),facts_fixture()
    rev=control("revenue",340)
    partial=control("costs",150;coverage=:partial)
    a=multidimensional_aggregate(facts,dims,[rev,partial];group_by=GRAIN)
    c=metric(a,"costs")
    @test c.declared_coverage==:partial
    @test c.expected_amount==150
    @test c.reconciliation==:not_checked
    @test c.source.coverage==:partial
    @test c.source.observed_amount==150
    @test ismissing(c.source.amount)
    @test c.selected.observed_amount==150
    @test c.grouping_reconciliation==:matched
    observed=metric(group(a,("c1","v1")),"costs")
    @test observed.coverage==:partial
    @test observed.observed_amount==40
    @test ismissing(observed.amount)
    @test observed.reason==:partial_source_coverage
    absent=metric(group(a,("c1","v2")),"costs")
    @test absent.coverage==:unknown
    @test ismissing(absent.observed_amount)
    @test ismissing(absent.amount)
    @test absent.fact_count==0
    @test absent.reason==:no_observed_rows
    a=multidimensional_aggregate(facts,dims,[rev,partial];group_by=GRAIN,
        filters=[DimensionFilter("vehicle","vehicle",["v2"])])
    @test metric(a,"costs").selected.coverage==:unknown
    @test ismissing(metric(a,"costs").selected.observed_amount)
    @test metric(a,"costs").grouping_reconciliation==:not_available
    @test metric(a,"revenue").selected.amount==50

    only_rev=filter(f->f.measure_id=="revenue",facts)
    unknown=control("costs",missing;coverage=:unknown)
    a=multidimensional_aggregate(only_rev,dims,[rev,unknown];group_by=GRAIN)
    @test metric(a,"costs").source.coverage==:unknown
    @test ismissing(metric(a,"costs").source.observed_amount)
    @test metric(a,"costs").selected.reason==:unknown_source_coverage
    @test all(g->metric(g,"costs").reason==:unknown_source_coverage,a.groups)
    a=multidimensional_aggregate(DimensionFact[],dims,[control("revenue",0),unknown];
        group_by=Pair{String,String}[])
    @test length(a.groups)==1
    @test amount(only(a.groups),"revenue")==0
    @test ismissing(amount(only(a.groups),"costs"))
    @test metric(a,"revenue").source.fact_count==0
    @test metric(a,"revenue").reconciliation==:matched
    @test metric(a,"costs").reconciliation==:not_checked

    # A globally partial measure is not promoted by a selected known sum
    # or by numerical equality with its independent control.
    p=segment_profitability(facts,dims,rev,partial;group_by=GRAIN)
    @test ismissing(p.selected.result_minor)
    @test all(g->ismissing(g.result_minor),p.groups)
    @test group(p,("c1","v1")).observed_costs_minor==40
    @test group(p,("c1","v2")).costs_coverage==:unknown
    @test ismissing(group(p,("c1","v2")).observed_costs_minor)
    @test all(g->g.result_reason==:incomplete_inputs,p.groups)
end

@testset "Segment profitability - signed amounts, complete margins and reconciliation" begin
    dims,facts=dimensions_fixture(),facts_fixture()
    r,k=control("revenue",340),control("costs",150)
    p=segment_profitability(facts,dims,r,k;group_by=GRAIN)
    @test p.currency=="PLN"
    @test p.scale==2
    @test p.selected.revenue_minor==340
    @test p.selected.costs_minor==150
    @test p.selected.result_minor==190
    @test p.selected.margin==19//34
    @test group(p,("c1","v1")).margin==3//5
    @test group(p,("c1","v2")).margin==1
    @test group(p,("c1","v2")).costs_minor==0
    @test group(p,("c2","v1")).result_minor==120
    negative=group(p,("c3","v1"))
    @test negative.result_minor==-10
    @test ismissing(negative.margin)
    @test negative.margin_reason==:nonpositive_revenue
    unallocated=group(p,("unallocated","unallocated"))
    @test unallocated.result_minor==-30
    @test unallocated.revenue_minor==0
    @test ismissing(unallocated.margin)
    @test sum(g.result_minor for g in p.groups)==p.selected.result_minor
    p=segment_profitability(facts,dims,r,k;group_by=["customer"=>"country"],
        filters=[DimensionFilter("customer","country",["PL"])])
    @test p.selected.result_minor==220
    @test p.selected.margin==11//17
    @test only(p.groups).margin==p.selected.margin
    @test metric(p.aggregation,"costs").source.amount==150
    @test metric(p.aggregation,"costs").selected.amount==120

    w=BigInt(typemax(Int64))
    wide=[fact("a","revenue","c1","v1",w),fact("b","revenue","c1","v1",w),
          fact("a","costs","c1","v1",-w)]
    p=segment_profitability(wide,dims,control("revenue",2*w),control("costs",-w);group_by=GRAIN)
    @test p.selected.result_minor==3*w
    @test p.selected.margin==3//2
    @test p.selected.result_minor isa BigInt
    @test only(p.groups).margin==3//2
    @test only(p.groups).result_minor==3*w
end

@testset "Multidimensional - independent cross-sectional oracle" begin
    dims=dimensions_fixture()
    segments=Dict("c1"=>"retail","c2"=>"business","c3"=>"business","unallocated"=>"unallocated")
    fleets=Dict("v1"=>"north","v2"=>"south","unallocated"=>"unallocated")
    customers=["c1","c2","c3","unallocated"]
    vehicles=["v1","v2","unallocated"]
    grains=(
        Pair{String,String}[],["customer"=>"customer"],["vehicle"=>"fleet"],
        ["customer"=>"segment","vehicle"=>"vehicle"],["vehicle"=>"fleet","customer"=>"segment"])
    for seed in 1:30
        # The oracle works on raw tuples; no library grouping or hierarchy helpers.
        records=[(; id=string(i),metric=isodd(i+seed) ? "revenue" : "costs",
            customer=customers[1+mod(i*seed+2*i+seed,4)],vehicle=vehicles[1+mod(i+seed,3)],
            value=mod(seed*7+i*13,91)-25) for i in 1:(5+mod(seed,10))]
        facts=[fact(r.id,r.metric,r.customer,r.vehicle,r.value) for r in records]
        totals=Dict(m=>sum((r.value for r in records if r.metric==m);init=0)
                    for m in ("revenue","costs"))
        controls=[control("revenue",totals["revenue"]),control("costs",totals["costs"])]
        for grain in grains, choice in 1:3
            selected=filter(r->choice==1 || (choice==2 ? r.customer in ("c1","c3") : r.vehicle=="v2"),records)
            filters=choice==1 ? DimensionFilter[] : choice==2 ?
                [DimensionFilter("customer","customer",["c1","c3"])] :
                [DimensionFilter("vehicle","fleet",["south"])]
            rawkey=r->Tuple(d=="customer" ? (l=="customer" ? r.customer : segments[r.customer]) :
                (l=="vehicle" ? r.vehicle : fleets[r.vehicle]) for (d,l) in grain)
            keys_expected=sort!(unique(Tuple[rawkey(r) for r in selected]))
            isempty(grain) && isempty(keys_expected) && push!(keys_expected,())
            p=segment_profitability(facts,dims,controls[1],controls[2];group_by=grain,filters)
            a=p.aggregation
            @test key.(a.groups)==keys_expected
            @test length(p.groups)==length(keys_expected)
            for m in ("revenue","costs")
                observed=filter(r->r.metric==m,selected)
                @test metric(a,m).source.amount==totals[m]
                @test metric(a,m).selected.amount==sum((r.value for r in observed);init=0)
                @test metric(a,m).selected.fact_count==length(observed)
                @test metric(a,m).grouping_reconciliation==:matched
                for g in a.groups
                    matches=filter(r->rawkey(r)==key(g),observed)
                    cell=metric(g,m)
                    @test cell.amount==sum((r.value for r in matches);init=0)
                    @test cell.fact_count==length(matches)
                    @test cell.coverage==:complete
                end
            end
            @test p.selected.result_minor==sum((r.metric=="revenue" ? r.value : -r.value for r in selected);init=0)
            @test sum((g.result_minor for g in p.groups);init=0)==p.selected.result_minor
            for g in p.groups
                @test g.result_minor==g.revenue_minor-g.costs_minor
                if g.revenue_minor>0
                    @test g.margin==g.result_minor//g.revenue_minor
                else
                    @test ismissing(g.margin)
                end
            end
        end
    end
end

@testset "Multidimensional - strict validation and full-source reconciliation" begin
    dims,facts=dimensions_fixture(),facts_fixture()
    r,k=control("revenue",340),control("costs",150)
    controls=[r,k]
    calc(f=facts,d=dims,m=controls;group_by=GRAIN,filters=DimensionFilter[])=
        multidimensional_aggregate(f,d,m;group_by,filters)
    @test_throws ArgumentError DimensionHierarchy("",["x"],[["a"]])
    @test_throws ArgumentError DimensionHierarchy("d",String[],[])
    @test_throws ArgumentError DimensionHierarchy("d",["x","x"],[["a","b"]])
    @test_throws ArgumentError DimensionHierarchy("d",["x","y"],[["a"]])
    @test_throws ArgumentError DimensionHierarchy("d",["x","y"],[["a","b"],["a","b"]])
    @test_throws ArgumentError DimensionHierarchy("d",["x","y","z"],[["a","b","c"],["d","b","e"]])
    @test_throws ArgumentError DimensionHierarchy("d",["x"],[[" "]])
    @test_throws ArgumentError DimensionHierarchy("d",["x"],[[missing]])
    @test_throws ArgumentError DimensionMeasure("a";unit_id="PLN",scale=2,coverage=:complete)
    @test_throws ArgumentError DimensionMeasure("a";unit_id="PLN",scale=true,coverage=:unknown)
    @test_throws ArgumentError DimensionMeasure("a";unit_id="PLN",scale=10,coverage=:unknown)
    @test_throws ArgumentError DimensionMeasure("a";unit_id="",scale=2,coverage=:unknown)
    @test_throws ArgumentError DimensionMeasure("a";unit_id="PLN",scale=2,coverage=missing)
    @test_throws ArgumentError control("a",1.0)
    @test_throws ArgumentError control("a",true)
    @test_throws ArgumentError fact("a","revenue","c1","v1",missing)
    @test_throws ArgumentError fact("a","revenue","c1","v1",1//2)
    @test_throws ArgumentError fact("a","revenue","c1","v1",true)
    @test_throws ArgumentError fact("a","revenue",missing,"v1",10)
    @test_throws ArgumentError DimensionFilter("customer","customer",["c1","c1"])
    @test_throws ArgumentError calc(facts,[dims;first(dims)],controls)
    @test_throws ArgumentError calc(facts,dims,[r,r])
    @test_throws ArgumentError calc(facts,dims,DimensionMeasure[])
    @test_throws ArgumentError calc([facts;first(facts)])
    @test_throws ArgumentError calc([facts;fact("other","bad","c1","v1",0)])
    @test_throws ArgumentError calc([facts;fact("other","costs","unknown","v1",0)])
    @test_throws ArgumentError calc([facts;DimensionFact("extra","revenue",Dict("customer"=>"c1"),0)])
    @test_throws ArgumentError calc([facts;DimensionFact("extra","revenue",Dict("customer"=>"c1","other"=>"v1"),0)])
    @test_throws ArgumentError calc([facts;fact("extra","revenue","retail","v1",0)])
    @test_throws ArgumentError calc(;group_by=["customer"=>"country","customer"=>"segment"])
    @test_throws ArgumentError calc(;group_by=["customer"=>"unknown"])
    @test_throws ArgumentError calc(;group_by=["other"=>"customer"])
    @test_throws ArgumentError calc(;group_by=[("customer","customer")])
    @test_throws ArgumentError calc(;filters=[DimensionFilter("customer","customer",["absent"])])
    @test_throws ArgumentError calc(;filters=[DimensionFilter("other","customer",["c1"])])
    @test_throws ArgumentError calc(;filters=[DimensionFilter("customer","other",["c1"])])
    @test_throws ArgumentError calc(;filters=[DimensionFilter("customer","customer",["c1"]),
                                            DimensionFilter("customer","customer",["c2"])])
    only_rev=filter(f->f.measure_id=="revenue",facts)
    @test_throws ArgumentError calc(only_rev,dims,[r,control("costs",missing;coverage=:partial)])
    @test_throws ArgumentError calc(facts,dims,[r,control("costs",missing;coverage=:unknown)])
    # Full source mismatch or duplicate cannot be hidden behind a filter.
    filters=[DimensionFilter("vehicle","vehicle",["v2"])]
    @test_throws ArgumentError calc(facts,dims,[r,control("costs",120)];filters)
    @test_throws ArgumentError calc([facts;first(facts)];filters)
    @test_throws ArgumentError calc([facts;fact("other","costs","c2","other",0)];filters)
    @test_throws ArgumentError segment_profitability(facts,dims,r,k;group_by=GRAIN,
        filters=[DimensionFilter("vehicle","vehicle",["not-listed"])])
    @test_throws ArgumentError segment_profitability(facts,dims,r,control("costs",150;unit="EUR");group_by=GRAIN)
    @test_throws ArgumentError segment_profitability(facts,dims,r,control("costs",150;scale=3);group_by=GRAIN)
    @test_throws ArgumentError segment_profitability(facts,dims,r,r;group_by=GRAIN)
    @test_throws ArgumentError segment_profitability(facts,dims,
        control("revenue",340;unit="hours"),control("costs",150;unit="hours");group_by=GRAIN)

    # Same source fact ID may carry distinct measures. No dimensions
    # represents a one-scope total, not a missing classification.
    shared=[DimensionFact("same","units",Dict(),3),DimensionFact("same","minutes",Dict(),12)]
    a=multidimensional_aggregate(shared,DimensionHierarchy[],
        [control("units",3;unit="piece",scale=0),control("minutes",12;unit="minute",scale=0)];
        group_by=Pair{String,String}[])
    @test amount(only(a.groups),"units")==3
    @test amount(only(a.groups),"minutes")==12
    empty_domain=[DimensionHierarchy("d",["leaf"],[])]
    a=multidimensional_aggregate(DimensionFact[],empty_domain,[control("revenue",0)];group_by=["d"=>"leaf"])
    @test isempty(a.groups)
    @test only(a.measures).selected.amount==0
end
end
