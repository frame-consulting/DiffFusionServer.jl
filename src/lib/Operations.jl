

"""
    get_aliases(session_id::String)

Get the aliases and their corresponding object types from the repository with the given session ID.
If the repository does not exist, an error response is returned.
"""
function get_aliases(session_id::String)
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    aliases_dictionary = OrderedDict{String, String}(
        alias => string(typeof(obj)) for (alias, obj) in repo
    )
    return aliases_dictionary
end



"""
    _unwrap_exception(e::Exception) -> Exception

Dig through RemoteException/CapturedException wrappers to reach the original
exception thrown on the worker. Returns `e` itself when no wrapper is found
or a wrapped field is inaccessible.
"""
function _unwrap_exception(e::Exception)
    if isa(e, RemoteException)
        try
            return _unwrap_exception(e.captured.ex)
        catch
            return e
        end
    elseif isa(e, CapturedException)
        try
            return _unwrap_exception(e.ex)
        catch
            return e
        end
    end
    return e
end


"""
    _is_exception_wrapper(e::Exception) -> Bool

True when `e` is still a transport/wrapper exception after unwrapping attempts
(i.e. the original worker exception could not be recovered).
"""
function _is_exception_wrapper(e::Exception)
    return isa(e, RemoteException) || isa(e, CapturedException) ||
           isa(e, TaskFailedException) || isa(e, CompositeException)
end


"""
    _resolve_future(f::Future) -> NamedTuple

Fetch a ready Future, handling both failure shapes:
- `fetch` throws the exception (typical with remote worker processes)
- `fetch` returns a RemoteException as the VALUE (observed with this
  server's worker pool configuration)

Returns `(ok=true, value=result, error=nothing)` on success, or
`(ok=false, value=nothing, error=exception)` on failure, where `error` is
unwrapped to the original worker exception when possible.
"""
function _resolve_future(f::Future)
    local value
    try
        value = fetch(f)
    catch e
        return (ok=false, value=nothing, error=_unwrap_exception(e))
    end
    if isa(value, Exception)
        # Failure arrived as the fetched value rather than a thrown exception
        return (ok=false, value=nothing, error=_unwrap_exception(value))
    end
    return (ok=true, value=value, error=nothing)
end


"""
    DependencyBuildError(alias, object_alias, root)

Thrown when a build references a repository alias whose stored Future failed.
Carries the dependency alias, the dependent object's alias, and the unwrapped
root cause, so the failure message names both aliases and shows the real
error instead of leaking a raw RemoteException into the dependent constructor.
"""
struct DependencyBuildError <: Exception
    alias::String          # dependency alias whose build failed
    object_alias::String   # the object being built that referenced it
    root::Exception        # unwrapped root cause
end

function Base.showerror(io::IO, e::DependencyBuildError)
    print(io, "Failed to resolve reference '{", e.alias, "}' in object with alias '",
          e.object_alias, "': dependency build failed. Root cause: ",
          sprint(showerror, e.root))
end


"""
    BuildRepository(repo, object_alias)

AbstractDict wrapper passed to DiffFusion.deserialise in place of the raw
repository. The upstream reference resolver (`{alias}` strings) looks up
entries via haskey/getindex; getindex here resolves stored Futures and throws
DependencyBuildError when a dependency's build failed, instead of leaking the
raw RemoteException into the dependent constructor. Pending futures are
fetched (blocking), matching the upstream resolver behaviour; the wrapper
never changes success-path semantics.
"""
struct BuildRepository <: AbstractDict{String, Any}
    repo::AbstractDict{String, Any}
    object_alias::String
end

Base.haskey(d::BuildRepository, k) = haskey(d.repo, k)
Base.keys(d::BuildRepository) = keys(d.repo)
Base.length(d::BuildRepository) = length(d.repo)
Base.iterate(d::BuildRepository, s...) = iterate(d.repo, s...)
Base.keytype(::Type{BuildRepository}) = String
Base.valtype(::Type{BuildRepository}) = Any

function Base.getindex(d::BuildRepository, k)
    obj = d.repo[k]  # KeyError propagates if absent (upstream checks haskey first)
    if isa(obj, Future)
        resolved = _resolve_future(obj)
        if !resolved.ok
            throw(DependencyBuildError(k, d.object_alias, resolved.error))
        end
        return resolved.value
    end
    return obj
end


