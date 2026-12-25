using Test
using LFAnalytics

@testset "Financial summary - synthetic reference cases" begin
    jan = financial_summary(Int64(5_000_000), Int64(4_000_000))
    feb = financial_summary(Int64(5_500_000), Int64(4_700_000))
    @test jan.result_minor == 1_000_000
    @test jan.margin == 1//5
    @test feb.result_minor == 800_000
    @test feb.margin == 8//55
    @test feb.result_minor - jan.result_minor == -200_000
    @test financial_summary(Int64(100), Int64(150)).margin == -1//2
    @test financial_summary(Int64(100), Int64(-20)).result_minor == 120
    @test ismissing(financial_summary(Int64(100), missing).result_minor)
    @test ismissing(financial_summary(missing, Int64(100)).margin)
    @test financial_summary(Int64(0), Int64(0)).result_minor == 0
    @test ismissing(financial_summary(Int64(0), Int64(0)).margin)
    @test ismissing(financial_summary(Int64(-100), Int64(0)).margin)
    @test_throws OverflowError financial_summary(typemax(Int64), Int64(-1))
    @test_throws MethodError financial_summary(1.0, 0.0)
end

include("financial_months.jl")
include("profitability.jl")
include("cost_volume_profit.jl")
include("cvp_sensitivity.jl")
include("integer_allocation.jl")

include("category_breakdown.jl")
include("multidimensional.jl")
include("portfolio_concentration.jl")
include("shared_cost_allocation.jl")
include("multidimensional_variance.jl")
include("price_volume_mix.jl")

include("variance_analysis.jl")
include("budget_actual.jl")

include("cash_flow.jl")
include("cash_forecast.jl")
include("monthly_forecast.jl")
include("seasonality.jl")
include("calendar_seasonality.jl")
include("aging.jl")

include("period_observations.jl")
include("calendar_reporting.jl")

include("financial_ratios.jl")

include("source_size.jl")
