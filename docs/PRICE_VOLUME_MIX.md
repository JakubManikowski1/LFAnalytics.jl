# Price–Volume–Mix revenue bridge (PVM-01-A)

## Purpose and comparable inputs

Explain the **observed revenue change**, not profit, between two comparable
snapshots. This is a fixed-order accounting decomposition, not identification
of causal pricing, demand elasticity, customer choices or a forecast.

Use the existing multidimensional fact, hierarchy, measure and filter
contracts. Exactly two measure roles are supplied per snapshot:

- Revenue: signed integer minor currency units, a three-letter uppercase
  currency code and explicit decimal scale.
- Quantity: signed integer ticks of **one common physical unit** (e.g. pieces,
  kg, hours), with an independent explicit decimal scale. A quantity amount of
  125 with scale 2 denotes 1.25 units. Separate incompatible units into
  separate analyses; the library does not convert or sum different units.

Each role has the same measure ID, unit and scale on both sides; the roles
are distinct. Complete coverage requires an independent expected full-source
total for each of the four controls. Facts carry a leaf assignment in every
dimension, and stable product identity is a designated leaf level. Supply
exactly one product leaf grouping in `group_by`; other dimensions may be
selected through the existing common filters. Do not group heterogeneous
products under a family and interpret changes in their average price as
pure price effects. No Cartesian completion or inference of product identity.

The caller establishes the same entity, comparable time horizons/cutoffs,
revenue recognition and tax/discount/return treatment, compatible product
definitions and quantity basis, and consistent attribution of both measures.
For instance, quantities shipped cannot silently stand in for units sold.
The source must not label quantities in different physical units with the
same unit ID. The product leaf must identify a genuine product/position;
unallocated facts are not fictitious products. An explicit nonproduct leaf
with a known revenue adjustment but no volume is treated as unattributed.
If the caller cannot certify consistent assignment and coverage, it must not
declare the controls complete. A reconciled amount alone cannot certify these
economic or data-provenance facts. There is no implicit correction of source
data or exchange rate conversion.

`multidimensional_variance` validates and reconciles each full snapshot
before selection, checks compatible measure metadata and aligns the sparse
union of product keys. Its complete absent cells are known zero; partial
or unknown absence stays missing. The entire comparison (including source
and selected amounts, controls, reconciliation, counts, coverage and
observed amounts) remains available in the result. If any measure is
incomplete in either snapshot, no PVM effects or comparable cohort are
published, even for an apparently complete selected subset. The independently
complete revenue delta remains available when quantities alone are incomplete.

## Classification

Use net totals at the selected product leaf; signed source corrections can
offset one another within the same leaf. With all four controls complete,
each observed product is classified as follows (0 = previous, 1 = current):

| Status | Rule | Treatment |
|---|---|---|
| `:comparable` | Both quantities positive, both revenues nonnegative | Volume, mix and price |
| `:entry` | Previous quantity and revenue zero; current quantity positive and revenue nonnegative | Entire current revenue as entry |
| `:exit` | Reverse of entry | Negative previous revenue as exit |
| `:inactive` | Both quantities and revenues zero | Zero effects |
| `:unattributed` | Negative net quantity, negative net revenue, or nonzero revenue with zero quantity | Entire signed revenue change retained separately |
| `:incomplete` | Any of the four controls incomplete | All effects missing |

For unattributed positions the first applicable reason is
`:negative_quantity`, `:negative_revenue`, `:revenue_without_quantity`.
An entry or exit denotes observed activity in this selection only, not a
claim that a product was introduced or discontinued company-wide. Explicit
zeros remain observably different from absence through the comparison's fact
counts. Zero revenue with positive quantity is a valid realized zero price.
A zero/negative quantity or negative net revenue does not yield a price.
Unit prices are available independently per complete eligible revenue/quantity
pair; this does not authorize a partial-cohort PVM.

## Attribution convention and exact arithmetic

Let r(i,t) denote net revenue in currency minor units and q(i,t) denote
quantity ticks. For eligible continuing products C, let Q(t) = sum(q(i,t))
over C, and s(i,0) = q(i,0)/Q(0). For those products, let
p(i,t) = r(i,t)/q(i,t) (minor currency units per tick). This is an exact
realized average, not a transaction-level price, a supplied list price,
or an imputation for an absent price. The result exposes the corresponding
`previous_unit_price` and `current_unit_price` in minor currency units per
**physical unit**, i.e. p(i,t) * 10^quantity_scale.

