
const _ERRORS = Dict{Symbol, Tuple{Int, Function}}(
    :UnknownSessionId => (1001, (session_id) -> "Unknown session ID: $session_id"),
    :MissingKey => (1002, (request_key, request) -> "Missing key in request: $request_key. Request: $request"),
    :AliasNotFound => (1003, (alias, session_id) -> "Alias not found: $alias in session: $session_id"),
    :OperationNotImplemented => (1004, (operation) -> "Operation not implemented: $operation"),
    :JSONParseError => (1005, (json_string, error) -> "Failed to parse JSON string: $json_string. Error: $error"),
    :OrderedDictParseError => (1006, (json_object, error) -> "Failed to parse OrderedDict from JSON object: $json_object. Error: $error"),
    :BuildObjectError => (1007, (dict_object, error) -> "Failed to build object of type: $dict_object. Error: $error"),
    :BuildObjectAsyncError => (1008, (dict_object, error) -> "Failed to build object asynchronously of type: $dict_object. Error: $error"),
    :AsyncBuildError => (1007, (alias, error_text) -> "Asynchronous build of object with alias: $alias failed. Error: $error_text"),
    :DependencyBuildError => (1007, (e) -> sprint(showerror, e)),
    :FutureNotReady => (1009, (alias) -> "Future object is not ready: $alias"),
    :SerialiseObjectError => (1010, (alias, obj_type, error) -> "Failed to serialise object with alias: $alias of type: $obj_type. Error: $error"),
    :AliasAlreadyExists => (1011, (alias, session_id) -> "Alias already exists: $alias in session: $session_id"),
    :ShouldNotHappen => (1012, (args...) -> "Internal error: This should not happen. Args: $args"),
    :AliasesAndObjectsLengthMismatch => (1013, (aliases, serialised_objs) -> "Length mismatch: $(length(aliases)) aliases but $(length(serialised_objs)) objects."),
)


function error_message(error_symbol::Symbol, args...)
    if haskey(_ERRORS, error_symbol)
        error_code, message_func = _ERRORS[error_symbol]
        return (error_code, message_func(args...))
    else
        return (9999, "Unknown error symbol: $error_symbol, args: $args")
    end
end


function error_response(error_symbol::Symbol, args...)
    error_code, message = error_message(error_symbol, args...)
    return OrderedDict("error_code" => error_code, "message" => message)
end


"""
    _INT64_Float64_HINT

Guidance about JSON integer/float ambiguity. Appended to BUILD error
messages when a MethodError's dumped argument types mention Int64.
JSON cannot distinguish integral floats from integers (standard serializers
collapse 1.0 to 1), so Float64-typed arguments can arrive as Int64.
"""
const _INT64_Float64_HINT = "Hint: some DiffFusion functions require Float64 arguments. Retry with float literals in the JSON payload (1.0, not 1). Note that standard JSON serializers collapse 1.0 to 1; assemble the payload as raw text if your serializer does."


"""
    _append_int64_hint!(response::AbstractDict, e::Exception) -> AbstractDict

When a BUILD fails with a MethodError whose dumped argument types mention
"Int64" (e.g. Vector{Int64} where Vector{Float64} is required), append the
Float64-literal hint to the error message. The existing message text is
preserved; the hint is appended, never replaced. Messages whose MethodError
text does not mention Int64 are left unchanged.

The match runs on sprint(showerror, e), which dumps argument TYPES
(::Int64). The string(e) interpolation embedded in the message dumps only
argument VALUES and never contains type names, so matching on the message
text alone would never fire. For non-MethodError exceptions the message
text is matched instead (covers MethodErrors wrapped in other errors).
"""
function _append_int64_hint!(response::AbstractDict, e::Exception)
    text = isa(e, MethodError) ? sprint(showerror, e) : string(Base.get(response, "message", ""))
    if occursin("MethodError", text) && occursin("Int64", text)
        msg = string(Base.get(response, "message", ""))
        if !occursin(_INT64_Float64_HINT, msg)
            response["message"] = msg * "\n" * _INT64_Float64_HINT
        end
    end
    return response
end


"""
    _error_text(e::Exception)

Error text embedded in build-failure messages. MethodError uses
sprint(showerror, e) because its showerror output includes the argument
types and the 'Closest candidates' list with the expected signature
(e.g. `!Matched::Matrix{T}` marking the mismatched argument); string(e)
dumps only argument values and omits that information. All other
exceptions are passed through unchanged so their existing message format
(string interpolation) is preserved.
"""
_error_text(e::Exception) = isa(e, MethodError) ? sprint(showerror, e) : e


"""
    _ASYNC_RETRY_HINT

Fallback guidance appended when a failed asynchronous build (BUILD_ASYNC)
could not be unwrapped to its underlying error on GET. Tells the client to
retry with a synchronous BUILD to obtain the complete error message.
"""
const _ASYNC_RETRY_HINT = "Hint: the underlying build error could not be fully recovered from the asynchronous result. Retry with operation BUILD (synchronous) and the same payload to get the complete error message."


"""
    _append_async_retry_hint!(response::AbstractDict) -> AbstractDict

Append the asynchronous-retry hint to an error message (idempotent).
"""
function _append_async_retry_hint!(response::AbstractDict)
    msg = string(Base.get(response, "message", ""))
    if !occursin(_ASYNC_RETRY_HINT, msg)
        response["message"] = msg * "\n" * _ASYNC_RETRY_HINT
    end
    return response
end
