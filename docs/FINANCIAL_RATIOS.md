# Financial statement ratios and working capital

These pure methods accept already classified and independently reconciled
financial-statement observations for one entity and scope. They do not create
a balance sheet or income statement from invoices, an income/expense register,
cash movements, tax bases or a revenue-only source. The caller establishes the
accounting basis, classification, source lineage and completeness. The methods
detect contradictions between complete controls; an arithmetic identity is not
evidence of source authenticity, audit approval or permission to access data.

## Input and observation conventions

- `FinancialStatementContext` identifies the same entity, scope (including
  consolidation perimeter), mapping version, currency, scale, accrual basis
  and current trade balance/flow bases. Currency is a trimmed uppercase
  three-letter code, scale 0–9; basis is `:statutory_accrual` or
  `:management_accrual`. No conversion or classification is performed.
- `StatementAmount(Int64(value); coverage=:complete)` requires explicit known
  completeness for every value. `:partial` retains an observed amount but
  it cannot participate in a complete calculation. `StatementAmount()` is
  `missing` with `:unknown`. Known zero is a complete zero, never an omitted
  field. No floating-point money, implicit coverage or missing-value imputation.
- `BalanceSheetSnapshot` is an end-of-day observation. It requires a source
  reference, date and status (`:open`, `:closed`, `:reopened`).
  Assets and liabilities are normalized nonnegative presented magnitudes;
  negative input in any of these positions is rejected rather than silently
  coerced, even with partial coverage. Equity, derived capital and results
  may be negative. Liabilities include provisions and other obligations
  belonging to the caller's current/noncurrent classification. The current
  asset components are disjoint, and the debt measure is specifically
  interest-bearing debt, not all liabilities.
- `FinancialFlowPeriod` is an inclusive flow window, not a balance. It has
  an explicit reference, start, cutoff and status; dates need not correspond
  to calendar months or a year. Income and expenses use ordinary-side positive
  amounts with signed corrections. A closed source does not prove complete
  coverage. Any explicit open/reopened input makes the combined output
  provisional, even when all calculations are available.
- `financial_position` works from one stock observation. For
  `financial_statement_ratios`, the closing date equals the flow cutoff and
  the optional opening date is immediately before the flow start. All
  supplied contexts must match exactly. A missing opening observation does
  not block closing ratios or flow-only margins; no opening is inferred
  from closing. Both endpoints must represent the same reporting policies
  and classifications, including any restatement.
- No annualization, calendar interpolation, population substitution,
  statutory tax calculation, forecast or credit-risk classification.
  Amounts provided as Int64 are widened before all sums, differences and
  ratios. Results use BigInt for monetary amounts, Rational{BigInt} for
  ratios and days (including exact fractional minor-unit stock averages).
  Ratios are not percentages.

## Controls and coverage

Supply each statement position itself and its independent control totals.
Whenever all terms of an identity have complete coverage, an inconsistency
throws ArgumentError, even if a different check is incomplete.

| Balance check | Identity or bound |
| --- | --- |
| Asset partition | total assets = current assets + noncurrent assets |
| Liability partition | total liabilities = current liabilities + noncurrent liabilities |
| Balance equation | total assets = total liabilities + equity |
| Disjoint current asset subsets | known complete cash + qualifying liquid short-term investments + inventories + current trade receivables cannot exceed complete current assets |
| Liability subsets | known complete current trade payables <= complete current liabilities; interest-bearing debt <= complete total liabilities |

All three core balance identities must be matched to calculate stock metrics
or to admit that stock observation to a mean. Qualifying current asset
subsets are not an exhaustive partition; missing residual assets are not
inferred or treated as zero. A complete subset cannot exceed a complete parent
even when another subset is missing. This check is a bound rather than an
assertion of exhaustive classification.

| Flow check | Identity or control |
| --- | --- |
| Sales partition | operating income = net sales + other operating income |
| Operating result | operating profit = operating income − operating expenses |
| Pretax result | profit before tax = operating profit + nonoperating income − nonoperating expenses |
| Net result | net profit = profit before tax − income tax expense |
| Turnover controls | each credit-sales, credit-purchases and inventory-cost-expensed total equals its independently supplied same-scope control |

