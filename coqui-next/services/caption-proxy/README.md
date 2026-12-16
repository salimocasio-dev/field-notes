# @coqui/caption-proxy

Caption proxy for the Coquí video feature: a platform-neutral worker that turns YouTube captions into clean WebVTT, and a native adapter that calls it from the Capacitor app. Zero runtime and zero dev dependencies. TypeScript is run directly by Node (native type stripping), so only erasable syntax is used.

## Wire contract

- `GET <proxy>?v=<11-char video id>&lang=<code>` (`lang` defaults to `es`; an invalid value falls back to `es`).
- `200` body is WebVTT, `Content-Type: text/vtt; charset=utf-8`.
- `400` invalid video id, `403` origin not allowed, `404` no captions or no timed captions, `405` method not allowed, `502` upstream failure (player lookup or caption fetch).
- Shared constants and helpers live in `src/wire.ts` and are used by both sides.

## Restricted origin policy

Two intentional differences from the Flutter worker (`coqui/packages/features/feature_video/tool/caption_worker/worker.js`):

1. Fail closed: with no `ALLOWED_ORIGINS`, every request that carries an `Origin` header is refused with 403 (the Flutter worker answered `*`).
2. Only `https:` origins are ever honoured. Loopback hosts, `http:`, `capacitor:`, `ionic:`, `file:` and malformed entries in `ALLOWED_ORIGINS` are silently dropped, so they are always refused.

Native requests carry no `Origin` header, are accepted, and receive no `Access-Control-*` headers (only `Vary: Origin`). Allowed browser origins get an exact `Access-Control-Allow-Origin`, never `*`.

Further hardening: the caption `baseUrl` must be `https:` on `www.youtube.com` or `youtube.com` (otherwise 502), and any thrown upstream fetch or JSON parse error becomes a 502 with the matching message instead of a crash. Parsing, track choice, caching key and upstream request shape are otherwise identical to the Flutter worker (`test/legacy-parity.test.ts` compares them against responses recorded from the legacy worker in `test/fixtures/legacy-golden.ts`).

## Native adapter

```ts
import { CapacitorHttp } from '@capacitor/core';
import { createNativeCaptionClient } from '@coqui/caption-proxy';

const client = createNativeCaptionClient({
  proxyUrl: import.meta.env.COQUI_CAPTION_PROXY_URL, // undefined or empty disables it
  http: (request) => CapacitorHttp.get(request),
});
const result = await client.fetchCaptions('abcdEFGH_-1', 'es');
if (result.kind === 'ok') use(result.vtt);
```

The proxy URL must be `https:`, without credentials, query, fragment or loopback host, or creation throws `TypeError`. Requests send only `Accept: text/vtt`. Results are a discriminated union on `kind`: `ok`, `disabled`, `invalid-request`, `forbidden`, `no-captions`, `upstream-error`, `bad-response`, `network-error`.

## Not deployed

There is no `wrangler.toml`, no secrets and no paid service here. `createCaptionWorker()` builds a Workers-style `{ fetch }` object but nothing deploys it.

## Checks

From this folder (Node 22.18 or newer):

```
node --test "test/**/*.test.ts"
tsc -p tsconfig.json
```

All network access in tests is faked.