Apply the fixed convention *baseline volume, then mix, then price*:

- Volume: p(i,0) * (Q(1) - Q(0)) * s(i,0).
- Mix: p(i,0) * (q(i,1) - Q(1) * s(i,0)).
- Price: (p(i,1) - p(i,0)) * q(i,1).

Volume scales the baseline mix at baseline prices, mix switches to current
composition at baseline prices, and price uses current quantities. Thus
price/quantity interaction is assigned to price; another ordering would
produce different individual effects. The continuing-product denominator
excludes entries, exits, inactive and explicitly unattributed products;
it is not the full selected net quantity. Its exact counts and quantities
are reported separately. If no comparable product exists, there is no
PVM denominator; entry, exit and unattributed effects still reconcile.
Nonapplicable effects contribute additive zero for classified products;
they are not estimates of counterfactual prices or quantities.

Each effect is Rational{BigInt} in minor currency units. Fractional minor
units are necessary and are not rounded within the bridge. The caller must
not interpret denominators as percentage scaling. Under complete coverage
verify independently for each product and the selected total:

    revenue change = volume + mix + price + entry + exit + unattributed

The independent selected revenue delta comes from the existing comparison,
not from summing the six effects. Residual is delta minus their sum; any
nonzero residual is an internal error. Complete reconciliation is compatible
with unattributed activity, so report both status and the unattributed effect.
Exact reconciliation is not an assertion that the attribution is causal.

## API and example

```julia
using LFAnalytics
dims = [DimensionHierarchy("product", ["sku"], [["A"], ["B"]])]
money(n) = DimensionMeasure("revenue"; unit_id="PLN", scale=2,
    coverage=:complete, expected_amount=n)
volume(n) = DimensionMeasure("quantity"; unit_id="piece", scale=0,
    coverage=:complete, expected_amount=n)
fact(id, measure, product, amount) =
    DimensionFact(id, measure, Dict("product"=>product), amount)
previous = [
    fact("1","revenue","A",600), fact("2","quantity","A",60),
    fact("3","revenue","B",800), fact("4","quantity","B",40)]
current = [
    fact("1","revenue","A",720), fact("2","quantity","A",60),
    fact("3","revenue","B",1080), fact("4","quantity","B",60)]
report = price_volume_mix(current, previous, dims,
    money(1800), volume(120), money(1400), volume(100);
    group_by=["product"=>"sku"])
report.bridge.effects
```

All amounts in grosz: volume +280, mix +120, price 0, entries/exits/
unattributed 0, selected change +400, residual 0. Product A and B have
opposing price effects of +120 and -120. A zero total price effect does not
mean prices did not change.

The return value retains currency/scale, quantity unit/scale, role IDs,
the named attribution convention, full comparison, cohort, product results
in canonical key order, and bridge. Each product has its original comparison
cells for revenue and quantity, status/reason, unit prices and effects.
The bridge has `revenue_delta_minor`, `effects`, `residual_minor`,
`reconciliation` and `status`:

- `:ok`: complete bridge with at least one continuing comparable position,
  no unattributed products.
- `:reconciled_with_unattributed`: complete, but at least one position
  has unattributed effects, including a possible zero net change.
- `:no_comparable_products`: complete with no continuing cohort and no
  unattributed positions.
- `:incomplete_inputs`: missing effects and residual, no reconciliation;
  an independent known revenue delta may still be available.

## Reuse and scope

The method composes `multidimensional_variance`, hence the existing
`multidimensional_aggregate`, hierarchy validation, full-control checks,
sparse union, coverage and exact changes. The same currency syntax check
as segment profitability is extracted and reused without changing that
method's contract. CVP sensitivity compares hypothetical unit economics
and cost/profit (including a separate interaction term); sales-mix
optimization searches feasible plans rather than attributing observed
revenue. Neither is used as a substitute for this different responsibility.
No new dependencies, runtime contracts or data access are introduced.