"""
    _async_build_error_response(alias::String, err::Exception) -> OrderedDict

Build the error response for a failed asynchronous build surfaced on GET or
via build_status. Uses error code 1007 (same as a synchronous BUILD failure)
with the original exception's showerror text (which dumps argument types),
plus the Int64 hint when applicable. The payload additively carries
"state" => "failed" and "failed_dependency" (the dependency alias when the
failure was caused by a referenced build, nothing for a self-failure), so a
single GET response doubles as a status probe. When the error is still a
wrapper exception after unwrapping (the original could not be recovered),
appends the retry-with-BUILD hint.
"""
function _async_build_error_response(alias::String, err::Exception)
    if isa(err, DependencyBuildError)
        response = error_response(:AsyncBuildError, alias, sprint(showerror, err))
        response["state"] = "failed"
        response["failed_dependency"] = err.alias
        _append_int64_hint!(response, err.root)
        return response
    end
    response = error_response(:AsyncBuildError, alias, sprint(showerror, err))
    response["state"] = "failed"
    response["failed_dependency"] = nothing
    _append_int64_hint!(response, err)
    if _is_exception_wrapper(err)
        _append_async_retry_hint!(response)
    end
    return response
end


"""
    _read_object(repo, alias::String, session_id::String)

Read and serialise one repository object. Futures are resolved explicitly so
a failed asynchronous build reports the underlying build error (code 1007)
instead of an opaque serialisation failure (code 1010). This is equivalent to
the previous `DiffFusion.serialise(future)` behaviour for successful builds,
since `serialise(o::Future) = serialise(fetch(o))` upstream.

Returns the serialised object on success, or an error response dictionary
(contains "error_code") on failure.
"""
function _read_object(repo, alias::String, session_id::String)
    if !haskey(repo, alias)
        return error_response(:AliasNotFound, alias, session_id)
    end
    obj = repo[alias]
    if isa(obj, Future)
        if !isready(obj)
            return error_response(:FutureNotReady, alias)
        end
        resolved = _resolve_future(obj)
        if !resolved.ok
            return _async_build_error_response(alias, resolved.error)
        end
        obj = resolved.value
    end
    try
        return DiffFusion.serialise(obj)
    catch e
        return error_response(:SerialiseObjectError, alias, typeof(obj), e)
    end
end


"""
    _future_outcome(f::Future) -> NamedTuple

Determine the outcome of a READY Future without blocking. Already-fetched
material (the cached value field) is inspected directly without fetching;
otherwise the future is fetched, which is non-blocking because isready(f)
is true. Pending futures must never be passed here (fetch would block).
"""
function _future_outcome(f::Future)
    cached = try
        getfield(f, :v)
    catch
        nothing
    end
    if isa(cached, Some)
        x = something(cached)
        if isa(x, Exception)
            return (ok=false, value=nothing, error=_unwrap_exception(x))
        end
        return (ok=true, value=x, error=nothing)
    end
    return _resolve_future(f)
end


"""
    _estimate_size_bytes(obj) -> Union{Int, Nothing}

Estimate the size of a built object for transport-limit decisions. Uses an
exposed `dims` property when present, then an `X` array field (e.g.
ScenarioCube.X), then the object itself when it is an AbstractArray;
assumes Float64 elements (8 bytes). Returns nothing rather than guessing.
"""
function _estimate_size_bytes(obj)
    try
        if hasproperty(obj, :dims)
            return Int(prod(getproperty(obj, :dims))) * 8
        elseif hasproperty(obj, :X) && getproperty(obj, :X) isa AbstractArray
            return Int(prod(size(getproperty(obj, :X)))) * 8
        elseif obj isa AbstractArray
            return Int(prod(size(obj))) * 8
        end
    catch
    end
    return nothing
end


"""
    build_status(session_id::String, alias::String)

Probe the build status of an alias without blocking or serialising the object.
Returns a payload with "state" one of "missing", "pending", "completed",
"failed", "not_async" ("running" cannot be distinguished from "pending" via
isready alone and is reported as "pending"). Failed states carry the unwrapped
error payload (error_code 1007, message, failed_dependency); completed states
carry "typename" and, when estimable, "estimated_size_bytes".
"""
function build_status(session_id::String, alias::String)
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    if !haskey(repo, alias)
        return OrderedDict{String,Any}("state" => "missing", "alias" => alias)
    end
    obj = repo[alias]
    if !isa(obj, Future)
        return OrderedDict{String,Any}(
            "state" => "not_async", "alias" => alias, "typename" => string(typeof(obj)))
    end
    if !isready(obj)
        return OrderedDict{String,Any}("state" => "pending", "alias" => alias)
    end
    outcome = _future_outcome(obj)
    if !outcome.ok
        response = _async_build_error_response(alias, outcome.error)
        response["alias"] = alias
        return response
    end
    value = outcome.value
    result = OrderedDict{String,Any}(
        "state" => "completed", "alias" => alias, "typename" => string(typeof(value)))
    estimated = _estimate_size_bytes(value)
    if estimated !== nothing
        result["estimated_size_bytes"] = estimated
    end
    return result
