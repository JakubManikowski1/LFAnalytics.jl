# Mathematical standard - Foundation draft

1. Money in the first PoC uses signed Int64 minor units. No binary floating-point
   money input. Overflow must fail, not wrap. Do not mix currency, scale, period
   or accounting basis. The caller must enforce these preconditions in v0.1.
2. Unknown is `missing`, not zero. Undefined metrics must be marked unavailable.
3. Ratios in this PoC use exact rational arithmetic; round only for presentation.
   The general decimal, currency-scale, rounding and serialization contracts
   remain to be designed before production integration.
4. Positive costs reduce the result; negative amounts represent net reversals.
   This convention and denominator rules are provisional and model-specific.
5. Never conflate tax income, management result, invoiced sales or cash flow.
6. Every model needs a stable identifier, version, input basis, formula, unit,
   assumptions, limitations, missing-data behavior, reference examples and tests.
7. Reference results must be derived independently of the function under test.
   Test boundary cases, overflow, zero, missing data and reconciliation.
8. For future statistical models document precision, tolerances, validation,
   uncertainty and reproducibility. Do not introduce ML before a real use case.
