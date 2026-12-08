# LFAnalytics.jl

An independent financial and business analytics library for Julia.

Status: private development, unreleased proof of concept. Intended license: MIT,
subject to IP ownership and release approval. No production data or LF-specific
business logic belongs here.

## Local development

Target Julia 1.10 or later in the 1.x series (initial compatibility target,
not a tested compatibility matrix). No third-party dependencies in the PoC.

```sh
julia --project=. -e 'using Pkg; Pkg.test()'
```

```julia
using LFAnalytics
financial_summary(Int64(5_500_000), Int64(4_700_000))
```

The sample amounts are synthetic PLN grosz. The result is 800,000 grosz;
the exact result margin is 8/55 (approximately 14.55%). The function assumes
comparable, already validated totals. It is not a statutory profit calculation.

See `docs/` for the provisional charter, methodology and model specification.
