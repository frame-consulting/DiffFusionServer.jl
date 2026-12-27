# Entrypoint script for the DiffFusionServer Docker container.
# Reads HOST and PORT from the environment (defaults: 0.0.0.0:8080)
# and starts the REST API server in blocking mode.

using DiffFusionServer

const HOST = get(ENV, "HOST", "0.0.0.0")
const PORT = parse(Int, get(ENV, "PORT", "8080"))

DiffFusionServer.start_server(port=PORT, host=HOST, async=false)
