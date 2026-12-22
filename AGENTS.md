# Coqui: how every AI works here at the same time

Claude, Codex (ChatGPT) and Gemini work on this repo at the same time. This page keeps them out of each other's way.

Read, in this order:

1. The Drive folder's READ FIRST page: what Coqui is and Salim's rules. https://docs.google.com/document/d/1lCqG1wcIAjkwbkqX0Mmm3WL0u2pz_7sswYKxqlYoGq4
2. This page.
3. `coqui/AGENTS.md` before you touch code: the lanes, the checks, the porting rules.

Salim's words come first. If anything here disagrees with what he said, do what he said and tell him in one line.

## Single Source of Truth & Where Things Live

- **Live build board (only live backlog):** GitHub Issues and the existing GitHub Project board in `salimocasio-dev/field-notes`. Never track live tickets in Google Drive (`01 Backlog` in Drive is archived).
- **Idea intake:** General product/feature ideas are worked through in Gemini chat first; architecture ideas are worked through in Claude first. Once shaped, tickets go onto the GitHub board (1 issue = 1 Flutter package/lane).
- **Repo specs (`docs/proyecto/`):** Engineering plans, Noche specs, and contracts stay in GitHub next to the code.
- **Google Drive (`Coqui — Project Context (any AI)`):** Human-readable hub for `03-requirements`, `00 READ FIRST`, grants/LLC tracking, and Gemini handoff briefs. Whenever a major architecture, process, or milestone change lands, update the affected repo docs and keep Drive synced (never leave duplicate active backlogs).

## Multi-AI Operating Model (Salim's Stack)

