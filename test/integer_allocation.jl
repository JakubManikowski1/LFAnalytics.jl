@testset "Integer allocation - reference and independent alternatives" begin
    c = [30,40]
    lower = [1,0]
    upper = [5,4]
    usage = [2 3; 1 1]
    capacity = [12,5]
    before = deepcopy((c,lower,upper,usage,capacity))
    r = bounded_integer_maximize(c,lower,upper,usage,capacity)
    @test r.status == :optimal
    @test r.objective_value == r.best_upper_bound == 170
    @test r.absolute_gap == 0
    @test r.solution.quantities == [3,2]
    @test r.solution.resource_usage == [12,5]
    @test r.solution.resource_slack == [0,0]
    @test r.solution.lower_slack == [2,2]
    @test r.solution.upper_slack == [2,2]
    @test r.solution.feasible
    @test r.solution.objective_value == r.objective_value
    @test r == bounded_integer_maximize(c,lower,upper,usage,capacity)
    @test (c,lower,upper,usage,capacity) == before

    a = evaluate_integer_allocation(c,lower,upper,usage,capacity,[4,1])
    @test a.feasible
    @test a.objective_value == 160
    @test r.objective_value - a.objective_value == 10
    @test a.resource_slack == [1,0]
    violation = evaluate_integer_allocation(c,lower,upper,usage,capacity,[0,5])
    @test !violation.feasible
    @test violation.resource_slack == [-3,0]
    @test violation.lower_slack == [-1,5]
    @test violation.upper_slack == [5,-1]
    @test violation.objective_value == 200
end

@testset "Integer allocation - infeasibility, bounded search and ties" begin
    r = bounded_integer_maximize([7,10],[0,0],[3,2],reshape([3,4],1,2),[10];max_nodes=1)
    @test r.status == :node_limit
    @test r.nodes_processed == 1
    @test r.solution.feasible
    @test r.objective_value == 20
    @test r.best_upper_bound == 24
    @test r.absolute_gap == 4
    full = bounded_integer_maximize([7,10],[0,0],[3,2],reshape([3,4],1,2),[10])
    @test full.status == :optimal
    @test full.solution.quantities == [2,1]
    @test full.objective_value == 24
    @test r.objective_value <= full.objective_value <= r.best_upper_bound
    infeasible = bounded_integer_maximize([1,2],[1,1],[4,4],reshape([1,2],1,2),[2])
    @test infeasible.status == :infeasible
    @test ismissing(infeasible.solution)
    @test ismissing(infeasible.objective_value)
    @test ismissing(infeasible.best_upper_bound)
    @test ismissing(infeasible.absolute_gap)
    @test infeasible.nodes_processed == 0
    signed = bounded_integer_maximize([-4,0,9],[2,1,0],[10,10,9],zeros(Int,0,3),Int[])
    @test signed.status == :optimal
    @test signed.solution.quantities == [2,1,9]
    @test signed.objective_value == 73
    @test isempty(signed.solution.resource_usage)
    zero = bounded_integer_maximize([6,8],[0,1],[8,3],reshape([1,0],1,2),[0])
    @test zero.solution.quantities == [0,3]
    @test zero.objective_value == 24
    ties = bounded_integer_maximize([5,5],[0,0],[5,5],reshape([1,1],1,2),[5])
    @test ties.status == :optimal
    @test ties.solution.quantities == [5,0]
    @test ties.objective_value == 25
    @test ties == bounded_integer_maximize([5,5],[0,0],[5,5],reshape([1,1],1,2),[5])
    fixed = bounded_integer_maximize([-3],[2],[2],zeros(Int,0,1),Int[])
    @test fixed.status == :optimal
    @test fixed.solution.quantities == [2]
    @test fixed.objective_value == -6
end

# Independent exhaustive oracle: does not call either library evaluator or
# solver helpers, and uses small values for which Int cannot overflow.
function allocation_oracle(c,l,u,a,b)
    best = nothing
    for x in Iterators.product((l[j]:u[j] for j in eachindex(c))...)
        all(i -> sum(a[i,j]*x[j] for j in eachindex(c)) <= b[i],eachindex(b)) || continue
        value = sum(c[j]*x[j] for j in eachindex(c))
        best = best === nothing ? value : max(best,value)
    end
    return best
end

