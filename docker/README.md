This folder contains Dockerfile(s) and files to build the image.

## Files

- `Dockerfile` — multi-stage build based on the official `julia:1.13` image.
- `start_server.jl` — container entrypoint; reads `HOST` and `PORT` from the environment.

## Build

From the repository root:

```bash
docker build -t diff-fusion-server -f docker/Dockerfile .
```

## Run

```bash
docker run -p 8080:8080 diff-fusion-server
```

The REST API is then available at `http://localhost:8080`.

### Configuration

| Variable | Default     | Description          |
|----------|-------------|----------------------|
| `HOST`   | `0.0.0.0`   | Bind address         |
| `PORT`   | `8080`      | Listen port          |

```bash
docker run -p 9000:9000 -e PORT=9000 diff-fusion-server
```

### Quick test

```bash
# Create a session
curl -X POST http://localhost:8080/session

# List aliases in the session (replace SID with the returned session_id)
curl http://localhost:8080/session/SID/aliases
```
