# 43 — Quest Factory: the 7-tool quest verification stack

> Epic #1758 (builds on Migration Epic #1571). Story QF04 (#1760). Written Dec 17, 2026.
> Source: the Dec 17, 2026 Deep Research report "Free and Open-Source Quest Factory Toolchain for LLM-Authored 3D Games" (Drive: https://docs.google.com/document/d/19Or6qW9L7MzMv6KjT7nRSsY5O_MtTlzqk5nVDye-qZQ/edit).
> The agent skill that applies this page is [`quest-factory/quest-qa-gate/SKILL.md`](quest-factory/quest-qa-gate/SKILL.md).

## 0. What Salim decided

On Dec 17, 2026 Salim approved Option 1 of the Deep Research report: adopt the full free, open-source 7-tool Quest Factory stack, run as fast parallel waves on the board's dependency order (no calendar weeks), so that agents get quest lines and gameplay mechanics right before a human opens the app.

Everything else on this page is the plan for carrying that out. Where a number or rule is an AI's own choice rather than the report's or Salim's, it says so.

## 1. Status: what exists today and what is planned

This page describes the target. Most of it is not built yet. Before you rely on a tool or command, check that its story is merged.

| Piece | Story | Lane | State on Dec 17, 2026 |
| --- | --- | --- | --- |
| Pinned dependencies (catalog + lockfile) | QF01 #1759 | `next-workspace` | not merged — the new Quest Factory packages are not installed yet (Playwright is already a `coqui-next` dependency) |
| Zod v4 manifest enums + Declarative Quest JSON | QF02 #1761 | `next-contracts` | blocked on #1759 |
| Mermaid quest flowchart + pedagogy/audio-bijection linter | QF03 #1762 | `next-guardrails` | blocked |
| This page + `quest-qa-gate` skill | QF04 #1760 | `docs` | this change |
| `@gltf-transform` room compiler, gltf-validator, rbush, navcat baking | QF05 #1763 | `next-asset-pipeline` | blocked |
| JSON→XState v5 compiler + Forward/Reverse BFS solver | QF06 #1764 | `next-world` | blocked |
| Ink (inkjs 2.4 + inkcheck) with Zod tag/EXTERNAL lint | QF07 #1765 | `next-content` | blocked |
| `@coqui/town-stage` on navcat, three-mesh-bvh, rbush | QF08 #1766 | `next-town-stage` | blocked |
| fast-check v5 fuzzer + goal-seeking headless bot | QF09 #1767 | `next-testing` | blocked |
| Playwright `page.clock`, teleport, 3×3 BVH audit, 4-up contact sheets | QF10 #1768 | `next-visual-qa` | blocked |
| vitest-evals gate + `pnpm verify:quest <questId>` CLI | QF11 #1769 | `next-content-tools` | blocked |
| `verify:quest`, SwiftShader WebGL2 QA and Mermaid PR comments in CI | QF12 #1770 | `github` | blocked |

`pnpm verify:quest` does not exist until QF11 merges. Until then, run the checks that do exist (§6).

## 2. The one structural rule

**Agents never author raw 3D coordinates, untyped string IDs, or quest logic coupled to Three.js objects.**

- Positions come from compiled room data (`rooms/<id>.spatial.json`, generated from Blender `.glb` extras or Schema-First Room JSON). Never `new THREE.Vector3(3.4, 0, -1.8)` or `mesh.position.set(...)` in quest code.
- Every room, NPC, prop, door, audio clip and vocabulary ID is a member of a generated Zod `z.enum(...)`. A typo fails compilation instead of failing in the app.
- Quest logic runs in `@coqui/world` (pure TypeScript, headless). `@coqui/town-stage` (vanilla Three.js) and the React UI only draw it and send input to it.

## 3. The seven tools

Versions are the ones the report names. QF01 #1759 pins the exact versions; that lockfile wins over this table.

| # | Tool | Job | Runs where |
| --- | --- | --- | --- |
| 1 | **Zod v4** (`zod`) | Generated World/Audio/Vocab manifest enums, Declarative Quest JSON, cross-provider `z.toJSONSchema()` for structured LLM output | app + CI |
| 2 | **Ink** (`inkjs` 2.4 + `inkcheck`) | Compiled branching dialogue, only where a conversation really branches. Short 2–6 line quest exchanges stay in Quest JSON | app (inkjs), CI (inkcheck) |
| 3 | **XState v5** (`xstate`, `xstate/graph`) + **graphology** (`graphology-dag`, `graphology-shortest-path`) | Declarative-JSON→XState compiler; Forward and Reverse BFS co-reachability proving zero soft-locks | app (xstate), CI (solver) |
| 4 | **fast-check v5** + **pure-rand** | Adversarial "impatient player" model-based fuzzing with shrunk 3–5 step counterexamples; seeded PRNG for bots and NPC variation | CI (fast-check), app (pure-rand) |
| 5 | **navcat** + **three-mesh-bvh** + **rbush** | Pure-TypeScript navmesh walking (0 KB WASM), accelerated tap raycasting, 2D R-tree triggers and clearance checks | app + CI |
| 6 | **@gltf-transform/core** + Khronos **gltf-validator** | Single-source room compiler: `.glb` extras → Zod-checked spatial JSON, offline navcat baking, mobile mesh/texture optimisation | offline / CI only |
| 7 | **Playwright** (`page.clock`, SwiftShader WebGL2, playwright-cli skills) + **vitest-evals** + **Mermaid** | Deterministic browser QA, raycast-vs-mesh audit, 4-up contact sheets for the critic, pedagogy evals, PR quest flowcharts | CI only |

No WASM runtime ships in the Capacitor app. Rapier and other WASM physics stay out unless a future story adds real rigid-body puzzles (lazy-loaded, off the critical path).

## 4. `pnpm verify:quest <questId>`: two self-heal loops

One command runs every stage for one quest. Agents run it before they open or update a pull request. It has two loops, one inside the other.

```mermaid
flowchart TD
  S0[Stage 0: room and asset compile<br/>on .glb edits] --> S1
  S1[Stage 1: constrained authoring<br/>Zod toJSONSchema, Ink] --> S2
  S2[Stage 2: static and language gate<br/>tsc, safeParse, ink compile, tag linter, lexicon] --> S3
  S3[Stage 3: solver and chaos gate<br/>graphology-dag, Forward + Reverse BFS, inkcheck, fast-check] --> S4
  S4[Stage 4: headless bot playtest<br/>navcat bot on @coqui/world] --> S5
  S2 -- fail: file:line, field path --> S1
  S3 -- fail: soft-lock trace, shrunk repro --> S1
  S4 -- fail: stall point, missing interactable --> S1
  S5[Stage 5: browser, raycast, visual critic<br/>max 3 rounds] -- must-fix --> S1
  S5 --> S6[Stage 6: PR gate<br/>Mermaid comment, contact sheets, eval pass rate]
```

### Loop 1 — Node deterministic repair loop (Stages 2–4)

No browser. Each failure is machine-exact, and the agent feeds it straight back into authoring (Stage 1):

- **Stage 2 — static and language gate:** `tsc --noEmit`, Zod `.safeParse()` with exact field paths, Ink compile, tag/EXTERNAL linter, audio-bijection and Spanish frequency/CEFR lexicon checks. Output: `file:line`, missing audio or glossary IDs, out-of-level words.
- **Stage 3 — solver and chaos gate:**
  1. Quest prerequisite graph is a DAG (`graphology-dag`); every room is reachable from the start room through the portal graph, with one-way and two-way doors kept apart.
  2. Forward BFS over `S = (room, questStep, flags, heldItems)` from the start state reaches at least one `completed` state; output the shortest golden path.
  3. Reverse BFS from every completion state gives the co-reachable set `C ⊆ R`. Assert `R \ C = ∅`. Any state in `R \ C` is a proven soft-lock; output the shortest action sequence that reaches it.
  4. Affordance invariant: in every non-terminal reachable state the active objective names a valid target entity and room, the target is spawned and interactable, its anchor is on a walkable navmesh polygon, and an unlocked portal path leads there.
  5. `inkcheck --strict` (no unvisited knots or loose ends) and fast-check `fc.modelRun` (out-of-order taps, mid-quest room exits, save/reload).
- **Stage 4 — headless bot:** a goal-seeking bot walks the quest on `@coqui/world` with navcat, a seeded PRNG and a virtual clock, budgeted in ticks. Output: the stall point or missing interactable; on a pass, one QA snapshot per quest step for Stage 5 (a QA snapshot, not the player save: see §5.3 rule 7).

**Cap (an AI's choice, not from the report): 5 repair rounds.** If Loop 1 still fails after the fifth fix, stop, push what you have, and release or escalate with the last failure output. Never weaken a check to get green.

### Loop 2 — bounded visual and clarity critic loop (Stage 5)

Runs only after Loop 1 is fully green.

- Playwright loads the Stage 4 snapshot for each step (`window.__GAME_QA__` teleport), steps frames with `page.clock`, and in CI launches Chromium with `--use-angle=swiftshader --enable-unsafe-swiftshader` (GPU-less runners otherwise have no WebGL2).
- 3×3 raycast audit: three-mesh-bvh hits must land on the visible mesh of the target, not an invisible volume or the wall in front of it.
- 4-up contact sheet at 390×844: arrival in the room; camera on the active objective with HUD and beacon; overhead navmesh/hitbox debug; open dialogue with word chips. Plus a short JSON state dump (`objectiveText`, `targetEntityId`, `roomId`, `drawCalls`).
- An **independent critic agent** (fresh context, not the builder) grades it against the `world-taste` rubric: is the next action unmistakable for a brand-new player; any floating or clipping props, hidden beacons, unreadable Spanish, safe-area overflow?
- **Hard cap: 3 rounds.** A must-fix still open after round 3 fails the gate.
- The critic runs as an interactive or delegated agent. A paid API critic needs Salim's yes and the exact cost first (AGENTS.md guardrail 6).

### Stage 6 — PR gate

QF12 posts the Mermaid quest flowchart, the contact sheets and the vitest-evals pass rate on the PR, and blocks merge on any failed stage. This sits alongside the normal merge gate in `AGENTS.md` and replaces none of it: `coqui.yml` + `coqui-guardrails.yml` green and a cross-company review on `HEAD`.

## 5. Rules agents must apply

### 5.1 Cross-provider structured output (Zod v4 `z.toJSONSchema()`)

Quest drafts come from Claude, Codex/OpenAI and Gemini. The wire schema must sit inside the subset all three accept:

1. **Plain object root, and no `oneOf` at any depth.** No top-level `anyOf`, `oneOf` or `z.discriminatedUnion` (OpenAI rejects it); unions go inside a property. Even there, Zod v4 emits `oneOf` for exclusive unions, `z.discriminatedUnion` included, and OpenAI's strict mode accepts nested `anyOf` but not `oneOf`. After `z.toJSONSchema()`, walk the emitted wire schema at every depth: rewrite each `oneOf` to `anyOf` (branches tagged with a `const` discriminator stay mutually exclusive), or refuse to send it. Keep the discriminated union in the local Zod schema and `.safeParse()` the reply.
2. **`additionalProperties: false` on every object**, nested ones included (use `z.strictObject` or `.strict()`).
3. **Every property is required; optional means nullable.** Write `field: z.string().nullable()`, never `.optional()`. The model sends `null` for "absent".
4. **At most 16 union-typed parameters per request**, counting every nullable field, and **at most 24 optional parameters**. Past these caps Claude answers HTTP 400 "Schema is too complex for compilation". Split large drafts into several calls.
5. **No recursive `$ref`** (Anthropic rejects it). Flatten trees into ID-linked lists.
6. **No numeric or length keywords on the wire.** Strip `minimum`, `maximum`, `minLength`, `maxLength` (and friends) from the emitted schema. Enforce those bounds and every cross-field rule locally with Zod `.safeParse()` straight after generation, and feed failures back as field paths.
7. **Quest-scoped ID enums on the wire (offline CI only), full manifests locally.** The full generated manifest enums are too big for a wire schema: the Town audio manifest alone has about 2,800 clip IDs, and OpenAI's strict mode allows at most 1,000 enum values across the whole schema, and at most 15,000 characters in total for any single string enum with more than 250 values. Splitting the draft does not help if every call still carries the full enum. So each offline Quest Factory authoring request uses `z.enum(...)` subsets scoped to the quest: only the rooms, NPCs, props, doors, audio clips and vocab IDs that quest may use, picked from the manifests before the call. Before sending, count the emitted schema's enum values and characters, and narrow the selection or refuse locally if a budget is exceeded. After the reply, validate every ID again against the full manifest enums with `.safeParse()`.
8. **Static runtime schemas for live Cloud Run generation (Dec 20, 2026 addendum, Epic `#1945`).** Per-request dynamic `z.enum(...)` schemas stay strictly for offline Quest Factory authoring. Live learner-facing Cloud Run generation (`41-dynamic-town-quests.md`) must never inject dynamic manifest IDs into a wire JSON Schema (which busts provider schema compilation and prompt-prefix caches); it renders plain delimited text by default and keeps a frozen, SHA-256-pinned static schema registry (`QuestLinesWireV1`, `#1975`) with local ID validation on both server and device.

### 5.2 `three-mesh-bvh` gotchas

1. Call **`BufferGeometry.center()`** on large or off-center geometry before building its BVH (then move the mesh, not the vertices). Off-center geometry gives loose bounds and slow, wrong picks.
2. **No `InterleavedBufferAttribute` on indexed geometry.** De-interleave first (for example `BufferGeometryUtils.deinterleaveGeometry`) or the BVH build fails or picks wrong triangles.
3. Keep geometry **group counts low**. Merge material groups where you can.
4. Set `raycaster.firstHitOnly = true` for taps.
5. Build BVHs offline and ship them with `MeshBVH.serialize()` / `deserialize()` instead of building on the phone.
6. Tap targets are tested against the visible mesh (the Stage 5 3×3 audit). An invisible hit volume larger than the prop is a bug.

### 5.3 `@coqui/world` determinism

`@coqui/world` (`coqui-next/packages/core/world`) is the simulation seam. It must run in Node exactly as in the app, so:

1. **No rendering or platform imports.** Never `three`, `@coqui/town-stage`, React, `window`, `document`, `Audio`, or Capacitor. It is a core-layer package; the guardrails (`check:boundaries`) already forbid core packages from importing features or the app.
2. **No wall clock.** Never `Date.now()`, `new Date()` without an injected time, or `performance.now()`. Time comes only from the injected `Clock` (`@coqui/contracts`), and bots advance a fixed-step virtual clock.
3. **No unseeded randomness.** Never `Math.random()`. Use the injected `Rng` (`@coqui/contracts`) and the existing helpers (`rngIndex`, `shuffle` in `daily.ts`). Once QF01 pins it, `pure-rand` sits behind the same `Rng` interface.
4. **Injected persistence, two separate stores.** Learner progress goes only through the injected `ProgressStore`. The Town save goes only through the engine's public `exportSave()` / `loadSave()` boundary; the app writes it to its own Town key-value store (`townStore`). `@coqui/world` never touches a real storage API, and the two records are never merged.
5. **Stable iteration order.** Tick NPCs and evaluate triggers in canonical (sorted ID or declared) order, never in hash or insertion order that can change between runs.
6. **Tick budgets, not milliseconds.** Bots and solvers are bounded by simulation ticks or explored states.
7. **The player save is not a replay snapshot.** `exportSave()` / `loadSave()` keep durable Town state only: loading clears the active prompt, re-syncs to the injected `Clock`, and keeps no RNG position. That is right for a player's save. But teleporting mid-dialogue with it can lose the prompt and diverge on the next random pick. Stage 4/5 teleport (QF09 #1767, QF10 #1768) needs a separate QA snapshot that also carries transient state (active prompt, dialogue position, `LearningOutcomes` consumed-grade bit), virtual time, the RNG state and the matching learner progress. Until that exists, start each Stage 5 step from the quest's start state and replay the golden-path actions under a seeded `Rng` and a fixed `Clock`. Never assume a mid-step `loadSave()` reproduces a run.
8. **Full-world DST & canonical proof key (Dec 20, 2026 addendum, Epic `#1943`).** `quest-fuzz.ts` must share the single canonical proof projection exported by `quest-solver.ts` (`#1947`, `#1948`) so completion-cache keys never drop `fields`, `draws`, `feedback`, `wait`, or `sleep`. Full-world simulation testing (`#1950`, `#1956`) adds 5-subsystem deterministic checksums (`world`, `progress`, `quest`, `actionLedger`, `epistemic`), snapshot-tail equivalence (`hash(replay(0..T)) === hash(restore(snapshot(S)) + replay(S..T))`), `assertTownInvariants`, and version-independent shrunk `FailureCapsuleV1` artifacts.

## 6. Until `verify:quest` exists

Run what is on `main` today, from the repo root:

```bash
pnpm --dir coqui-next install --frozen-lockfile
pnpm --dir coqui-next check:boundaries
pnpm --dir coqui-next check:strict
pnpm --dir coqui-next check:pedagogy
pnpm --dir coqui-next check:types
pnpm --dir coqui-next test
```

Each QF story adds its stage behind its own command. QF11 then puts them all behind `pnpm verify:quest <questId>`.

## 7. Curated external agent skills

Install a small, focused set. Never a large dump of rules.

| Skill pack | Licence | Use | Skip |
| --- | --- | --- | --- |
| `gamedev-skills/awesome-gamedev-agent-skills` | Apache-2.0 | Router skill; `threejs-scene-setup`, `threejs-materials-lighting`, `threejs-gltf-loading`; `level-design` (key/ability soft-lock checks, one-way doors); `dialogue-systems`, `camera-systems`, `game-feel` (juice stays off the simulation), `save-systems`, `audio-design`, `game-ui-ux`, `performance-optimization`; the `game-loop` playtest workflow | engine-specific Godot/Unity/Roblox skills |
| `CloudAI-X/threejs-skills` | MIT | The 12 vanilla Three.js skills (fundamentals, geometry, materials, lighting, textures, animation, loaders, shaders, postprocessing, interaction, performance, asset pipeline) | **its React Three Fiber skill**. R3F is banned in `coqui-next` (`check:boundaries`) |
| `StarKnightt/world-taste` | MIT | Fixed-camera Playwright check, 0.25× slow-motion stutter check, contact-sheet rubric, builder-and-critic loop (Stage 5) | its WebGPU/TSL starter; we stay on WebGL2 |
| `moh4696/open-3d-skills` | MIT | `site-check` (Chromium + WebKit, three widths, frame time, blank canvas, overflow) and `frame-capture` (virtual-clock 60 fps video) | the rest |
| `microsoft/playwright-cli` (`--skills=agents`) | Apache-2.0 | Token-light CLI browser automation with snapshots saved to disk | `@playwright/mcp` for CI. MCP is for interactive debugging only, `--headless --isolated`, never on a logged-in profile |

Many of these skills are already loaded in Claude Code sessions on this machine (`world-taste`, `site-check`, `frame-capture`, the `threejs-*` and cross-engine skills). Codex and Gemini sessions install them per the pack's README. Installing a pack costs nothing; none of them may call a paid API without Salim's yes.

## 8. Anti-patterns this stack removes

| Anti-pattern | What kills it |
| --- | --- |
| Misspelled or invented room/prop/audio IDs | Generated Zod enums + strict structured output + Ink LIST/EXTERNAL compile + tag linter |
| Key behind its own locked door; leaving mid-quest strands it | Reverse BFS co-reachability (`R \ C = ∅`) + fast-check mid-quest exits and save/reload |
| Hard-coded coordinates; quest code touching meshes | `.glb` extras → room compiler → spatial JSON; `@coqui/world` imports no Three.js |
| Green CI but unclickable on a phone | `window.__GAME_QA__` raycast-vs-visible-mesh audit, `page.clock` stepping, independent critic |
| Heavy WASM in the WebView; builder approves its own build | Pure-TS navcat/three-mesh-bvh/rbush; deterministic CI the builder cannot waive; separate critic and cross-company review |

## 9. Parallel worktrees and merging

- One QF story = one lane = one worktree on `lane/<lane>/<n>`. A subagent edits only its story's lane paths (table in §1) plus `coqui/requests/`.
- A clean git merge can still break imports or runtime behaviour across packages. After any QF story merges, the next story's builder runs the full `coqui-next` checks (`check:types`, `test`, `build`) on fresh `origin/main` before starting.
- Nothing here changes the rules in `AGENTS.md` or `coqui/AGENTS.md`. Where they differ, those pages and Salim's words win.

## 10. Follow-ups outside `lane:docs`

- Mirror the skill into the agents' skill folders (`.claude/skills/quest-qa-gate/SKILL.md`, and `.agents/` for Codex/Gemini), and add a pointer to it from `AGENTS.md`. Request: `coqui/requests/1760-docs-needs-agent-config-quest-qa-gate-skill-mirror.md`. `AGENTS.md` and `.agents/` are owner-locked (CODEOWNERS), so that change needs Salim's approval.
