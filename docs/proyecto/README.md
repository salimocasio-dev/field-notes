# Coquí project pages

> **Current workflow (Nov 24, 2026):** Read root `AGENTS.md` and `coqui/AGENTS.md` first. The single live build board is GitHub Issues / the GitHub Project board (not Drive `01 Backlog`). See `docs/proyecto/DRIVE_SYNC_PENDING.md` for Drive mirror edits.

Copies of the claude.ai Project "Coqui - Language Learning App" pages, so any session (Claude Code included) can read them.
Start with 00-start-here.md. 01-plan, 02-all-40-scenes and 06-stories-1-3-game are tabs of the plan doc: https://claude.ai/artifact/DAUEyjyynrQe5x1uZRFKcJ
A session that changes the build updates 00 and 08 here (and in the Project, if it can reach it).
The move to Flutter (Nov 19 2026): 14-flutter-handoff.md is the first message for the session that runs it; 11-flutter-plan, 12-flutter-contracts, 13-flutter-orders, 11-pixel-engine and pixel/ are its pages. 11-pixel-engine is superseded (Dec 13, 2026): the Town draws with smooth 60 fps GPU Flutter `Canvas` rendering (Epic #1393, page 34 §0.7).
The bigger story frame and many views per scene (Nov 29 2026, #397): 26-story-frame.md, with its mock-ups in frame/.
The fort check, A1's final check (Nov 30 2026, #42): `27-fort-check.md` (deprecated and replaced by `33-cefr-test-formats.md`).
Real CEFR test formats — level check (SIELE Global) and stage exams (DELE A1/A2/B1) (Dec 2 2026): `33-cefr-test-formats.md`, with level-check and stage-exam boards in `noche/`.
Writing a story (Nov 20 2026): 16-story-kit.md and the sheet for the scene in kit/ are all a writer reads. The checker and the sheet maker are historia/tools/revisa_cuento.py and hojas_escena.py.
YouTube playlists, transcripts, the 1-line kill switch, the speech-to-text comparison and the permission ledger (Dec 1 2026, #506): 29-youtube-playlists-transcripts.md. Informs #511.
Town Cast Bible & Gemini 3.8 Flash TTS Voice Design Registry — 30 dialect-neutral cast voices (es-PR default + es-419 add-on, FR, AR), Meshy recipes, 45 PR lexical confirms, and batch cost estimate (Dec 1 2026, #538): 31-town-cast-voices.md.
Town v1 Room-by-Room Game Design, Cast Placement, Interactive Loop & Visual Shot List — Day 1 family-house A1 Kid + Mamá loop and Dec 5 redesign decisions (§0), 26-NPC room/time schedule (`<= 2` per interior), 3D GPU `Canvas` rendering (smooth 60 fps, Dec 13 2026, §0.7) + HD Meshy sprite placement across 11 v1 rooms & Town Map, and anti-slop PR gate (Dec 3 2026, #759): 34-town-v1-game-design.md.
Waiting for Salim's yes (Dec 3 2026, #799):
- 35-level-check-review.md: the four rules we added to the level check, in plain English, and the price of the 31 test recordings. #696 waits for it.
- 36-town-calls.md: calls with Danny designed from the beginning around the Town. Replaces the Classic-place calls (#3).
- 37-llm-generation.md: stories, goal packs and word pictures made by a language model (Dec 3, brought up to date Dec 8 2026, #1206). Model, exact prices read Dec 8, limits, where the key lives, what the learner sees while waiting and when it fails, the build stories, and one yes/no for Salim (#788).

The offline Spanish dictionary for word meanings (Dec 6 2026, #958): 38-offline-dictionary.md. Source (English Wiktionary, CC BY-SA 4.0), licence, which words, size, the file and its tool, the lookup, and the stories #1025 to #1031 and #959.

One name per word and one backup file (Dec 8 2026, #1205): 40-word-names-and-backup.md. The saved name of every word (never a Town item id), merging old records on phones, the one backup file for Move my progress and Start over, and the build stories #1233 to #1244.

Voiced Dynamic Town Quests on `coqui-next` (Dec 13–15, updated Dec 20, 2026, Epic #1945, #1946): 41-dynamic-town-quests.md. Unified progress record across the whole app, on-device deterministic `QuestSkeleton` + 1-pass delimited-text render, static runtime wire schema, swappable voice config, atomic IndexedDB clip cache, Google Cloud Run + Firestore + Firebase Auth backend, Dec 20 daily Town streak credit ruling, and revised Gate A (`<= $0.270`) / Gate B approval gates.

Juan calls on our own pipeline (Dec 17, reconciled Dec 20, 2026, Epic #1944, #1946): 42-coqui-voice-calls.md. Server-owned Spanish A1 call pipeline on `coqui-next/services/call-relay/` (`/v1/call/ws`), `<2 ms` deterministic turn/picture gate fixing the three Dec 17 bugs, warm single Scribe v3 Live session, Gemini 3.5 Flash-Lite (`thinking_level: "minimal"`, 550-token CQRS projection), ElevenLabs `eleven_v4_turbo` pricing (~$0.059–$0.079/call uncached), and pending paid latency/STT/Gate D1 checks.

Quest Factory — the 7-tool quest verification stack (Dec 17, updated Dec 20, 2026, Epic #1758, #1760, #1946): 43-quest-factory.md. The 7 tools, the `pnpm verify:quest <questId>` two-loop self-heal workflow, cross-provider Zod v4 structured-output rules (plus the offline vs. live static runtime schema split), three-mesh-bvh gotchas, `@coqui/world` determinism & full-world DST rules (canonical proof key `#1947`/`#1948` and snapshot-tail equivalence `#1950`/`#1956`, tracked under Living 3D Town Spine Epic `#1943`), and curated agent skills. The agent skill that applies it is quest-factory/quest-qa-gate/SKILL.md.
