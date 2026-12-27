# DiffFusionServer

[![Stable](https://img.shields.io/badge/docs-stable-blue.svg)](https://frame-consulting.github.io/DiffFusionServer.jl/stable/)
[![Dev](https://img.shields.io/badge/docs-dev-blue.svg)](https://frame-consulting.github.io/DiffFusionServer.jl/dev/)
[![Build Status](https://github.com/frame-consulting/DiffFusionServer.jl/actions/workflows/CI.yml/badge.svg?branch=main)](https://github.com/frame-consulting/DiffFusionServer.jl/actions/workflows/CI.yml?query=branch%3Amain)
[![Coverage](https://codecov.io/gh/frame-consulting/DiffFusionServer.jl/branch/main/graph/badge.svg)](https://codecov.io/gh/frame-consulting/DiffFusionServer.jl)

A Julia package that exposes the [DiffFusion.jl](https://github.com/frame-consulting/DiffFusion.jl)
simulation framework — joint simulation of financial risk factors, risk-neutral
valuation of financial instruments, and portfolio risk measures (XVA /
Counterparty Credit Risk) — through a **REST API** (HTTP/JSON).

## Features

- **Session-based repositories**: each session holds an isolated
  alias → object store, pre-populated with static objects (`true`, `false`,
  `NoPathInterpolation`, `LinearPathInterpolation`, `SobolBrownianIncrements`,
  `PseudoBrownianIncrements`, and all values of the DiffFusion enum types).
- **Three posting operations**: `COPY` (store serialised dict as-is),
  `BUILD` (deserialise synchronously via `DiffFusion.deserialise`),
  `BUILD_ASYNC` (deserialise on a worker pool, returns a `Future`).
- **Batch operations** for posting, retrieving, and deleting multiple objects.

## Requirements

- Julia 1.13
- DiffFusion.jl 0.10.0
- Oxygen.jl 1.13 (REST routing)

## Installation

```julia
using Pkg
Pkg.add(url="https://github.com/frame-consulting/DiffFusionServer.jl")
```

or, for development:

```bash
git clone https://github.com/frame-consulting/DiffFusionServer.jl
cd DiffFusionServer.jl
julia --project=. -e 'using Pkg; Pkg.instantiate()'
```

## Quick Start

```julia
using DiffFusionServer

# async=true returns immediately; the server keeps running in the background.
DiffFusionServer.start_server(port=8080, async=true)
```

Endpoints then available at `http://127.0.0.1:8080`:

| Endpoint | Description |
|----------|-------------|
| `/session`, `/session/{sid}/...` | REST API (see below) |
| `/docs` | Oxygen-generated API documentation |

## Docker

A Dockerfile is provided to run DiffFusionServer as a containerised REST API
service. See [docker/README.md](docker/README.md) for full build and run
instructions.

```bash
# Build the image (from the repository root)
docker build -t diff-fusion-server -f docker/Dockerfile .

# Run the container
docker run -p 8080:8080 diff-fusion-server
```

The REST API is then available at `http://localhost:8080`. The container
accepts `HOST` and `PORT` environment variables to override the bind address
and listen port.

## Core Concepts

### Sessions and aliases

Every object lives in a **session repository** under a unique string **alias**.
Create a session first, then post objects into it. Aliases conventionally use
prefixes: `yc/` yield curve, `pa/` parameter, `md/` model, `ch/` correlation
holder, `ct/` context, `sim/` simulation, `path/` path, `cube/` scenario cube.

### Serialised object dictionaries

Objects are posted as JSON dictionaries in the DiffFusion serialisation
format. Every object dict needs:

```json
{
  "typename": "DiffFusion.FlatForward",
  "constructor": "FlatForward",
  "alias": "yc/USD:SOFR",
  "rate": 0.0358
}
```

- `constructor` must be a name in `DiffFusion._eligible_func_names`.
- Positional constructor arguments are top-level keys (in dictionary order);
  keyword arguments go in a nested `"kwargs"` dict.
- References to other repository objects use `"{alias}"` syntax
  (e.g. `"correlation_holder": "{ch/STD}"`). References are resolved at
  `BUILD` time, so **post objects in dependency order**.
- The string `"nothing"` (without braces) represents Julia's `nothing`.

### HTTP status mapping

| Status | Error codes |
|--------|-------------|
| 200 | success (no `error_code`) |
| 400 | 1002, 1004, 1011, 1013 (bad request) |
| 404 | 1001, 1003 (unknown session / alias) |
| 500 | all other errors (build, serialisation, internal) |

## REST API

Base URL: `http://127.0.0.1:8080` (default port).

| Method | Path | Description |
|--------|------|-------------|
| POST | `/session` | Create a session; returns `{"session_id": ...}` |
| DELETE | `/session/{sid}` | Delete a session and all its objects |
| GET | `/session/{sid}/aliases` | List all aliases and their Julia types |
| GET | `/session/{sid}/object/{alias}` | Get one serialised object |
| PUT | `/session/{sid}/object/{alias}?operation=BUILD&override=true` | Post one object (body = serialised dict) |
| DELETE | `/session/{sid}/object/{alias}` | Delete one object |
| POST | `/session/{sid}/objects` | Batch post; body: `{"aliases": [...], "objects": [...], "override": true, "operation": "BUILD"}` |
| POST | `/session/{sid}/objects/get` | Batch get; body: `{"aliases": [...]}` |
| POST | `/session/{sid}/objects/delete` | Batch delete; body: `{"aliases": [...]}` |
| GET | `/session/{sid}/builds` | List all asynchronous builds in the session with their states |
| GET | `/session/{sid}/object/{alias}/status` | Probe one alias's build state (non-blocking, never serialises the object) |

Aliases containing `/` or `:` must be **percent-encoded** in URL path segments
(e.g. `yc/USD:SOFR` → `yc%2FUSD%3ASOFR`). Query parameters: `operation`
(`COPY`/`BUILD`/`BUILD_ASYNC`, default `BUILD`), `override` (default `true`).

### Example

```bash
# Create a session
curl -X POST http://127.0.0.1:8080/session
# => {"session_id":"..."}

# Post a yield curve (BUILD deserialises it into a DiffFusion object)
curl -X PUT "http://127.0.0.1:8080/session/$SID/object/yc%2FUSD%3ASOFR?operation=BUILD" \
  -H "Content-Type: application/json" \
  -d '{"typename":"DiffFusion.FlatForward","constructor":"FlatForward","alias":"yc/USD:SOFR","rate":0.0358}'

# Read it back
curl http://127.0.0.1:8080/session/$SID/object/yc%2FUSD%3ASOFR
```

### Build status probes

After posting with `operation=BUILD_ASYNC`, the object is stored as a `Future`.
Two non-blocking endpoints inspect asynchronous builds without serialising
the object:

- `GET /session/{sid}/object/{alias}/status` returns `{"state": ...}` with
  `state` one of `missing` (alias absent), `pending` (build still running),
  `completed` (with `typename` and, when estimable, `estimated_size_bytes`),
  `failed` (with the unwrapped error, `error_code` 1007, and
  `failed_dependency` when a referenced build caused the failure), or
  `not_async` (alias holds a plain object).
- `GET /session/{sid}/builds` returns `{"builds": [{"alias": ..., "state": ...}, ...]}`
  for every stored `Future` in the session.

A `failed` state carries an `error_code`, so it maps to HTTP 500 — the same
convention as `GET /session/{sid}/object/{alias}` on a failed build. All
other states return 200; an unknown session returns 404.

## Error and Success Codes

Errors are returned as `{"error_code": <int>, "message": <string>}`.

| Code | Symbol | Meaning |
|------|--------|---------|
| 1001 | `UnknownSessionId` | Session does not exist |
| 1002 | `MissingKey` | Missing key in request |
| 1003 | `AliasNotFound` | Alias not in repository |
| 1004 | `OperationNotImplemented` | Unknown operation string |
| 1005 | `JSONParseError` | JSON parsing failed |
| 1006 | `OrderedDictParseError` | OrderedDict parsing failed |
| 1007 | `BuildObjectError`, `AsyncBuildError` | Deserialisation/build failed (sync, or async failure surfaced on GET) |
| 1008 | `BuildObjectAsyncError` | Async build failed |
| 1009 | `FutureNotReady` | Async result not yet available |
| 1010 | `SerialiseObjectError` | Serialisation failed |
| 1011 | `AliasAlreadyExists` | Alias exists and `override=false` |
| 1012 | `ShouldNotHappen` | Internal error |
| 1013 | `AliasesAndObjectsLengthMismatch` | Batch input length mismatch |
| 9999 | — | Fallback for unknown error symbols |

Success codes: 2001 `ObjectCopied`, 2002 `ObjectBuilt`,
2003 `ObjectBuiltAsync`, 2004 `ObjectDeleted` (8999 = unknown-symbol fallback).

## Project Structure

```
src/
├── DiffFusionServer.jl     # module; includes; start_server(port, host, async)
├── lib/
│   ├── Config.jl              # operations, worker pool
│   ├── Errors.jl              # error codes 1001–1013, 9999
│   ├── Success.jl             # success codes 2001–2004, 8999
│   ├── Repository.jl          # session repositories, static initial objects
│   └── Operations.jl          # get/post/delete object(s)
└── rest/
    └── Routes.jl              # REST endpoints (@oxidize called once, here)

test/
├── runtests.jl
├── unittests/                 # lib, rest (mirrors src/)
└── componenttests/            # end-to-end workflows incl. full simulation
    └── json/                  # model_objects / instrument_objects / simulation_objects
```

## Development

```bash
# Run the full test suite (unit + component tests)
julia --project=. -e 'using Pkg; Pkg.test()'
```

The suite covers the operations layer, REST endpoints (HTTP integration),
and full component workflows (model → instruments → simulation → scenario
cubes → EE/MV) via both the direct API and the REST transport.

## Author

Sebastian Schlenkrich (sebastian.schlenkrich@frame-consult.de) and contributors.
Built on [DiffFusion.jl](https://github.com/frame-consulting/DiffFusion.jl) by
[FRAME Consulting](https://www.frame-consult.de/).