@testset "Integer allocation - exhaustive oracle and certificates" begin
    for seed in 1:180
        n = 2 + mod(seed,3)
        m = mod(seed,4)
        l = [mod(seed+2*j,3) for j in 1:n]
        u = [l[j]+mod(seed*j+3*j^2,5) for j in 1:n]
        c = [mod(seed*(j+2)+7*j,17)-5 for j in 1:n]
        a = [mod(seed+i*j+3*j^2+2*i,5) for i in 1:m, j in 1:n]
        b = [mod(seed*(i+3)+i^2,26) for i in 1:m]
        oracle = allocation_oracle(c,l,u,a,b)
        r = bounded_integer_maximize(c,l,u,a,b)
        if oracle === nothing
            @test r.status == :infeasible
            @test ismissing(r.solution)
            @test ismissing(r.best_upper_bound)
        else
            @test r.status == :optimal
            @test r.objective_value == oracle
            @test r.best_upper_bound == oracle
            @test r.absolute_gap == 0
            x = r.solution.quantities
            @test all(l .<= x) && all(x .<= u)
            @test all(i -> sum(a[i,j]*x[j] for j in 1:n) <= b[i],1:m)
            @test sum(c[j]*x[j] for j in 1:n) == oracle
            @test r.solution.feasible
            @test r.solution == evaluate_integer_allocation(c,l,u,a,b,x)

            for budget in (1,2,4)
                limited = bounded_integer_maximize(c,l,u,a,b;max_nodes=budget)
                @test limited.status in (:optimal,:node_limit)
                @test limited.nodes_processed <= budget
                @test limited.solution.feasible
                @test limited.objective_value <= oracle <= limited.best_upper_bound
                @test limited.absolute_gap == limited.best_upper_bound-limited.objective_value
                @test (limited.status == :optimal) == iszero(limited.absolute_gap)
                @test limited.solution ==
                    evaluate_integer_allocation(c,l,u,a,b,limited.solution.quantities)
            end
        end
    end
end

@testset "Integer allocation - wide exact arithmetic and strict inputs" begin
    wide = BigInt(typemax(Int64))
    r = bounded_integer_maximize([typemax(Int64),typemax(Int64)],[0,0],
                                 [typemax(Int64),typemax(Int64)],
                                 reshape([typemax(Int64),typemax(Int64)],1,2),
                                 [wide^2+wide])
    @test r.status == :optimal
    @test r.objective_value == wide^2+wide
    @test r.solution.resource_usage == [wide^2+wide]
    @test r.solution.resource_slack == [0]
    @test r.objective_value isa BigInt
    @test eltype(r.solution.quantities) == BigInt
    @test r.nodes_processed == 1

    c,l,u,a,b = [5],[0],[3],reshape([2],1,1),[4]
    @test_throws ArgumentError bounded_integer_maximize(Int[],Int[],Int[],zeros(Int,0,0),Int[])
    @test_throws ArgumentError bounded_integer_maximize(c,[0,0],u,a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,[3,3],a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,zeros(Int,2,1),b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,zeros(Int,1,2),b)
    @test_throws ArgumentError bounded_integer_maximize(c,[-1],u,a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,[4],u,a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,reshape([-1],1,1),b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,a,[-1])
    @test_throws ArgumentError bounded_integer_maximize([true],l,u,a,b)
    @test_throws ArgumentError bounded_integer_maximize([5.0],l,u,a,b)
    @test_throws ArgumentError bounded_integer_maximize([missing],l,u,a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,[false],u,a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,[missing],a,b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,reshape([1//2],1,1),b)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,a,[true])
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,a,b;max_nodes=0)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,a,b;max_nodes=-1)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,a,b;max_nodes=true)
    @test_throws ArgumentError bounded_integer_maximize(c,l,u,a,b;max_nodes=wide+1)
    @test_throws ArgumentError evaluate_integer_allocation(c,l,u,a,b,Int[])
    @test_throws ArgumentError evaluate_integer_allocation(c,l,u,a,b,[-1])
    @test_throws ArgumentError evaluate_integer_allocation(c,l,u,a,b,[true])
    @test_throws ArgumentError evaluate_integer_allocation(c,l,u,a,b,[1.0])
    @test_throws ArgumentError evaluate_integer_allocation(c,l,u,a,b,[missing])
    excess = evaluate_integer_allocation(c,l,u,a,b,[5])
    @test !excess.feasible
    @test excess.resource_slack == [-6]
    @test excess.upper_slack == [-2]
    @test excess.objective_value == 25
end
