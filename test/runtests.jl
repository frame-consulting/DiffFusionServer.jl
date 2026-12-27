using DiffFusionServer
using Test

@testset "DiffFusionServer.jl" begin
    include("unittests/unittests.jl")
    include("componenttests/componenttests.jl")
end
