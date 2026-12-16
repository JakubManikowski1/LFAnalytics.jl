@testset "Source file size policy" begin
    root = dirname(@__DIR__)
    limit = 600
    for (dir, subdirs, files) in walkdir(root)
        filter!(name -> name ∉ (".git", ".julia"), subdirs)
        for file in files
            endswith(file, ".jl") || continue
            full = joinpath(dir, file)
            @testset "$(relpath(full, root))" begin
                @test countlines(full) <= limit
            end
        end
    end
end
