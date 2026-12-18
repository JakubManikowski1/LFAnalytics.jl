module MultidimensionalVarianceTests
using Test, LFAnalytics

function dimensions()
    return [
        DimensionHierarchy("customer",["customer","segment"],
            [["c1","retail"],["c2","business"],["c3","business"],["c4","business"],
             ["c5","retail"],["unallocated","unallocated"]]),
        DimensionHierarchy("vehicle",["vehicle","fleet"],
            [["v1","north"],["v2","south"],["unallocated","unallocated"]])]
end
fact(id,m,c,v,a) = DimensionFact(id,m,Dict("customer"=>c,"vehicle"=>v),a)
control(id,a;coverage=:complete,unit="PLN",scale=2) =
    DimensionMeasure(id;unit_id=unit,scale,coverage,expected_amount=a)
const GRAIN=["customer"=>"customer","vehicle"=>"vehicle"]
function fixture()
    previous=[fact("r1","revenue","c1","v1",100),fact("r2","revenue","c2","v1",100),
        fact("r3","revenue","c3","v2",90),fact("k1","costs","c1","v1",40),
        fact("k2","costs","c2","v1",60),fact("k3","costs","c3","v2",30)]
    current=[fact("r1","revenue","c1","v1",150),fact("r2","revenue","c2","v1",70),
        fact("r4","revenue","c4","v2",80),fact("r5","revenue","c5","v1",-10),
        fact("k1","costs","c1","v1",50),fact("k2","costs","c2","v1",20),
        fact("k4","costs","c4","v2",30),fact("k5","costs","unallocated","unallocated",10)]
    return (; current,previous,dims=dimensions(),cr=control("revenue",290),ck=control("costs",110),
        pr=control("revenue",290),pk=control("costs",130))
end
profit(f=fixture();group_by=GRAIN,filters=DimensionFilter[]) =
    segment_profitability_variance(f.current,f.previous,f.dims,f.cr,f.ck,f.pr,f.pk;group_by,filters)
compare(f=fixture();group_by=GRAIN,filters=DimensionFilter[]) =
    multidimensional_variance(f.current,f.previous,f.dims,[f.cr,f.ck],[f.pr,f.pk];group_by,filters)
key(g)=Tuple(p.member_id for p in g.key)
group(a,k)=only(filter(g->key(g)==k,a.groups))
metric(a,id)=only(filter(m->m.measure_id==id,a.measures))

@testset "Multidimensional variance - exact union, bridge and ranking" begin
    f=fixture()
    p=profit(f);a=p.comparison
    @test p.currency=="PLN"
    @test p.scale==2
    @test p.revenue_measure_id=="revenue"
    @test p.cost_measure_id=="costs"
    @test [m.measure_id for m in a.measures]==["costs","revenue"]
    @test key.(p.groups)==[("c1","v1"),("c2","v1"),("c3","v2"),("c4","v2"),("c5","v1"),("unallocated","unallocated")]
    @test key.(p.groups)==key.(a.groups)
    @test p.selected.previous.result_minor==160
    @test p.selected.current.result_minor==180
    @test p.selected.revenue_effect_minor==0
    @test p.selected.cost_effect_minor==20
    @test p.selected.result_delta_minor==20
    @test p.selected.residual_minor==0
    @test p.selected.margin_delta==2//29
    @test p.source==p.selected
    @test p.grouping_residual_minor==0
    @test p.grouping_reconciliation==:matched
    @test metric(a,"costs").selected.delta_amount==-20
    @test metric(a,"costs").selected.relative_change==-2//13
    @test metric(a,"costs").residual_amount==0
    @test all(m->m.grouping_reconciliation==:matched,a.measures)
    @test all(m->m.current_reconciliation==m.previous_reconciliation==:matched,a.measures)
    @test [g.result_delta_minor for g in p.groups]==[40,10,-60,50,-10,-10]
    @test [g.cost_effect_minor for g in p.groups]==[-10,40,30,-30,0,-10]
    @test key.(p.drivers)==[("c3","v2"),("c4","v2"),("c1","v1"),("c2","v1"),("c5","v1"),("unallocated","unallocated")]
    @test sum(g.result_delta_minor for g in p.groups)==p.selected.result_delta_minor
    new=group(a,("c4","v2"))
    @test metric(new,"revenue").previous.amount==0
    @test metric(new,"revenue").previous.fact_count==0
    @test metric(new,"revenue").delta_amount==80
    @test ismissing(metric(new,"revenue").relative_change)
    @test metric(new,"revenue").relative_reason==:nonpositive_base
    old=group(a,("c3","v2"))
    @test metric(old,"revenue").current.amount==0
    @test metric(old,"revenue").relative_change==-1
    @test ismissing(group(p,("c3","v2")).margin_delta)
    @test group(p,("c3","v2")).margin_reason==:nonpositive_revenue
    @test group(p,("c1","v1")).margin_delta==1//15
    @test group(p,("c5","v1")).current.result_minor==-10
    @test ismissing(group(p,("c5","v1")).current.margin)
    @test isequal(p,profit((;f...,current=reverse(f.current),previous=reverse(f.previous),dims=reverse(f.dims))))
    @test isequal(a,compare(f))
    @test a.measures[1].current_expected_amount==110
    @test a.measures[1].previous_expected_amount==130
