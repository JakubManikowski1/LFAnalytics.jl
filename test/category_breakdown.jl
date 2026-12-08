@testset "Category breakdown - exact reference cases" begin
    ca = CategoryAmount
    rows = [ca("services", Int64(1_200_000)), ca("goods", Int64(2_000_000)),
            ca("goods", Int64(300_000)), ca("wages", Int64(900_000)),
            ca("other", Int64(300_000))]
    r = category_breakdown(rows; coverage=:complete, expected_minor=Int64(4_700_000))
    @test r.coverage == :complete
    @test r.reconciliation == :matched
    @test r.observed_total_minor == 4_700_000
    @test r.expected_minor == 4_700_000
    @test r.share_reason == :ok
    @test [e.category for e in r.entries] == ["goods", "services", "wages", "other"]
    @test [e.amount_minor for e in r.entries] == [2_300_000, 1_200_000, 900_000, 300_000]
    @test [e.share for e in r.entries] == [23//47, 12//47, 9//47, 3//47]
    @test sum(e.share for e in r.entries) == 1
    @test r.concentration.top1_share == 23//47
    @test r.concentration.top3_share == 44//47
    @test r.concentration.hhi == 763//2209
    @test category_breakdown(reverse(rows); coverage=:complete, expected_minor=Int64(4_700_000)) == r
    tie = category_breakdown([ca("b", Int64(20)), ca("a", Int64(20))];
                             coverage=:complete, expected_minor=Int64(40))
    @test [e.category for e in tie.entries] == ["a", "b"]
    @test tie.concentration.hhi == 1//2
    @test tie.concentration.top3_share == 1
    single = category_breakdown([ca("one", Int64(100))]; coverage=:complete, expected_minor=Int64(100))
    @test single.concentration.hhi == 1
    @test single.concentration.top1_share == 1
    @test single.concentration.top3_share == 1

    partial = category_breakdown([ca("a", Int64(70))]; coverage=:partial, expected_minor=Int64(100))
    @test partial.observed_total_minor == 70
    @test partial.share_reason == :partial_coverage
    @test partial.reconciliation == :not_checked
    @test ismissing(only(partial.entries).share)
    @test ismissing(partial.concentration.hhi)
    unknown = category_breakdown(CategoryAmount[]; coverage=:unknown, expected_minor=Int64(100))
    @test ismissing(unknown.observed_total_minor)
    @test unknown.share_reason == :unknown_coverage
    @test isempty(unknown.entries)
    @test ismissing(unknown.concentration.top3_share)
    zero = category_breakdown(CategoryAmount[]; coverage=:complete, expected_minor=Int64(0))
    @test zero.observed_total_minor == 0
    @test zero.reconciliation == :matched
    @test zero.share_reason == :nonpositive_total
    @test ismissing(zero.concentration.top1_share)
    signed = category_breakdown([ca("a", Int64(120)), ca("b", Int64(-20))];
                                coverage=:complete, expected_minor=Int64(100))
    @test signed.observed_total_minor == 100
    @test signed.share_reason == :negative_category
    @test all(e -> ismissing(e.share), signed.entries)
    @test ismissing(signed.concentration.hhi)
    corrected = category_breakdown([ca("a", Int64(120)), ca("a", Int64(-20))];
                                   coverage=:complete, expected_minor=Int64(100))
    @test corrected.share_reason == :ok
    @test only(corrected.entries).share == 1
    negative = category_breakdown([ca("a", Int64(-1))]; coverage=:complete, expected_minor=Int64(-1))
    @test negative.share_reason == :nonpositive_total
    @test negative.observed_total_minor == -1
    wide = category_breakdown([ca("a", typemax(Int64)), ca("a", Int64(1)), ca("a", Int64(-1))];
                              coverage=:complete, expected_minor=typemax(Int64))
    @test wide.observed_total_minor == typemax(Int64)
    @test only(wide.entries).share == 1
    @test_throws OverflowError category_breakdown([ca("a", typemax(Int64)), ca("a", Int64(1))]; coverage=:partial)
    @test_throws OverflowError category_breakdown([ca("a", typemax(Int64)), ca("b", Int64(1))]; coverage=:partial)
    @test_throws ArgumentError category_breakdown(rows; coverage=:complete, expected_minor=Int64(1))
    @test_throws ArgumentError category_breakdown(rows; coverage=:complete)
    @test_throws ArgumentError category_breakdown(rows; coverage=:unknown)
    @test_throws ArgumentError category_breakdown(CategoryAmount[]; coverage=:partial)
    @test_throws ArgumentError category_breakdown(CategoryAmount[]; coverage=:bad)
    @test_throws ArgumentError ca(" ", Int64(0))
    @test_throws ArgumentError ca(" a", Int64(0))
    @test_throws MethodError ca("a", 10.0)
end
