## What I need

Keep the caption proxy's legacy parity coverage while removing the dynamic import of a worker outside its workspace package at `coqui-next/services/caption-proxy/test/legacy-parity.test.ts:51`. Arrange the reference worker or its recorded results as a package-local fixture with a static reference.

## Why

Order #1575 checks the same static module boundaries in package tests as in production source. The existing parity test constructs a file URL for the old Flutter tree at runtime. The package also has a separate request for the existing type-aware lint failures in `1574-next-workspace-needs-next-caption-proxy-lint-baseline.md`.

## What I am using meanwhile

The guardrail test suite exercises the boundary directly with synthetic fixtures. The full workspace boundary check reports the existing parity import.

## Order and branch

Order #1575, branch `lane/next-guardrails/1575`. For lane `next-caption-proxy`.
