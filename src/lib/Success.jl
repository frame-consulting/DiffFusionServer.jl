

const _SUCCESS_CODES = Dict{Symbol, Tuple{Int, Function}}(
    :ObjectCopied => (2001, (alias, object_type, session_id) -> "Object copied with alias: $alias, type: $object_type in session: $session_id"),
    :ObjectBuilt => (2002, (alias, object_type, session_id) -> "Object built with alias: $alias, type: $object_type in session: $session_id"),
    :ObjectBuiltAsync => (2003, (alias, object_type, session_id) -> "Object built asynchronously with alias: $alias, type: $object_type in session: $session_id"),
    :ObjectDeleted => (2004, (alias, object_type, session_id) -> "Object deleted with alias: $alias, type: $object_type in session: $session_id"),
)


function success_message(success_symbol::Symbol, args...)
    if haskey(_SUCCESS_CODES, success_symbol)
        success_code, message_func = _SUCCESS_CODES[success_symbol]
        return (success_code, message_func(args...))
    else
        return (8999, "Unknown success symbol: $success_symbol, args: $args")
    end
end


function success_response(success_symbol::Symbol, args...)
    success_code, message = success_message(success_symbol, args...)
    return OrderedDict("success_code" => success_code, "message" => message)
end
