# FIN-001 - Financial Summary (PoC)

Status: draft; provisional model ID and version 0.1.0.

Inputs: revenue and cost totals, each Int64 minor units or missing. The two
amounts must cover the same entity, currency, scale, period and accounting
basis. The PoC does not establish their completeness or source precedence.

Result = revenue - costs. Result margin = result / revenue if revenue > 0.
Missing input prevents calculation of the corresponding derived output.
Zero or negative revenue makes the margin unavailable. Reject overflow.

Synthetic reference (PLN, two decimal places):

| Period | Revenue | Costs | Simplified result | Margin |
| --- | ---: | ---: | ---: | ---: |
| January | 50,000 | 40,000 | 10,000 | 20% |
| February | 55,000 | 47,000 | 8,000 | 8/55 (approx. 14.55%) |

Do not label the result as statutory profit, EBIT, EBITDA or taxable income.
The model does not infer a company's profit from invoices alone. No tax or VAT
computation, inventory adjustments, cash basis conversion or account mapping.