Operating return requires the matched operating result; net-profit returns
require matched operating, pretax and net-result checks. Margins additionally
require the sales partition. No absent result line is derived and treated as
a complete independent control. Each turnover has its own control; it does
not require unrelated income-statement checks. The caller must establish
independent provenance for controls (e.g. reconciliation of credit transactions
to the matching population) rather than copying a value and asserting
independence. Stock and flow source references identify the input observations;
the caller retains line-level/control-level provenance.

Each metric returns `(value, reason)`. An available measure has `:ok`;
an undefined value is `missing`, with the reason. Coverage is not equated
with approval. Incomplete core balance controls suppress stock metrics and
means; incomplete profit controls suppress dependent profit ratios; an
incomplete turnover control suppresses its turnover/rate and days only.
An undefined dependent metric therefore does not imply a zero value.

## Closing stock formulas

Abbreviations: A = total assets; CA = current assets; CL = current liabilities;
L = total liabilities; E = equity; D = interest-bearing debt; C = cash and
cash equivalents; I = inventory; Q = qualifying liquid short-term investments
(excluding cash/equivalents); AR/AP = current trade receivables/payables.

| Output field | Formula |
| --- | --- |
| current_ratio | CA / CL |
| quick_ratio | (C + Q + AR) / CL |
| cash_ratio | C / CL |
| liabilities_to_assets / liabilities_to_equity | L / A; L / E |
| debt_to_assets / debt_to_equity | D / A; D / E |
| net_working_capital_minor | CA − CL |
| operating_working_capital_minor | I + AR − AP |
| capital_employed_minor | A − CL |

The quick and cash conventions are explicitly narrow: no presumed liquidity
of prepaid expenses, other current assets or unidentified investments.
Operating working capital is the narrow trade/inventory definition, excluding
cash, financial debt and other operating assets/liabilities. It is not net
working capital. Negative derived working capital remains signed. All ratio
denominators must be positive; a zero numerator with a positive denominator
is a valid zero. Negative equity remains observable but equity-denominated
ratios are undefined. No thresholds or health grades are asserted.

## Flow and stock-to-flow formulas

For any stock X, mean(X) = (opening X + closing X)/2, an arithmetic endpoint
mean rather than a time-weighted daily mean. An endpoint average can be exact
but may not represent large intra-period fluctuations. ROA uses mean total
assets, ROE mean equity, and ROCE the mean of total assets less current
liabilities. ROE and ROCE require strictly positive relevant capital at both
endpoints, not merely a positive average. ROA requires a positive mean of
nonnegative total assets. Losses give signed returns/margins. The returns
describe the supplied interval, without annualization. ROCE is specifically
the operating-profit return on capital employed (not a different EBIT
definition chosen by the caller).

| Output field | Formula |
| --- | --- |
| operating_margin | operating profit / net sales |
| net_margin | net profit / net sales |
| roa | net profit / mean(A) |
| roe | net profit / mean(E) |
| roce | operating profit / mean(A − CL) |
| receivables_turnover | credit sales / mean(AR) |
| inventory_turnover | inventory cost expensed / mean(I) |
| payables_turnover | credit purchases / mean(AP) |
| dso | actual days × mean(AR) / credit sales |
| dio | actual days × mean(I) / inventory cost expensed |
| dpo | actual days × mean(AP) / credit purchases |
| cash_conversion_cycle_days | DSO + DIO − DPO |

The day count is inclusive actual calendar days, including leap days and
non-calendar fiscal intervals (not 30/360 or an annual approximation).
Receivables and payables must use the same tax treatment and matched trade
population as their respective credit flows: `:tax_inclusive` or
`:tax_exclusive`, explicitly asserted in the context. Receivables and
payables bases can be different from each other but each must match its own
denominator. Valuation (including adjustments, impairment and scope) must
be compatible. Inventory cost expensed is the matched carrying-cost flow
of inventory sold/consumed, not total business expenses. Credit purchases
are the matched trade-credit purchases, not automatically cost of sales.
Do not infer credit flows from all sales or total costs when absent, or
convert VAT mechanically. A basis of `:unknown` disables the respective
trade turnover and its days. These are endpoint-based descriptive turnover
measures, not payment predictions.