end


"""
    list_builds(session_id::String)

List every asynchronous build (stored Future) in the session with its state
("pending", "completed", or "failed"). Never blocks: pending futures are not
fetched; ready futures are fetched only to distinguish completed from failed.
"""
function list_builds(session_id::String)
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    builds = []
    for (alias, obj) in repo
        if isa(obj, Future)
            state = "pending"
            if isready(obj)
                outcome = _future_outcome(obj)
                state = outcome.ok ? "completed" : "failed"
            end
            push!(builds, OrderedDict{String,Any}("alias" => alias, "state" => state))
        end
    end
    return OrderedDict{String,Any}("builds" => builds)
end


"""
    get_object(
        session_id::String,
        alias::String,
        )

Get the object with the given alias from the repository with the given session ID.
If the repository or alias does not exist, an error response is returned. If the
object is a Future and is not ready, an error response is returned. If an
asynchronous build failed, the underlying build error is returned (code 1007).
If the object cannot be serialised, an error response is returned.
"""
function get_object(
    session_id::String,
    alias::String,
    )
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    return _read_object(repo, alias, session_id)
end


"""
    get_objects(
        session_id::String,
        aliases::Vector{String},
        )

Get the objects with the given aliases from the repository with the given session ID.
If the repository does not exist, an error response is returned. If any alias does not exist
or any object cannot be read, an error response is returned.
"""
function get_objects(
    session_id::String,
    aliases::Vector{String},
    )
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    result_dict = OrderedDict{String, Any}()
    for alias in aliases
        result = _read_object(repo, alias, session_id)
        if isa(result, AbstractDict) && haskey(result, "error_code")
            return result
        end
        result_dict[alias] = result
    end
    return result_dict
end


"""
    _leading_string_accepted(func::Function) -> Bool

True when at least one method of `func` declares a first positional
parameter whose type accepts a String value (`String <: T`) — the positional
reality of the alias-anchored constructor convention (the repository alias
travels inside the payload dict as the first positional argument). The check
is type-based, not name-based, because upstream argument names are not
uniform (e.g. simple_model's first parameter is named `m_alias`). Methods
whose signature cannot be introspected keep the check lenient (returns
true), so a payload that upstream would accept is never rejected here.
"""
function _leading_string_accepted(func::Function)
    all_read = true
    for m in methods(func)
        accepted = try
            params = Base.unwrap_unionall(m.sig).parameters
            length(params) >= 2 && (String <: params[2])
        catch
            all_read = false
            continue
        end
        accepted && return true
    end
    return !all_read
end


"""
    _validate_alias_key(constructor_name::String) -> Union{String, Nothing}

Reject an in-dict 'alias' key when no method of the constructor accepts a
leading alias string. Background: upstream key validation skips function
constructors entirely, so an in-dict 'alias' on such a function is passed
as a positional argument and surfaces as a confusing MethodError (or binds
to an unintended parameter). For these functions the repository alias
travels in the URL path (REST: /session/{sid}/object/{alias}), not in the
payload dict. Struct type constructors and non-callable constants are left
to upstream. Returns an error message string, or nothing when the payload
may proceed.
"""
function _validate_alias_key(constructor_name::String)
    func = try
        Core.eval(DiffFusion, Meta.parse(constructor_name))
    catch
        return nothing  # unresolvable name; upstream reports its own error
    end
    isa(func, Function) || return nothing  # types/constants: upstream handles
    _leading_string_accepted(func) && return nothing
    return "the 'alias' key is only valid in the payload for constructors whose first positional parameter takes the repository alias string; '$constructor_name' has no such method — pass the repository alias in the URL path and remove 'alias' from the payload dict."
end


