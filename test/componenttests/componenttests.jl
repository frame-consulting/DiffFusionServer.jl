using DiffFusionServer
using Test

@testset "Component Tests" begin
    include("operations/test_operations.jl")
    include("rest/test_routes.jl")
end
