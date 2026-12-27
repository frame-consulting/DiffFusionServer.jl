using DiffFusionServer
using Test
using OrderedCollections
using Distributed

@testset "Operations.jl" begin

    @testset "get_aliases() - unknown session ID" begin
        result = DiffFusionServer.get_aliases("nonexistent-session")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1001
        @test occursin("nonexistent-session", result["message"])
    end

    @testset "get_aliases() - valid session ID" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.get_aliases(session_id)

        @test result isa OrderedDict{String,String}

        # initial_repository() pre-populates these aliases
        @test haskey(result, "true")
        @test haskey(result, "false")
        @test haskey(result, "NoPathInterpolation")
        @test haskey(result, "LinearPathInterpolation")
        @test haskey(result, "SobolBrownianIncrements")
        @test haskey(result, "PseudoBrownianIncrements")

        # Values are type names as strings
        @test result["true"] == string(typeof(true))
        @test result["false"] == string(typeof(false))

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_aliases() - reflects repository changes" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)

        # Add a custom entry
        repo["my_custom_object"] = 42

        result = DiffFusionServer.get_aliases(session_id)
        @test haskey(result, "my_custom_object")
        @test result["my_custom_object"] == string(typeof(42))

        # Remove an entry
        delete!(repo, "my_custom_object")
        result2 = DiffFusionServer.get_aliases(session_id)
        @test !haskey(result2, "my_custom_object")

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_object() - unknown session ID" begin
        result = DiffFusionServer.get_object("nonexistent-session", "some_alias")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1001
        @test occursin("nonexistent-session", result["message"])
    end

    @testset "get_object() - unknown alias" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.get_object(session_id, "nonexistent_alias")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1003
        @test occursin("nonexistent_alias", result["message"])
        @test occursin(session_id, result["message"])
        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_object() - Future not ready" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)

        # Add a Future that is not ready
        future = Future()
        repo["pending_future"] = future

        result = DiffFusionServer.get_object(session_id, "pending_future")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1009
        @test occursin("pending_future", result["message"])

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_object() - serialisation success or error" begin
        session_id = DiffFusionServer.repository_session_id()

        # "true" and "false" are pre-populated by initial_repository()
        result = DiffFusionServer.get_object(session_id, "true")

        if result isa OrderedDict && haskey(result, "error_code")
            @test result["error_code"] == 1010
            @test haskey(result, "message")
        else
            @test result == 1
        end

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_object() - error responses are OrderedDict" begin
        session_id = DiffFusionServer.repository_session_id()

        # Error case: unknown alias
        result1 = DiffFusionServer.get_object(session_id, "bad_alias")
        @test result1 isa OrderedDict{String,Any}

        # Error case: unknown session
        result2 = DiffFusionServer.get_object("bad_session", "alias")
        @test result2 isa OrderedDict{String,Any}

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_objects() - unknown session ID" begin
        result = DiffFusionServer.get_objects("nonexistent-session", ["alias1", "alias2"])
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1001
        @test occursin("nonexistent-session", result["message"])
    end

    @testset "get_objects() - unknown alias in list" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.get_objects(session_id, ["true", "nonexistent_alias"])
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1003
        @test occursin("nonexistent_alias", result["message"])
        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_objects() - Future not ready" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)

        future = Future()
        repo["pending_future"] = future

        result = DiffFusionServer.get_objects(session_id, ["true", "pending_future"])
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1009
        @test occursin("pending_future", result["message"])

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_objects() - empty aliases list" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.get_objects(session_id, String[])
        @test result isa OrderedDict{String,Any}
        @test isempty(result)
        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_objects() - multiple valid aliases" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.get_objects(session_id, ["true", "false"])

        if haskey(result, "error_code")
            # Serialisation failed for one of the objects
            @test result["error_code"] == 1010
        else
            # All serialised successfully
            @test result isa OrderedDict{String,Any}
            @test haskey(result, "true")
            @test haskey(result, "false")
            @test length(result) == 2
        end

        # Cleanup
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - unknown session ID" begin
        result = DiffFusionServer.post_object("nonexistent-session", "alias", "data")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1001
    end

    @testset "post_object() - invalid operation" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_object(session_id, "alias", "data", true, "INVALID_OP")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1004
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - alias exists without override" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        repo["existing_alias"] = "some_value"

        result = DiffFusionServer.post_object(session_id, "existing_alias", "data", false, "COPY")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1011
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - COPY operation" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_object(session_id, "copied_obj", "test_data", true, "COPY")

        # COPY may succeed (2001) or fail at serialise step (1007)
        if haskey(result, "error_code")
            @test result["error_code"] == 1007
        else
            @test haskey(result, "success_code")
            @test result["success_code"] == 2001
            # Verify object was stored
            repo = DiffFusionServer.repository(session_id)
            @test haskey(repo, "copied_obj")
        end
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - BUILD operation" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_object(session_id, "built_obj", "test_data", true, "BUILD")

        # BUILD may succeed (2002) or fail at serialise/deserialise (1007)
        if haskey(result, "error_code")
            @test result["error_code"] == 1007
        else
            @test haskey(result, "success_code")
            @test result["success_code"] == 2002
            repo = DiffFusionServer.repository(session_id)
            @test haskey(repo, "built_obj")
        end
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - BUILD_ASYNC operation" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_object(session_id, "async_obj", "test_data", true, "BUILD_ASYNC")

        # BUILD_ASYNC may succeed (2003) or fail (1007/1008)
        if haskey(result, "error_code")
            @test result["error_code"] in (1007, 1008)
        else
            @test haskey(result, "success_code")
            @test result["success_code"] == 2003
            repo = DiffFusionServer.repository(session_id)
            @test haskey(repo, "async_obj")
        end
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - override allows overwrite" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        repo["overwrite_me"] = "original"

        # With override=true, should not get AliasAlreadyExists
        result = DiffFusionServer.post_object(session_id, "overwrite_me", "new_data", true, "COPY")
        @test !haskey(result, "error_code") || result["error_code"] != 1011

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_objects() - length mismatch" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_objects(session_id, ["a", "b", "c"], ["x", "y"])
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1013
        @test occursin("3", result["message"])
        @test occursin("2", result["message"])
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_objects() - empty vectors" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_objects(session_id, String[], Any[])
        @test result isa OrderedDict{String,Any}
        @test isempty(result)
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_objects() - unknown session ID" begin
        result = DiffFusionServer.post_objects("nonexistent-session", ["a", "b"], ["x", "y"])
        @test result isa OrderedDict{String,Any}
        # Each alias gets its own error result (post_object is called per-alias)
        @test haskey(result, "a")
        @test haskey(result, "b")
        @test result["a"]["error_code"] == 1001
        @test result["b"]["error_code"] == 1001
    end

    @testset "post_objects() - batch COPY operation" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.post_objects(session_id, ["obj1", "obj2"], ["data1", "data2"], true, "COPY")

        @test result isa OrderedDict{String,Any}
        @test haskey(result, "obj1")
        @test haskey(result, "obj2")

        # Each result is either a success or an error response
        for alias in ("obj1", "obj2")
            r = result[alias]
            @test r isa OrderedDict{String,Any}
            @test haskey(r, "error_code") || haskey(r, "success_code")
        end

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_objects() - partial failure (one bad alias)" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        repo["existing"] = "value"

        # First alias succeeds (or fails on serialise), second hits AliasAlreadyExists
        result = DiffFusionServer.post_objects(
            session_id,
            ["new_alias", "existing"],
            ["data1", "data2"],
            false,  # override=false
            "COPY",
        )

        @test haskey(result, "new_alias")
        @test haskey(result, "existing")
        # "existing" should get AliasAlreadyExists (1011)
        @test result["existing"]["error_code"] == 1011

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_object() - unknown session ID" begin
        result = DiffFusionServer.delete_object("nonexistent-session", "alias")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1001
    end

    @testset "delete_object() - unknown alias" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.delete_object(session_id, "nonexistent_alias")
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "error_code")
        @test result["error_code"] == 1003
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_object() - successful deletion" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)

        # "true" is pre-populated by initial_repository()
        @test haskey(repo, "true")

        result = DiffFusionServer.delete_object(session_id, "true")

        @test result isa OrderedDict{String,Any}
        @test haskey(result, "success_code")
        @test result["success_code"] == 2004
        @test occursin("true", result["message"])
        @test occursin(session_id, result["message"])

        # Verify the alias is actually gone
        @test !haskey(repo, "true")

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_object() - delete already deleted alias" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        repo["temp_alias"] = 42

        # First delete succeeds
        result1 = DiffFusionServer.delete_object(session_id, "temp_alias")
        @test result1["success_code"] == 2004

        # Second delete fails with AliasNotFound
        result2 = DiffFusionServer.delete_object(session_id, "temp_alias")
        @test result2["error_code"] == 1003

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_objects() - unknown session ID" begin
        result = DiffFusionServer.delete_objects("nonexistent-session", ["a", "b"])
        @test result isa OrderedDict{String,Any}
        @test haskey(result, "a")
        @test haskey(result, "b")
        @test result["a"]["error_code"] == 1001
        @test result["b"]["error_code"] == 1001
    end

    @testset "delete_objects() - empty aliases list" begin
        session_id = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.delete_objects(session_id, String[])
        @test result isa OrderedDict{String,Any}
        @test isempty(result)
        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_objects() - batch delete success" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        repo["del1"] = 1
        repo["del2"] = 2

        result = DiffFusionServer.delete_objects(session_id, ["del1", "del2"])

        @test haskey(result, "del1")
        @test haskey(result, "del2")
        @test result["del1"]["success_code"] == 2004
        @test result["del2"]["success_code"] == 2004

        # Verify both are gone from the repo
        @test !haskey(repo, "del1")
        @test !haskey(repo, "del2")

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_objects() - partial failure (one bad alias)" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)
        repo["good_alias"] = "value"

        result = DiffFusionServer.delete_objects(session_id, ["good_alias", "bad_alias"])

        @test result["good_alias"]["success_code"] == 2004
        @test result["bad_alias"]["error_code"] == 1003

        # Verify good_alias was deleted despite bad_alias failing
        @test !haskey(repo, "good_alias")

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - JSON-encoded string input" begin
        session_id = DiffFusionServer.repository_session_id()

        # Some clients stringify nested arguments. A JSON object sent
        # as a string must be parsed and built like a nested dict.
        json_str = "{\"typename\":\"DiffFusion.FlatForward\",\"constructor\":\"FlatForward\",\"alias\":\"yc/USD:SOFR\",\"rate\":0.0358}"
        result = DiffFusionServer.post_object(session_id, "yc/USD:SOFR", json_str, true, "BUILD")
        @test result["success_code"] == 2002

        repo = DiffFusionServer.repository(session_id)
        @test haskey(repo, "yc/USD:SOFR")
        @test repo["yc/USD:SOFR"] isa DiffFusionServer.DiffFusion.FlatForward

        # Whitespace-padded JSON strings are parsed as well.
        result = DiffFusionServer.post_object(session_id, "yc/Padded", "  " * json_str, true, "BUILD")
        @test result["success_code"] == 2002
        @test repo["yc/Padded"] isa DiffFusionServer.DiffFusion.FlatForward

        # JSON array strings (e.g. leg groups) are parsed as well.
        array_str = "[\"{yc/USD:SOFR}\",\"{yc/Padded}\"]"
        result = DiffFusionServer.post_object(session_id, "group", array_str, true, "BUILD")
        @test result["success_code"] == 2002
        @test repo["group"] isa Vector
        @test length(repo["group"]) == 2

        # Batch posting with string-encoded objects.
        aliases = ["yc/A", "yc/B"]
        objs = [
            "{\"typename\":\"DiffFusion.FlatForward\",\"constructor\":\"FlatForward\",\"alias\":\"yc/A\",\"rate\":0.01}",
            "{\"typename\":\"DiffFusion.FlatForward\",\"constructor\":\"FlatForward\",\"alias\":\"yc/B\",\"rate\":0.02}",
        ]
        results = DiffFusionServer.post_objects(session_id, aliases, objs, true, "BUILD")
        @test results["yc/A"]["success_code"] == 2002
        @test results["yc/B"]["success_code"] == 2002

        # Reference strings are not valid JSON and must keep working.
        result = DiffFusionServer.post_object(session_id, "ref", "{true}", true, "BUILD")
        @test result["success_code"] == 2002
        @test repo["ref"] == true

        # Unknown references still fail with a build error.
        result = DiffFusionServer.post_object(session_id, "bad_ref", "{nonexistent}", true, "BUILD")
        @test result["error_code"] == 1007

        # Plain strings pass through unchanged.
        result = DiffFusionServer.post_object(session_id, "plain", "hello", true, "COPY")
        @test result["success_code"] == 2001
        @test repo["plain"] == "hello"

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - upstream key validation (default-on)" begin
        session_id = DiffFusionServer.repository_session_id()

        # Wrong key name: 'rate' instead of 'fixed_rate' for FixedRateCoupon.
        # Upstream DiffFusion.deserialise throws ArgumentError, wrapped as 1007.
        wrong_obj = OrderedDict{String,Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "rate" => 0.03,           # WRONG — should be 'fixed_rate'
            "year_fraction" => 1.0,
            "pay_time" => 1.0,
        )

        # Default (validate_keys=true): wrong keys are caught upstream.
        result = DiffFusionServer.post_object(session_id, "coupon/default", wrong_obj, true, "BUILD")
        @test haskey(result, "error_code")
        @test result["error_code"] == 1007
        @test occursin("FixedRateCoupon", result["message"])
        @test occursin("rate", result["message"])

        # Opt-out (validate_keys=false): legacy positional behavior restored.
        result = DiffFusionServer.post_object(session_id, "coupon/optout", wrong_obj, true, "BUILD"; validate_keys=false)
        @test result["success_code"] == 2002

        # Correct key names build successfully.
        correct_obj = OrderedDict{String,Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1.0,
            "fixed_rate" => 0.03,
            "year_fraction" => 1.0,
        )
        result = DiffFusionServer.post_object(session_id, "coupon/good", correct_obj, true, "BUILD")
        @test result["success_code"] == 2002

        repo = DiffFusionServer.repository(session_id)
        coupon = repo["coupon/good"]
        @test coupon isa DiffFusionServer.DiffFusion.FixedRateCoupon
        @test coupon.pay_time == 1.0
        @test coupon.fixed_rate == 0.03
        @test coupon.year_fraction == 1.0

        # Validation also works for parametric (UnionAll) constructors like FlatForward.
        wrong_ff = OrderedDict{String,Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "FlatForward",
            "alias" => "yc/Test",
            "interest_rate" => 0.05,   # WRONG — should be 'rate'
        )
        result = DiffFusionServer.post_object(session_id, "yc/Test", wrong_ff, true, "BUILD")
        @test haskey(result, "error_code")
        @test result["error_code"] == 1007

        # Correct FlatForward still works.
        correct_ff = OrderedDict{String,Any}(
            "typename" => "DiffFusion.FlatForward",
            "constructor" => "FlatForward",
            "alias" => "yc/Good",
            "rate" => 0.05,
        )
        result = DiffFusionServer.post_object(session_id, "yc/Good", correct_ff, true, "BUILD")
        @test result["success_code"] == 2002

        # COPY operation bypasses validation (stores as-is).
        result = DiffFusionServer.post_object(session_id, "coupon/copy", wrong_obj, true, "COPY")
        @test result["success_code"] == 2001

        # Nested object validation: wrong key in a nested coupon inside a leg.
        nested_wrong = OrderedDict{String,Any}(
            "typename" => "DiffFusion.DeterministicCashFlowLeg",
            "constructor" => "DeterministicCashFlowLeg",
            "alias" => "leg/bad",
            "cashflows" => [
                OrderedDict{String,Any}(
                    "typename" => "DiffFusion.FixedRateCoupon",
                    "constructor" => "FixedRateCoupon",
                    "rate" => 0.03,    # WRONG — nested wrong key
                    "year_fraction" => 1.0,
                    "pay_time" => 1.0,
                ),
            ],
            "notionals" => [1000000.0],
            "curve_key" => "EUR:XCCY",
            "fx_key" => "nothing",
            "payer_receiver" => 1,
        )
        result = DiffFusionServer.post_object(session_id, "leg/bad", nested_wrong, true, "BUILD")
        @test haskey(result, "error_code")
        @test result["error_code"] == 1007

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_object() - numeric coercion Int64 to Float64" begin
        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)

        # Regression test: JSON cannot distinguish integral floats from integers
        # (JSON.stringify(0.0) → "0"), so 0.0 and 5.0 round-trip as Int64.
        # collateral_call_times(Δt::ModelTime, first::ModelTime, last::ModelTime)
        # with ModelTime = Float64 fails dispatch with Int64 arguments.
        # The coercion in post_object must convert them to Float64.
        obj = OrderedDict{String,Any}(
            "typename" => "DiffFusion.StepRangeLen",
            "constructor" => "collateral_call_times",
            "Δt" => 0.019230769230769232,
            "first_call_time" => 0,   # Int64 — requires coercion
            "last_call_time" => 5,    # Int64 — requires coercion
        )
        result = DiffFusionServer.post_object(session_id, "margin/times", obj, true, "BUILD")
        @test result["success_code"] == 2002
        times = repo["margin/times"]
        @test eltype(times) == Float64
        @test first(times) == 0.0
        @test last(times) <= 5.0 + 0.019230769230769232  # within one step of 5.0

        # FixedRateCoupon: pay_time::ModelTime (Float64) is coerced,
        # year_fraction::ModelValue (Number) accepts Int64 and is NOT coerced.
        obj2 = OrderedDict{String,Any}(
            "typename" => "DiffFusion.FixedRateCoupon",
            "constructor" => "FixedRateCoupon",
            "pay_time" => 1,       # Int64 → coerced to 1.0 (ModelTime = Float64)
            "fixed_rate" => 0.03,
            "year_fraction" => 1,  # Int64 → NOT coerced (ModelValue = Number)
        )
        result2 = DiffFusionServer.post_object(session_id, "coupon/integral", obj2, true, "BUILD")
        @test result2["success_code"] == 2002
        coupon = repo["coupon/integral"]
        @test coupon.pay_time === 1.0          # coerced to Float64
        @test coupon.fixed_rate == 0.03
        @test coupon.year_fraction == 1        # stays Int64 (Number accepts it)

        # COPY operation is not affected by coercion (stores as-is).
        obj_copy = OrderedDict{String,Any}(
            "typename" => "DiffFusion.StepRangeLen",
            "constructor" => "collateral_call_times",
            "Δt" => 0.019230769230769232,
            "first_call_time" => 0,
            "last_call_time" => 5,
        )
        result_copy = DiffFusionServer.post_object(session_id, "margin/copy", obj_copy, true, "COPY")
        @test result_copy["success_code"] == 2001
        # The stored object is the serialised dict, not a built StepRangeLen
        @test repo["margin/copy"] isa AbstractDict

        # Nested objects are also coerced (e.g. coupons inside a leg).
        nested = OrderedDict{String,Any}(
            "typename" => "DiffFusion.DeterministicCashFlowLeg",
            "constructor" => "DeterministicCashFlowLeg",
            "alias" => "leg/integral",
            "cashflows" => [
                OrderedDict{String,Any}(
                    "typename" => "DiffFusion.FixedRateCoupon",
                    "constructor" => "FixedRateCoupon",
                    "pay_time" => 1,       # Int64 — needs coercion inside nested object
                    "fixed_rate" => 0.03,
                    "year_fraction" => 1.0,
                ),
            ],
            "notionals" => [1000000.0],
            "curve_key" => "EUR:XCCY",
            "fx_key" => "nothing",
            "payer_receiver" => 1,
        )
        result_nested = DiffFusionServer.post_object(session_id, "leg/integral", nested, true, "BUILD")
        @test result_nested["success_code"] == 2002
        leg = repo["leg/integral"]
        @test leg.cashflows[1].pay_time === 1.0  # nested coercion worked

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "_validate_build_payload() - in-dict alias key classification" begin
        V = DiffFusionServer._validate_build_payload

        # simple_model's first parameter is named m_alias (upstream naming
        # inconsistency) — the type-based check must still allow in-dict alias.
        d = OrderedDict{String,Any}("typename" => "DiffFusion.SimpleModel", "constructor" => "simple_model", "alias" => "md/x", "models" => [])
        @test V(d) === nothing

        # alias-anchored function (first parameter alias::String) — allowed.
        d = OrderedDict{String,Any}("typename" => "DiffFusion.CorrelationHolder", "constructor" => "correlation_holder", "alias" => "ch/x")
        @test V(d) === nothing

        # plain function with no string-accepting first parameter — rejected.
        d = OrderedDict{String,Any}("typename" => "Any", "constructor" => "model_implied_volatilties", "alias" => "v")
        @test occursin("URL path", V(d))
        d = OrderedDict{String,Any}("typename" => "Any", "constructor" => "swap_rate_variance", "alias" => "v")
        @test occursin("URL path", V(d))
        d = OrderedDict{String,Any}("typename" => "DiffFusion.Path", "constructor" => "path", "alias" => "p")
        @test occursin("URL path", V(d))

        # struct type constructor — left to upstream key validation.
        d = OrderedDict{String,Any}("typename" => "DiffFusion.FlatForward", "constructor" => "FlatForward", "alias" => "y")
        @test V(d) === nothing

        # entry constructors take context_key::String first — in-dict alias
        # remains allowed (status quo; the context_key convention is
        # documented in the DiffFusion.jl documentation).
        d = OrderedDict{String,Any}("typename" => "DiffFusion.NumeraireEntry", "constructor" => "numeraire_entry", "alias" => "ne/x", "context_key" => "EUR")
        @test V(d) === nothing
    end

    @testset "build_status() and list_builds()" begin
        # Unknown session
        result = DiffFusionServer.build_status("nonexistent", "x")
        @test result["error_code"] == 1001
        result = DiffFusionServer.list_builds("nonexistent")
        @test result["error_code"] == 1001

        session_id = DiffFusionServer.repository_session_id()
        repo = DiffFusionServer.repository(session_id)

        # Missing alias
        result = DiffFusionServer.build_status(session_id, "nope")
        @test result["state"] == "missing"
        @test result["alias"] == "nope"

        # Plain (non-Future) object -> not_async
        repo["plain"] = 42
        result = DiffFusionServer.build_status(session_id, "plain")
        @test result["state"] == "not_async"
        @test result["typename"] == "Int64"

        # Pending future (never fetched, never blocks)
        repo["pend"] = Future()
        result = DiffFusionServer.build_status(session_id, "pend")
        @test result["state"] == "pending"

        # Completed future
        done = Future()
        put!(done, 3.14)
        repo["done"] = done
        result = DiffFusionServer.build_status(session_id, "done")
        @test result["state"] == "completed"
        @test result["typename"] == "Float64"

        # Failed future (exception stored as the value)
        failed = Future()
        put!(failed, ErrorException("boom"))
        repo["fail"] = failed
        result = DiffFusionServer.build_status(session_id, "fail")
        @test result["state"] == "failed"
        @test result["error_code"] == 1007
        @test haskey(result, "failed_dependency")

        # list_builds sees exactly the three futures, with correct states
        result = DiffFusionServer.list_builds(session_id)
        @test !haskey(result, "error_code")
        builds = Dict(b["alias"] => b["state"] for b in result["builds"])
        @test builds == Dict("pend" => "pending", "done" => "completed", "fail" => "failed")

        # Session without any futures -> empty builds list
        empty_sid = DiffFusionServer.repository_session_id()
        result = DiffFusionServer.list_builds(empty_sid)
        @test result["builds"] == []
        DiffFusionServer.delete_repository!(empty_sid)

        DiffFusionServer.delete_repository!(session_id)
    end

end