end

@testset "Multidimensional variance - filters, hierarchy and isolated source totals" begin
    f=fixture()
    ns=DimensionFilter("vehicle","fleet",["north"])
    bs=DimensionFilter("customer","segment",["business"])
    p=profit(f;group_by=["customer"=>"segment"],filters=[ns])
    @test key.(p.groups)==[("business",),("retail",)]
    @test p.source.result_delta_minor==20
    @test p.selected.previous.revenue_minor==200
    @test p.selected.current.revenue_minor==210
    @test p.selected.previous.costs_minor==100
    @test p.selected.current.costs_minor==70
    @test p.selected.result_delta_minor==40
    @test p.selected.margin_delta==1//6
    @test group(p,("business",)).result_delta_minor==10
    @test group(p,("retail",)).result_delta_minor==30
    p=profit(f;filters=[ns,bs])
    @test only(p.groups).result_delta_minor==10
    @test isequal(p,profit(f;filters=[bs,ns]))
    p=profit(f;group_by=Pair{String,String}[])
    @test key(only(p.groups))==()
    @test only(p.groups).result_delta_minor==20
    p=profit(f;filters=[DimensionFilter("customer","customer",String[])])
    @test isempty(p.groups)
    @test isempty(p.drivers)
    @test p.selected.result_delta_minor==0
    @test ismissing(p.selected.margin_delta)
    @test p.grouping_reconciliation==:matched
    p=profit(f;group_by=Pair{String,String}[],filters=[DimensionFilter("customer","customer",String[])])
    @test key(only(p.groups))==()
    @test only(p.groups).result_delta_minor==0
end

@testset "Multidimensional variance - independent coverage and partial bridge" begin
    f=fixture()
    a=compare((; f...,pk=control("costs",130;coverage=:partial)))
    c=metric(a,"costs")
    @test c.previous_declared_coverage==:partial
    @test c.previous_reconciliation==:not_checked
    @test c.selected.previous.observed_amount==130
    @test ismissing(c.selected.previous.amount)
    @test ismissing(c.selected.delta_amount)
    @test ismissing(c.residual_amount)
    @test c.grouping_reconciliation==:not_available
    @test metric(group(a,("c4","v2")),"costs").previous.coverage==:unknown
    @test ismissing(metric(group(a,("c4","v2")),"costs").previous.observed_amount)
    @test metric(a,"revenue").selected.delta_amount==0
    p=profit((; f...,pk=control("costs",130;coverage=:partial)))
    @test p.selected.revenue_effect_minor==0
    @test ismissing(p.selected.cost_effect_minor)
    @test ismissing(p.selected.result_delta_minor)
    @test ismissing(p.selected.margin_delta)
    @test ismissing(p.grouping_residual_minor)
    @test isempty(p.drivers)
    @test all(g->ismissing(g.result_delta_minor),p.groups)
    @test group(p,("c1","v1")).revenue_effect_minor==50
    @test group(p,("c1","v1")).previous.observed_costs_minor==40
    @test p.selected.result_reason==:incomplete_inputs

    previous=filter(x->x.measure_id=="revenue",f.previous)
    p=profit((; f...,previous,pk=control("costs",missing;coverage=:unknown)))
    @test p.selected.previous.costs_coverage==:unknown
    @test ismissing(p.selected.previous.costs_minor)
    @test p.selected.revenue_effect_minor==0
    @test ismissing(p.selected.cost_effect_minor)
    # Complete empty source vs unknown empty source.
    empty=DimensionFact[]
    f0=(; f...,current=empty,previous=empty,cr=control("revenue",0),ck=control("costs",0),
        pr=control("revenue",0),pk=control("costs",0))
    p=profit(f0;group_by=Pair{String,String}[])
    @test p.selected.result_delta_minor==0
    @test ismissing(p.selected.margin_delta)
    @test only(p.groups).result_delta_minor==0
    p=profit((; f0...,pr=control("revenue",missing;coverage=:unknown));group_by=Pair{String,String}[])
    @test ismissing(p.selected.revenue_effect_minor)
    @test p.selected.cost_effect_minor==0
    @test ismissing(p.selected.result_delta_minor)
    @test p.grouping_reconciliation==:not_available
