---
name: quest-qa-gate
description: Coquí Quest Factory gate. Use before opening or updating any pull request that adds or changes a Town quest, quest step, room layout, NPC dialogue, Ink file, world manifest, or @coqui/world / @coqui/town-stage behaviour. Runs `pnpm verify:quest <questId>` (or the per-stage checks until it exists), applies the two self-heal loops, and enforces the no-raw-coordinates, no-string-ID and @coqui/world determinism rules.
---

# quest-qa-gate

The full reference is `docs/proyecto/43-quest-factory.md`. This skill is the short checklist. When they disagree, `AGENTS.md`, `coqui/AGENTS.md` and Salim's words win, then page 43, then this file.

## 0. First, check what exists

`pnpm verify:quest` lands with QF11 (#1769). The stages land with QF01–QF12 (epic #1758). Before using a command or package, check it is on `origin/main`:

```bash
git fetch origin && git show origin/main:coqui-next/package.json | grep -n 'verify:quest'
```

If it is missing, run the checks that do exist (§3) and say in the PR which stages were unavailable. Never claim a stage you did not run.

## 1. Hard rules (never break)

1. **No raw coordinates.** Positions come from compiled room data (`rooms/<id>.spatial.json`). Never `new THREE.Vector3(...)` or `mesh.position.set(...)` in quest or world code.
2. **No string IDs.** Rooms, NPCs, props, doors, audio clips and vocab are generated Zod `z.enum(...)` members. Never invent or hand-type an ID that is not in the manifest.
3. **Quest logic lives in `@coqui/world`, not in Three.js.** `@coqui/town-stage` and the UI only draw and send input.
4. **`@coqui/world` is deterministic:**
   - no `three`, `@coqui/town-stage`, React, `window`, `document`, `Audio`, or Capacitor imports;
   - no `Date.now()`, `performance.now()`, or bare `new Date()`; use the injected `Clock`;
   - no `Math.random()`; use the injected `Rng` (`rngIndex` / `shuffle`);
   - learner progress only through the injected `ProgressStore`; the Town save only through the engine's `exportSave()` / `loadSave()` (the app keeps it in its separate Town store);
   - stable, canonical iteration order;
   - bots and solvers bounded by ticks or states, never milliseconds;
   - `loadSave()` restores a player save, not a replay snapshot: it clears the active prompt, re-syncs the clock and keeps no RNG position. For QA, replay from the quest start under a seeded `Rng` and a fixed `Clock` until the QA snapshot (QF09/QF10) exists.
5. **Ink only where a conversation branches.** Short 2–6 line exchanges stay in Quest JSON.
6. **No WASM runtime in the app.** Walking is navcat, taps are three-mesh-bvh, triggers are rbush.
7. **Never weaken, skip or delete a check to get green.**
8. **No paid spend.** Critic and review agents run interactively or by delegation. A paid API call needs Salim's yes with the exact amount first.

## 2. The two loops

### Loop 1 — Node deterministic repair (Stages 2–4), max 5 rounds

Run `pnpm verify:quest <questId>`. On a Stage 2, 3 or 4 failure, read the exact output and fix the cause, then rerun:

- Stage 2: Zod field path, `file:line`, missing audio or glossary ID, out-of-level word. Fix the data, not the schema.
- Stage 3: a prerequisite cycle path, an orphaned room, a shortest trace to a soft-lock state (`R \ C ≠ ∅`), an unvisited Ink knot, or a shrunk 3–5 step fast-check repro. Fix the broken transition the trace names.
- Stage 4: the bot's stall point or missing interactable.

After 5 rounds still red: stop, push, report the last output, and release or escalate (`AGENTS.md`, "When you are stuck").

### Loop 2 — visual and clarity critic (Stage 5), max 3 rounds

Only after Loop 1 is fully green. Playwright teleports to each step's snapshot, runs the 3×3 raycast audit, and renders a 4-up 390×844 contact sheet plus a JSON state dump. A **separate critic agent with fresh context** (never the builder) grades it with the `world-taste` rubric. Fix every must-fix and rerun. A must-fix still open after round 3 fails the gate: do not open the PR as ready.

## 3. Until `verify:quest` exists

From the repo root:

```bash
pnpm --dir coqui-next install --frozen-lockfile
pnpm --dir coqui-next check:boundaries
pnpm --dir coqui-next check:strict
pnpm --dir coqui-next check:pedagogy
pnpm --dir coqui-next check:types
pnpm --dir coqui-next test
```

Plus each QF stage command that has merged. Report each one with its numbers in the PR.

## 4. Structured LLM output (Zod v4 `z.toJSONSchema()`)

- Plain object root: no top-level `anyOf`, `oneOf` or discriminated union.
- No `oneOf` at any depth: Zod v4 emits it for exclusive and discriminated unions, and OpenAI strict mode rejects it. Walk the emitted schema and rewrite `oneOf` to `anyOf` (or refuse to send); keep the union in local Zod and `.safeParse()` the reply.
- `additionalProperties: false` on every object.
- Every property required; "optional" is `.nullable()`, never `.optional()`.
- At most 16 union-typed parameters (nullable counts) and 24 optional parameters per request. Split bigger drafts.
- ID enums on the wire are quest-scoped subsets, never the full manifests (the audio manifest alone is about 2,800 IDs). OpenAI strict allows at most 1,000 enum values per schema, and at most 15,000 characters for a string enum with more than 250 values. Count the emitted schema's enum budget before sending, and narrow or refuse if it is over. Validate the reply against the full manifest enums locally.
- No recursive `$ref`.
- Strip `minimum` / `maximum` / `minLength` / `maxLength` from the wire schema; enforce them with `.safeParse()` right after generation.

## 5. three-mesh-bvh

- `BufferGeometry.center()` on large or off-center geometry before building the BVH.
- No `InterleavedBufferAttribute` on indexed geometry: de-interleave first.
- Few geometry groups; `raycaster.firstHitOnly = true`; serialize BVHs offline.

## 6. Parallel worktrees

- One story, one lane, one worktree on `lane/<lane>/<n>`. Edit only your lane's paths plus `coqui/requests/`.
- A clean merge can still break things. Before starting on top of newly merged QF work, run `check:types`, `test` and `build` on fresh `origin/main`.

## 7. Recommended external skills

`awesome-gamedev-agent-skills` (Three.js, level-design, dialogue-systems, game-feel, camera, save, audio, UI, performance, game-loop), `CloudAI-X/threejs-skills` (**not** its React Three Fiber skill, which is banned here), `world-taste` (critic rubric, contact sheets; skip WebGPU/TSL), `open-3d-skills` (`site-check`, `frame-capture`), `playwright-cli` skills. Details: page 43 §7.

## 8. Done means

All stages that exist are green on your `HEAD`, the PR body lists each with its numbers, and the normal `AGENTS.md` merge gate still applies (`coqui.yml` + `coqui-guardrails.yml` green, cross-company review on `HEAD`). This gate adds to that merge gate and replaces none of it.