"""
    _validate_build_payload(d::AbstractDict) -> Union{String, Nothing}

Validate the top-level shape of a dict payload intended for BUILD/BUILD_ASYNC.
Returns an error message string, or nothing when the payload may proceed to
DiffFusion.deserialise.

Background: the upstream deserialiser dispatches dicts on `haskey(o, "typename")`
alone — any dict without a 'typename' key silently falls back to plain-dict
deserialisation and is stored as a Dict, returning success. That masked payload
errors (a missing typename meant the constructor was never called). Validation
here is top-level only; nested dicts (kwargs, termstructure_dict, ...) keep
using the upstream plain-dict path legitimately. Bare arrays, strings and
scalars are not dicts and keep their current behaviour.

Checks:
- 'typename' and 'constructor' must either both be present or both be absent;
- with both keys present, the constructor name must be eligible;
- with both keys present, an in-dict 'alias' key is rejected when no method
  of the constructor accepts a leading alias string (the repository alias
  comes from the URL path, not the payload);
- a plain data dict (neither key) is rejected — raw data must be posted with
  operation=COPY.
"""
function _validate_build_payload(d::AbstractDict)
    has_typename = haskey(d, "typename")
    has_constructor = haskey(d, "constructor")
    if has_typename && has_constructor
        fc = d["constructor"]
        if !isa(fc, AbstractString)
            return "the 'constructor' key must be a string, got $(typeof(fc))."
        end
        if !(fc in DiffFusion._eligible_func_names)
            return "constructor '$fc' is not an eligible DiffFusion constructor name (must be a name in DiffFusion._eligible_func_names)."
        end
        if haskey(d, "alias")
            alias_error = _validate_alias_key(fc)
            if alias_error !== nothing
                return alias_error
            end
        end
        return nothing
    end
    if has_typename || has_constructor
        present = has_typename ? "typename" : "constructor"
        missing = has_typename ? "constructor" : "typename"
        return "object payload has '$present' but no '$missing' — both keys are required to build an object (use operation=COPY to store a plain data dict)."
    end
    return "plain data dict without 'typename' and 'constructor' keys cannot be built — use operation=COPY to store raw data, or add both keys to build an object."
end


"""
    post_object(
        session_id::String,
        alias::String,
        serialised_obj::Any,
        override::Bool = true,
        operation::String = _BUILD_OP;
        validate_keys::Bool = true,
        )

Post an object to the repository with the given session ID and alias. The object is provided in a serialised form.
The serialised object may be passed as a dict/vector or as a JSON-encoded string (parsed automatically).
If the repository does not exist, an error response is returned. If the alias already exists and override is false, an error response is returned. If the operation is not implemented, an error response is returned.
The operation can be one of the following:
- "COPY": Copy the object to the repository.
- "BUILD": Build the object in the repository.
- "BUILD_ASYNC": Build the object asynchronously in the repository.

Key validation, arity checking, and numeric coercion are handled upstream by
DiffFusion.deserialise (upstream DiffFusion.jl). The `validate_keys`
keyword is passed through; it defaults to `true` matching the upstream default.
Set `validate_keys=false` to opt out for legacy serialised formats that use
key names differing from Julia struct field names. Upstream validation errors
(ArgumentError) are wrapped as BuildObjectError (1007) with the upstream
message preserved.
"""
function post_object(
    session_id::String,
    alias::String,
    serialised_obj::Any,
    override::Bool = true,
    operation::String = _BUILD_OP;
    validate_keys::Bool = true,
    )
    if !(operation in _OPERATIONS)
        return error_response(:OperationNotImplemented, operation)
    end
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    if !override && haskey(repo, alias)
        return error_response(:AliasAlreadyExists, alias, session_id)
    end
    #
    # Some clients send the serialised object as a JSON-encoded string
    # instead of a nested dict. Left unparsed, such a
    # string would reach DiffFusion.deserialise(::String, repo), which
    # mistakes the leading '{' / trailing '}' of a JSON object for an
    # '{alias}' repository reference and fails with an assertion error.
    # Parse object/array-shaped strings first; strings that are not valid
    # JSON (e.g. '{alias}' references or plain values) are kept as-is.
    if isa(serialised_obj, AbstractString)
        s = strip(serialised_obj)
        if length(s) >= 2 && ((first(s) == '{' && last(s) == '}') || (first(s) == '[' && last(s) == ']'))
            try
                serialised_obj = JSON.parse(serialised_obj, dicttype=OrderedDict{String,Any})
            catch
                # Not valid JSON — keep the raw string (reference or plain value).
            end
        end
    end
    #
    local _serialised_object
    try
        # We first serialise the object (again) to ensure types match
        # expected DiffFusion types.
        _serialised_object = DiffFusion.serialise(serialised_obj)
    catch e
        return error_response(:BuildObjectError, serialised_obj, _error_text(e))
    end
    #
    # Top-level payload shape validation for build operations (COPY exempt).
    if operation != _COPY_OP && isa(_serialised_object, AbstractDict)
        payload_error = _validate_build_payload(_serialised_object)
        if payload_error !== nothing
            return error_response(:BuildObjectError, _serialised_object, payload_error)
        end
    end
    #
    if operation == _COPY_OP
        # For COPY operation, we just store the serialised object as is.
        repo[alias] = _serialised_object
        return success_response(:ObjectCopied, alias, string(typeof(_serialised_object)), session_id)
    end
    #
    if operation == _BUILD_OP
        try
            obj = DiffFusion.deserialise(_serialised_object, BuildRepository(repo, alias); validate_keys=validate_keys)
            repo[alias] = obj
            return success_response(:ObjectBuilt, alias, string(typeof(obj)), session_id)
        catch e
            if isa(e, DependencyBuildError)
                # A referenced dependency's build failed: report the root cause
                # with both aliases named (error code 1007 preserved).
                response = error_response(:DependencyBuildError, e)
                _append_int64_hint!(response, e.root)
                return response
            end
            response = error_response(:BuildObjectError, _serialised_object, _error_text(e))
            if isa(e, AssertionError)
                # Upstream @assert messages name only the failed condition;
                # append the repository alias so the client can locate the
                # offending object (the async error path already names the
                # alias in its preamble).
                response["message"] = string(Base.get(response, "message", "")) *
                    " [assertion failed while building alias '$alias']"
            end
            # Append a Float64-literal hint when the MethodError's dumped
            # argument types mention Int64 (JSON integer/float ambiguity).
            _append_int64_hint!(response, e)
            return response
        end
    #
    elseif operation == _BUILD_ASYNC_OP
        try
            obj_future = remotecall(
                () -> DiffFusion.deserialise(_serialised_object, BuildRepository(repo, alias); validate_keys=validate_keys),
                _WORKER_POOL,
            )
            repo[alias] = obj_future
            return success_response(:ObjectBuiltAsync, alias, string(typeof(obj_future)), session_id)
        catch e
            return error_response(:BuildObjectAsyncError, _serialised_object, e)
        end
    #
    else
        return error_response(:OperationNotImplemented, operation)
    end
    return error_response(:ShouldNotHappen, session_id, alias, serialised_obj, override, operation)