end

@testset "Multidimensional variance - arbitrary precision and generic measures" begin
    w=big(10)^40
    f=fixture()
    current=[fact("r","revenue","c1","v1",2*w),fact("k","costs","c1","v1",-w)]
    previous=[fact("r","revenue","c1","v1",w),fact("k","costs","c1","v1",w)]
    p=profit((; f...,current,previous,cr=control("revenue",2*w),ck=control("costs",-w),
        pr=control("revenue",w),pk=control("costs",w)))
    @test p.selected.revenue_effect_minor==w
    @test p.selected.cost_effect_minor==2*w
    @test p.selected.result_delta_minor==3*w
    @test p.selected.result_delta_minor isa BigInt
    @test p.selected.margin_delta==3//2
    @test p.selected.margin_delta isa Rational{BigInt}
    x=[DimensionFact("x","hours",Dict(),3),DimensionFact("x","pieces",Dict(),10)]
    y=[DimensionFact("x","hours",Dict(),-2),DimensionFact("x","pieces",Dict(),5)]
    a=multidimensional_variance(x,y,DimensionHierarchy[],
        [control("hours",3;unit="hour",scale=1),control("pieces",10;unit="piece",scale=0)],
        [control("pieces",5;unit="piece",scale=0),control("hours",-2;unit="hour",scale=1)];
        group_by=Pair{String,String}[])
    @test metric(a,"hours").selected.delta_amount==5
    @test ismissing(metric(a,"hours").selected.relative_change)
    @test metric(a,"pieces").selected.relative_change==1
    @test metric(a,"pieces").unit_id=="piece"
    @test metric(a,"hours").scale==1
    @test length(a.groups)==1
end

