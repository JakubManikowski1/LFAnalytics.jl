# Synthetic product snapshots. The reference expectations below use explicit
# controls independent of the PVM implementation, and exact staged revenues.
function pvm_dimensions(ids=["A","B","C","D","E","F","G","H"])
    return [DimensionHierarchy("product",["sku","family"],[[id,"all"] for id in ids]),
        DimensionHierarchy("channel",["leaf"],[["web"],["store"]])]
end

function pvm_facts(rows)
    facts = DimensionFact[]
    for (i,(id,channel,revenue,quantity)) in enumerate(rows)
        members = Dict("product"=>id,"channel"=>channel)
        ismissing(revenue) || push!(facts,DimensionFact(string(i),"revenue",members,revenue))
        ismissing(quantity) || push!(facts,DimensionFact(string(i),"quantity",members,quantity))
    end
    return facts
end

function pvm_controls(revenue,quantity;currency="PLN",scale=2,unit="piece",qscale=0,
                      rcoverage=:complete,qcoverage=:complete)
    return (DimensionMeasure("revenue";unit_id=currency,scale,coverage=rcoverage,expected_amount=revenue),
        DimensionMeasure("quantity";unit_id=unit,scale=qscale,coverage=qcoverage,expected_amount=quantity))
end

function pvm_report(current,previous,cc,pc;dimensions=pvm_dimensions(),
                    group_by=["product"=>"sku"],filters=DimensionFilter[])
    return price_volume_mix(pvm_facts(current),pvm_facts(previous),dimensions,
        cc...,pc...;group_by,filters)
end

pvm_product(report,id) = only(p for p in report.products if only(p.key).member_id==id)

@testset "PVM-01-A / exact staged revenue bridge and product grain" begin
    previous = [("A","web",600,60),("B","store",800,40)]
    current = [("A","web",720,60),("B","store",1080,60)]
    cc,pc = pvm_controls(1800,120),pvm_controls(1400,100)
    r = pvm_report(current,previous,cc,pc)
    @test r.currency=="PLN"
    @test r.scale==2
    @test r.quantity_unit_id=="piece"
    @test r.quantity_scale==0
    @test r.cohort==(product_count=2,previous_quantity=100,current_quantity=120)
    @test r.convention==:baseline_volume_then_mix_then_current_quantity_price
    @test r.bridge.status==:ok
    @test r.bridge.revenue_delta_minor==400
    @test r.bridge.residual_minor==0
    @test r.bridge.reconciliation==:matched
    @test r.bridge.effects.volume_effect_minor==280
    @test r.bridge.effects.mix_effect_minor==120
    @test r.bridge.effects.price_effect_minor==0
    @test r.bridge.effects.entry_effect_minor==0
    @test r.bridge.effects.exit_effect_minor==0
    @test r.bridge.effects.unattributed_effect_minor==0
    a,b = pvm_product(r,"A"),pvm_product(r,"B")
    @test a.previous_unit_price==10
    @test a.current_unit_price==12
    @test b.previous_unit_price==20
    @test b.current_unit_price==18
    @test a.effects.volume_effect_minor==120
    @test a.effects.mix_effect_minor==-120
    @test a.effects.price_effect_minor==120
    @test b.effects.volume_effect_minor==160
    @test b.effects.mix_effect_minor==240
    @test b.effects.price_effect_minor==-120
    @test all(x->x isa Rational{BigInt},values(r.bridge.effects))
    @test sum(values(a.effects))==120
    @test sum(values(b.effects))==280
    @test isequal(r,pvm_report(reverse(current),reverse(previous),cc,pc;
        dimensions=reverse(pvm_dimensions()))) # fact IDs change but counts/amounts do not

    selected = pvm_report(current,previous,cc,pc;
        filters=[DimensionFilter("channel","leaf",["web"])])
    @test selected.cohort.product_count==1
    @test selected.bridge.effects.volume_effect_minor==0
    @test selected.bridge.effects.mix_effect_minor==0
    @test selected.bridge.effects.price_effect_minor==120
    @test selected.bridge.revenue_delta_minor==120
    revenue = only(m for m in selected.comparison.measures if m.measure_id=="revenue")
    @test revenue.source.delta_amount==400
    @test revenue.current_reconciliation==:matched
    @test revenue.previous_reconciliation==:matched

    @test_throws ArgumentError pvm_report(current,previous,pvm_controls(1799,120),pc;
        filters=[DimensionFilter("channel","leaf",["web"])])
    @test_throws ArgumentError pvm_report(current,previous,cc,pvm_controls(1400,99);
        filters=[DimensionFilter("channel","leaf",["web"])])
end

