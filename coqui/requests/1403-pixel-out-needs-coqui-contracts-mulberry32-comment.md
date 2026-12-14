# Request: reword the pixel-engine mention in coqui_contracts' mulberry32.dart

## What I need
In `coqui/packages/core/coqui_contracts/lib/src/mulberry32.dart`, about line 25, reword the DECISION comment so it no longer names the deleted pixel-engine package, for example: "Math.imul on unsigned 32-bit values, by 16-bit halves, kept private here: coqui_contracts may depend on nothing." Then remove that path from the allowlist in `coqui/tool/test/no_pixel_engine_test.dart` (a tool lane follow-up).

## Why
Story `#1403`'s "Done when": zero references to the deleted pixel-engine package in `coqui/`.

## What I am using meanwhile
The guard test allowlists that one comment line.

## Order and branch
Order `#1403`, branch `lane/pixel_out/1403`.
