# Request: coqui_ui must declare each font file once

## What I need
`coqui_ui/pubspec.yaml` declares every font twice: once as `family: Literata` and once as `family: packages/coqui_ui/Literata`, with the same assets. Drop the duplicate `packages/coqui_ui/<family>` families, or otherwise declare each font file once, for every family in the file (Roboto, Atkinson Hyperlegible Next, Bricolage Grotesque and its Display, Literata and its Italic, Lexend, Noto Sans Arabic). `TextStyle(package: 'coqui_ui')` lookups must keep working, and so must coqui_ui's own goldens.

## Why
Story 1492, "Deduplicate Literata font requests (4 requests instead of 8)". The web build fetches each Literata file twice (8 requests instead of 4), and the other families are doubled the same way.

## What I am using meanwhile
Nothing. The app ships both declarations.

## Order and branch
Order `#1492`, branch `lane/app/1492`. The fix is in the design lane (`coqui_ui`).
