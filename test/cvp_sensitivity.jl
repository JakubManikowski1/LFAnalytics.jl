module CVPSensitivityTests
using Test, LFAnalytics

scenario(p=10000, v=7000, q=400, f=1000000) =
    CVPScenario(; unit_price_minor=p, unit_variable_cost_minor=v,
        sales_units=q, fixed_costs_minor=f)

@testset "CVP scenarios - exact baseline and joint driver effects" begin
    base = scenario()
    a = cvp_scenario_summary(base)
    @test a.inputs == (unit_price_minor=10000, unit_variable_cost_minor=7000,
                       sales_units=400, fixed_costs_minor=1000000)
    @test a.revenue_minor == 4_000_000
    @test a.variable_costs_minor == 2_800_000
    @test a.unit_contribution.contribution_minor == 3000
    @test a.unit_contribution.ratio == 3//10
    @test a.contribution_minor == 1_200_000
    @test a.profit_minor == 200_000
    @test a.profit_margin == 1//20
    @test a.profit_reason == a.margin_reason == :ok
    @test a.profit_minor isa BigInt
    @test a.profit_margin isa Rational{BigInt}

    b = scenario(11000,7200,450,1100000)
    r = compare_cvp_scenarios(base,b)
    @test r.baseline == a
    @test r.scenario == cvp_scenario_summary(b)
    @test r.scenario.profit_minor == 610_000
    @test r.scenario.profit_margin == 61//495
    @test r.changes.revenue_minor == 950_000
    @test r.changes.variable_costs_minor == 440_000
    @test r.changes.fixed_costs_minor == 100_000
    @test r.changes.contribution_minor == 510_000
    @test r.changes.profit_minor == 410_000
    @test r.changes.profit_relative_change == 41//20
    @test r.changes.profit_relative_reason == :ok
    @test r.changes.profit_margin_change_pp == (61//495 - 1//20)*100
    @test r.bridge.price_effect_minor == 400_000
    @test r.bridge.variable_cost_effect_minor == -80_000
    @test r.bridge.volume_effect_minor == 150_000
    @test r.bridge.fixed_cost_effect_minor == -100_000
    @test r.bridge.interaction_minor == 40_000
    @test r.bridge.total_minor == r.changes.profit_minor
    @test r.bridge.reason == :ok
    same = compare_cvp_scenarios(base,base)
    @test same.bridge.total_minor == same.changes.profit_minor == 0
    @test same.changes.profit_relative_change == 0
    @test same.changes.profit_margin_change_pp == 0
    reverse = compare_cvp_scenarios(b,base)
    @test reverse.changes.profit_minor == -410_000
    @test reverse.bridge.total_minor == -410_000
    @test reverse.changes.profit_relative_change == -41//61
end

@testset "CVP sensitivity - explicit levels, same baseline, no mutation" begin
    base = scenario()
    for (driver, levels, profits) in (
        (:unit_price_minor, [11000,9000,10000], [600000,-200000,200000]),
        (:unit_variable_cost_minor, [8000,6000,7000], [-200000,600000,200000]),
        (:sales_units, [500,300,400], [500000,-100000,200000]),
        (:fixed_costs_minor, [1200000,800000,1000000], [0,400000,200000]))
        before = copy(levels)
        r = cvp_sensitivity(base,driver,levels)
        @test levels == before
        @test r.driver == driver
        @test r.baseline == cvp_scenario_summary(base)
        @test [row.level for row in r.rows] == levels
        @test [row.scenario.profit_minor for row in r.rows] == profits
        for row in r.rows
            @test row.scenario.inputs[driver] == row.level
            @test all(k -> k == driver || row.scenario.inputs[k] == r.baseline.inputs[k],
                      keys(r.baseline.inputs))
            @test row.bridge.interaction_minor == 0
            @test row.bridge.total_minor == row.changes.profit_minor
            @test row.changes.profit_minor == row.scenario.profit_minor - r.baseline.profit_minor
        end
        @test r.rows[end].changes.profit_minor == 0
    end
    for (driver,levels) in ((:profit_minor,[1]), (:volume,[1]), (:sales_units,Int64[]),
                           (:sales_units,[1,1]), (:sales_units,[-1]), (:sales_units,[1.0]),
                           (:sales_units,[true]), (:sales_units,[missing]),
                           (:sales_units,[big(1)]), (:sales_units,[1,"2"]))
        @test_throws ArgumentError cvp_sensitivity(base,driver,levels)
    end
end

@testset "CVP scenarios - missing and zero, negative contribution" begin
    base = scenario()
    for mask in 0:15
        values = (10000,7000,400,1000000)
        x = scenario((mask & (1 << (i-1)) == 0 ? values[i] : missing for i in 1:4)...)
        a = cvp_scenario_summary(x)
        @test ismissing(a.revenue_minor) == (ismissing(x.unit_price_minor) || ismissing(x.sales_units))
        @test ismissing(a.variable_costs_minor) == (ismissing(x.unit_variable_cost_minor) || ismissing(x.sales_units))
        @test ismissing(a.contribution_minor) == (mask & 7 != 0)
        @test ismissing(a.profit_minor) == (mask != 0)
        @test ismissing(a.profit_margin) == (mask != 0)
        @test a.profit_reason == (mask == 0 ? :ok : :incomplete_inputs)
        c = compare_cvp_scenarios(base,x)
        @test ismissing(c.changes.profit_minor) == (mask != 0)
        @test ismissing(c.bridge.total_minor) == (mask != 0)
        @test c.bridge.reason == (mask == 0 ? :ok : :incomplete_inputs)
        @test c.changes.profit_relative_reason == (mask == 0 ? :ok : :incomplete_inputs)
    end
    z = cvp_scenario_summary(scenario(10000,7000,0,1000000))
    @test z.revenue_minor == z.contribution_minor == z.variable_costs_minor == 0
    @test z.profit_minor == -1000000
    @test ismissing(z.profit_margin)
    @test z.margin_reason == :nonpositive_revenue
    @test ismissing(cvp_scenario_summary(scenario(missing,7000,0,0)).profit_minor)
    @test ismissing(cvp_scenario_summary(scenario(10000,missing,0,0)).variable_costs_minor)
    @test cvp_scenario_summary(scenario(0,7000,400,1000000)).profit_minor == -3800000
    loss = cvp_scenario_summary(scenario(100,150,10,20))
    @test loss.contribution_minor == -500
    @test loss.profit_minor == -520
    @test loss.profit_margin == -13//25
    for x in (scenario(100,100,10,0), scenario(100,150,10,20))
        c = compare_cvp_scenarios(x,base)
        @test !ismissing(c.changes.profit_minor)
        @test ismissing(c.changes.profit_relative_change)
        @test c.changes.profit_relative_reason == :nonpositive_baseline_profit
        @test c.bridge.reason == :ok
    end
    r = cvp_sensitivity(scenario(missing,7000,400,1000000), :unit_price_minor,[10000])
    @test ismissing(r.baseline.profit_minor)
    @test only(r.rows).scenario.profit_minor == 200000
    @test ismissing(only(r.rows).changes.profit_minor)
    for i in 1:4
        args = fill(Int64(0),4)
        args[i] = -1
        @test_throws DomainError scenario(args...)
    end
    @test_throws TypeError scenario(1.0,0,0,0)
    @test_throws TypeError scenario(1,0,true,0)
end

@testset "CVP scenarios - wide integers and independent reconciliation" begin
    h = typemax(Int64)
    wide = BigInt(h)
    a = scenario(h,0,h,0)
    b = scenario(0,h,h,h)
    r = compare_cvp_scenarios(a,b)
    @test r.baseline.profit_minor == wide^2
    @test r.scenario.profit_minor == -wide^2-wide
    @test r.changes.profit_minor == -2wide^2-wide
    @test r.bridge.total_minor == r.changes.profit_minor
    @test r.bridge.price_effect_minor == -wide^2
    @test r.bridge.variable_cost_effect_minor == -wide^2
    @test r.bridge.fixed_cost_effect_minor == -wide
    # Exhaustive small domain, including zero and unprofitable scenarios.
    for p in (0,1,7), v in (0,2,9), q in (0,1,5), f in (0,3)
        prior = scenario(4,3,2,1) # profit = 1
        x = scenario(p,v,q,f)
        c = compare_cvp_scenarios(prior,x)
        expected = big(p)*q - big(v)*q - f
        @test c.scenario.profit_minor == expected
        @test c.changes.profit_minor == expected-1
        @test c.bridge.total_minor == expected-1
        @test c.changes.revenue_minor-c.changes.variable_costs_minor-c.changes.fixed_costs_minor == expected-1
        @test c.bridge.interaction_minor == big((p-4)-(v-3))*(q-2)
    end
end
end
