# 1760 — docs needs agent config: mirror the quest-qa-gate skill

## What I need

1. A copy of `docs/proyecto/quest-factory/quest-qa-gate/SKILL.md` at `.claude/skills/quest-qa-gate/SKILL.md`, so Claude Code loads it as a project skill. Use a symlink or a copy kept in sync; the `docs/` file stays the source.
2. The same skill exposed to Codex and Gemini sessions (under `.agents/`, or wherever their skill loader reads).
3. One line in root `AGENTS.md` pointing Quest Factory work (Epic #1758) to the skill and to `docs/proyecto/43-quest-factory.md`.

## Why

Story QF04 (#1760) asks for a project-owned `quest-qa-gate` skill that agents load, referenced from `AGENTS.md`. `.claude/` is in no lane, so `check_lanes.py` rejects it on a `lane/docs/*` branch. `AGENTS.md` and `.agents/` are owner-locked in `.github/CODEOWNERS`, so a lane PR may not auto-merge them.

## What I am using meanwhile

The skill lives at `docs/proyecto/quest-factory/quest-qa-gate/SKILL.md` with valid skill frontmatter. Agents can read it there by path; page 43 links to it.

## Order and branch

Order #1760 (QF04, Epic #1758). Filed from `lane/docs/1760`. The change needs Salim's approval (CODEOWNERS paths), so it must not auto-merge.
