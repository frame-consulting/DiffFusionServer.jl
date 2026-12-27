using DiffFusionServer
using Test
using HTTP
using JSON
using OrderedCollections

@testset "Routes.jl" begin

    @testset "_http_status()" begin
        # Success results (no error_code key) -> 200
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("success_code" => 2001)) == 200
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("data" => 42)) == 200
        @test DiffFusionServer._http_status("plain string") == 200
        @test DiffFusionServer._http_status(42) == 200

        # Not-found errors -> 404
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1001)) == 404  # UnknownSessionId
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1003)) == 404  # AliasNotFound

        # Bad-request errors -> 400
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1002)) == 400  # MissingKey
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1004)) == 400  # OperationNotImplemented
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1011)) == 400  # AliasAlreadyExists
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1013)) == 400  # LengthMismatch

        # Internal errors -> 500
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1007)) == 500  # BuildObjectError
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 1010)) == 500  # SerialiseObjectError
        @test DiffFusionServer._http_status(OrderedDict{String,Any}("error_code" => 9999)) == 500  # Unknown symbol
    end

    @testset "_json_response()" begin
        # Success response
        resp = DiffFusionServer._json_response(OrderedDict{String,Any}("success_code" => 2001, "message" => "OK"))
        @test resp isa HTTP.Response
        @test resp.status == 200
        body = JSON.parse(String(resp.body))
        @test body["success_code"] == 2001

        # Error response -> 404
        resp = DiffFusionServer._json_response(OrderedDict{String,Any}("error_code" => 1001, "message" => "Not found"))
        @test resp.status == 404

        # Error response -> 400
        resp = DiffFusionServer._json_response(OrderedDict{String,Any}("error_code" => 1004, "message" => "Bad op"))
        @test resp.status == 400

        # Error response -> 500
        resp = DiffFusionServer._json_response(OrderedDict{String,Any}("error_code" => 1007, "message" => "Build failed"))
        @test resp.status == 500
    end

    @testset "_query_params()" begin
        req = HTTP.Request("GET", "/session/abc/aliases?foo=bar&operation=COPY")
        params = DiffFusionServer._query_params(req)
        @test params["foo"] == "bar"
        @test params["operation"] == "COPY"

        # No query string
        req = HTTP.Request("GET", "/session/abc/aliases")
        params = DiffFusionServer._query_params(req)
        @test isempty(params)
    end

    @testset "REST endpoints (HTTP integration)" begin
        port = 8099
        DiffFusionServer.start_server(port=port, async=true)
        sleep(3)
        base = "http://127.0.0.1:$port"

        @testset "session lifecycle" begin
            # Create session
            r = HTTP.post("$base/session")
            @test r.status == 200
            sid = JSON.parse(String(r.body))["session_id"]
            @test sid isa String
            @test length(sid) > 0

            # Delete session
            r = HTTP.delete("$base/session/$sid")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["deleted"] == true

            # Verify session is gone -> 404
            r = HTTP.get("$base/session/$sid/aliases"; status_exception=false)
            @test r.status == 404
        end

        @testset "aliases endpoint" begin
            r = HTTP.post("$base/session")
            sid = JSON.parse(String(r.body))["session_id"]

            r = HTTP.get("$base/session/$sid/aliases")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test haskey(body, "true")
            @test haskey(body, "false")
            @test body["true"] == "Bool"

            HTTP.delete("$base/session/$sid")
        end

        @testset "object CRUD via HTTP" begin
            r = HTTP.post("$base/session")
            sid = JSON.parse(String(r.body))["session_id"]

            # GET pre-existing object
            r = HTTP.get("$base/session/$sid/object/true")
            @test r.status == 200

            # PUT new object (COPY)
            r = HTTP.put("$base/session/$sid/object/test_obj?operation=COPY", "{\"value\": 123}")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["success_code"] == 2001

            # GET the posted object
            r = HTTP.get("$base/session/$sid/object/test_obj")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["value"] == 123

            # DELETE the object
            r = HTTP.delete("$base/session/$sid/object/test_obj")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["success_code"] == 2004

            # GET deleted object -> 404
            r = HTTP.get("$base/session/$sid/object/test_obj"; status_exception=false)
            @test r.status == 404

            HTTP.delete("$base/session/$sid")
        end

        @testset "unknown session returns 404" begin
            r = HTTP.get("$base/session/nonexistent/aliases"; status_exception=false)
            @test r.status == 404
            body = JSON.parse(String(r.body))
            @test body["error_code"] == 1001
        end

        @testset "unknown alias returns 404" begin
            r = HTTP.post("$base/session")
            sid = JSON.parse(String(r.body))["session_id"]

            r = HTTP.get("$base/session/$sid/object/nonexistent"; status_exception=false)
            @test r.status == 404
            body = JSON.parse(String(r.body))
            @test body["error_code"] == 1003

            HTTP.delete("$base/session/$sid")
        end

        @testset "batch operations" begin
            r = HTTP.post("$base/session")
            sid = JSON.parse(String(r.body))["session_id"]

            # Batch POST (COPY)
            batch_body = JSON.json(Dict(
                "aliases" => ["batch_a", "batch_b"],
                "objects" => [Dict("x" => 1), Dict("x" => 2)],
                "operation" => "COPY",
            ))
            r = HTTP.post("$base/session/$sid/objects", batch_body)
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test haskey(body, "batch_a")
            @test haskey(body, "batch_b")

            # Batch GET
            get_body = JSON.json(Dict("aliases" => ["batch_a", "batch_b"]))
            r = HTTP.post("$base/session/$sid/objects/get", get_body)
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["batch_a"]["x"] == 1
            @test body["batch_b"]["x"] == 2

            # Batch DELETE
            del_body = JSON.json(Dict("aliases" => ["batch_a", "batch_b"]))
            r = HTTP.post("$base/session/$sid/objects/delete", del_body)
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["batch_a"]["success_code"] == 2004
            @test body["batch_b"]["success_code"] == 2004

            HTTP.delete("$base/session/$sid")
        end

        @testset "invalid operation returns 400" begin
            r = HTTP.post("$base/session")
            sid = JSON.parse(String(r.body))["session_id"]

            r = HTTP.put("$base/session/$sid/object/x?operation=INVALID", "{}"; status_exception=false)
            @test r.status == 400
            body = JSON.parse(String(r.body))
            @test body["error_code"] == 1004

            HTTP.delete("$base/session/$sid")
        end

        @testset "build status endpoints" begin
            # Unknown session -> 404 on both routes
            r = HTTP.get("$base/session/nonexistent/builds"; status_exception=false)
            @test r.status == 404
            r = HTTP.get("$base/session/nonexistent/object/x/status"; status_exception=false)
            @test r.status == 404

            r = HTTP.post("$base/session")
            sid = JSON.parse(String(r.body))["session_id"]

            # Missing alias -> 200 with state "missing" (probe, not a fetch)
            r = HTTP.get("$base/session/$sid/object/nope/status")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["state"] == "missing"

            # Plain (COPY) object -> not_async
            r = HTTP.put("$base/session/$sid/object/plain?operation=COPY", "{\"value\": 1}")
            @test r.status == 200
            r = HTTP.get("$base/session/$sid/object/plain/status")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["state"] == "not_async"

            # No asynchronous builds yet -> empty list
            r = HTTP.get("$base/session/$sid/builds")
            @test r.status == 200
            body = JSON.parse(String(r.body))
            @test body["builds"] == []

            # Async build -> poll status until it leaves the pending state
            payload = "{\"typename\":\"DiffFusion.FlatForward\",\"constructor\":\"FlatForward\",\"alias\":\"yc/USD:SOFR\",\"rate\":0.0358}"
            r = HTTP.put("$base/session/$sid/object/yc%2FUSD%3ASOFR?operation=BUILD_ASYNC", payload; status_exception=false)
            if r.status == 200
                state = "pending"
                for _ in 1:50
                    r = HTTP.get("$base/session/$sid/object/yc%2FUSD%3ASOFR/status"; status_exception=false)
                    body = JSON.parse(String(r.body))
                    state = body["state"]
                    state == "pending" || break
                    sleep(0.2)
                end
                @test state in ("completed", "failed")

                # The build appears in the session's builds list
                r = HTTP.get("$base/session/$sid/builds")
                @test r.status == 200
                body = JSON.parse(String(r.body))
                @test length(body["builds"]) == 1
                @test body["builds"][1]["alias"] == "yc/USD:SOFR"
                @test body["builds"][1]["state"] == state
            end

            HTTP.delete("$base/session/$sid")
        end
    end

end
