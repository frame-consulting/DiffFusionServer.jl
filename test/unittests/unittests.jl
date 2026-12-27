using DiffFusionServer
using Test

@testset "Unit Tests" begin
    include("lib/test_config.jl")
    include("lib/test_errors.jl")
    include("lib/test_operations.jl")
    include("lib/test_repository.jl")
    include("lib/test_success.jl")
    include("rest/test_routes.jl")
end
