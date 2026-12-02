# feature_video needs coqui_platform / coqui_contracts: ElevenLabs Scribe HTTP proxy transport

## What I need

1. In `coqui_contracts` (and exposed via `coqui_wiring` `Services` or wired in `app`): a platform transport seam matching `ScribeTranscriptTransport` in `feature_video`, or a contract interface for posting transcription requests to the build-time Scribe proxy (`--dart-define=COQUI_SCRIBE_PROXY_URL=...`).
2. In `coqui_platform`: an HTTP implementation (web and IO) that talks to the Cloudflare Worker proxy configured at build time via `COQUI_SCRIBE_PROXY_URL` (`ScribeProxyConfig`), with:
   - Zero ElevenLabs API keys anywhere in client code.
   - Server-side origin allowlist, rate limiting, and YouTube-host rejection (`youtube.com`, `youtu.be`, `youtube-nocookie.com`, `googlevideo.com`, `ytimg.com`).
   - Server-side SSRF protection: if the Cloudflare Worker proxy fetches `CreatorLicensedAudioUrl`, it MUST enforce an explicit **host allowlist** of creator-licensed domains (e.g. `laits.utexas.edu`) and reject private, loopback, and link-local IP ranges after DNS resolution to prevent SSRF (never rely on a client blocklist alone).
   - A hard cumulative `$5` USD testing cap (~25 audio hours at `$0.20/hr`, backed by the `$5` ElevenLabs dashboard billing limit).
   - Multipart upload for `LocalAudioFile` and JSON body for `CreatorLicensedAudioUrl`, passing `model_id` (`scribe_v2`), optional `language_code` (from `course.language.code`, omitted when null), and `timestamps_granularity: 'word'`.
   - Exact HTTP status to `AutoTranscriptErrorKind` mapping:
     - `200`: parse `ScribeTranscriptResponse.fromJson(json)`.
     - `402`, or `429` with `code == 'cap_reached'`: `AutoTranscriptErrorKind.capReached` (parsing `spentUsd` / `capUsd` if present).
     - `429` (rate limit): `AutoTranscriptErrorKind.rateLimited` (parsing `Retry-After` header into `retryAfterSeconds`).
     - `401` / `403`: `AutoTranscriptErrorKind.unauthorized`.
     - `5xx` or network/timeout errors: `AutoTranscriptErrorKind.transient`.
     - Other `4xx`: `AutoTranscriptErrorKind.failed`.

## Why

`feature_video` now has `ElevenLabsScribeAutoTranscriptProvider`, WebVTT conversion (`scribeToWebVtt`), YouTube ToS audio-source validation (`ScribeAudioSource`), retry backoff, and `video` storage caching, but `feature_video` cannot make live HTTP calls directly or depend on platform HTTP plugins (`web`, `dart:io`) across web/mobile without `coqui_platform` and `coqui_contracts`/`coqui_wiring`.

## What I am using meanwhile

`feature_video` defines its own local `ScribeTranscriptTransport` interface, `ScribeProxyConfig`, and `ElevenLabsScribeAutoTranscriptProvider`, and tests everything through an in-memory fake transport (`$0` spend, zero live network calls).

## Order and branch

Order 511, branch `lane/feature_video/511`.
