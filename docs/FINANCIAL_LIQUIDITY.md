# Booked cash flow and open-item aging (development slice 5)

## Cash flow (booked, external to a declared account scope)

`CashMovement` represents one uniquely identified, normalized booked movement.
Amounts are signed `Int64` minor units. `cash_flow_summary` sums in `BigInt`.
The caller supplies the inclusive monthly cutoff, common currency and scale,
and coverage of a declared consolidated account/cash scope. The model rejects
mixed units, duplicate IDs and dates outside the window. No currency conversion.

External inflows/outflows are positive magnitudes, net is their difference.
Exclude only verified transfers within the declared scope, with both legs
classified consistently by the source adapter. An unmatched/unresolved movement
must be `:unclassified`, not silently excluded or assumed external. A verified
transfer in transit may have only one leg in the selected month; observed booked
net (including all classes) and external net are different measures.

Complete coverage and no unclassified rows are needed for definitive external
flows. `:partial` retains observed movements only, `:unknown` has missing
amounts. A complete empty dataset is zero; an empty partial dataset is not a
verified zero. This is a direct summary of recorded movements, not a statutory
cash flow statement, bank balance, forecast, or proof of source completeness.
Loan proceeds, loan repayments, tax payments and owner transfers may be external
cash flows without being revenue or expense.

## Aging (receivables and payables separately)

`OpenItem` is one remaining positive outstanding amount at a stated `as_of` date,
after allocations, payments and corrections at or before that date. Upstream must
normalize credit balances separately, resolve duplicates, and keep each side
independent. No automatic application of payments or credit notes. All rows must
match the cutoff and units. Do not mix document net amounts with gross outstanding
amounts. Dates must reflect the applicable payment schedule at the cutoff.

Buckets: not due (including due today), 1-30, 31-60, 61-90, >90 days overdue,
and unknown due date. Calendar days. Full outstanding total requires complete
coverage; full overdue amount and exact overdue share additionally require all
due dates. Known overdue among observed rows is separately reported. Shares are
ratios, not percentages. Zero denominator gives `missing`.

All results are deterministic and exact; no source access, inference, or FX.
Test fixtures are synthetic. Version 0.1.0 is a development identifier, not a
released methodology certification. Before production, verify input semantics,
coverage and reconciliation against the underlying bookkeeping system.
