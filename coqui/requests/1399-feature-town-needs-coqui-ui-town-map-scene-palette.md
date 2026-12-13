# Request: dedicated Noche scene art tokens for Town Map GPU Canvas

## What I need
Dedicated `NocheTownMapColors` (or scene art tokens in `coqui_ui`) for Caribbean Town Map sky, ocean, sand, tropical foliage, terracotta/stucco building facades, and evening/night glow accents.

## Why
Order `#1399` replaced the `PpEngine` CPU pixel renderer with a 60 fps GPU Flutter `Canvas` Town Map; `feature_town/AGENTS.md` requires shared Noche tokens from `coqui_ui` rather than feature-local palettes.

## What I am using meanwhile
Deriving all Town Map Canvas colors strictly from existing `NocheColors` tokens via `Color.lerp` and `.withValues(alpha: ...)` in `feature_town` (zero raw `Color(0x...)` or hardcoded `Color.fromARGB(...)` palette literals).

## Order and branch
Order `#1399`, branch `lane/feature_town/1399`.
