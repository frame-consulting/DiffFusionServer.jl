using DiffFusionServer
using Test
using HTTP
using JSON
using OrderedCollections

@testset "Component: REST API" begin

    json_dir = joinpath(@__DIR__, "..", "json")
    port = 8098
    DiffFusionServer.start_server(port=port, async=true)
    sleep(3)
    base = "http://127.0.0.1:$port"

    # Helper: create a session via REST, return session_id
    function new_session()
        r = HTTP.post("$base/session")
        return JSON.parse(String(r.body))["session_id"]
    end

    # Helper: URL-encode an alias for use in path segments
    enc(alias) = HTTP.URIs.escapeuri(alias)

    # Helper: batch post objects via REST
    function rest_post_objects(sid, aliases, objects; override=true, operation="BUILD")
        body = JSON.json(Dict(
            "aliases" => aliases,
            "objects" => objects,
            "override" => override,
            "operation" => operation,
        ))
        r = HTTP.post("$base/session/$sid/objects", body)
        return JSON.parse(String(r.body))
    end

    @testset "post_objects() - model objects from JSON via REST" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        sid = new_session()
        results = rest_post_objects(sid, aliases, objects)

        @test results isa AbstractDict
        @test length(results) == length(aliases)

        failures = Dict{String,Any}()
        for alias in aliases
            r = results[alias]
            if haskey(r, "error_code")
                failures[alias] = r
            end
        end

        if !isempty(failures)
            @info "Failed to build $(length(failures)) objects:" failures
        end
        @test isempty(failures)

        # Verify all aliases are present via REST
        r = HTTP.get("$base/session/$sid/aliases")
        aliases_result = JSON.parse(String(r.body))
        for alias in aliases
            @test haskey(aliases_result, alias)
        end

        HTTP.delete("$base/session/$sid")
    end

    @testset "post_objects() - instrument objects from JSON via REST" begin
        model_objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        model_aliases = [obj["alias"] for obj in model_objects]

        instrument_objects = JSON.parsefile(joinpath(json_dir, "instrument_objects.json"))
        instrument_aliases = [obj["alias"] for obj in instrument_objects]

        sid = new_session()

        # Build models first
        model_results = rest_post_objects(sid, model_aliases, model_objects)
        model_failures = [a for a in model_aliases if haskey(model_results[a], "error_code")]
        @test isempty(model_failures)

        # Then build instruments
        instrument_results = rest_post_objects(sid, instrument_aliases, instrument_objects)

        @test length(instrument_results) == length(instrument_aliases)

        failures = Dict{String,Any}()
        for alias in instrument_aliases
            r = instrument_results[alias]
            if haskey(r, "error_code")
                failures[alias] = r
            end
        end

        if !isempty(failures)
            @info "Failed to build $(length(failures)) instruments:" failures
        end
        @test isempty(failures)

        HTTP.delete("$base/session/$sid")
    end

    @testset "get_aliases() after building model objects via REST" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        sid = new_session()
        rest_post_objects(sid, aliases, objects)

        r = HTTP.get("$base/session/$sid/aliases")
        @test r.status == 200
        result = JSON.parse(String(r.body))

        for alias in aliases
            @test haskey(result, alias)
        end

        HTTP.delete("$base/session/$sid")
    end

    @testset "get_object() round-trip after BUILD via REST" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        sid = new_session()
        rest_post_objects(sid, aliases, objects)

        # Pick a simple object for round-trip verification
        r = HTTP.get("$base/session/$sid/object/$(enc("yc/USD:SOFR"))")
        @test r.status == 200
        result = JSON.parse(String(r.body))
        @test !haskey(result, "error_code")

        HTTP.delete("$base/session/$sid")
    end

    @testset "delete_objects() - batch cleanup via REST" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        sid = new_session()
        rest_post_objects(sid, aliases, objects)

        # Delete all built objects via REST batch delete
        del_body = JSON.json(Dict("aliases" => aliases))
        r = HTTP.post("$base/session/$sid/objects/delete", del_body)
        @test r.status == 200
        results = JSON.parse(String(r.body))

        for alias in aliases
            @test haskey(results, alias)
            @test results[alias]["success_code"] == 2004
        end

        # Verify objects are gone via REST
        r = HTTP.get("$base/session/$sid/aliases")
        remaining = JSON.parse(String(r.body))
        for alias in aliases
            @test !haskey(remaining, alias)
        end

        HTTP.delete("$base/session/$sid")
    end

    @testset "post_objects() - simulation workflow via REST" begin
        model_objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        model_aliases = [obj["alias"] for obj in model_objects]

        instrument_objects = JSON.parsefile(joinpath(json_dir, "instrument_objects.json"))
        instrument_aliases = [obj["alias"] for obj in instrument_objects]

        sim_dict = JSON.parsefile(joinpath(json_dir, "simulation_objects.json"); dicttype=OrderedDict{String,Any})
        sim_aliases = collect(keys(sim_dict))
        sim_objects = [sim_dict[a] for a in sim_aliases]

        sid = new_session()

        # Step 1: Build model objects
        model_results = rest_post_objects(sid, model_aliases, model_objects)
        model_failures = [a for a in model_aliases if haskey(model_results[a], "error_code")]
        if !isempty(model_failures)
            @info "Model build failures:" model_failures
        end
        @test isempty(model_failures)

        # Step 2: Build instrument objects
        instrument_results = rest_post_objects(sid, instrument_aliases, instrument_objects)
        instrument_failures = [a for a in instrument_aliases if haskey(instrument_results[a], "error_code")]
        if !isempty(instrument_failures)
            @info "Instrument build failures:" instrument_failures
        end
        @test isempty(instrument_failures)

        # Step 3: Build simulation workflow (sim → path → swap → cube → EE → MV)
        sim_results = rest_post_objects(sid, sim_aliases, sim_objects)

        @test length(sim_results) == length(sim_aliases)

        sim_failures = Dict{String,Any}()
        for alias in sim_aliases
            r = sim_results[alias]
            if haskey(r, "error_code")
                sim_failures[alias] = r
            end
        end

        if !isempty(sim_failures)
            @info "Simulation workflow failures:" sim_failures
        end
        @test isempty(sim_failures)

        # Verify all simulation objects are present via REST
        r = HTTP.get("$base/session/$sid/aliases")
        repo_aliases = JSON.parse(String(r.body))
        for alias in sim_aliases
            @test haskey(repo_aliases, alias)
        end

        # Verify we can retrieve the final EE result via REST
        r = HTTP.get("$base/session/$sid/object/$(enc("cube/EUR6M-USD3M-jIKbhm/EE"))")
        @test r.status == 200
        ee_result = JSON.parse(String(r.body))
        @test !haskey(ee_result, "error_code")

        HTTP.delete("$base/session/$sid")
    end

end
