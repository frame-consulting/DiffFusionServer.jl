using DiffFusionServer
using Test

@testset "Config.jl" begin

    @testset "Operation constants" begin
        @test DiffFusionServer._COPY_OP == "COPY"
        @test DiffFusionServer._BUILD_OP == "BUILD"
        @test DiffFusionServer._BUILD_ASYNC_OP == "BUILD_ASYNC"
    end

    @testset "_OPERATIONS tuple" begin
        @test DiffFusionServer._OPERATIONS isa Tuple
        @test length(DiffFusionServer._OPERATIONS) == 3
        @test DiffFusionServer._COPY_OP in DiffFusionServer._OPERATIONS
        @test DiffFusionServer._BUILD_OP in DiffFusionServer._OPERATIONS
        @test DiffFusionServer._BUILD_ASYNC_OP in DiffFusionServer._OPERATIONS
    end

    @testset "Operation values are unique" begin
        @test length(unique(DiffFusionServer._OPERATIONS)) == length(DiffFusionServer._OPERATIONS)
    end

end
