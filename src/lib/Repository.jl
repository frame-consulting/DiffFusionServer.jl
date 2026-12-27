
"""
    _REPOSITORIES

The global dictionary of object repositories.
"""
const _REPOSITORIES = OrderedDict{String, OrderedDict{String,Any}}()


"""
    repository_session_id()

Generate a new unique session ID for a repository.
"""
function repository_session_id()
    session_id = string(uuid4())
    _REPOSITORIES[session_id] = initial_repository()
    return session_id
end


"""
    repository(session_id::String)

Get the object repository with the given session ID. If the repository does not exist, an error is thrown.
"""
function repository(session_id::String)
    if haskey(_REPOSITORIES, session_id)
        return _REPOSITORIES[session_id]
    else
        error("Repository with session ID '$session_id' does not exist.")
    end
end


"""
    delete_repository!(session_id::String)

Remove the repository with the given session ID. Returns `true` if deleted, `false` if the session ID did not exist.
"""
function delete_repository!(session_id::String)
    if haskey(_REPOSITORIES, session_id)
        delete!(_REPOSITORIES, session_id)
        return true
    else
        return false
    end
end


"""
    initial_repository()

Create an object repository and initialise with some static objects.
"""
function initial_repository()
    repo = OrderedDict{String,Any}(
        "true" => true,
        "false" => false,
        "SobolBrownianIncrements" => DiffFusion.sobol_brownian_increments,
        "PseudoBrownianIncrements" => DiffFusion.pseudo_brownian_increments,
    )
    # Pre-populate all values of the DiffFusion enum types so clients can
    # reference them directly (e.g. "{SwaptionCashSettlement}" or
    # "{LinearPathInterpolation}") instead of posting them first. Registering
    # via instances() picks up new enum values added upstream automatically;
    # only a new enum TYPE requires adding it to this list. GET of these
    # aliases returns the upstream enumeration representation
    # ({typename, constructor, enumeration}) via serialise(o::Enum).
    for T in (DiffFusion.PathInterpolation, DiffFusion.SwaptionSettlement,
              DiffFusion.BenchmarkTimesScaling)
        for v in instances(T)
            repo[string(v)] = v
        end
    end
    return repo
end
