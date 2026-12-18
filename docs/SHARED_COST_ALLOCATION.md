# Explicit shared-cost allocation (MDA-03-A)

## Purpose and method

Attribute a declared pool of shared expenses (or reversals) using an
explicit, nonnegative additive driver, such as measured hours or units.
Keep direct costs separate. This is a deterministic management analysis,
not a statutory calculation, inferred causal attribution, optimization
of the driver or an estimate of missing costs. All data are synthetic in
the tests. The caller establishes the common entity, period, accounting
basis, population, currency and mapping version; the pure library does not
resolve source identity or authorize data.

For each pool with complete driver coverage and a positive reconciled
total weight W, let A be its signed amount in scaled monetary units. At
each explicitly observed coordinate i with positive aggregated weight w_i:

1. Compute q_i and r_i by integer division of abs(A) * w_i by W.
2. Assign q_i units; assign the remaining abs(A) - sum(q_i) units one
   each to recipients in descending remainder order.
3. Break equal remainders by lexicographic leaf coordinate ordered by
   dimension ID. Apply the original sign to every amount.

Use BigInt throughout monetary and weight arithmetic. Negative reversals
use the same rule with the opposite sign. Each pool reconciles exactly;
zero-weight coordinates receive nothing. Positive weight can produce a
zero amount, retained for audit. Rounding is per pool, not across unrelated
pools. Reordering source rows or hierarchies does not change all-leaf
allocation. No Cartesian expansion, float normalization or implicit
allocation driver.

## Inputs and coverage

- `SharedCostPool(pool_id, amount_minor, key_id)`: unique pool identifier,
  signed integer, and a declared allocation key ID or `nothing` (no key).
  Multiple pools may use the same key.
- Existing `DimensionHierarchy`, `DimensionMeasure`, `DimensionFact` and
  `DimensionFilter` types retain their validation and coverage semantics.
- Shared control: one independent monetary measure. Complete coverage
  reconciles the full sum of pools to its expected amount.
- Driver controls: one measure per referenced key with its own unit,
  scale, coverage and independent expected total when complete. Each
  driver fact is a nonnegative integer on a full declared leaf coordinate.
  Duplicate coordinates are added; duplicate fact IDs within a measure
  are rejected. Only exactly the referenced controls are accepted. Drivers
  are not compared, combined or converted across keys. Caller is
  responsible for driver suitability and independence.
- `unallocated_members`: explicit full leaf coordinate for unresolved
  shared expenses, present in the declared hierarchies. Driver facts at
  that coordinate cannot have positive weight. No member is invented.
- Distinct `allocated_measure_id` and `unallocated_measure_id` identify
  the derived cost components. Monetary and driver measure namespaces
  are separate.

Full-scope driver validation and allocation occur before report grouping
or filtering. Partial or unknown key coverage, no key, or a confirmed
zero-weight key leaves the entire pool unallocated, not redistributed
over the observed subset. Unknown shared coverage has no pools; partial
coverage permits allocation of observed pools but not a claim about the
complete source. An incomplete source never produces complete derived
cost components. Complete zero is distinct from unknown.

## API and result

```julia
using LFAnalytics

dims = [DimensionHierarchy("client", ["leaf"], [["A"], ["B"], ["U"]])]
money(id, n) = DimensionMeasure(id; unit_id="PLN", scale=2,
    coverage=:complete, expected_amount=n)
driver = DimensionMeasure("hours"; unit_id="hours", scale=0,
    coverage=:complete, expected_amount=2)
weights = [
    DimensionFact("h1", "hours", Dict("client"=>"A"), 1),
    DimensionFact("h2", "hours", Dict("client"=>"B"), 1),
]
pools = [SharedCostPool("rent", 101, "hours"),
         SharedCostPool("unmapped", 20, nothing)]
shared = money("shared", 121)
options = (unallocated_members=Dict("client"=>"U"),
           allocated_measure_id="allocated", unallocated_measure_id="unallocated")

a = allocate_shared_costs(pools, dims, shared, weights, [driver]; options...)
# A = 51, B = 50; U = 20. Source = 121, residual = 0.
a.audit.allocated.amount
a.audit.unallocated.amount
a.audit.pools

facts = [
    DimensionFact("r1", "revenue", Dict("client"=>"A"), 200),
    DimensionFact("r2", "revenue", Dict("client"=>"B"), 200),
    DimensionFact("d1", "direct", Dict("client"=>"A"), 50),
    DimensionFact("d2", "direct", Dict("client"=>"B"), 70),
]
report = allocated_segment_profitability(facts, dims,
    money("revenue", 400), money("direct", 120), shared,
    money("total", 241), pools, weights, [driver];
    group_by=["client"=>"leaf"], options...)
# Before shared costs: 280. Attributed result: 159 (including U = -20).
report.selected.profitability_before_shared
report.selected.attributed_profitability
```

