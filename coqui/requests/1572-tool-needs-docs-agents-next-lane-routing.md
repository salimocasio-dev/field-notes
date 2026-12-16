## What I need

`AGENTS.md`, section "Execute lanes", optimal list, should say:

1. Which `next-*` lanes go to which runner:
   - `claude` (Opus high plus Sonnet): `next-contracts`, `next-ui`, `next-platform`, `next-app`, `next-workspace`, `next-caption-proxy`, `next-call-relay`, `next-release`, `next-retirement`.
   - `codex` (Astra high plus Sol): `next-progress`, `next-content`, `next-world`, `next-wiring`, `next-testing`, `next-guardrails`, `next-parity`, `next-asset-pipeline`, `next-visual-qa`, `next-feature-review`, `next-feature-check`, `next-content-tools`, `next-e2e`.
   - `gemini` (Neon high plus Hydrogen): `next-town-stage`, `next-town-scenes`, `next-town-overlays`, `next-feature-town`, `next-feature-words`, `next-feature-library`, `next-feature-video`, `next-feature-profile`, `next-feature-speaking`.
2. In `--agent optimal` mode only, a story whose lanes are all `next-ui`, `coqui_ui` or `design` plans on Fable 5.2 (`claude-fable-5-2`, effort high); the board agent stays `claude` and the executor is still Sonnet. `--agent claude` always means Opus.
3. Stories in `coqui_contracts`, `github`, `next-contracts`, `next-release` and `next-retirement` never auto-merge: after CI and the cross-company review pass on HEAD they wait for Salim's merge.

## Why

`tools/launch.py` and `tools/lanes.json` (story #1572) now route and flag these lanes. AGENTS.md is the page every agent reads first, so it must say the same thing.

## What I am using meanwhile

`tools/launch.py` (`OPTIMAL_CLAUDE_LANES`, `OPTIMAL_CODEX_LANES`, `OPTIMAL_GEMINI_LANES`, `OPTIMAL_FABLE_LANES`) and the `no_auto_merge` flags in `tools/lanes.json` are the source of truth.

## Order and branch

- Story #1572 (`lane/tool/1572`) lands the code. A `lane/docs/<n>` story updates AGENTS.md afterwards.