A zero or negative flow denominator disables both its turnover and days.
A zero mean stock with positive flow gives zero days but undefined turnover.
A negative cash conversion cycle is valid; missing any component suppresses it.
Reason codes distinguish `:incomplete_inputs`, `:incomplete_balance_controls`,
`:incomplete_profit_controls`, `:opening_unavailable`,
`:nonpositive_denominator`, `:nonpositive_capital_endpoint`,
`:undeclared_trade_basis`, `:incomplete_flow_control`,
`:nonpositive_flow` and `:incomplete_components`.

## Synthetic reference example

```julia
using Dates: Date
using LFAnalytics

known(n) = StatementAmount(Int64(n); coverage=:complete)
ctx = FinancialStatementContext("demo", "standalone", "mapping-1";
    currency="PLN", scale=2, basis=:statutory_accrual,
    receivables_basis=:tax_inclusive, payables_basis=:tax_inclusive)

opening = BalanceSheetSnapshot(ctx, Date(2024,1,31); source_ref="balance-jan",
    period_status=:closed,
    total_assets=known(1000), current_assets=known(400), noncurrent_assets=known(600),
    total_liabilities=known(600), current_liabilities=known(250),
    noncurrent_liabilities=known(350), equity=known(400),
    cash_and_equivalents=known(60), liquid_short_term_investments=known(20),
    inventories=known(100), current_trade_receivables=known(120),
    current_trade_payables=known(80), interest_bearing_debt=known(300))

closing = BalanceSheetSnapshot(ctx, Date(2024,2,29); source_ref="balance-feb",
    period_status=:closed,
    total_assets=known(1200), current_assets=known(500), noncurrent_assets=known(700),
    total_liabilities=known(750), current_liabilities=known(300),
    noncurrent_liabilities=known(450), equity=known(450),
    cash_and_equivalents=known(80), liquid_short_term_investments=known(40),
    inventories=known(120), current_trade_receivables=known(160),
    current_trade_payables=known(100), interest_bearing_debt=known(400))

flows = FinancialFlowPeriod(ctx, Date(2024,2,1), Date(2024,2,29);
    source_ref="pnl-feb", period_status=:closed,
    net_sales=known(480), other_operating_income=known(20),
    operating_income=known(500), operating_expenses=known(400),
    operating_profit=known(100), nonoperating_income=known(20),
    nonoperating_expenses=known(30), profit_before_tax=known(90),
    income_tax_expense=known(20), net_profit=known(70),
    credit_sales=known(420), credit_sales_control=known(420),
    credit_purchases=known(360), credit_purchases_control=known(360),
    inventory_cost_expensed=known(330), inventory_cost_control=known(330))

p = financial_position(closing)
r = financial_statement_ratios(closing, flows; opening)
@assert p.metrics.current_ratio.value == 5//3
@assert p.metrics.net_working_capital_minor.value == 200
@assert p.metrics.operating_working_capital_minor.value == 180
@assert r.profitability.roa.value == 7//110
@assert r.profitability.roe.value == 14//85
@assert r.profitability.roce.value == 4//33
@assert r.turnover.cash_conversion_cycle_days.value == 145//12
```

All amounts are synthetic minor units. No annualized percentages are implied.

## Implementation and reuse notes

- **REUSE**: `src/financial_months.jl`, `_AMOUNT`, `_validate_coverage`,
  `_complete`, `_same_basis` for amounts, complete-only aggregation
  and common unit/basis checks; `src/cash_flow.jl`, `_liquidity_id`,
  `_liquidity_units` for normalized identifiers and currency/scale.
- **KEEP_SEPARATE**: `financial_summary`, `profitability_summary` and
  calendar reporting compose a simplified revenue-minus-cost result from
  monthly totals; they cannot establish a full income statement or balance
  observations. Their interfaces and exact arithmetic are unchanged.
  `cash_flow_summary` and `aging_summary` operate on movement/open-item
  observations, not the full reconciled balance or turnover denominators.
  No reconstruction from these inputs; the exact ratio conventions are
  consistent, with a different period and stock/flow contract.
- **CREATE**: the minimum distinct statement/stock/flow contract, independent
  controls and exact ratio/working-capital composition in
  `src/financial_statements.jl` and `src/financial_ratios.jl`.
  No new package dependency, persistence, I/O, wire schema, or existing API
  change. The normal regression suite includes the new reference/oracle,
  missing data, reconciliation, date, scope, denominator and wide-amount tests.
