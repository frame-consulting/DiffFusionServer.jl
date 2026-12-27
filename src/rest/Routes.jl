@oxidize

"""
    _http_status(result)

Determine the HTTP status code from an operation result.
Returns 200 for success, 404 for not-found errors, 400 for bad-request errors,
and 500 for internal/serialisation errors.
"""
function _http_status(result)
    if !isa(result, AbstractDict) || !haskey(result, "error_code")
        return 200
    end
    code = result["error_code"]
    if code in (1001, 1003)        # UnknownSessionId, AliasNotFound
        return 404
    elseif code in (1002, 1004, 1011, 1013)  # MissingKey, OperationNotImplemented, AliasAlreadyExists, LengthMismatch
        return 400
    else
        return 500                  # SerialiseObjectError, BuildObjectError, etc.
    end
end


"""
    _json_response(result)

Wrap an operation result into an Oxygen-compatible JSON response with appropriate HTTP status.
"""
function _json_response(result)
    status = _http_status(result)
    return HTTP.Response(status, JSON.json(result))
end


"""
    _parse_body(req)

Parse the request body as JSON. Handles both String and Vector{UInt8} body types.
"""
function _parse_body(req)
    body = req.body
    # Unwrap HTTP.BytesBody if present
    if isa(body, HTTP.BytesBody)
        body = body.data
    end
    if isa(body, Vector{UInt8})
        body = String(body)
    end
    return JSON.parse(body)
end


"""
    _query_params(req)

Extract query parameters from the request target URL as a Dict{String,String}.
"""
function _query_params(req)
    return HTTP.URIs.queryparams(HTTP.URI(req.target))
end


# ============================================================================
# Session management
# ============================================================================

@post "/session" function(req)
    session_id = repository_session_id()
    return _json_response(OrderedDict{String,Any}("session_id" => session_id))
end

@delete "/session/{sid}" function(req, sid)
    deleted = delete_repository!(sid)
    if deleted
        return _json_response(OrderedDict{String,Any}("deleted" => true, "session_id" => sid))
    else
        return _json_response(error_response(:UnknownSessionId, sid))
    end
end


# ============================================================================
# Repository queries
# ============================================================================

@get "/session/{sid}/aliases" function(req, sid)
    return _json_response(get_aliases(sid))
end

@get "/session/{sid}/object/{alias}" function(req, sid, alias)
    return _json_response(get_object(sid, alias))
end


# ============================================================================
# Single-object mutations
# ============================================================================

@put "/session/{sid}/object/{alias}" function(req, sid, alias)
    body = _parse_body(req)
    query = _query_params(req)
    override = Base.get(query, "override", "true") == "true"
    operation = Base.get(query, "operation", _BUILD_OP)
    return _json_response(post_object(sid, alias, body, override, operation))
end

@delete "/session/{sid}/object/{alias}" function(req, sid, alias)
    return _json_response(delete_object(sid, alias))
end


# ============================================================================
# Batch operations
# ============================================================================

@post "/session/{sid}/objects/get" function(req, sid)
    body = _parse_body(req)
    aliases = String[body["aliases"]...]
    return _json_response(get_objects(sid, aliases))
end

@post "/session/{sid}/objects" function(req, sid)
    body = _parse_body(req)
    aliases = String[body["aliases"]...]
    objects = body["objects"]
    override = Base.get(body, "override", true)
    operation = Base.get(body, "operation", _BUILD_OP)
    return _json_response(post_objects(sid, aliases, objects, override, operation))
end

@post "/session/{sid}/objects/delete" function(req, sid)
    body = _parse_body(req)
    aliases = String[body["aliases"]...]
    return _json_response(delete_objects(sid, aliases))
end


# ============================================================================
# Build status probes (non-blocking; never serialise the object)
# ============================================================================

@get "/session/{sid}/builds" function(req, sid)
    return _json_response(list_builds(sid))
end

@get "/session/{sid}/object/{alias}/status" function(req, sid, alias)
    return _json_response(build_status(sid, alias))
end
