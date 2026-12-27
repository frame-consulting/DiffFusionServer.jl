using DiffFusionServer
using DiffFusion
using Test
using OrderedCollections

@testset "Repository.jl" begin

    @testset "initial_repository()" begin
        repo = DiffFusionServer.initial_repository()
        @test repo isa OrderedDict{String,Any}
        @test haskey(repo, "true")
        @test haskey(repo, "false")
        @test haskey(repo, "NoPathInterpolation")
        @test haskey(repo, "LinearPathInterpolation")
        @test haskey(repo, "SobolBrownianIncrements")
        @test haskey(repo, "PseudoBrownianIncrements")
        @test repo["true"] === true
        @test repo["false"] === false
        # enum values are pre-populated via instances() over the enum types
        @test haskey(repo, "SwaptionCashSettlement")
        @test haskey(repo, "SwaptionPhysicalSettlement")
        @test haskey(repo, "ForwardRateScaling")
        @test haskey(repo, "ZeroRateScaling")
        @test haskey(repo, "DiagonalScaling")
        @test repo["SwaptionCashSettlement"] === DiffFusion.SwaptionCashSettlement
        @test repo["SwaptionPhysicalSettlement"] === DiffFusion.SwaptionPhysicalSettlement
        @test repo["ForwardRateScaling"] === DiffFusion.ForwardRateScaling
        @test repo["LinearPathInterpolation"] === DiffFusion.LinearPathInterpolation
    end

    @testset "repository_session_id()" begin
        session_id = DiffFusionServer.repository_session_id()
        @test session_id isa String
        @test length(session_id) > 0
        @test haskey(DiffFusionServer._REPOSITORIES, session_id)

        # Each call generates a unique session ID
        session_id2 = DiffFusionServer.repository_session_id()
        @test session_id != session_id2
        @test haskey(DiffFusionServer._REPOSITORIES, session_id2)
    end

    @testset "repository(session_id)" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        @test repo isa OrderedDict{String,Any}
        @test haskey(repo, "true")

        # Non-existent session ID throws an error
        @test_throws ErrorException DiffFusionServer.repository("nonexistent-session-id-12345")
    end

    @testset "_REPOSITORIES global state" begin
        @test DiffFusionServer._REPOSITORIES isa OrderedDict{String,OrderedDict{String,Any}}

        # repository_session_id() adds entries, repository() retrieves the same object
        session_id = DiffFusionServer.repository_session_id()
        repo1 = DiffFusionServer.repository(session_id)
        repo2 = DiffFusionServer.repository(session_id)
        @test repo1 === repo2
    end

    @testset "delete_repository!(session_id)" begin
        # Delete an existing repository
        session_id = DiffFusionServer.repository_session_id()
        @test haskey(DiffFusionServer._REPOSITORIES, session_id)
        @test DiffFusionServer.delete_repository!(session_id) === true
        @test !haskey(DiffFusionServer._REPOSITORIES, session_id)

        # Accessing a deleted repository throws an error
        @test_throws ErrorException DiffFusionServer.repository(session_id)

        # Deleting a non-existent session ID returns false
        @test DiffFusionServer.delete_repository!("nonexistent-session-id-99999") === false

        # Deleting the same session ID twice: first true, second false
        session_id2 = DiffFusionServer.repository_session_id()
        @test DiffFusionServer.delete_repository!(session_id2) === true
        @test DiffFusionServer.delete_repository!(session_id2) === false
    end

end
