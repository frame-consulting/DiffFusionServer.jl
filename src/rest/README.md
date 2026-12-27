# REST API

This folder contains the REST routes and API specification (`Routes.jl`).
The server exposes a REST API only — there is no MCP endpoint.

## Starting the Server

```julia
using DiffFusionServer
DiffFusionServer.start_server(port=8080)
```

The server exposes:
- **REST API** at `http://127.0.0.1:8080/...`
- **API docs** at `http://127.0.0.1:8080/docs`

## Endpoints

### Session Management

| Method | Path | Description |
|---|---|---|
| `POST` | `/session` | Create a new session. Returns `{"session_id": "..."}` |
| `DELETE` | `/session/{sid}` | Delete a session |

### Repository Queries

| Method | Path | Description |
|---|---|---|
| `GET` | `/session/{sid}/aliases` | List all aliases and their types |
| `GET` | `/session/{sid}/object/{alias}` | Get a single object (serialised) |

### Single-Object Mutations

| Method | Path | Description |
|---|---|---|
| `PUT` | `/session/{sid}/object/{alias}?operation=COPY\|BUILD\|BUILD_ASYNC&override=true\|false` | Post an object. Body: JSON object |
| `DELETE` | `/session/{sid}/object/{alias}` | Delete an object |

### Batch Operations

| Method | Path | Description |
|---|---|---|
| `POST` | `/session/{sid}/objects/get` | Get multiple objects. Body: `{"aliases": ["a", "b"]}` |
| `POST` | `/session/{sid}/objects` | Post multiple objects. Body: `{"aliases": [...], "objects": [...], "override": true, "operation": "BUILD"}` |
| `POST` | `/session/{sid}/objects/delete` | Delete multiple objects. Body: `{"aliases": ["a", "b"]}` |

### Build Status Probes

Non-blocking inspection of asynchronous (`BUILD_ASYNC`) builds. These endpoints
never serialise the object and never wait on a pending build.

| Method | Path | Description |
|---|---|---|
| `GET` | `/session/{sid}/builds` | List every asynchronous build in the session: `{"builds": [{"alias": ..., "state": "pending"\|"completed"\|"failed"}]}` |
| `GET` | `/session/{sid}/object/{alias}/status` | Probe one alias: `{"state": "missing"\|"pending"\|"completed"\|"failed"\|"not_async", ...}` |

Status states: `missing` (alias absent), `pending` (build still running),
`completed` (with `typename` and, when estimable, `estimated_size_bytes`),
`failed` (with the unwrapped error, `error_code` 1007, and `failed_dependency`
when a referenced build caused the failure), `not_async` (alias holds a plain
object). A `failed` state carries an `error_code` and therefore maps to HTTP
500 — the same convention as `GET /session/{sid}/object/{alias}` on a failed
build. All other states return 200; an unknown session returns 404.

## Alias URL Encoding

Aliases frequently contain `/` (e.g. `yc/USD:SOFR`, `md/G3`, `cube/EUR6M-USD3M-jIKbhm/EE`). Since `/` is the URL path separator, aliases used in path segments **must be percent-encoded** by the client.

| Alias | Encoded for URL path |
|---|---|
| `yc/USD:SOFR` | `yc%2FUSD%3ASOFR` |
| `md/G3` | `md%2FG3` |
| `cube/EUR6M-USD3M-jIKbhm/EE` | `cube%2FEUR6M-USD3M-jIKbhm%2FEE` |

The server automatically decodes percent-encoded path parameters. Batch endpoints (`/objects`, `/objects/get`, `/objects/delete`) pass aliases in the JSON body and require **no encoding**.

Example (Julia client):
```julia
using HTTP
alias = "yc/USD:SOFR"
encoded = HTTP.URIs.escapeuri(alias)  # "yc%2FUSD%3ASOFR"
HTTP.get("http://127.0.0.1:8080/session/$sid/object/$encoded")
```

Example (curl):
```bash
curl -s "http://127.0.0.1:8080/session/$SID/object/yc%2FUSD%3ASOFR"
```

## Response Format

Success responses contain `success_code` and `message`:
```json
{"success_code": 2001, "message": "Object copied with alias: ..."}
```

Error responses contain `error_code` and `message`:
```json
{"error_code": 1001, "message": "Unknown session ID: ..."}
```

HTTP status codes: 200 (success), 400 (bad request), 404 (not found), 500 (internal error).