@testset "Multidimensional variance - independent raw-fact oracle" begin
    f=fixture()
    seg=Dict("c1"=>"retail","c2"=>"business","c3"=>"business","c4"=>"business","c5"=>"retail",
        "unallocated"=>"unallocated")
    for seed in 1:24
        records=t->[(;id=string(j),m=isodd(j+t) ? "revenue" : "costs",
            c=("c1","c2","c3","c4","c5","unallocated")[1+mod(j*seed+t,6)],
            v=("v1","v2","unallocated")[1+mod(j+t,3)],a=mod(seed*7+j*13+t*11,103)-35)
            for j in 1:(6+mod(seed+t,9))]
        x,y=records(1),records(2)
        make=rows->[fact(r.id,r.m,r.c,r.v,r.a) for r in rows]
        total=(rows,id)->sum((r.a for r in rows if r.m==id);init=0)
        ff=(; f...,current=make(x),previous=make(y),cr=control("revenue",total(x,"revenue")),
            ck=control("costs",total(x,"costs")),pr=control("revenue",total(y,"revenue")),
            pk=control("costs",total(y,"costs")))
        for grain in (GRAIN,["customer"=>"segment"],Pair{String,String}[]), choice in 1:3
            filters=choice==1 ? DimensionFilter[] : choice==2 ?
                [DimensionFilter("vehicle","vehicle",["v1"])] :
                [DimensionFilter("customer","segment",["business"])]
            match=r->choice==1 || (choice==2 ? r.v=="v1" : seg[r.c]=="business")
            xs,ys=filter(match,x),filter(match,y)
            rawkey=r->Tuple(d=="customer" ? (l=="customer" ? r.c : seg[r.c]) : r.v for (d,l) in grain)
            expected=sort!(unique(Tuple[rawkey(r) for r in vcat(xs,ys)]))
            isempty(grain) && isempty(expected) && push!(expected,())
            p=profit(ff;group_by=grain,filters)
            a=p.comparison
            @test key.(a.groups)==expected
            for id in ("revenue","costs")
                m=metric(a,id)
                @test m.source.current.amount==total(x,id)
                @test m.source.previous.amount==total(y,id)
                @test m.selected.delta_amount==total(xs,id)-total(ys,id)
                @test m.residual_amount==0
                for g in a.groups
                    c=metric(g,id)
                    xx=filter(r->rawkey(r)==key(g)&&r.m==id,xs)
                    yy=filter(r->rawkey(r)==key(g)&&r.m==id,ys)
                    @test c.current.amount==sum((r.a for r in xx);init=0)
                    @test c.previous.amount==sum((r.a for r in yy);init=0)
                    @test c.current.fact_count==length(xx)
                    @test c.previous.fact_count==length(yy)
                    @test c.delta_amount==c.current.amount-c.previous.amount
                    @test isequal(c.relative_change,c.previous.amount>0 ? c.delta_amount//c.previous.amount : missing)
                end
            end
            @test p.selected.result_delta_minor==total(xs,"revenue")-total(xs,"costs")-
                total(ys,"revenue")+total(ys,"costs")
            @test p.grouping_residual_minor==0
            @test sum((g.result_delta_minor for g in p.groups);init=0)==p.selected.result_delta_minor
            for g in p.groups
                @test g.result_delta_minor==g.revenue_effect_minor+g.cost_effect_minor
                @test g.residual_minor==0
                @test isequal(g.margin_delta,g.current.revenue_minor>0&&g.previous.revenue_minor>0 ?
                    g.current.result_minor//g.current.revenue_minor-g.previous.result_minor//g.previous.revenue_minor : missing)
            end
        end
    end
end

@testset "Multidimensional variance - strict comparability and source validation" begin
    f=fixture()
    @test_throws ArgumentError compare((;f...,pr=control("other",290)))
    @test_throws ArgumentError compare((;f...,pr=control("revenue",290;unit="EUR")))
    @test_throws ArgumentError compare((;f...,pr=control("revenue",290;scale=3)))
    @test_throws ArgumentError compare((;f...,pr=control("costs",290)))
    # Both single-snapshot aggregation and two-snapshot comparison use the
    # same nonempty, unique measure-index validation.
    for controls in (DimensionMeasure[], [f.cr,f.cr])
        @test_throws ArgumentError multidimensional_aggregate(f.current,f.dims,controls;group_by=GRAIN)
        @test_throws ArgumentError multidimensional_variance(f.current,f.previous,f.dims,
            controls,[f.pr,f.pk];group_by=GRAIN)
        @test_throws ArgumentError multidimensional_variance(f.current,f.previous,f.dims,
            [f.cr,f.ck],controls;group_by=GRAIN)
    end
    @test_throws ArgumentError profit((;f...,pr=control("costs",130),pk=control("revenue",290)))
    @test_throws ArgumentError profit((;f...,ck=control("costs",110;unit="EUR")))
    @test_throws ArgumentError profit((;f...,cr=control("revenue",290;unit="hours"),ck=control("costs",110;unit="hours")))
    filters=[DimensionFilter("vehicle","vehicle",["v2"])]
    @test_throws ArgumentError compare((;f...,pr=control("revenue",291));filters)
    @test_throws ArgumentError compare((;f...,ck=control("costs",111));filters)
    @test_throws ArgumentError compare((;f...,previous=[f.previous;first(f.previous)]);filters)
    @test_throws ArgumentError compare((;f...,current=[f.current;fact("bad","costs","unknown","v1",0)]);filters)
    @test_throws ArgumentError compare((;f...,pk=control("costs",missing;coverage=:unknown));filters)
    @test_throws ArgumentError compare(f;group_by=["customer"=>"unknown"])
    @test_throws ArgumentError compare(f;filters=[DimensionFilter("vehicle","fleet",["other"])])
    @test_throws ArgumentError multidimensional_variance(DimensionFact[],DimensionFact[],DimensionHierarchy[],
        DimensionMeasure[],DimensionMeasure[];group_by=Pair{String,String}[])
end
end
