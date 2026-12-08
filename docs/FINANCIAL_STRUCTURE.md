# Financial structure (development slice 3)

Public, infrastructure-independent API: `CategoryAmount` and
`category_breakdown(rows; coverage, expected_minor=missing)`.

Inputs are signed Int64 amounts in common minor units and stable category IDs.
The caller guarantees common entity, currency, scale, period and basis, and
must avoid duplicate source records. Multiple distinct records in the same
category are intentionally added. There is no automatic source deduplication.

Complete breakdowns reconcile exactly to the provided expected total; partial
breakdowns expose observed amounts but suppress shares and concentration.
Unknown data is missing, never zero. Empty, complete zero is valid.
Negative net categories or nonpositive totals suppress all shares, avoiding
misleading composition percentages in the presence of net reversals.

For eligible data, share = category amount / total, top-1/top-3 = largest one
or up to three category shares, HHI = sum of squared shares (0..1).
All shares are exact BigInt rationals; the amount aggregation uses BigInt
intermediates and checked Int64 outputs. Output order is deterministic: net
amount descending, category ID ascending for ties. HHI is an arithmetic
concentration measure of the supplied groups, not a sector competition metric
or proof of counterparty risk. Do not compare HHI across differing groupings.

Synthetic cost reference: 23,000; 12,000; 9,000; 3,000 PLN, total 47,000 PLN.
Top-1 = 23/47; top-3 = 44/47; HHI = 763/2209.

No dependency on the LF application, no production data, no tax calculation.
