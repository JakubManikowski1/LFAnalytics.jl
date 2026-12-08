@testset "Result variance - exact additive bridge" begin
    p, q = Date(2026,1,1), Date(2026,2,1)
    a = test_month(p, Int64(5_000_000), Int64(4_000_000))
    b = test_month(q, Int64(5_500_000), Int64(4_700_000))
    v = result_variance(b,a)
    @test v.status == :complete
    @test v.current_period == q
    @test v.previous_period == p
    @test v.currency == "PLN"
    @test v.scale == 2
    @test v.basis == :recorded_income_expense
    @test v.revenue_effect_minor == 500_000
    @test v.cost_effect_minor == -700_000
    @test v.result_delta_minor == -200_000
    @test v.residual_minor == 0
    @test v.result_delta_minor == v.revenue_effect_minor + v.cost_effect_minor
    @test v.result_delta_minor isa BigInt
    saved = result_variance(test_month(q, Int64(100), Int64(40)), test_month(p, Int64(100), Int64(70)))
    @test saved.cost_effect_minor == 30
    @test saved.revenue_effect_minor == 0
    @test saved.result_delta_minor == 30
    reversed = result_variance(test_month(q, Int64(0), Int64(-10)), test_month(p, Int64(0), Int64(20)))
    @test reversed.cost_effect_minor == 30
    @test reversed.result_delta_minor == 30
    @test reversed.residual_minor == 0
    incomplete = result_variance(test_month(q, Int64(200), Int64(50); cc=:partial),
                                 test_month(p, Int64(100), Int64(40)))
    @test incomplete.status == :incomplete_inputs
    @test incomplete.revenue_effect_minor == 100
    @test ismissing(incomplete.cost_effect_minor)
    @test ismissing(incomplete.result_delta_minor)
    @test ismissing(incomplete.residual_minor)
    ryc = result_variance(test_month(q, Int64(200), missing; basis=:revenue_only),
                          test_month(p, Int64(100), missing; basis=:revenue_only))
    @test ryc.revenue_effect_minor == 100
    @test ismissing(ryc.cost_effect_minor)
    @test ismissing(ryc.result_delta_minor)
    @test ryc.status == :incomplete_inputs
    for status in (:open,:reopened)
        v = result_variance(test_month(q, Int64(200), Int64(50); status), a)
        @test v.status == :not_closed
        @test all(ismissing, (v.revenue_effect_minor,v.cost_effect_minor,v.result_delta_minor,v.residual_minor))
    end
    @test result_variance(b,test_month(p,Int64(100),Int64(30);status=:reopened)).status == :not_closed
    @test_throws ArgumentError result_variance(a,b)
    @test_throws ArgumentError result_variance(test_month(Date(2026,3,1),Int64(100),Int64(40)),a)
    @test_throws ArgumentError result_variance(test_month(q,Int64(100),Int64(40);currency="EUR"),a)
    @test_throws ArgumentError result_variance(test_month(q,Int64(100),Int64(40);basis=:management_accrual),a)
    wide = result_variance(test_month(q, typemax(Int64),Int64(0)),test_month(p,typemin(Int64),Int64(0)))
    @test wide.revenue_effect_minor == BigInt(typemax(Int64)) - BigInt(typemin(Int64))
    @test wide.result_delta_minor > typemax(Int64)
    @test wide.residual_minor == 0
    @test_throws OverflowError result_variance(test_month(q,typemax(Int64),Int64(-1)),a)
end

@testset "Category variance - signed amounts and complete reconciliation" begin
    ca = CategoryAmount
    a = [ca("a",Int64(50)),ca("b",Int64(40)),ca("gone",Int64(10))]
    b = [ca("a",Int64(60)),ca("a",Int64(10)),ca("b",Int64(20)),ca("new",Int64(30))]
    kwargs = (; current_coverage=:complete, previous_coverage=:complete,
                 current_expected_minor=Int64(120), previous_expected_minor=Int64(100))
    v = category_variance(b,a; side=:revenue, kwargs...)
    @test v.status == :complete
    @test v.side == :revenue
    @test v.total_change_minor == 20
    @test v.total_effect_minor == 20
    @test v.residual_minor == 0
    @test [e.category for e in v.entries] == ["new","a","b","gone"]
    @test [e.previous_minor for e in v.entries] == [0,50,40,10]
    @test [e.current_minor for e in v.entries] == [30,70,20,0]
    @test [e.effect_minor for e in v.entries] == [30,20,-20,-10]
    @test sum(e.effect_minor for e in v.entries) == v.total_effect_minor
    @test category_variance(reverse(b),reverse(a);side=:revenue,kwargs...) == v
    cost = category_variance(b,a;side=:costs,kwargs...)
    @test cost.side == :costs
    @test cost.total_effect_minor == -20
    @test [e.effect_minor for e in cost.entries] == [-30,-20,20,10]
    @test cost.residual_minor == 0
    zero = category_variance(CategoryAmount[],CategoryAmount[];side=:costs,
        current_coverage=:complete,previous_coverage=:complete,
        current_expected_minor=Int64(0),previous_expected_minor=Int64(0))
    @test zero.status == :complete
    @test isempty(zero.entries)
    @test zero.total_effect_minor == 0
    @test zero.residual_minor == 0
    signed = category_variance([ca("a",Int64(-20))],[ca("a",Int64(10))];side=:costs,
        current_coverage=:complete,previous_coverage=:complete,
        current_expected_minor=Int64(-20),previous_expected_minor=Int64(10))
    @test signed.total_change_minor == -30
    @test signed.total_effect_minor == 30
    @test only(signed.entries).effect_minor == 30
    @test signed.residual_minor == 0
    wide = category_variance([ca("a",typemax(Int64))],[ca("a",typemin(Int64))];side=:revenue,
        current_coverage=:complete,previous_coverage=:complete,
        current_expected_minor=typemax(Int64),previous_expected_minor=typemin(Int64))
    @test wide.total_effect_minor > typemax(Int64)
    @test wide.total_effect_minor == only(wide.entries).effect_minor
    @test wide.residual_minor == 0
    partial = category_variance(b,a;side=:revenue,current_coverage=:partial,
        previous_coverage=:complete,previous_expected_minor=Int64(100))
    @test partial.status == :incomplete_coverage
    @test isempty(partial.entries)
    @test ismissing(partial.total_change_minor)
    @test ismissing(partial.total_effect_minor)
    @test ismissing(partial.residual_minor)
    unknown = category_variance(CategoryAmount[],a;side=:costs,current_coverage=:unknown,
        previous_coverage=:complete,previous_expected_minor=Int64(100))
    @test unknown.status == :incomplete_coverage
    @test isempty(unknown.entries)
    @test_throws ArgumentError category_variance(b,a;side=:bad,kwargs...)
    @test_throws ArgumentError category_variance(b,a;side=:costs,current_coverage=:complete,
        previous_coverage=:complete,current_expected_minor=Int64(119),previous_expected_minor=Int64(100))
    @test_throws ArgumentError category_variance(b,a;side=:costs,current_coverage=:partial,
        previous_coverage=:complete,previous_expected_minor=Int64(99))
    @test_throws ArgumentError category_variance(b,a;side=:costs,current_coverage=:unknown,
        previous_coverage=:complete,previous_expected_minor=Int64(100))
    @test_throws ArgumentError category_variance(b,a;side=:costs,current_coverage=:complete,
        previous_coverage=:complete,previous_expected_minor=Int64(100))
end