All amounts in the example are synthetic PLN grosz.

`allocate_shared_costs` returns the derived component `facts` and
`measures` for composition, plus `audit`:

- independent shared-source cell and reconciliation, full driver
  aggregation and source controls (`keys = nothing` if no keys);
- sorted pool entries, each with explicit key, amount, status
  (`:allocated`, `:no_key`, `:incomplete_key`, `:zero_weight`),
  recipient leaf coordinates, weight (missing if unresolved) and amounts;
- allocated/unallocated coverage-aware cells, observed and complete
  residuals, and absolute unallocated amounts (not merely the signed net);
- overall status `:incomplete_source`, `:unallocated_costs` or
  `:fully_allocated`. Nonzero unresolved pools that cancel in the net
  still produce `:unallocated_costs`. Zero-value unresolved pools remain
  explicit in the audit, although they have no unresolved monetary amount.

Generated component controls reconcile arithmetic but are not independent
source evidence. Incomplete source cells report amounts only as observed
where available; the audit does not synthesize missing observations.

`allocated_segment_profitability` composes those components with revenue,
direct costs and an independently provided total-cost control. Inputs to
the monetary fact list may include only revenue and direct cost. All six
monetary measure IDs must differ, and currency and scale must match.
Complete total costs require complete direct and shared controls; the
full series of generated total-cost facts must match the independent
total. Partial total controls are not promoted to complete. Full
reconciliation happens even if the user filters out the affected groups.
The full audit is unchanged by filters, and `source`, `selected`,
`groups` retain the component cells, exact profitability before shared
costs, attributed profitability (including unresolved costs at the
reserved coordinate), and a cost residual when all components are
complete, together with a separate observed-cost residual when a total
observation is available. The observed check is not a claim about missing
cost components. Margin is the exact result divided by positive revenue, using
sums, not averages. The unresolved coordinate is part of the full
reconciled report; filtering or rolling up does not make it an allocation.
Do not interpret the attributed profitability of an individual segment as
its true profitability when costs remain unallocated; inspect the full
allocation audit. Any pre-existing direct cost or revenue at the reserved
coordinate remains explicitly there and is not redistributed.

## Verification and reuse gate

| Decision | Existing implementation | Application |
|---|---|---|
| REUSE | `multidimensional.jl`: hierarchy, facts, measures, full-source reconciliation and grouping | Aggregate driver weights at leaf grain; group all revenue and attributed cost components using the same API. |
| EXTEND | `segment_profitability.jl`: `_segment_profitability`, `_segment_measure_currency` | Reuse exact margin, currency/scale validation and extract the existing result reconciliation into a shared helper; preserve the public API and existing tests. |
| CREATE | `shared_cost_allocation.jl`: pool and exact largest-remainder allocation | Only new driver-to-cost arithmetic, explicit unresolved policy and composition. |
| KEEP_SEPARATE | `integer_allocation.jl`: resource-constrained integer optimization | A different objective and feasible-set contract; no solver needed for proportional apportionment. |
| KEEP_SEPARATE | Host accounting and partner allocation rules | No tax/business rules or external runtime dependencies enter the independent analytical library. |

Tests cover full and filtered reconciliation, hierarchical groups, signed
rounding, key reuse, strict source controls, partial/unknown/zero coverage,
net cancellation, deterministic ordering, BigInt amounts and independent
small-problem enumeration of integer solutions minimizing squared distance
to rational quotas (with the specified tie-break). The existing regression
suite and 600-physical-line policy remain in effect. The library has no
new dependencies, external operations, persistence or real client data.