end


"""
    post_objects(
        session_id::String,
        aliases::Vector{String},
        serialised_objs::AbstractVector,
        override::Bool = true,
        operation::String = _BUILD_OP,
        )

Post multiple objects to the repository. The aliases and serialised objects must have the same length. If they do not, an error response is returned.
Each object is posted using the `post_object` function. If any alias already exists and override is false, an error response is returned for that alias. If the operation is not implemented, an error response is returned for that alias.
The operation can be one of the following:
- `_BUILD_OP`: Build the object synchronously.
- `_BUILD_ASYNC_OP`: Build the object asynchronously.
- `_COPY_OP`: Copy the object as is.
"""
function post_objects(
    session_id::String,
    aliases::Vector{String},
    serialised_objs::AbstractVector,
    override::Bool = true,
    operation::String = _BUILD_OP;
    validate_keys::Bool = true,
    )
    if length(aliases) != length(serialised_objs)
        return error_response(:AliasesAndObjectsLengthMismatch, aliases, serialised_objs)
    end
    results = OrderedDict{String, Any}()
    try
        for (alias, serialised_obj) in zip(aliases, serialised_objs)
            result = post_object(session_id, alias, serialised_obj, override, operation; validate_keys=validate_keys)
            results[alias] = result
            # Do not stop on error since earlier aliases may have been successfully posted.
            # Instead, we return the results for all aliases.
        end
    catch e
        return error_response(:ShouldNotHappen, session_id, aliases, serialised_objs, override, operation, e)
    end
    #
    return results
end


"""
    delete_object(
        session_id::String,
        alias::String,
        )

Delete the object with the given alias from the repository with the given session ID.
If the repository does not exist, an error response is returned. If the alias does not exist,
an error response is returned. If the object is successfully deleted, a success response is returned.
"""
function delete_object(
    session_id::String,
    alias::String,
    )
    if !haskey(_REPOSITORIES, session_id)
        return error_response(:UnknownSessionId, session_id)
    end
    repo = _REPOSITORIES[session_id]
    if !haskey(repo, alias)
        return error_response(:AliasNotFound, alias, session_id)
    end
    object_type = string(typeof(repo[alias]))
    delete!(repo, alias)
    return success_response(:ObjectDeleted, alias, object_type, session_id)
end


"""
    delete_objects(
        session_id::String,
        aliases::Vector{String},
        )

Delete multiple objects from the repository with the given session ID.
"""
function delete_objects(
    session_id::String,
    aliases::Vector{String},
    )
    results = OrderedDict{String, Any}()
    for alias in aliases
        result = delete_object(session_id, alias)
        results[alias] = result
        # Do not stop on error since earlier aliases may have been successfully deleted.
        # Instead, we return the results for all aliases.
    end
    return results
end