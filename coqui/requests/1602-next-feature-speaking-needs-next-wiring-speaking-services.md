# Expose optional callSession and per-feature scoped storage on CoquiServices in @coqui/wiring

## What I need

In `coqui-next/packages/core/wiring`:

- Add optional `readonly callSession?: CallSession` (or required `callSession: CallSession` once `@coqui/contracts` ships `CallSession` and `@coqui/platform` provides it) and a `useCallSession()` hook on `CoquiServices` / `CoquiProvider`.
- Add per-feature scoped `KeyValueStore` access (such as `storageSpace(name)` or pre-scoped `speakStorage` / `voiceTestStorage`), since today `CoquiServices` only exposes a single `keyValueStore` shared across features.
- Expose optional `skillCheckResults` on `ProgressStore` in `@coqui/contracts` (already implemented on `PalabrasStore` in `@coqui/progress`) so feature packages do not need duck-typed checks.

## Why

Story `#1602` ports `@coqui/feature-speaking` (`HablarTab`, `CallScreen`, `VoiceTestScreen`, `SpeakingModule`) and needs clean service injection through `CoquiServices` without modifying `@coqui/wiring` from the feature lane.

## What I am using meanwhile

`SpeakingOptions` / `SpeakingProvider` in `coqui-next/packages/features/speaking/src/speaking-module.tsx` accepts optional `callSession` (falling back to `UNAVAILABLE_CALL_SESSION`), `speakStorage` (falling back to a `coqui.speak.`-prefixed adapter over `useKeyValueStore()`), and `voiceTestStorage` (falling back to a `coqui.hablaprueba.`-prefixed adapter over `useKeyValueStore()`).

## Order and branch

Order #1602, branch `lane/next-feature-speaking/1602`.
