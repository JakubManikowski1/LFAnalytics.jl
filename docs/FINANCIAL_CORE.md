# Financial Core v0.1 - development slice 2

This extends the original, still-unreleased `financial_summary` PoC without
changing its API. `MonthlyTotals` enforces explicit input metadata. The
following names are provisional, not a stable public model registry.

| Function | Contract |
| --- | --- |
| `financial_summary` | Low-level exact difference and ratio of comparable totals; caller validates coverage |
| `monthly_summary` | Observed totals plus coverage and simplified balance only if both totals are complete |
| `compare_months` | Adjacent closed periods; per-metric complete coverage; exact absolute and relative changes |
| `year_to_date` | Calendar January through selected month, no missing months, earlier months closed |

Int64 amounts are signed minor units with an explicit scale. Use exact BigInt
rational ratios and BigInt differences. Reject overflow when an aggregate or
balance is outside Int64. Never silently round source values. Negative costs
represent reversals. `missing` is unknown, not zero. A known partial amount can
be displayed only with its coverage; it is excluded from derived balance,
margin and comparative calculations. A complete amount can still be provisional
when the period is open/reopened. A closed period does not guarantee coverage.
Relative changes require a strictly positive baseline. Margin is unavailable
for nonpositive revenue; margin changes are percentage points. YTD margin is
calculated from aggregate totals, not averaged monthly percentages.

Assumptions: same entity, currency, scale, basis and comparable methods;
no FX, tax, inventory accounting or source classification. The currency code
is syntax-checked only. The caller must establish source identity, completeness
and reconciliation. No financial statement or profit can be inferred from
these totals alone. No fiscal-year variants, cash flow, category breakdowns,
YoY, thresholds or forecasting in this slice.

Synthetic checks: January revenue 50,000 PLN, costs 40,000; February 55,000 and
47,000. Recorded balances 10,000 and 8,000; margins 1/5 and 8/55. February
relative changes: revenue +1/10, costs +7/40, balance -1/5. Margin difference
-60/11 percentage points. February YTD revenue 105,000, costs 87,000, balance
18,000, margin 6/35. These are independently calculated reference quantities.
