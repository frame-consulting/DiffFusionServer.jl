using DiffFusionServer
using Test
using OrderedCollections

@testset "Success.jl" begin

    @testset "_SUCCESS_CODES dictionary structure" begin
        @test DiffFusionServer._SUCCESS_CODES isa Dict{Symbol,Tuple{Int,Function}}
        @test length(DiffFusionServer._SUCCESS_CODES) == 4
    end

    @testset "success_message() known symbols" begin
        # ObjectCopied
        code, msg = DiffFusionServer.success_message(:ObjectCopied, "my_alias", "MyType", "session-42")
        @test code == 2001
        @test occursin("my_alias", msg)
        @test occursin("MyType", msg)
        @test occursin("session-42", msg)
        @test occursin("copied", msg)

        # ObjectBuilt
        code, msg = DiffFusionServer.success_message(:ObjectBuilt, "my_alias", "MyType", "session-42")
        @test code == 2002
        @test occursin("my_alias", msg)
        @test occursin("MyType", msg)
        @test occursin("session-42", msg)
        @test occursin("built", msg)

        # ObjectBuiltAsync
        code, msg = DiffFusionServer.success_message(:ObjectBuiltAsync, "my_alias", "MyType", "session-42")
        @test code == 2003
        @test occursin("my_alias", msg)
        @test occursin("MyType", msg)
        @test occursin("session-42", msg)
        @test occursin("asynchronously", msg)

        # ObjectDeleted
        code, msg = DiffFusionServer.success_message(:ObjectDeleted, "my_alias", "MyType", "session-42")
        @test code == 2004
        @test occursin("my_alias", msg)
        @test occursin("MyType", msg)
        @test occursin("session-42", msg)
        @test occursin("deleted", msg)
    end

    @testset "success_message() unknown symbol" begin
        code, msg = DiffFusionServer.success_message(:NonExistentSuccess, "arg1", "arg2")
        @test code == 8999
        @test occursin("NonExistentSuccess", msg)
        @test occursin("Unknown success symbol", msg)
    end

    @testset "success_message() return type" begin
        result = DiffFusionServer.success_message(:ObjectCopied, "a", "T", "s")
        @test result isa Tuple{Int,String}
        @test length(result) == 2
    end

    @testset "success_response()" begin
        # Known symbol
        resp = DiffFusionServer.success_response(:ObjectCopied, "my_alias", "MyType", "session-42")
        @test resp isa OrderedDict{String,Any}
        @test haskey(resp, "success_code")
        @test haskey(resp, "message")
        @test resp["success_code"] == 2001
        @test occursin("my_alias", resp["message"])

        # Another known symbol
        resp = DiffFusionServer.success_response(:ObjectBuilt, "alias2", "Type2", "sess-99")
        @test resp["success_code"] == 2002
        @test occursin("alias2", resp["message"])

        # Unknown symbol
        resp = DiffFusionServer.success_response(:NonExistentSuccess, "arg1")
        @test resp["success_code"] == 8999
        @test occursin("Unknown success symbol", resp["message"])

        # Return type check
        @test resp isa OrderedDict{String,Any}
    end

end
