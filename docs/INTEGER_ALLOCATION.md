# Exact bounded integer allocation

A dependency-free solver and alternative evaluator for finite, bounded
integer allocation problems. They are mathematical routines, not a
business-specific model or a general LP/MILP solver.

## Formulation

Maximize the sum of objective coefficients times decision quantities:

    maximize c'x
    subject to l <= x <= u
               A*x <= b
               x integer

The vectors c, l and u have one element per decision variable. A has one
row per resource and one column per variable; b has one element per row.
All inputs are explicit integers, with signed c and nonnegative l, u, A, b.
Finite upper bounds are mandatory, and every lower bound must not exceed its
upper bound. Zero resource rows are valid. Missing, fractional and Boolean
coefficients are rejected, not imputed or rounded. The same applies to
explicit quantities. Units must be coherent within each resource row.

This formulation covers, for example, allocation of indivisible sales units
with contribution coefficients, demand bounds and shared capacity. Constant
fixed costs can be subtracted from all objective values by the caller;
this does not change the maximizer. It cannot represent fixed-charge
activation costs, minimum aggregate quantities, equalities, signed resource
coefficients, continuous quantities, uncertainty or nonlinear interactions.
Do not reinterpret missing demand/capacity as zero or unlimited.

## Reference

```julia
using LFAnalytics

c, lower, upper = [30, 40], [1, 0], [5, 4]
A, capacity = [2 3; 1 1], [12, 5]
r = bounded_integer_maximize(c, lower, upper, A, capacity)
@assert r.status == :optimal
@assert r.solution.quantities == [3, 2]
@assert r.objective_value == r.best_upper_bound == 170
@assert r.absolute_gap == 0

alternative = evaluate_integer_allocation(c, lower, upper, A, capacity, [4, 1])
@assert alternative.feasible
@assert alternative.objective_value == 160
@assert alternative.resource_slack == [1, 0]
```

The alternative evaluator reports the exact objective and usage even for
infeasible alternatives. Lower slack is x-l, upper slack is u-x, and resource
slack is b-A*x. Negative slack is an explicit violation, not unused capacity.
Do not compare an infeasible alternative as a valid recommendation.

## Search and certificates

Branch-and-bound starts at the vector of minimum quantities. Because resource
coefficients are nonnegative, infeasibility there proves infeasibility of the
whole problem. A nonpositive objective coefficient can be fixed at its lower
bound without reducing the maximum. Remaining variable ranges are tightened
using each resource independently and bisected during the deterministic
depth-first search. A greedy allocation supplies a feasible incumbent.
The bound is the minimum over the unrestricted box objective and per-resource
fractional-knapsack relaxations, floored to an integer objective; each is a
valid upper bound independently, not a joint LP relaxation.

- **optimal:** feasible solution, globally certified objective, zero gap.
- **infeasible:** no feasible allocation; solution, objective, bound and gap are missing.
- **node_limit:** feasible incumbent, conservative global upper bound and positive
  absolute objective gap. Not a certified optimal mix.

The global upper bound includes all unprocessed boxes (using inherited
conservative bounds) and the incumbent. The absolute gap equals the difference
between that upper bound and the attained objective, in objective units.
All monetary or other objective arithmetic and resource usage is widened to
BigInt before calculations. No floating-point tolerance is used.

The default limit is 100,000 processed boxes; callers can supply a positive
machine-sized integer max_nodes. This controls search work, not wall time,
memory or input size. For service use impose independent input and execution
limits. Worst-case combinatorial complexity remains exponential, especially
with interacting constraints. The solver returns one deterministic maximizer
when proved, not all tied alternatives or a guaranteed lexicographic optimum.
No dual prices, reduced costs, LP sensitivity or economic recommendation are
implied. Re-solve explicit alternative assumptions and inspect the new status
and gap. Tests include independent exhaustive enumeration, infeasibility,
limited-search certificates, negative objectives and wide integer arithmetic.
