using DiffFusionServer
using Test
using JSON
using OrderedCollections

@testset "Component: Operations" begin

    json_dir = joinpath(@__DIR__, "..", "json")

    @testset "post_objects() - model objects from JSON" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        session_id = DiffFusionServer.repository_session_id()
        results = DiffFusionServer.post_objects(session_id, aliases, objects, true, "BUILD")

        @test results isa OrderedDict{String,Any}
        @test length(results) == length(aliases)

        # Collect any failures for reporting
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

        # Verify all aliases are now in the repository
        repo = DiffFusionServer.repository(session_id)
        for alias in aliases
            @test haskey(repo, alias)
        end

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_objects() - instrument objects from JSON" begin
        # Instruments reference curves/fixings from model objects,
        # so we need to build models first in the same session.
        model_objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        model_aliases = [obj["alias"] for obj in model_objects]

        instrument_objects = JSON.parsefile(joinpath(json_dir, "instrument_objects.json"))
        instrument_aliases = [obj["alias"] for obj in instrument_objects]

        session_id = DiffFusionServer.repository_session_id()

        # Build models first
        model_results = DiffFusionServer.post_objects(session_id, model_aliases, model_objects, true, "BUILD")
        model_failures = [a for a in model_aliases if haskey(model_results[a], "error_code")]
        @test isempty(model_failures)

        # Then build instruments
        instrument_results = DiffFusionServer.post_objects(session_id, instrument_aliases, instrument_objects, true, "BUILD")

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

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_aliases() after building model objects" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        session_id = DiffFusionServer.repository_session_id()
        DiffFusionServer.post_objects(session_id, aliases, objects, true, "BUILD")

        result = DiffFusionServer.get_aliases(session_id)
        @test result isa OrderedDict{String,String}

        for alias in aliases
            @test haskey(result, alias)
        end

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "get_object() round-trip after BUILD" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        session_id = DiffFusionServer.repository_session_id()
        DiffFusionServer.post_objects(session_id, aliases, objects, true, "BUILD")

        # Pick a simple object for round-trip verification
        result = DiffFusionServer.get_object(session_id, "yc/USD:SOFR")

        # Should get a serialised dict back, not an error
        @test !haskey(result, "error_code")

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "delete_objects() - batch cleanup" begin
        objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        aliases = [obj["alias"] for obj in objects]

        session_id = DiffFusionServer.repository_session_id()
        DiffFusionServer.post_objects(session_id, aliases, objects, true, "BUILD")

        # Delete all built objects
        results = DiffFusionServer.delete_objects(session_id, aliases)

        for alias in aliases
            @test haskey(results, alias)
            @test results[alias]["success_code"] == 2004
        end

        # Verify repo only has the initial static objects left
        repo = DiffFusionServer.repository(session_id)
        for alias in aliases
            @test !haskey(repo, alias)
        end

        DiffFusionServer.delete_repository!(session_id)
    end

    @testset "post_objects() - simulation workflow (sim → path → cube → EE/MV)" begin
        # Load all three JSON files
        model_objects = JSON.parsefile(joinpath(json_dir, "model_objects.json"))
        model_aliases = [obj["alias"] for obj in model_objects]

        instrument_objects = JSON.parsefile(joinpath(json_dir, "instrument_objects.json"))
        instrument_aliases = [obj["alias"] for obj in instrument_objects]

        sim_dict = JSON.parsefile(joinpath(json_dir, "simulation_objects.json"); dicttype=OrderedDict{String,Any})
        sim_aliases = collect(keys(sim_dict))
        sim_objects = [sim_dict[a] for a in sim_aliases]

        session_id = DiffFusionServer.repository_session_id()

        # Step 1: Build model objects (curves, models, context)
        model_results = DiffFusionServer.post_objects(session_id, model_aliases, model_objects, true, "BUILD")
        model_failures = [a for a in model_aliases if haskey(model_results[a], "error_code")]
        if !isempty(model_failures)
            @info "Model build failures:" model_failures
        end
        @test isempty(model_failures)

        # Step 2: Build instrument objects (swap legs)
        instrument_results = DiffFusionServer.post_objects(session_id, instrument_aliases, instrument_objects, true, "BUILD")
        instrument_failures = [a for a in instrument_aliases if haskey(instrument_results[a], "error_code")]
        if !isempty(instrument_failures)
            @info "Instrument build failures:" instrument_failures
        end
        @test isempty(instrument_failures)

        # Step 3: Build simulation workflow (sim → path → cube → EE → MV)
        # Objects are posted in array order; each references previous ones via {alias}
        sim_results = DiffFusionServer.post_objects(session_id, sim_aliases, sim_objects, true, "BUILD")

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

        # Verify all simulation objects are in the repository
        repo = DiffFusionServer.repository(session_id)
        for alias in sim_aliases
            @test haskey(repo, alias)
        end

        # Verify we can retrieve the final EE result
        ee_result = DiffFusionServer.get_object(session_id, "cube/EUR6M-USD3M-jIKbhm/EE")
        @test !haskey(ee_result, "error_code")

        DiffFusionServer.delete_repository!(session_id)
    end

end
