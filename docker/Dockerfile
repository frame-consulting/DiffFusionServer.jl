# DiffFusionServer.jl — REST API server for DiffFusion.jl
#
# Build:  docker build -t diff-fusion-server -f docker/Dockerfile .
# Run:    docker run -p 8080:8080 diff-fusion-server
#
# Environment variables:
#   HOST  — bind address (default: 0.0.0.0)
#   PORT  — listen port  (default: 8080)

FROM julia:1.13

LABEL org.opencontainers.image.title="DiffFusionServer" \
      org.opencontainers.image.description="REST API server for DiffFusion.jl" \
      org.opencontainers.image.source="https://github.com/frame-consulting/DiffFusionServer.jl" \
      org.opencontainers.image.authors="Sebastian Schlenkrich <sebastian.schlenkrich@frame-consult.de>"

WORKDIR /app

# Copy project files first to leverage Docker layer caching for dependencies.
COPY Project.toml Manifest.toml ./

# Instantiate the Julia environment (downloads and installs all dependencies).
RUN julia --project=. -e 'using Pkg; Pkg.instantiate()'

# Copy the source code.
COPY src/ ./src/

# Precompile the package so the server starts quickly at container runtime.
RUN julia --project=. -e 'using Pkg; Pkg.precompile()'

# Copy the server entrypoint script.
COPY docker/start_server.jl ./start_server.jl

# DiffFusionServer defaults to port 8080.
EXPOSE 8080

ENV HOST=0.0.0.0 \
    PORT=8080

CMD ["julia", "--project=.", "start_server.jl"]
