## What I need

`coqui-next/tools/guardrails/quest-flowchart.mjs` should export a Mermaid diagram for the canonical Family House pack at `coqui-next/packages/core/content/quests/family_house/`. Today it reads one QF02 `quest.json` and rejects the extended quests (`q00.json` to `q15.json`) with errors like `Unknown quest trigger kind "speech"` (q00) and `Unknown quest trigger kind "tapAny"` (q07, q15). Either accept the pack directory or accept each extended quest file, and support the extended trigger kinds.

## Why

#1988 / #1862: the Quest Factory CI (`.github/scripts/quest_ci.py`) now plans the changed-pack Mermaid comment for `family_house`, but has no diagram to show for it.

## What I am using meanwhile

`quest_ci.py` verifies `family_house` and posts the results table. Its quest-flow section says there is no diagram yet and why, without running the exporter.

## Order and branch

#1988 on `lane/github/1988`. The exporter is owned by `next-guardrails`. Once it lands, a `github` follow-up points `quest_ci.py`'s flowchart step at the pack.
