using DiffFusionServer
using Test
using OrderedCollections

@testset "Errors.jl" begin

    @testset "_ERRORS dictionary structure" begin
        @test DiffFusionServer._ERRORS isa Dict{Symbol,Tuple{Int,Function}}
        @test length(DiffFusionServer._ERRORS) == 15
    end

    @testset "error_message() known symbols" begin
        # UnknownSessionId
        code, msg = DiffFusionServer.error_message(:UnknownSessionId, "abc-123")
        @test code == 1001
        @test msg == "Unknown session ID: abc-123"

        # MissingKey
        code, msg = DiffFusionServer.error_message(:MissingKey, "foo", "{\"bar\": 1}")
        @test code == 1002
        @test occursin("foo", msg)
        @test occursin("Missing key", msg)

        # AliasNotFound
        code, msg = DiffFusionServer.error_message(:AliasNotFound, "my_alias", "session-42")
        @test code == 1003
        @test occursin("my_alias", msg)
        @test occursin("session-42", msg)

        # OperationNotImplemented
        code, msg = DiffFusionServer.error_message(:OperationNotImplemented, "DELETE")
        @test code == 1004
        @test msg == "Operation not implemented: DELETE"

        # JSONParseError
        code, msg = DiffFusionServer.error_message(:JSONParseError, "{invalid}", "parse error at line 1")
        @test code == 1005
        @test occursin("{invalid}", msg)
        @test occursin("parse error", msg)

        # OrderedDictParseError
        code, msg = DiffFusionServer.error_message(:OrderedDictParseError, "{\"a\":1}", "type error")
        @test code == 1006
        @test occursin("OrderedDict", msg)

        # BuildObjectError
        code, msg = DiffFusionServer.error_message(:BuildObjectError, "MyType", "constructor failed")
        @test code == 1007
        @test occursin("MyType", msg)
        @test occursin("constructor failed", msg)

        # BuildObjectAsyncError
        code, msg = DiffFusionServer.error_message(:BuildObjectAsyncError, "MyType", "async failed")
        @test code == 1008
        @test occursin("MyType", msg)
        @test occursin("async", msg)

        # AsyncBuildError (shares code 1007 with BuildObjectError; surfaced on GET
        # when a failed BUILD_ASYNC future is read back)
        code, msg = DiffFusionServer.error_message(:AsyncBuildError, "my_alias", "MethodError: no method matching")
        @test code == 1007
        @test occursin("my_alias", msg)
        @test occursin("Asynchronous build", msg)
        @test occursin("MethodError", msg)

        # DependencyBuildError (shares code 1007; formats the DependencyBuildError
        # exception via showerror — construct one to exercise the message)
        err = DiffFusionServer.DependencyBuildError("dep/a", "obj/b", ErrorException("root cause text"))
        code, msg = DiffFusionServer.error_message(:DependencyBuildError, err)
        @test code == 1007
        @test occursin("{dep/a}", msg)
        @test occursin("obj/b", msg)
        @test occursin("dependency build failed", msg)
        @test occursin("root cause text", msg)

        # FutureNotReady
        code, msg = DiffFusionServer.error_message(:FutureNotReady, "my_future")
        @test code == 1009
        @test msg == "Future object is not ready: my_future"

        # SerialiseObjectError
        code, msg = DiffFusionServer.error_message(:SerialiseObjectError, "my_alias", "MyType", "serialisation failed")
        @test code == 1010
        @test occursin("my_alias", msg)
        @test occursin("MyType", msg)
        @test occursin("serialisation failed", msg)

        # AliasAlreadyExists
        code, msg = DiffFusionServer.error_message(:AliasAlreadyExists, "my_alias", "session-42")
        @test code == 1011
        @test occursin("my_alias", msg)
        @test occursin("session-42", msg)
        @test occursin("already exists", msg)

        # ShouldNotHappen
        code, msg = DiffFusionServer.error_message(:ShouldNotHappen, "arg1", "arg2")
        @test code == 1012
        @test occursin("should not happen", msg)
        @test occursin("Internal error", msg)

        # AliasesAndObjectsLengthMismatch
        code, msg = DiffFusionServer.error_message(:AliasesAndObjectsLengthMismatch, ["a", "b", "c"], ["x", "y"])
        @test code == 1013
        @test occursin("3", msg)
        @test occursin("2", msg)
        @test occursin("mismatch", msg)

    end

    @testset "error_message() unknown symbol" begin
        code, msg = DiffFusionServer.error_message(:NonExistentError, "arg1", "arg2")
        @test code == 9999
        @test occursin("NonExistentError", msg)
        @test occursin("Unknown error symbol", msg)
    end

    @testset "error_message() return type" begin
        result = DiffFusionServer.error_message(:UnknownSessionId, "test")
        @test result isa Tuple{Int,String}
        @test length(result) == 2
    end

    @testset "error_response()" begin
        # Known symbol
        resp = DiffFusionServer.error_response(:UnknownSessionId, "abc-123")
        @test resp isa OrderedDict{String,Any}
        @test haskey(resp, "error_code")
        @test haskey(resp, "message")
        @test resp["error_code"] == 1001
        @test resp["message"] == "Unknown session ID: abc-123"

        # Another known symbol
        resp = DiffFusionServer.error_response(:OperationNotImplemented, "DELETE")
        @test resp["error_code"] == 1004
        @test resp["message"] == "Operation not implemented: DELETE"

        # Unknown symbol
        resp = DiffFusionServer.error_response(:NonExistentError, "arg1")
        @test resp["error_code"] == 9999
        @test occursin("Unknown error symbol", resp["message"])

        # Return type check
        @test resp isa OrderedDict{String,Any}
    end

end