@testset "PVM-01-A / sparse activity, signed corrections and zero quantities" begin
    previous = [("A","web",300,30),("C","web",100,5),("D","web",50,0),
        ("E","web",50,-2),("F","web",20,2),("G","web",0,0)]
    current = [("A","web",360,30),("B","web",90,3),("D","web",75,0),
        ("E","web",20,1),("F","web",-10,2),("G","web",0,0)]
    r = pvm_report(current,previous,pvm_controls(535,36),pvm_controls(520,35))
    @test r.cohort==(product_count=1,previous_quantity=30,current_quantity=30)
    @test r.bridge.status==:reconciled_with_unattributed
    @test r.bridge.revenue_delta_minor==15
    @test r.bridge.effects.volume_effect_minor==0
    @test r.bridge.effects.mix_effect_minor==0
    @test r.bridge.effects.price_effect_minor==60
    @test r.bridge.effects.entry_effect_minor==90
    @test r.bridge.effects.exit_effect_minor==-100
    @test r.bridge.effects.unattributed_effect_minor==-35
    @test r.bridge.residual_minor==0
    @test pvm_product(r,"B").status==:entry
    @test ismissing(pvm_product(r,"B").previous_unit_price)
    @test pvm_product(r,"B").quantity.previous.fact_count==0
    @test pvm_product(r,"C").status==:exit
    @test ismissing(pvm_product(r,"C").current_unit_price)
    @test pvm_product(r,"D").reason==:revenue_without_quantity
    @test pvm_product(r,"E").reason==:negative_quantity
    @test pvm_product(r,"F").reason==:negative_revenue
    @test pvm_product(r,"G").status==:inactive
    @test !any(p->only(p.key).member_id=="H",r.products)
    @test all(p->sum(values(p.effects))==p.revenue.delta_amount,r.products)

    # Net signed facts can cancel inside the same product. The price is
    # a realized net ratio, not a reconstruction of individual sale prices.
    corrected = pvm_report([("A","web",120,10),("A","web",-20,-2)],
        [("A","web",100,10)],pvm_controls(100,8),pvm_controls(100,10))
    @test corrected.bridge.status==:ok
    @test corrected.bridge.effects.volume_effect_minor==-20
    @test corrected.bridge.effects.price_effect_minor==20
    @test corrected.bridge.effects.mix_effect_minor==0
    @test corrected.bridge.residual_minor==0

    # No common active product means no PVM denominator; entry/exit remains exact.
    separate = pvm_report([("B","web",90,3)],[("A","web",100,5)],
        pvm_controls(90,3),pvm_controls(100,5))
    @test separate.cohort.product_count==0
    @test separate.bridge.status==:no_comparable_products
    @test separate.bridge.effects.entry_effect_minor==90
    @test separate.bridge.effects.exit_effect_minor==-100
    @test separate.bridge.residual_minor==0
    empty = pvm_report([],[],pvm_controls(0,0),pvm_controls(0,0))
    @test isempty(empty.products)
    @test empty.bridge.status==:no_comparable_products
    @test all(iszero,values(empty.bridge.effects))
    @test empty.bridge.reconciliation==:matched

    free = pvm_report([("A","web",20,2)],[("A","web",0,2)],
        pvm_controls(20,2),pvm_controls(0,2))
    @test pvm_product(free,"A").previous_unit_price==0
    @test pvm_product(free,"A").status==:comparable
    @test free.bridge.effects.price_effect_minor==20
end

