# 13-week direct cash-flow forecast

D05-A implements an explicit scenario, not a statistical forecast. The user of
the library supplies dated expected external cash receipts and payments and a
cash opening balance. No booked cash flows, invoices, or budget totals are
implicitly transformed into future movements.

```julia
using Dates, LFAnalytics

start = Date(2026, 1, 5)
rows = [
    ExpectedCashMovement("receipt-1", start, Int64(80_000); currency="PLN", scale=2),
    ExpectedCashMovement("payment-1", start + Day(6), Int64(-120_000); currency="PLN", scale=2),
    ExpectedCashMovement("payment-2", start + Day(7), Int64(-75_000); currency="PLN", scale=2),
]
p = cash_flow_forecast(rows; start, currency="PLN", scale=2,
    opening_as_of=start-Day(1), opening_minor=Int64(100_000),
    opening_coverage=:complete, weekly_coverage=fill(:complete, 13))
@assert p.weeks[1].closing_minor == 60_000
@assert p.weeks[2].closing_minor == -15_000
@assert p.closing_minor == -15_000
@assert p.first_negative_week == 2
@assert p.negative_week_end_status == :negative_week_end
```

All amounts are synthetic signed Int64 minor units; positive expected
movements increase cash and negative expected movements decrease cash. Output
arithmetic is exact BigInt, including sums and magnitudes outside Int64.

## Time grain and assumptions

- The inclusive start anchors 13 consecutive seven-day windows (91 days).
  It need not be a Monday. The final included date is start + 90 days.
- Opening cash is the balance at the end of the day immediately preceding
  start. Negative balances are allowed. The source must use the same
  consolidated cash-account scope, currency and scale as every movement.
- Movement IDs are unique across the full horizon and amounts are nonzero.
  Mixed units, out-of-window dates and duplicates are rejected.
- The caller supplies settlement dates, de-duplicates obligations and excludes
  verified internal transfers within the declared consolidated scope. There is
  no accounting classification, FX conversion, payment scheduling, or inference.

## Coverage and projection

Supply exactly 13 weekly coverage values, each describing BOTH expected
receipt and payment inclusion for that week. Completeness is relative to the
explicit scenario, not a promise that future cash movements will occur.

- Complete: explicit absence of movements means zero. Weekly inflows (positive
  magnitude), outflows (positive magnitude), and net = inflows - outflows are
  available.
- Partial: observed counts and flow totals remain visible, but definitive
  weekly flows are missing.
- Unknown: no rows allowed; observed and definitive amounts are missing.

Opening coverage is independent: unknown requires a missing opening amount;
partial or complete requires an amount. For partial opening, the observed
amount is retained but no balance projection is made.

Each week-end balance equals the available week opening plus the complete net
movement. After any missing balance or incomplete week, closing balances
remain missing; later complete weekly flows remain available independently.
Horizon-level flows require all 13 weeks complete, even if opening is unknown.
The final balance and minimum week-end balance require all balances known.
For a fully specified scenario the final balance must reconcile to opening plus
total net flows; status is complete. Otherwise status is incomplete_inputs.

The first_negative_week is the first 1-based week with a **strictly negative**
known closing balance, or missing. negative_week_end_status is:

- negative_week_end: a negative closing was observed in the known projected
  prefix (even if later weeks are incomplete).
- no_negative_week_end: every week-end balance is available and nonnegative.
- unknown: no negative closing is available, but at least one closing is missing.

The minimum week-end balance excludes the supplied opening balance. A negative
opening that is recovered by the first week's end is not a negative week-end.
No intraday or intraweek liquidity guarantee, funding requirement, probability,
solvency assessment, or prediction from historical data is inferred.
