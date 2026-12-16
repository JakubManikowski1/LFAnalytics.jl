# LFAnalytics.jl development policy

## Julia source file size

Each authored Julia code file must contain at most 600 physical lines,
including blank lines and comments. The rule applies to every `.jl` file
in the repository, including root-level and nested source, tests, examples
and CI scripts. Repository metadata and the local Julia depot (`.git/`,
`.julia/`) are excluded.

Split code into cohesive files before exceeding this limit. Preserve useful
documentation and test coverage; do not compress statements or remove tests
to satisfy the limit. The regular regression suite checks the limit.