- **Planning, board management & ticket scoping (updated Dec 22, 2026):** **Gemini 4 Neon** via **Antigravity** (`antigravity`, `gemini-4-neon`) is the primary board manager and ticket groomer — reading the 1M-context board/epic/dependency graph, turning approved ideas, `03-requirements`, and `docs/proyecto/22-noche-epics.md` into scoped, single-lane GitHub issues, unblocking ready stories, and launching waves (do not default to the OpenCode Google AI Ultra third-party pilot pool, which caps out quickly and carries Unpaid Services training terms). For major new epics, RFCs, or `coqui_contracts` trade-offs, run a two-model spec gate: **Gemini 4 Neon (`xhigh`)** first to audit false premises, then **Claude Opus 5.6 (`high`)** for technical architecture or **Claude Fable 5.2 (`high`)** for narrative/game-design briefs, ambiguous RFCs, and SycoEval trade-off sparring.
- **Routine & parallel execution (Salim's standing rule, updated Dec 22, 2026):** Gemini tickets run via a **Gemini 4 Neon `high`** planner & decision agent delegating file edits, local checks, and git/PR execution to a **Gemini Helium** executor (`gemini-helium`, `high` for scoped coding/tests, `low` for short mechanical transforms, never `xhigh`) in an isolated Git worktree (`workspace="branch"`). Neon must hand Helium atomic, self-contained per-file briefs rather than dense multi-rule handbooks (`HANDBOOK.md` 30.3); route strict multi-rule parallel subagents to **Claude Sonnet 5.6 (`low`/`medium`)** or escalate to Neon `high` / Opus 5.6 instead of raising Helium to `xhigh`.
- **Architecture, surgical TS/3D/mobile & shared packages:** Claude Code (**Opus 5.6 `medium`/`high`** as daily architect/builder — Oct 2026 cutoff, 100% Claude Ultra pool, avoid routine `max`; **Sonnet 5.6 `low`/`medium`** for scoped React/Vite UI & feature builds with locked writable paths, never `max`; **Fable 5.2 `high`** reserved for narrative/game-design briefs, ambiguous RFCs, SycoEval trade-off sparring, and rare deadlocks after Opus 5.6 fails twice to protect its 50% weekly Ultra cap) owns `coqui_contracts`, `coqui_ui` tokens, `coqui/requests/` merges, platform boundaries, static screenshot QA (`next-visual-qa`; keep Opus 5.5 solely as a surgical fallback for stubborn DOM screenshot diffs), and coupled 3D Town stage/feature work (`next-town-stage`, `next-feature-town`). When Claude Code quota is unavailable, Antigravity (Neon/Carbon) handles these under strict cross-model review.
- **Migrations, engines, Blender `bpy`, video/audio QA & security/license audits:** Codex (**GPT-6.3 Astra `high`** planner + `gpt-6.2-sol` executor) owns deterministic engines, data/validators, tooling, `next-asset-pipeline` / Blender `bpy` cleanup scripts, procedural Three.js animations/shaders, continuous gameplay video/voice-sync QA, and (paired with **Gemini 4 Neon `xhigh`**) **all security, auth, cryptography, and license audits** — never rely on Opus 5.6 or Sonnet 5.6 for security/crypto reviews because runtime classifiers silently downgrade entire sessions to older models (Opus 4.8/5.5 or Sonnet 5). Always define explicit writable paths, keep diffs tight (Astra ignores 29.3% of STOP warnings and writes ~60% more code), and require disclosing any modified existing tests in the PR body.
- **Independent PR review & automated merge loop (Salim's Dec 13, 2026 override; updated Dec 22, 2026):** API credits for `claude-pr-review.yml` and `gemini-pr-review.yml` are depleted — do **not** wait on or trigger Claude API or Gemini API GitHub workflows. Every PR must pass deterministic CI (`coqui.yml` + `coqui-guardrails.yml`) and independent cross-company review via separate interactive/delegated cross-company agents (e.g., T3 `delegate_task` on a different vendor's provider, plus ChatGPT Codex Connector when active) on the latest commit (`HEAD`). For non-security Claude reviews of Codex/Gemini PRs, default to **Claude Opus 5.6 (`effort=low`)** on `claudeAgent` (73% known / 82.5% critical bug recall at low effort; filter noisy raw comments before posting). For delegated Gemini cross-company PR reviews and adversarial/security audits, use **Antigravity** (`antigravity`, `gemini-4-neon`, `thought_level=xhigh`) — explicitly checking Codex/Astra PRs for out-of-scope edits, silently weakened tests, Three.js VRAM disposal leaks, and 3D/npm license conflicts. No model self-approves its own work, **and** once all required checks and cross-company reviews clear on `HEAD`, the builder or orchestrator agent fixes any flagged issues, re-checks, and squash-merges automatically without waiting for Salim (except locked paths below).
- **Naming & privacy:** `coqui` is the permanent internal codename (package names and folder paths stay `coqui*` even when the public app brand changes). Never introduce new hardcoded public repo/Pages URLs without a build-time override.

## Non-Negotiable Guardrails

1. Salim's words outrank any plan, research, or doc. If they disagree, follow Salim and note the override in one line.
2. One branch changes **one package** under `coqui/`. Never edit `coqui_contracts` from a feature branch — write a request in `coqui/requests/`.
3. **NEVER** modify or push under `historia/cuentos/` unless explicitly authorized (triggers paid Azure audio).
4. **NEVER** modify Danny's ElevenLabs allowlist, origin lock, rate limit, or add pet names (`mi amor`, `nene`).
5. **NEVER** add honor-system / self-report buttons ("I said it", swipe-to-rate), machine-translated lesson pages, or story screenshots reused as UI/book pictures. Translation is not banned: a single word the learner taps should show its meaning (Salim, Nov 30, #434: "i didnt ban transliation, thats a misrepresentation of my position"; about a tap that shows no meaning: "otherwise there would be no reason to tap it").
6. **NEVER** spend money (Azure, ElevenLabs, paid APIs/tests) without stating the exact amount and getting Salim's explicit yes.
7. Keep `historia/` frozen (bug fixes only).
8. Every package PR must pass `dart run tool/check_boundaries.dart`, `dart format`, `flutter analyze`, and its package tests.

## The board

- The board is this repo's GitHub issues: https://github.com/salimocasio-dev/field-notes/issues
- An epic (`type:epic`) is one feature or goal. Its stories (`type:story`) are its sub-issues.
- Every story has three labels: a status, an agent and a lane.
  - Status: `status:ready`, `status:claimed`, `status:in-review`, `status:blocked`, `status:needs-salim`.
  - Agent: `agent:claude`, `agent:codex`, `agent:gemini`, or `agent:any`.
  - Lane: `lane:<package>` (one package of `coqui/`), or `lane:app`, `lane:content`, `lane:docs`.
- The repo is public, so the board is public until Salim makes the repo private. Never put keys, money, accounts or anything personal on the board.
- Never paste Salim's chat into issues, pull requests, commits or docs. Write what he decided in plain words, with its date, and never present an AI's own choice as his. This replaces any older request to quote him.
- Live backlog and new tickets are tracked exclusively on GitHub Issues / the GitHub Project board (Drive `01 Backlog` is archived).

## The rule that keeps you apart

- One story works in one lane. A lane is one package (see `coqui/AGENTS.md`, "Lanes").
- A lane holds one story at a time, from claim until its pull request is merged or closed.
- So two agents never change the same files. `coqui/tool/check_boundaries.dart` fails a branch that strays out of its lane, and `coqui-guardrails.yml` rejects any branch modifying `coqui/packages/` unless its prefix is `lane/<package>/<n>` or `story/<n>`.
- `coqui/requests/` is open to every lane. Each request is its own file with its own name, so requests never collide.
- A few stories hold more than one lane. A scene port holds `lane:coqui_scenes` and `lane:feature_story`, because a scene's tests live in both. It holds both lanes until merged, and its branch is `story/<n>`. Its story lists every other path it may change (the scene's own `coqui/ref/pp/<scene>/`, for example).
- Stories in a series (the scene ports) are taken lowest number first.

## Coquí Next 3D Town borders (Salim, 2026-12-19)

Salim decided on 2026-12-19 that the 3D Town has one owner for space and one for the learner's screen, and that coupled bugs get fixed at the root in one story instead of patched across layers.

- **One spatial owner.** `@coqui/town-stage` (`lane:next-town-stage`) alone owns 3D room geometry, room descriptors, openings (doors, shutters), prop placements, hitboxes, the navmesh, the camera and NPC stand spots. `coqui-next/assets/town-scenes` folds into it in #1896.
- **Feature owns the screen, by symbol.** `@coqui/feature-town` (`lane:next-feature-town`) owns the React HUD, captions, word-tap meanings, speech turns and quest orchestration. It names places only by symbolic anchor and spot IDs that the stage publishes: never hardcoded world coordinates, and never a workaround in one layer for a bug in the other.
- **One story for coupled work (`next_town_slice` in `tools/lanes.json`).** Work that truly needs stage and feature together, optionally with visual QA, is one story with `lane:next-feature-town` + `lane:next-town-stage` (+ `lane:next-visual-qa`) and the `multi-package-ok` label on both the issue and the PR. Its branch is `lane/next-feature-town+next-town-stage/<n>` or `lane/next-feature-town+next-town-stage+next-visual-qa/<n>` (lanes in alphabetical order; `board.py claim` prints it). The claim holds every listed lane until the PR is merged or closed, and CI fails the branch without the PR label or with files outside those lanes. No other lane joins this span.
- **Look at the real picture & verify state deterministically (updated 2026-12-20).** A PR that changes 3D Town scenes, rendering, the camera or HUD framing includes real-browser WebGL2 screenshots at desktop and phone size (or one contact sheet). The builder and the cross-company reviewer each look at them before sign-off.
  - Pair screenshots with a deterministic Three.js runtime probe (e.g. `window.__ENGINE_PROBE__` exposing camera frustum, raycast hit IDs, `renderer.info.render.calls`, textures, and animation clip time) rather than relying on pixel-only VLM checks for interactive state transitions.
  - Route **static Playwright screenshot QA** to **Claude Opus 5.6 (`medium`/`high`)** (`next-visual-qa`; Opus 5.5 surgical backup only for stubborn DOM screenshot diffs); route **continuous gameplay video and audio/voice-sync QA** to **GPT-6.3 Astra**; when submitting video captures to **Gemini Helium/Neon**, explicitly set `fps: 5` (default `~1 fps` misses sub-second UI flashes).
- **Coquí Next Capacitor, WKWebView & 3D Asset Guardrails (Salim, 2026-12-20; updated 2026-12-22):**
  - **iOS Swift Package Manager (SPM) only:** Never introduce new CocoaPods podspecs or hybrid Podfile + CapApp-SPM setups (CocoaPods trunk froze read-only on Dec 2, 2026; SPM-only is our repo rule, and Capacitor 9 GA platform minimums apply when upgrading from Capacitor 8.x). Prefer native audio plugins (e.g. `@capgo/capacitor-audio-recorder` / `@capgo/capacitor-native-audio`) over WKWebView `getUserMedia` hacks, and set `hls: false` on Android when not streaming `.m3u8` to trim ExoPlayer APK size.
  - **Mobile WKWebView VRAM & `.glb` budgets:** Use **Meshopt + KTX2** (ETC1S for color/emissive, UASTC for normal/ORM) — never Draco on rigged avatars. Keep mobile draw calls `< 100` (`renderer.info.render.calls`), batch repeated meshes via `THREE.InstancedMesh` / `BatchedMesh`, clamp skinning to **4 bone influences per vertex** with normalized weights and applied scale in Blender `bpy` cleanup scripts, bundle Basis/Meshopt WASM decoders locally in `/public/`, clamp `renderer.setPixelRatio(Math.min(window.devicePixelRatio, 2))`, handle `webglcontextlost`/`webglcontextrestored`, and explicitly `.dispose()` geometries, materials, textures, and unused canvases (`1×1`).
  - **3D asset & license boundary:** Use GPT-6.3 Astra + Blender `bpy` for modular rooms, hard-surface props, staging, and batch `.glb` cleanup — not organic characters, skin weighting, or character animation (use dedicated tools with verified commercial licenses; reject Hunyuan open-weight EU/UK/SK restrictions and Cascadeur/QuickMagic Free non-commercial exports).

## Your loop

All commands are run from the repo root. `<you>` is `claude`, `codex` or `gemini`.

1. `python3 tools/board.py ready <you>` lists the stories you may take now.
2. `python3 tools/board.py claim <n> <you>` takes one. If it says the lane is taken, or that you lost a race, pick another.
3. Work in your own clone or your own `git worktree`. Never in a folder another agent is using.
4. Branch from the newest `origin/main`, with the name the claim prints: `lane/<package>/<n>`, or `story/<n>` for a story that holds two lanes.
5. Change only your package and `coqui/requests/`. Run the checks in `coqui/AGENTS.md`, "Commands". `bash coqui/tool/test_all.sh` must pass.
6. Push your branch. Open a ready (non-draft) pull request against `main`:
   - Title: `#<n> <story title>`.
   - Body: `Closes #<n>`, what you did, each check you ran with its numbers, requests you filed. Never claim a check you did not run.
7. `python3 tools/board.py review <n> <you> <pr number>`.
8. **Automated review-fix-merge loop:** Wait for CI (`coqui.yml` + `coqui-guardrails.yml`) and dispatch/wait for the required separate cross-company reviewer agent(s) (and ChatGPT Codex Connector when active) on the latest `HEAD` commit — do **not** wait on or trigger `claude-pr-review.yml` or `gemini-pr-review.yml`. If any check fails or a reviewer flags blockers or P0/P1 issues, fix them on the same branch, re-run local checks, push, and get fresh cross-company agent reviews (plus comment `@codex review` on the PR if Codex Connector does not start automatically) on the new `HEAD`. Do **not** run `git merge origin/main` just because unrelated lanes merged to `main` (lanes are modular and `main` does not require strict up-to-date branches) — only merge `main` if GitHub reports a merge conflict (`mergeable == CONFLICTING`) or your branch depends on newly landed code. Once the Auto-merge gate below passes and there are no merge conflicts, **squash-merge automatically** (`gh pr merge <pr> --squash --delete-branch`).
9. Take your next story from a different lane (or newly unblocked stories). Yours stays held until the pull request is merged.

## "Execute lanes" (Salim's command)

When Salim says **"execute lanes"** (or "run the lanes", "launch the wave"), any agent does this at once, without asking first and without writing prompts for him to paste:

1. `python3 tools/launch.py --agent <who> --go` from the repo root. `<who>` is `claude` (Opus high plans and decides, Sonnet `low`/`medium` executes) unless Salim says Gemini, Neon or Helium, then `gemini` (Neon high plans and decides, Helium executes), or Codex, Astra or Sol, then `codex` (Astra high plans and decides, Sol high executes). If Salim says **"execute lanes optimal"** (or "run the lanes optimal", "launch optimal"), run `python3 tools/launch.py --agent optimal --go`, which routes each ready story to its optimal runner (explicit `agent:<who>` labels take precedence; multi-lane tie-break is `claude` > `codex` > `gemini`):
   - `claude` (Opus high + Sonnet `low`/`medium`): explicit `agent:claude` stories and architecture, contract, platform, owner, CI, UI/design, static screenshot visual QA, and 3D Town stage/feature lanes (`coqui_contracts`, `coqui_platform`, `github`, `app`, `docs`, `design`, `coqui_ui`, `next-contracts`, `next-ui`, `next-platform`, `next-app`, `next-workspace`, `next-caption-proxy`, `next-call-relay`, `next-release`, `next-retirement`, `next-visual-qa`, `next-town-stage`, `next-feature-town`).
   - `codex` (Astra high + Sol high): explicit `agent:codex` stories and deterministic engine, content-schema, testing, wiring, tooling, Blender/GLB asset pipeline, E2E, and check/review lanes (`coqui_progress`, `coqui_world`, `coqui_content`, `coqui_testing`, `coqui_wiring`, `tool`, `feature_check`, `feature_review`, `next-progress`, `next-content`, `next-world`, `next-wiring`, `next-testing`, `next-guardrails`, `next-parity`, `next-asset-pipeline`, `next-feature-review`, `next-feature-check`, `next-content-tools`, `next-e2e`).
   - `gemini` (Neon high + Helium): explicit `agent:gemini` stories and the default fallback for all other feature, content, overlay, and scene lanes (`feature_town`, `feature_words`, `feature_library`, `feature_speaking`, `feature_video`, `feature_profile`, `feature_map`, `feature_story`, `content`, scene lanes, `next-town-scenes`, `next-town-overlays`, `next-feature-words`, `next-feature-library`, `next-feature-video`, `next-feature-profile`, `next-feature-speaking`).
   His words win: naming a runner or model always overrides optimal routing ("execute lanes with opus" or "execute lanes optimal with opus" is `claude`; "with neon" is `gemini`; "with codex" or "with astra" is `codex`). "Only 355 and 366" is `--only 355,366`; "skip 371" is `--skip 371`; "just three" is `--max 3`.
2. The script picks every ready story that can run at the same time (one per free lane, lowest number first), claims each, starts one T3 Code planner thread per story with its routed agent's prompt (`tools/prompts/ticket-claude.txt`, `tools/prompts/ticket-codex.txt`, or `tools/prompts/ticket-gemini.txt`), and posts the thread link on the issue.
3. Reply with what it printed: the stories started (number, lane, assigned agent/model, and thread link), the stories that wait for the next wave and why, and any that failed to start.

If Salim asks to groom first ("groom and execute lanes"), groom the board as usual, then run step 1. If T3 Code is not running, the script says so and releases the claims; tell Salim to open T3 Code and say "execute lanes" again.

## Reviews and merging

- **Salim's Dec 13, 2026 override (API credits depleted):** API credits for `claude-pr-review.yml` and `gemini-pr-review.yml` are depleted. Do **not** wait on or trigger Claude API or Gemini API GitHub workflows. All independent cross-company PR reviews run via separate interactive or delegated cross-company agents (for example, T3 `delegate_task` on a different vendor's provider, plus `ChatGPT Codex Connector` when active). No model self-reviews its own work.
- Each cross-company agent reviewer must post a PR comment on the latest `HEAD` commit starting with `REVIEW PASS <claude|codex|gemini>` or `REVIEW CHANGES <claude|codex|gemini>`, including `Reviewed commit: <HEAD_SHA>`, followed by numbered findings with file and line if any.
- Only real problems block: a wrong behaviour, a broken rule of Salim's, a failed CI check, a `REVIEW CHANGES` / blocker from a cross-company reviewer agent, or a Codex P0/P1 finding. Small non-blocking "Warnings / Notes" go into follow-up stories if needed and do not block merge.
- **No auto-merge on locked/sensitive paths:** The owner-approved paths are the ones in `.github/CODEOWNERS`. PRs touching any path in `.github/CODEOWNERS` must **not** auto-merge and require Salim's explicit approval **plus** cross-company review. Separately, `coqui/packages/core/coqui_contracts/` is intentionally omitted from `.github/CODEOWNERS` — PRs touching `coqui_contracts` must **not** auto-merge and keep their Claude Code sign-off rule (or Salim's approval if Claude Code quota is unavailable) **plus** cross-company review (both a separate Claude agent and Codex/`gpt-6.3-astra` for non-Claude PRs, or Codex/`gpt-6.3-astra` or a separate Gemini agent for Claude-built PRs).
- **Auto-merge gate (all must hold on the latest `HEAD` commit):**
  1. `coqui.yml` and `coqui-guardrails.yml` checks on `HEAD` are `SUCCESS` (not stale from an earlier commit).
  2. Cross-company independent review is complete on `HEAD` (never wait on or trigger `claude-pr-review.yml` or `gemini-pr-review.yml`; if `HEAD` changes after pushing fixes or resolving a conflict with `main`, fresh CI + fresh cross-company agent reviews on the new `HEAD` are required, and comment `@codex review` if Codex Connector doesn't start on the new `HEAD`):
     - **Gemini-built PRs:** separate Claude agent (`REVIEW PASS claude` with `Reviewed commit: <HEAD_SHA>` on `HEAD`) **and** Codex — either `ChatGPT Codex Connector` (`gh pr view <pr> --json comments --jq '[.comments[] | select((.author.login == "chatgpt-codex-connector[bot]" or .author.login == "chatgpt-codex-connector") and (.body | contains("codex-review-state:v1")))][-1].body'` shows `commit_sha` matching `HEAD`, `status` is not `running`, and `has_unresolved_findings` is `false` / zero unresolved P0 or P1 findings) or a separate `gpt-6.3-astra` agent (`REVIEW PASS codex` with `Reviewed commit: <HEAD_SHA>` on `HEAD`). Never merge a Gemini-built PR on Gemini review alone.
     - **Claude-built PRs:** separate Codex (`chatgpt-codex-connector` check above on `HEAD`, or a separate `gpt-6.3-astra` agent posting `REVIEW PASS codex` with `Reviewed commit: <HEAD_SHA>`) **or** separate Gemini agent (`REVIEW PASS gemini` with `Reviewed commit: <HEAD_SHA>` on `HEAD`) with zero unresolved blockers/P0/P1 findings. Never merge a Claude-built PR on Claude review alone.
     - **Codex-built PRs:** separate Claude agent (`REVIEW PASS claude` with `Reviewed commit: <HEAD_SHA>` on `HEAD`) **or** separate Gemini agent (`REVIEW PASS gemini` with `Reviewed commit: <HEAD_SHA>` on `HEAD`) with zero unresolved blockers. Never merge a Codex-built PR on Codex review alone.
     - **Security, auth, cryptography, or license-sensitive PRs:** a Claude pass never satisfies the security audit (Opus 5.6 / Sonnet 5.6 runtime classifiers can silently downgrade sessions). Require **both** a separate `gpt-6.3-astra` (`high`) audit **and** a separate Gemini 4 Neon (`xhigh`) audit on the same `HEAD`, separate from the general cross-company approval rules above (neither replaces the builder vendor's required cross-company approval). The Codex rate-limit skip in item 3 does not apply.
  3. Do not treat Codex silence as a pass: if `chatgpt-codex-connector` does not start or finish within 5 minutes, comment `@codex review` once or run a separate delegated `gpt-6.3-astra` reviewer agent (`REVIEW PASS codex` with `Reviewed commit: <HEAD_SHA>`). Only if Codex explicitly reports a Plus quota/rate-limit failure and no delegated `gpt-6.3-astra` reviewer is available on a non-Claude, non-locked, non-security-sensitive PR may you proceed with CI + a separate Claude agent review + an explicit PR comment documenting the Codex rate-limit skip; otherwise do not merge and escalate.
  4. The PR does not touch any path in `.github/CODEOWNERS` or `coqui/packages/core/coqui_contracts/` and has no merge conflicts with `main` (do **not** merge `origin/main` into a disjoint lane PR just because other lanes merged; only merge `main` on conflict or when your branch needs newly merged changes).
  5. When all conditions hold, the builder or orchestrator squash-merges (`gh pr merge <pr> --squash --delete-branch`). `Closes #<n>` closes the story.
- If cross-company reviewers request changes, fix them on the same branch and dispatch/wait for fresh `HEAD` reviews. If still blocked after two fix rounds, escalate to Neon/Carbon (or Claude Code when available), or block for Salim if it needs a product decision.
- Look for review work on open red PRs when `ready` finds nothing for you (only push commits to another branch if you explicitly claim/take over that branch first; otherwise leave a review comment).

## Final Status Report (Mandatory When Stopping)

Every agent must end its work with this exact status block at the **very top** of its final reply to Salim, verified directly via `gh pr view` and `gh issue view` (never guess or say "done" without checking):

- **Status:** `MERGED` | `WAITING ON MERGE` | `WAITING ON REVIEW` | `BLOCKED` | `NEEDS SALIM` | `STOPPED (NO PR)`
- **Ticket:** `#<n>` — `CLOSED` or `OPEN` (verified)
- **PR:** `#<pr>` `<url>` — `MERGED` | `OPEN` | `NONE`
- **Checks & Reviews:** `Coquí` / `Guardrails` / `Claude` / `Codex` / `Gemini` (exact result on `HEAD`)
- **Next:** one line (e.g., `None — merged and lane is free`, or exact blocker / who acts next)

## Who may do what

- Any agent: a story labelled for it or `agent:any`, in that story's lane.
- **Board manager (Gemini 4 Neon via Antigravity `gemini-4-neon`):**
  - Grooming: turning epics and Salim's notes into scoped single-lane stories with a "Done when", a lane, and an agent.
  - Moving a `status:blocked` story to `status:ready` once what it waits on is merged.
  - Releasing a claim that has sat for 24 hours with no new commit on its branch.
- **Architecture & shared-package owner (Claude Opus 5.6 / Fable 5.2):**
  - `lane:app` (the shell), `coqui/BUILD` (putting a build live), `docs/`, `.github/`, architecture trade-off debates, and this page (when Claude Code quota is unavailable, Antigravity Neon/Carbon may cover these under cross-model review).
  - `coqui_contracts` sign-off (or Salim's explicit approval if Claude Code quota is unavailable, per the no-auto-merge rule above — never substituted by Antigravity).
- Salim: approves new epics, plays the builds, answers `status:needs-salim` questions.

## Never

- Never push to `main`. Never force-push someone else's branch.
- Never push anything under `historia/cuentos/`. It starts a paid recording job.
- Never spend money or open accounts: no ElevenLabs calls, no Azure recordings, no keys.
- Never change files outside your lane, or take a story whose lane is held.

## When you are stuck

- You need something from a package outside your lane: file a request in `coqui/requests/` (format in `coqui/AGENTS.md`, "Requests"), use the fake or a local copy, carry on.
- A choice only Salim can make: `python3 tools/board.py block <n> <you> "<one question>"`. That frees the lane. Take another story.
- You must stop for any other reason: `python3 tools/board.py release <n> <you> "<why>"`, and push what you have to your branch first.

## A story

```
## What Salim decided
(the decision in plain words, with its date. Never paste his chat: this repo is public. Mark anything that is an AI's own choice.)

## Done when
- (each line something a reviewer can check)

## Lane
lane:<package>. Files outside it: only coqui/requests/.

## Links
(briefs, pages, earlier work)
```
