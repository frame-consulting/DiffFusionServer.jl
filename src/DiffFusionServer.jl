module DiffFusionServer

using DiffFusion
using Distributed
using HTTP
using JSON
using OrderedCollections
using Oxygen
using UUIDs


include("lib/Config.jl")
include("lib/Errors.jl")
include("lib/Operations.jl")
include("lib/Repository.jl")
include("lib/Success.jl")
include("rest/Routes.jl")


"""
    start_server(; port=8080, host="127.0.0.1")

Start the DiffFusionServer REST API server.
"""
function start_server(; port::Int=8080, host::String="127.0.0.1", async::Bool=false)
    println("Starting DiffFusionServer REST API on http://$host:$port")
    serve(; port=port, host=host, async=async)
end

end
