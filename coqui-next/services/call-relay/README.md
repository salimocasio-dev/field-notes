# @coqui/call-relay

Call relay for Danny's phone calls: the server that decides who may call, how often and for how long, hands out single-use call tickets, and owns the call socket. Zero runtime and zero dev dependencies. TypeScript is run directly by Node (native type stripping), so only erasable syntax is used. Every outside system is an injected port with an in-memory fake in `test/`.

## Wire contract

The security design is [page 25](../../../docs/proyecto/25-call-token-server.md); sections 4 to 9 are what this package implements.

- `POST /v1/call-token` with `Authorization: Bearer <credential>` and `X-Firebase-AppCheck: <limited-use token>`. Checks, in order: origin, credential, per-person request count, App Check (consumed), body, limits. `200` returns a 60-second single-use ticket inside `signedUrl` (always this server's own `wss:` address), with `Cache-Control: no-store`.
- Errors are `{ "error": { "code", "message", ... } }` with `400 invalid_request`, `401 auth_required | auth_invalid | app_check_failed`, `403 origin_not_allowed`, `429 daily_limit_reached | concurrent_call_active | too_many_requests`, `503 service_busy | upstream_unavailable`.
- `GET /v1/call/ws?ticket=<ticket>` (WebSocket upgrade, handled by the host that calls `openCallSocket`). The first message must be `{ "type": "auth", "credential", "appCheck" }` within 5 seconds. Only then is the ticket consumed and the call started. Close codes: `4400` bad ticket, `4401` auth failed or timed out, `4403` ticket refused, `1011` upstream unavailable or lease unconfirmed.
- The server decides the call's job, opening, length and word lists from a read-only course catalog. The client sends only `language`, `placeId`, `callId` and optional `wordsOpen` / `wordsHeard`, which are matched word by word against the call's own words.
- Limits are fixed in code (`DEFAULT_LIMITS`). No environment variable can change them; tests pass `limitsForTests` explicitly.

## Limits and leases

All limit decisions are single store transactions: a reservation (60 s) is made with the ticket, and turned into a counted call plus a lease when the socket authenticates. The lease lasts 60 s and is renewed every 20 s with its own random id. A call stops 5 s before the last lease expiry the store confirmed, so a freed slot never overlaps a running call. Renew and release only touch the exact lease id they own.

## Ports

`Clock`, `Scheduler`, `RandomSource`, `IdTokenVerifier`, `AppCheckVerifier`, `TesterCodeStore`, `Store` (Firestore-shaped transactions), `Logger` (a closed event shape: no free-form fields), `CallSocket`, and `CallPipeline`. The pipeline is the seam where the voice pipeline plugs in. A port that throws means the provider is unreachable and the request fails closed with `503 upstream_unavailable`.

Tickets, credentials, tester codes, App Check tokens and query strings are never logged, returned in an error or placed in an exception message.

## Not deployed

There is no Cloud Run config, no secret and no ElevenLabs client here. The voice pipeline plugs into `CallPipeline` in a later story. The host must also cap WebSocket frame and message size; the relay refuses a first message over 8,192 characters before parsing it, but it cannot bound a frame the host has already buffered. Building the deploy-time catalog snapshot and adding the Cloud Logging exclusion for `/v1/call/ws` are deploy work that needs an explicit go-ahead.

## Checks

From this folder (Node 22.18 or newer):

```
node --test "test/**/*.test.ts"
tsc -p tsconfig.json
```

All network access in tests is faked.
