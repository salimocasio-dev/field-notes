# Add CallSession, CallEvent, CallStartFailure, CallStartError, CallToken, CallTokenSource, and RepasoCatalog to @coqui/contracts

## What I need

In `coqui-next/packages/core/contracts`:

- Add the live call contract types matching `coqui/packages/core/coqui_contracts/lib/src/call.dart`:
  - `CallEvent` discriminated union (`connected`, `agentLine`, `heard`, `mode`, `tool`, `callError`, `ended`)
  - `CALL_START_FAILURES` and `CallStartFailure` (`microphone`, `library`, `failed`, `unavailable`, `dailyLimit`, `authRequired`, `serviceBusy`)
  - `CallStartError` (`Error` subclass with `kind` and default `name`)
  - `CallToken`, `makeSignedUrlCallToken`, `makeConversationCallToken`, and `CallTokenSource`
  - `CallSession` and `UNAVAILABLE_CALL_SESSION`
- Add `RepasoCatalog` (and `RepasoWord` / `RepasoSay` / `supportsRepasoCatalog`) matching `coqui/packages/core/coqui_contracts/lib/src/repaso.dart`, or expose typed `repaso` access alongside `CourseCatalog`.

## Why

Story `#1602` ports `feature_speaking` to `@coqui/feature-speaking` in `coqui-next` without modifying `@coqui/contracts` directly.

## What I am using meanwhile

Provisional `CallEvent`, `CallStartFailure`, `CallStartError`, `CallToken`, `CallTokenSource`, `CallSession`, and `UNAVAILABLE_CALL_SESSION` live in `coqui-next/packages/features/speaking/src/call-contracts.ts`, and `src/reply-fit.ts` / `src/call-review.ts` accept both a duck-typed `RepasoCatalog` (`repaso.word(w)`) and `ContentCatalog`'s raw `repaso` JSON (`repaso.palabras[]`). Note that `CallScreen`'s `show_picture` word badge is the intentional fallback until a picture/scene renderer contract is ported (matching Flutter Noche `call_screen.dart`).

## Order and branch

Order #1602, branch `lane/next-feature-speaking/1602`.