@testset "PVM-01-A / coverage and units" begin
    previous = [("A","web",100,10),("B","store",90,9)]
    current = [("A","web",120,12),("B","store",100,missing)]
    pc = pvm_controls(190,19)
    partial = pvm_report(current,previous,pvm_controls(220,missing;qcoverage=:partial),pc)
    @test partial.bridge.status==:incomplete_inputs
    @test partial.bridge.revenue_delta_minor==30
    @test all(ismissing,values(partial.bridge.effects))
    @test ismissing(partial.bridge.residual_minor)
    @test partial.bridge.reconciliation==:not_available
    @test ismissing(partial.cohort.product_count)
    @test ismissing(partial.cohort.previous_quantity)
    @test all(p->p.status==:incomplete,partial.products)
    @test ismissing(pvm_product(partial,"A").current_unit_price)
    @test ismissing(pvm_product(partial,"B").quantity.current.amount)
    @test all(p->all(ismissing,values(p.effects)),partial.products)
    limited = pvm_report(current,previous,pvm_controls(220,missing;qcoverage=:partial),pc;
        filters=[DimensionFilter("channel","leaf",["web"])])
    @test limited.bridge.status==:incomplete_inputs
    @test limited.bridge.revenue_delta_minor==20
    unknown = pvm_report([("A","web",missing,7)],previous,
        pvm_controls(missing,7;rcoverage=:unknown),pc)
    @test ismissing(unknown.bridge.revenue_delta_minor)
    @test ismissing(pvm_product(unknown,"A").current_unit_price)
    @test all(ismissing,values(unknown.bridge.effects))

    # Integer ticks are hundredths of kg. Price is grosz per kg, not per tick.
    scaled = pvm_report([("A","web",303,200)],[("A","web",100,125)],
        pvm_controls(303,200;unit="kg",qscale=2),pvm_controls(100,125;unit="kg",qscale=2))
    a = pvm_product(scaled,"A")
    @test scaled.quantity_scale==2
    @test scaled.quantity_unit_id=="kg"
    @test a.previous_unit_price==80
    @test a.current_unit_price==303//2
    @test a.effects.volume_effect_minor==60
    @test a.effects.price_effect_minor==143
    @test a.effects.mix_effect_minor==0
    @test scaled.bridge.residual_minor==0

    cc = pvm_controls(120,12)
    prev = [("A","web",100,10)]
    cur = [("A","web",120,12)]
    good = pvm_controls(100,10)
    @test_throws ArgumentError pvm_report(cur,prev,cc,pvm_controls(100,10;unit="kg"))
    @test_throws ArgumentError pvm_report(cur,prev,cc,pvm_controls(100,10;qscale=1))
    @test_throws ArgumentError pvm_report(cur,prev,cc,pvm_controls(100,10;currency="EUR"))
    @test_throws ArgumentError pvm_report(cur,prev,cc,pvm_controls(100,10;scale=0))
    @test_throws ArgumentError pvm_report(cur,prev,pvm_controls(120,12;currency="pln"),
        pvm_controls(100,10;currency="pln"))
    @test_throws ArgumentError pvm_report(cur,prev,cc,reverse(good))
    @test_throws ArgumentError pvm_report(cur,prev,(cc[1],cc[1]),(good[1],good[1]))
    @test_throws ArgumentError pvm_report(cur,prev,cc,good;group_by=Pair{String,String}[])
    @test_throws ArgumentError pvm_report(cur,prev,cc,good;group_by=["product"=>"family"])
    @test_throws ArgumentError pvm_report(cur,prev,cc,good;
        group_by=["product"=>"sku","channel"=>"leaf"])
    @test_throws ArgumentError pvm_report(cur,prev,cc,good;group_by=["bad"=>"sku"])
    @test_throws ArgumentError pvm_report(cur,prev,cc,good;
        filters=[DimensionFilter("product","sku",["unknown"])])
    @test_throws ArgumentError pvm_report(vcat(cur,cur),prev,cc,good)
end

@testset "PVM-01-A / independent staged-revenue oracle and wide amounts" begin
    # The oracle constructs four portfolio revenue levels, rather than
    # reusing product effect formulae or the library's comparison.
    for a0 in 1:4, b0 in 1:4, a1 in 1:4, b1 in 1:4
        old_quantities = [big(a0),big(b0)]
        new_quantities = [big(a1),big(b1)]
        old_revenue = [big(13),big(17)]
        new_revenue = [big(19),big(11)]
        old = [("A","web",13,a0),("B","web",17,b0)]
        new = [("A","web",19,a1),("B","web",11,b1)]
        report = pvm_report(new,old,pvm_controls(30,a1+b1),pvm_controls(30,a0+b0))
        old_price = old_revenue .// old_quantities
        volume_level = sum(old_revenue)*(sum(new_quantities)//sum(old_quantities))
        mix_level = sum(old_price .* new_quantities)
        @test report.bridge.effects.volume_effect_minor==volume_level-sum(old_revenue)
        @test report.bridge.effects.mix_effect_minor==mix_level-volume_level
        @test report.bridge.effects.price_effect_minor==sum(new_revenue)-mix_level
        @test report.bridge.residual_minor==0
        for (i,p) in enumerate(report.products)
            @test sum(values(p.effects))==new_revenue[i]-old_revenue[i]
        end
    end
    wide = big(10)^40
    r = pvm_report([("A","web",wide*3+1,wide+2),("B","web",wide,3)],
        [("A","web",wide*2,wide),("B","web",wide+1,2)],
        pvm_controls(wide*4+1,wide+5),pvm_controls(wide*3+1,wide+2))
    @test r.bridge.revenue_delta_minor==wide
    @test r.bridge.residual_minor==0
    @test all(x->x isa Rational{BigInt},values(r.bridge.effects))
    @test sum(values(r.bridge.effects))==wide
end
