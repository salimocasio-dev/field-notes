# 34. Town v1 Room-by-Room Game Design, Cast Placement, Interactive Loop & Visual Shot List

- **Story:** `#759` (`lane:docs`)
- **Parent Epic:** `#517` (`T5 — Playable Town v1`)
- **Updated:** `#934` (Dec 5, 2026 — Salim's Town redesign decisions, §0; parent epics `#517`, `#785`)
- **Updated:** `#1394` (Dec 13, 2026 — rendering: smooth 60 fps GPU Flutter `Canvas` replaces the pixel engine, §0.7; parent epic `#1393`)
- **Feeds:** `#757` (`feature_town` 3D rooms), `#758` (`feature_town` 3D Town Map), `content/town/es/` room/NPC placement cleanup, `coqui_contracts`/`coqui_world` schedule gating, and `feature_town` gameplay
- **Reconciled Against:**
  - [`docs/proyecto/32-a1-in-town-spec.md`](32-a1-in-town-spec.md)
  - [`docs/proyecto/31-town-cast-voices.md`](31-town-cast-voices.md)
  - [`content/town/es/town_layout.json`](../../content/town/es/town_layout.json)
  - [`content/town/es/npcs.json`](../../content/town/es/npcs.json)
  - [`content/town/es/rooms/*.json`](../../content/town/es/rooms/)
  - [`coqui/packages/core/coqui_contracts/lib/src/town.dart`](../../coqui/packages/core/coqui_contracts/lib/src/town.dart)
  - `coqui/packages/features/feature_town/` GPU `Canvas` room, map and creator painters (`#1398`, `#1399`, `#1400`; `coqui_pixel` is being removed, `#1403`)
  - [`coqui/packages/core/coqui_scenes/`](../../coqui/packages/core/coqui_scenes/) (`ColmadoDentro`, `CasaBase`, `CocinaK` visual quality bar — zero runtime import of `coqui_scenes`)
  - `/Users/salimocasio/coqui-qwen/town-assets/baked/manifest.json` (`137` baked assets: `14` bodies, `10` hair, `14` accessories, `79` props, `8` exteriors, `7` vehicles, `5` animals)
  - Contract fields from section 2.1 (added in #760): [`coqui/packages/core/coqui_contracts/lib/src/town.dart`](../../coqui/packages/core/coqui_contracts/lib/src/town.dart)

> **Salim's Words (`#759`, Verbatim):**
> - `"wtf is this town. is this even built on the engine? wtf is this"`
> - `"Was the came design i saw provisional too? because it was basically all the character at once packed into a room. it made zero sense"`
> - `"yes and make sure they actualy design a game and dont give me this bullshit again."`

> [!CAUTION]
> **Standing Non-Negotiable Guardrails:**
> - **Spend:** every paid call needs Salim's yes to its exact figure. Approved: Wave 1 Town voice recording up to `$1.00` cumulative (Dec 5, §0.5); `$0.2962` already spent on the first 860 clips. Zero Voice Design, Azure, ElevenLabs, or Meshy credit calls. (Re-drawing the Meshy models we already have costs `$0`.)
> - **`historia/cuentos/` untouched:** Never modify or push under `historia/cuentos/`.
> - **Zero pet names:** `mi amor`, `nene`, `nena`, and `cariño` are strictly forbidden across all cast lines and prompts.
> - **Zero honor-system buttons:** No self-report buttons ("I said it", swipe-to-rate).
> - **Zero machine-translated lesson pages:** No machine-translated lesson pages or English translation walls on Town screens (max **1 due word per graded line**; on-demand single-word tap audio/meaning preserved per root `AGENTS.md` / `#434`).
> - **Zero numeric need meters/counters on Town HUD:** Needs show as compact wordless `TownNeedBadge`s, only when actionable (§0.2).
> - **French (`content/town/fr/`) & Arabic (`content/town/ar/`) proof packs untouched:** All new `TownNpc` schedule/sprite fields and `TownRoomDoorway` fields are optional and backwards-compatible when omitted.
> - **Zero `coqui_scenes` runtime dependency:** `feature_town` draws rooms, the Town Map and the Character Creator directly on Flutter's GPU `Canvas` (§0.7) with the existing HD sprite packs (`128×128` angled props, `144×192` angled characters) and never imports `coqui_scenes` or `SceneSheet` (nor `coqui_pixel`, once `#1400` lands).

---

## 0. Dec 5, 2026 Town Redesign Decisions (Override Any Older Text on This Page)

> **Salim's Words (Dec 5, 2026 playtest, Verbatim):**
> - HUD: `"one is the UI itself. I don't see the point of have a day/night button, the headphone icon which I don't even know what it doesn't. A review button again I don't know what it does."`
> - Captions: `"The subtitles are enormous and obnoxious especially because the sentences are way to fucking long for beginner A1."`
> - Needs: `"A need indicate make sense because the game is open ending so without it theres no way to know what to do. but whatever need indicators were already there we either missing or not clear at all."`
> - Bed: `"you can also sleep anytime. its not the serious. mama just puts him to bed when he gets tired. aint that complicated."`
> - Toddler talk: `"the scafold is stupid. every word is new in the beginning. the the way we did it in classic is we made it impossible for someone to give the wrong answer. thats the same thing we do with kids. we say "Can you give me the red crayon?" while handing them the red crayon."`
> - Context words: `"Those words were taught with context. It's not that complicated. Mom enters the room hola Abuela hola como estas."`
> - Lines: `"Clips are stupid cheap. So I should have PLENTY of lines. theres no reason to have a shortage of lines. there should be multiple variations. it should feel like actual characters talking, not robots"`
> - Budget: `"800 lines sounds light. i approve as many lines as needed up to $1 to do this right."`
> - Camera: `"I think a camera that changes perspective depending on your position in the room makes the most sense so you can see things the best."`
> - Camera: `"Our engine is 3d. so 2.5 or something to make this possible should be easy. follows, moves in, turns"`
> - Models: `"it doesnt make sense that theres a limitation with my meshy models when they are liteterally 3d models"`
>
> Not a quote: Salim picked "Day 1 is the family house" (page 32's `75%` gate, not this page's old five-minute tour), and approved the recommendation "4 corner views + follow + 2 whole-number zooms first, benchmark a live smooth turn on the kitchen before deciding" (`"1: good with you rec"`).

### 0.1 Day 1 Is the Family House

- The old five-minute tour (Town map → colmado → plaza → home) is dropped.
- Day 1: the kid starts in `family_house_front` with Mamá. Day 1 teaching happens in `family_house_front`, `family_house_living` and `family_house_patio` (Stage A1-1, page 32 §3.2).
- Other Town places open as the words before them are learned: page 32 §1.1 / §2.4, `>= 75%` of the previous stage's core words `met`.
- Places not open yet show as closed on the Town Map (§3.3). The map button stays.
- Inside the house no door is locked. All six `family_house` rooms are walkable from Day 1 (the kid must reach the bed any time, §0.3). The stage order decides what Mamá teaches next, not which door opens. Planner decision (`#934`), from Salim's bed quote above.

### 0.2 Clean Screen and Need Badges (built by `#935`)

- Over the room, Town draws only: one round, icon-only `Town map` button at the top start corner (top-left in left-to-right languages; directional `topStart` so Arabic mirrors it); the room title, shown about 2 s on entry while Mamá says it, then faded; compact `TownNeedBadge` need badges; the caption. Shell pills and the floating `NocheTabBar` are untouched. The items gear (A2 home), the A2 scheduled-visit banner and the hidden grow-up pill are untouched.
- Deleted: the Morning pill, the moon/Sleep button, the duplicate bottom Map pill, the invisible bottom band, the map-exit rectangle over the porch floor, and the floating Review pill whenever a companion is present. Review stays only when the pack has no companion (today `fr`/`ar`). Instead of Review, due words come first when the kid enters a room that has them.
- **Need badge:** shown only when a need is due AND at least one due word in that need area has a real tap target in an open room. Tapping it makes Mamá guide the kid there (lighting the door arrow when the target is in another room). No numbers or meters.
- **Caption:** one line that hugs its words, never more than 2 rows (a test fails a 3rd row at 360 px width), centred just above the `NocheTabBar`, no separate name row (a tiny inline name only when two people can speak in the room), fades about 2.5 s after the voice ends. Tapping Mamá replays the line; there is no Repeat button. Tapping a single Spanish word still shows its meaning (`#434`).
- **Quiet (mic-off) toggle:** shown only beside the mic during a speaking turn. Never on an idle room.

### 0.3 Bed and Sleep

- First tap on the bed names it ("la cama") like any other thing.
- A second tap sleeps (`SleepAtHome`) any time. When the kid is tired, Mamá takes him to the bedroom and puts him to bed herself. There is no sleep button.

### 0.4 Mamá Talks Like a Parent to a Toddler

- Short, warm, natural Spanish, the way a parent talks to a toddler. Every word is new at first: no "already known words" scaffold allowlist, no one-new-word-per-line rule, no per-line word cap.
- Every first encounter is impossible to get wrong: Mamá walks to the thing, kneels and points, the thing bounces while she names it ("Mira. La silla."). When she asks for it, she shows it at the same time, like asking "Can you give me the red crayon?" while handing it over (Salim's toddler-talk quote above).
- Mamá leads, she does not trail: she walks to the next thing or door and the kid follows. If the kid wanders, she follows and names whatever is tapped. After about 10 s idle: "Ven." and the next thing glows.
- Words that are not objects (`hola`, `gracias`, `ven`, `sí`, `yo`, `tú`, …) are taught in real moments, as in the classic course: Mamá walks into the kitchen and says "¡Hola, Abuela! ¿Cómo estás?"; she calls "Ven" and the kid walks over; "Abre la puerta" and the kid taps the door. Never flashcard pop-ups or quiz buttons.
- Still true: one thing is asked at a time (max 1 due word per graded line); never the same sentence twice in a row; zero pet names; free taps are untracked and never penalised.

### 0.5 A Rich Line Bank, Up to `$1.00`

- Every line is recorded whole, in the voice of the character who says it. Never stitched.
- Many natural variations per moment for each family voice: Mamá, Papá, Abuela, Abuelo, Hermana and Coquí. Every object tap says the name in the voice of someone in the room.
- **Picking:** each pool plays through like a shuffled deck before a line returns; never the same line back to back. A line whose clip is not recorded yet is skipped, never shown silent. Subtitle text matches clip text.
- Audio preload is scoped to the current room and the speakers in it, so phone memory stays bounded (`#931`).
- **Budget:** Salim approved up to `$1.00` cumulative for Wave 1 (the budget quote above). `$0.2962` is spent; about `$0.70` is left. The recorder refuses any run that would cross `$1.00` (`#932`, `#933`). The line list and exact figure go to Salim before each recording run. The Gemini batch price doubles on Jan 1, 2027, so record before Dec 31, 2026.

### 0.6 Real 3D Rooms, Solid Furniture, Walk-Through Doors

- **One camera for every room:** the angled corner view of the 3D Town Map (two walls meeting at the back corner), drawn on Flutter's GPU `Canvas` (§0.7). It replaces the front-cut camera wherever this page says front-cut.
- **First build, proved on the kitchen:** 4 corner views + a camera that follows the kid + 2 zoom steps (the close step when the kid stands at a thing or Mamá shows one). The view is chosen from where the kid stands and changes with a short fade only after the kid has crossed well past the middle, so it never flickers. Proof for Salim on his phone: pictures from each corner at both zoom steps plus a short screen recording of a turn, before any other room. A live smooth turn is benchmarked on the kitchen before deciding between smooth turning and quarter-turn steps.
- **Meshy models are real 3D:** furniture uses the HD angled pictures made from the models' 3D data (one per corner view), so tops and sides show, not flattened at fixed angles. Bigger props, soft shadows, smooth scaling (§0.7). `$0`, no Meshy credits. Characters use pictures at eight angles until their skeleton and walk motion reach the app.
- **Taps:** things and doors are hit-tested against their projected 3D bounding box, front to back. Floor unprojection is used only to walk on empty floor.
- **Collision:** each prop has a real footprint on the floor; path-finding runs on a floor grid around footprints; tapping a thing walks the kid to the free spot in front of it. Every tappable thing and every door is reachable, and no spawn or spot is inside a footprint.
- **Doors:** walking into a door goes through it; tapping a door walks the kid there and through; the kid arrives at the matching door of the next room. Each door has a small sign: an icon plus its Spanish name. A floor arrow shows only on the door Mamá is leading to. The front gate is the way to the map. No invisible exits.
- **Where the floor plan lives** (Planner decision, `#934`): footprints, wall planes and door positions in floor coordinates live in Dart (`feature_town` room specs, path-finding and camera; the path-finding and camera code moves from `coqui_pixel` into `feature_town` in `#1400`). Room JSON keeps ids and metadata. No `coqui_contracts` change; the `fr`/`ar` packs stay untouched.

### 0.7 Dec 13, 2026 Rendering: Smooth 60 fps GPU Flutter Canvas (Overrides Any Pixel-Engine Text on This Page)

> **Salim's Words (Dec 13, 2026, Verbatim):**
> - `"the pixelation of the engine, it is required and does it increase performance? i feel like its pointless and just makes the game harder to use"`
> - `"I'd like to remove it completely. its useless"`

Decision (Dec 13, 2026, Epic `#1393`): the Town stops using the pixel engine. Page 11-pixel-engine is superseded.

- **Renderer:** every room, the Town Map and the Character Creator preview are drawn directly on Flutter's GPU `Canvas` by a `CustomPainter`, at the phone's own resolution, animating at up to 60 fps. No `PpEngine`, no `Uint32List` pixel buffer, no `PixelView`, no per-frame `decodeImageFromPixels` upload, no `216 × 384` bake, no 14 fps cap.
- **No pixelation anywhere:** zero Bayer dithering, zero 5-step colour ramps, zero nearest-neighbour or whole-number-only scaling, zero `FilterQuality.none`. Floors, walls, slab sides, windows, doors, streets and buildings are anti-aliased Flutter paths with smooth gradients; time-of-day grading, sunlight patches and lamp glows are smooth radial gradients.
- **Sprites:** the existing HD pictures stay: angled props (`128 × 128`, `TownAngledPropPack`) and angled characters (`144 × 192`, `CreatorSpritePack` from `creator_angled_hd_sprites.bin`). Each is decoded once into a cached GPU `ui.Image` (disposed on teardown), sorted back to front, and drawn with `FilterQuality.medium` and `isAntiAlias = true`, with a soft oval floor shadow. No new Meshy spend.
- **Cues and feedback:** the guided glow rim, floor glow, tap ring, bounce, sparkles, music notes, need and thought cues are smooth vector shapes or crisp native Flutter widgets, never scaled-up pixel bitmaps. Signs stay crisp Flutter text (`TownSignOverlay`).
- **Unchanged:** the corner camera with its 4 corner views, camera follow and 2 zoom steps (§0.6), front-to-back hit-testing on projected 3D boxes, walk-through doors, footprints and path-finding, cast caps, quests, audio, and every HUD rule on this page. Zoom steps are no longer tied to whole-number scales.
- **Reduced motion:** when the OS asks for reduced motion (`MediaQuery.disableAnimations`), idle animation stands still, as before.
- **Coordinates:** positions on this page such as `(108, 332)` are logical positions in the `216 × 384` room design space. They scale smoothly to the phone; they are not pixel-buffer pixels.
- **Reading older text:** wherever this page names pixel-engine helpers (`PpEngine`, `PpBuild`, `PpPalette`, `BakedSet`, `DynamicOverlaySet`, `castShadow`, `applyShadows`, `windowOn`, `flatRoof`, `planeFace`, `bayerAt`, `drawGlints`, `e.leaves`, `e.tufts`, `KIND_GRASS`), it describes *what* to draw, not *how*: draw it as smooth GPU `Canvas` geometry with soft shadows. Words such as "dithered", "pixel", "`1px`", "`14 fps`" or "whole-number scale" read as smooth, anti-aliased and up to 60 fps.
- **Delivery:** rooms `#1398`, Town Map `#1399`, Character Creator and badges `#1400` (removes `coqui_pixel` from `feature_town`), then `coqui_ui` `#1401`, `coqui_wiring` `#1402`, and deleting `coqui_pixel` `#1403`.

---

## Root-Cause Diagnosis: Why Prior PRs (`#536`, `#537`, `#648`, `#649`) Failed Salim's Quality Bar

1. **Flat 2D `fillRect()` Slop Instead of 3D `PpBuild` + Meshy Sprites:**
   - [`town_room_art.dart`](../../coqui/packages/features/feature_town/lib/src/town_room_art.dart) (`paintArchitecture()`, `fillRect()`) painted a flat 2D rectangle wall (`y < wallH`), flat floor (`engine.zb[row + x] = 0.0`), and crude `fillRect()` boxes for windows, rugs, shelves, counters, and doors, while [`town_room_visuals.dart`](../../coqui/packages/features/feature_town/lib/src/town_room_visuals.dart) painted flat primitive props.
   - [`town_map_art.dart`](../../coqui/packages/features/feature_town/lib/src/town_map_art.dart) (`renderTownFrame()`, `_paintBuilding()`) drew flat 2D facades, stick trees, and `TownRoomArt.fillRect()` lamp posts and citizen icons instead of a 3D `PpBuild` town ground plane with baked Meshy `ext_*` exteriors and `veh_*` vehicles.
2. **All 7 `family_house` NPCs Dumped Into Every Room Simultaneously ("Clown-Car Rooms"):**
   - [`TownA1Layer.npcsForRoom()`](../../coqui/packages/features/feature_town/lib/src/town_a1_layer.dart) filtered solely by `n.homeBuildingId == snapshot.currentBuildingId` with zero room-ID filter, zero `TownTimeBlock` schedule, zero `minLifeStage` gate, and zero B2 spouse mutual-exclusion gate.
   - Because [`content/town/es/npcs.json`](../../content/town/es/npcs.json) currently tags `mama`, `papa`, `abuela`, `hermana`, `coqui_mascota`, `spouse_f`, and `spouse_m` all with `homeBuildingId: "family_house"` (and puts `spouse_f`/`spouse_m` at `level: "a2"`), every room in `family_house` spawned **7 NPCs at once** — including both future B2 spouses inside an A1 kid's house!
3. **`coqui_mascota` Rendered as a Human Sprite:**
   - `coqui_mascota` in `npcs.json` set `appearance.bodyId: "ani_coqui"`, which was fed into the human `CharacterCompositor` and fell back to a human rig instead of blitting the baked `48×48` `ani_coqui` animal sprite.
4. **Sterile 4-Column Grid `touchAreas` With No Physical Doorways:**
   - [`content/town/es/rooms/family_house_*.json`](../../content/town/es/rooms/) laid out `touchAreas` in a mechanical 4-column grid (`x = 14, 62, 110, 158`, `y = 90, 120, 150, 180`, `w = 42, h = 24`) floating over empty back-wall space instead of matching rendered 3D Meshy prop bounds, and defined zero physical in-room doorways/exit chevrons for room-to-room movement.

---

## 1. Day 1 Playable Loop: The Family House (`a1_kid` + Mamá)

Every Town v1 element exists to deliver a calm, legible, rewarding Spanish immersion loop on Day 1 inside the family house — **one clear moment at a time**, never a checklist or wall of UI boxes. Day 1 is the family house (§0.1); there are no time stamps.

### 1.1 Day 1 Beats (Where, Who, What)

| Beat | Location | Active Cast | Player Focus | Exit |
| --- | --- | --- | --- | --- |
| **0** | Character Creator (`a1_kid`) | Player kid preview | Pick kid body, skin, hair, colors, kid-safe gear. | Confirm → spawns in `family_house_front` (Day 1 `morning`). |
| **1** | `family_house_front` (*El frente*) | `mama` only (`1` NPC) | Mamá greets, walks to the porch table, kneels and points; the juice bounces as she names it. | Front door: first tap names "la puerta" and opens it; walking through enters `family_house_living`. |
| **2** | `family_house_living` (*La sala*) | `mama` only in `morning` (`papa` only in `evening`) | Mamá leads to the sofa, table, lamp, radio, then calls "Ven." toward the patio door. | Patio door → `family_house_patio`. |
| **3** | `family_house_patio` (*El patio*) | `hermana` + `ani_coqui` (`2` max) | Hermana leads a sunlit backyard moment; Mamá waits in the sala. | Back through `door_to_living`. |
| **4** | Needs and bedtime | Mamá, then none in `family_house_bedroom` once she leaves | Need badges only when actionable; when tired, Mamá takes the kid to bed. | Calm fade into Day 2 `morning`. |

### 1.2 Detailed Beat Breakdowns

#### Beat 0: Character Creator (`a1_kid` Mode)
- Presents **only** kid bodies: `body_child`, `body_kid_overalls`, `body_kid_dress` and `body_kid_hoodie`, which the app ships today, and the optional `body_toddler_romper` once it is packed (§4.1).
- Exposes all 10 `hair_*` options, 5 skin tones, shirt/accent palettes, and kid-safe starter accessories only: `acc_backpack`, `acc_cap`, `acc_glasses_round`, `acc_glasses_rect`, `acc_sunhat`.
- Adult suits/dresses/coats (`body_formal_suit`, `body_formal_dress`, `body_coat_medical`, `body_apron`, `body_work_shirt`) and adult gear (`acc_beard_short`, `acc_mustache`, `acc_briefcase`, `acc_helmet_moto`, `acc_bouquet`) are **hidden** in `a1_kid` mode.
- Confirming initializes `TownSave.worldFlags['lifeStage'] = 'a1_kid'`, `movedOut = false`, `currentBuildingId = 'family_house'`, `currentRoomId = 'family_house_front'`, `timeBlock = TownTimeBlock.morning`, `townDay = 1`.
- Later changes open only from the mirror or clothes props (never by tapping the kid).

#### Beat 1: `family_house_front` (*El frente*)
- **Cast:** Strictly `mama` (Elena) — `1` NPC.
- **Staging:** Player spawns at `(108, 332)` on the sunlit tiled porch; Mamá stands at `mama_spot (68, 326)` and drops into her baked `mama_kneeling` pose (`body_casual_skirt` -> `mama_kneeling`) when addressing the kid.
- **Moment:** Mamá greets (`¡Buenos días!`, zero pet names), walks to the porch table, kneels and points; the juice bounces as she names it. A soft, smooth gold rim glow + gentle glint draws attention to `prop_glass_juice` and `prop_water_bottle` on the porch table and to the front doorway (`ov_family_front_door`). Tapping an object plays a 180ms squash-bounce, gold sparkle ring, native `es-PR` pronunciation, and a brief Spanish word echo (`freeTapEchoKey`).
- **Exit:** The front door: first tap names "la puerta" and opens it; walking through enters `family_house_living`.

#### Beat 2: `family_house_living` (*La sala*)
- **Cast:** On Day 1 `morning`, `mama` only (`1` NPC; `papa` appears here strictly in `evening`).
- **Staging:** Corner-view 3D living room with sofa (`prop_sofa`), coffee/side table (`prop_dining_table`), reading lamp (`prop_desk_lamp`), radio (`prop_radio`), phone (`prop_phone`), potted plant (`prop_houseplant`), and framed family portrait.
- **Moment:** Mamá leads to the sofa, table, lamp and radio, then calls "Ven." toward the patio door. Tapping `prop_desk_lamp` toggles a warm, smooth radial floor light glow; tapping `prop_radio` spawns floating music notes; tapping `prop_sofa` invites a brief rest/sit beat (`seated` pose). Only one prompt/bubble is active at a time.
- **Exits:** Walk-through doors with icon + Spanish signs (§0.6): kitchen (`door_to_kitchen`), garden glass door (`door_to_patio`), hallway (`door_to_bedroom` / `door_to_bathroom`), and front (`door_to_front`).

#### Beat 3: `family_house_patio` (*El patio*)
- **Cast:** `hermana` (Sofía) + `coqui_mascota` (`ani_coqui` 48×48 animal sprite perched on `prop_houseplant` / garden wall) = **`2` actors max**. Mamá waits inside `family_house_living` watching through the open patio door so the patio never exceeds 2 non-player actors.
- **Moment:** Hermana leads the moment. Tapping `ani_coqui` triggers its hop + `¡Co-quí!` chirp; Hermana invites a joyful sunlit backyard tap+speak beat (`flor`, `sol`, `amiga`, `juega`).
- **Exit:** Garden door (`door_to_living`) leads directly back to `family_house_living`.

#### Beat 4: Needs and Bedtime
- Need badges appear only when actionable (§0.2).
- When the kid is tired, Mamá takes him to `family_house_bedroom`. On the bed, the first tap names "la cama" and the second tap sleeps (§0.3).
- Calm fade into Day 2 `morning`, with zero dead-end screens.

#### After Day 1
The kitchen's words come with Stage A1-3. Town places open by the page 32 gate (`>= 75%` of the previous stage's core words `met`) and show closed on the Town Map until then. The colmado and plaza specs in §3.2 stay as the design for when those places open.

### 1.3 Interactive Feel & Anti-Clutter Rules (Mandatory Across All Rooms)

1. **Clear Visual Affordances:** Active interactive Meshy props show a subtle, anti-aliased warm gold (`#FFD166`) or sky (`#56B4E9`) rim glow pulse + gentle idle glint/breath, animated smoothly at up to 60 fps (still under reduced motion), when highlighted or due. Never draw flat debug rectangles or sterile grid overlays.
2. **One Clear Moment at a Time:** One caption line (max 2 rows, §0.2); one thing asked at a time (**max 1 due word per graded line**); Mamá kneels beside the kid (`mama_kneeling`) when she shows something. Never stack banners, tooltips, or modals.
3. **Rewarding Tap & Speech Feedback:**
   - **Tap:** `180 ms` scale-bounce micro-pulse + warm gold sparkle ring + soft chime + native `es-PR` audio + crisp Spanish echo chip (`freeTapEchoKey`). Tapping a Spanish word in the echo chip or dialogue bubble preserves on-demand single-word meaning (per Salim's Nov 30 / `#434` rule in root `AGENTS.md`), while never showing machine-translated lesson pages or full-screen English translation walls. Zero wrong-tap penalty during free exploration.
   - **Speech:** Mic pill shows live wave animation; the mic-off (Quiet) toggle appears only beside the mic during a speaking turn (§0.2). On match: green/gold sparkle + NPC happy nod + chime. On miss/low-confidence: gentle in-character `"¿Perdón?"` / `"¿Cómo?"` repeat with zero harsh red error banners or score loss.
   - **A1 Quiet Mode:** `TownQuietReplyBubbles` are strictly disabled at `CefrLevel.a1`; with the mic off, learners tap the physical 3D prop or NPC directly (`SubmitListeningPick`). The toggle is shown only during a speaking turn (§0.2).
4. **Physical Spatial Navigation:** Every interior room has walk-through doors, each with a small sign (icon + Spanish name); a floor arrow shows only on the door Mamá is leading to; no invisible exits, no mystery dead ends (§0.6).
5. **Zero Clutter & Zero Dead-End Screens:** Zero numeric counters, zero machine-translated lesson pages or English translation walls (while preserving on-demand single-word meaning when a learner taps a Spanish word, per root `AGENTS.md` / `#434`), zero honor-system buttons. Sleep, exit, and unlock transitions always lead smoothly to the next playable room or time block.

---

## 2. Strict Per-Room Cast Roster, Life-Stage Gates & Time-of-Day Schedule (All 26 Spanish NPCs)

### 2.1 Contract Additions (`coqui_contracts` / `coqui_world` / `feature_town`)

In [`coqui/packages/core/coqui_contracts/lib/src/town.dart`](../../coqui/packages/core/coqui_contracts/lib/src/town.dart), `TownNpc` and `TownRoomLayout` have optional backwards-compatible fields (added in #760). **Scope of fallback:** the backwards-compatible fallback (omitted `roomSchedule` falling back to `homeBuildingId` + `spots`) is **only** for minimal proof packs (`content/town/fr/`, `content/town/ar/` with 1–2 NPCs) and **MUST NOT** be treated as resolving the `content/town/es/` clown-car bug — `content/town/es/npcs.json` MUST migrate all 26 NPCs onto explicit schedules before Town v1 ships.

1. **`TownNpc` additions:**
   - `homeRoomId` (`String?`) — default room inside `homeBuildingId`.
   - `roomSchedule` (`Map<TownTimeBlock, String?>`) — target `roomId` per time block; JSON `null` (or an omitted time-block key) **exclusively** represents absence from stage — never a magic `'off_stage'` string in JSON or Dart.
   - `minLifeStage` (`TownLifeStage?`) — `enum TownLifeStage { a1Kid, a2Adult }` (JSON values `'a1_kid'`, `'a2_adult'`; strict deserialization throwing on unknown values; `null` = allowed in both).
   - `spriteId` (`String?`) — non-human world sprite key (e.g., `'ani_coqui'`). When non-null, `feature_town` blits from `town_world_sprites.bin` and **never** calls human `CharacterCompositor`.
   - `requiresFlag` (`TownFlagCondition?`) — structured immutable `TownFlagCondition` value class (`final String key; final Object? equals;`), serialized as `{"key": "chosenSpouseId", "equals": "spouse_f"}` (when `equals == null`, checks `worldFlags[key] == true`; when `equals != null`, checks `worldFlags[key] == equals`), ensuring only the chosen B2 spouse ever spawns.
2. **`TownRoomLayout` & `TownRoomDoorway` additions:**
   - `TownRoomLayout.doorways` (`List<TownRoomDoorway>`, defaulting to `const []` when omitted in FR/AR proof packs).
   - `TownRoomDoorway` immutable value class with `id` (`String`), `targetKind` (`enum TownDoorwayTargetKind { room, townMap }`), `targetRoomId` (`String?`), `x, y, w, h` (`double`), `direction` (`enum TownDoorwayDirection { north, south, east, west, exit }`, JSON values `'north'`, `'south'`, `'east'`, `'west'`, `'exit'`; strict deserialization throwing on unknown values), and `labelKey` (`String?`).
   - **Mutually exclusive doorway target invariant:** when `targetKind == TownDoorwayTargetKind.room`, `targetRoomId` is required and non-empty (and no `targetBuildingId` field exists); when `targetKind == TownDoorwayTargetKind.townMap`, `targetRoomId` MUST be `null` (exiting directly to the Town Map).

### 2.2 Six Hard Placement Invariants

1. **Hard Interior Cap (`<= 2`):** Total non-player actors rendered inside **any** interior room at **any** `(timeBlock, lifeStage, cefrLevel)` is strictly **`<= 2`** (counting scheduled NPCs + Mamá companion + animal NPCs). If a room already has `2` scheduled actors for that `(timeBlock, lifeStage)`, Mamá waits off-stage/in the adjacent room and **never** spawns as a 3rd actor.
2. **Quiet Personal Rooms (`0` NPCs):** `family_house_bedroom`, `family_house_bathroom`, `home_living`, and `home_kitchen` **always have `0` scheduled NPCs** across all 5 `TownTimeBlock`s (and Mamá never follows into them). **Exception (Dec 5, §0.3):** at bedtime Mamá walks the kid into `family_house_bedroom` to put him to bed, then leaves.
3. **Day-1 `family_house_front`:** Contains **ONLY `mama`** (`1` NPC).
4. **Strict Separation of Family, Clerks, Neighbors & Spouses:**
   - `abuela` belongs in `family_house_kitchen`; `hermana` + `coqui_mascota` (`ani_coqui`) belong on `family_house_patio`; `papa` belongs in `family_house_living` in `evening` only; `colmado_clerk` (Don Luis) works alone behind the counter in `colmado_interior`.
   - `duena`, `vecino`, and `vecina` are strictly `level: a2`, `minLifeStage: a2_adult`, appearing **only** at `home_doorstep` or `plaza_square` on staggered schedules — **never** inside `home_living`, `home_kitchen`, or any `family_house_*` room.
   - `spouse_f` (Lucía) and `spouse_m` (Andrés) are strictly `level: b2`, `minLifeStage: a2_adult` (`S10`/`B2` only — fixing the bug in `content/town/es/npcs.json` where both had `level: "a2"`). Neither ever appears in A1, A2, or B1, and at B2 `S10` **at most one** (matching `worldFlags['chosenSpouseId']`) appears on `family_house_patio` in `evening` alongside `ani_coqui` (`2` max).
5. **Animal Sprite Rule:** `coqui_mascota` uses `spriteId: "ani_coqui"` (`48×48` in `town_world_sprites.bin`) and **never** passes through human `CharacterCompositor`.
6. **Minimum Spatial Separation:** Every pair of actors (player + NPCs) in the same room maintains foot-anchor separation **`>= 34 px` horizontally** (on the same depth band) and **`>= 28 px` Euclidean distance**, strictly inside `walkablePolygon` (except counter-behind clerks such as `colmado_clerk` at their counter strip).

### 2.3 Complete 26-NPC Master Schedule Table

*Table legend:* `off_stage` (or `—`) in the human-readable `roomSchedule` column below is shorthand for absence from stage and **always serializes to JSON `null`** (or an omitted time-block key) — never a magic `'off_stage'` string in JSON or Dart.

| # | `id` | Name | `homeBuildingId` | `homeRoomId` | `roomSchedule` (`morning` / `midday` / `afternoon` / `evening` / `night`) | `level` | `minLifeStage` | Verified Appearance / `spriteId` | `voiceId` |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | `mama` | Mamá (Elena) | `family_house` | `family_house_front` | `morning=family_house_front`, `midday=family_house_living`, `afternoon=family_house_front`, `evening=family_house_kitchen`, `night=off_stage` | `a1` | `a1_kid` | `body_casual_skirt` + `hair_wavy_mid` + `acc_tote_bag` *(outdoor)* | `mama__es-PR` |
| 2 | `papa` | Papá (Carlos) | `family_house` | `family_house_living` | `morning=off_stage`, `midday=off_stage`, `afternoon=off_stage`, `evening=family_house_living`, `night=off_stage` | `a1` | `a1_kid` | `body_work_shirt` + `hair_side_part` + `acc_mustache` | `papa__es-PR` |
| 3 | `abuela` | Abuela (Doña Rosa) | `family_house` | `family_house_kitchen` | `morning=family_house_kitchen`, `midday=family_house_kitchen`, `afternoon=family_house_kitchen`, `evening=family_house_kitchen`, `night=off_stage` | `a1` | `a1_kid` | `body_cardigan` + `hair_bun` + `acc_glasses_round` | `abuela__es-PR` |
| 4 | `abuelo` | Abuelo (Don Héctor) | `town_square` | `plaza_square` | `morning=plaza_square`, `midday=plaza_square`, `afternoon=fort_approach`, `evening=plaza_square`, `night=off_stage` | `a1` | `a1_kid` | `body_cardigan` + `hair_short_messy` + `acc_sunhat`, `acc_mustache` | `abuelo__es-PR` |
| 5 | `hermana` | Hermana (Sofía) | `family_house` | `family_house_patio` | `morning=family_house_patio`, `midday=park_path`, `afternoon=family_house_patio`, `evening=off_stage`, `night=off_stage` | `a1` | `a1_kid` | `body_kid_dress` *(fallback `body_child`; A2+ `body_hoodie`)* + `hair_ponytail` + `acc_backpack` | `hermana__es-PR` |
| 6 | `coqui_mascota` | El Coquí | `family_house` | `family_house_patio` | `morning=family_house_patio`, `midday=park_path`, `afternoon=family_house_patio`, `evening=family_house_patio`, `night=family_house_patio` | `a1` | `a1_kid` | **`spriteId: ani_coqui`** *(animal sprite ONLY)* | `coqui_mascota__es-PR` |
| 7 | `colmado_clerk` | Don Luis | `grocery_store` | `colmado_interior` | `morning=colmado_interior`, `midday=colmado_interior`, `afternoon=colmado_interior`, `evening=colmado_interior`, `night=off_stage` | `a1` | `a1_kid` | `body_apron` + `hair_fade` + `acc_mustache` | `colmado_clerk__es-PR` |
| 8 | `fonda_cook` | Cheo | `diner` | `diner_interior` | `morning=off_stage`, `midday=diner_interior`, `afternoon=diner_interior`, `evening=diner_interior`, `night=off_stage` | `a1` | `a1_kid` | `body_apron` + `hair_curly_afro` + `acc_beard_short` | `fonda_cook__es-PR` |
| 9 | `fonda_mesera` | Marisol | `diner` | `diner_interior` | `morning=diner_interior`, `midday=diner_interior`, `afternoon=diner_interior`, `evening=diner_interior`, `night=off_stage` | `a1` | `a1_kid` | `body_apron` + `hair_ponytail` | `fonda_mesera__es-PR` |
| 10 | `guagua_driver` | Raúl | `bus_stop` | `bus_stop_platform` | `morning=bus_stop_platform`, `midday=bus_stop_platform`, `afternoon=bus_stop_platform`, `evening=bus_stop_platform`, `night=off_stage` | `a1` | `a1_kid` | `body_work_shirt` + `hair_fade` + `acc_cap`, `acc_sunglasses` | `guagua_driver__es-PR` |
| 11 | `police_civic` | Oficial Vega | `town_square` | `plaza_square` | `morning=bus_stop_platform`, `midday=off_stage`, `afternoon=bus_stop_platform`, `evening=off_stage`, `night=plaza_square` | `a1` | `a1_kid` | `body_work_shirt` + `hair_fade` + `acc_cap` | `police_civic__es-PR` |
| 12 | `vendor_plaza` | Don Pedro | `town_square` | `plaza_square` | `morning=plaza_square`, `midday=beach_shade`, `afternoon=plaza_square`, `evening=off_stage`, `night=off_stage` | `a1` | `a1_kid` | `body_casual_tee` + `hair_short_messy` + `acc_sunhat` | `vendor_plaza__es-PR` |
| 13 | `doctor` | Dra. Morales | `clinic` | `clinic_reception` | `morning=clinic_reception`, `midday=clinic_reception`, `afternoon=clinic_reception`, `evening=off_stage`, `night=off_stage` | `a1` | `a1_kid` | `body_coat_medical` + `hair_side_part` + `acc_glasses_round` | `doctor__es-PR` |
| 14 | `duena` | Doña Carmen | `home` | `home_doorstep` | `morning=home_doorstep`, `midday=off_stage`, `afternoon=off_stage`, `evening=off_stage`, `night=off_stage` | `a2` | `a2_adult` | `body_cardigan` + `hair_bob` + `acc_glasses_rect` | `duena__es-PR` |
| 15 | `vecino` | Javier | `home` | `home_doorstep` | `morning=off_stage`, `midday=off_stage`, `afternoon=home_doorstep`, `evening=plaza_square`, `night=off_stage` | `a2` | `a2_adult` | `body_casual_tee` + `hair_short_messy` + `acc_cap` | `vecino__es-PR` |
| 16 | `vecina` | Valeria | `home` | `home_doorstep` | `morning=off_stage`, `midday=plaza_square`, `afternoon=plaza_square`, `evening=home_doorstep`, `night=off_stage` | `a2` | `a2_adult` | `body_casual_skirt` + `hair_braids` + `acc_sunglasses` | `vecina__es-DO` *(`vecina__es-PR` in pure PR)* |
| 17 | `tienda_clerk` | Camila | `clothing_shop` | `clothing_shop_interior` | `morning=clothing_shop_interior`, `midday=clothing_shop_interior`, `afternoon=clothing_shop_interior`, `evening=off_stage`, `night=off_stage` | `a2` | `a2_adult` | `body_casual_skirt` + `hair_long_straight` + `acc_tote_bag` | `tienda_clerk__es-CO` |
| 18 | `mechanic` | Tito | `garage` | `garage_bay` | `morning=garage_bay`, `midday=garage_bay`, `afternoon=garage_bay`, `evening=off_stage`, `night=off_stage` | `a2` | `a2_adult` | `body_hoodie` + `hair_short_messy` + `acc_beanie`, `acc_beard_short` | `mechanic__es-MX` |
| 19 | `bank_clerk` | Lic. Beatriz | `bank` | `bank_lobby` | `morning=bank_lobby`, `midday=bank_lobby`, `afternoon=bank_lobby`, `evening=off_stage`, `night=off_stage` | `a2` | `a2_adult` | `body_formal_dress` + `hair_bun` + `acc_glasses_rect`, `acc_briefcase` | `bank_clerk__es-PE` |
| 20 | `pharmacist` | Marcos | `pharmacy` | `pharmacy_counter` | `morning=pharmacy_counter`, `midday=pharmacy_counter`, `afternoon=pharmacy_counter`, `evening=pharmacy_counter`, `night=off_stage` | `a2` | `a2_adult` | `body_coat_medical` + `hair_side_part` + `acc_glasses_rect` | `pharmacist__es-CU` |
| 21 | `friend_m` | Mateo | `town_square` | `park_grounds` | `morning=off_stage`, `midday=park_grounds`, `afternoon=beach_shore`, `evening=park_grounds`, `night=off_stage` | `a2` | `a2_adult` | `body_hoodie` + `hair_curly_afro` + `acc_backpack` | `friend_m__es-VE` |
| 22 | `friend_f` | Gabriela | `town_square` | `park_grounds` | `morning=off_stage`, `midday=park_grounds`, `afternoon=beach_shore`, `evening=off_stage`, `night=off_stage` | `a2` | `a2_adult` | `body_casual_tee` + `hair_bob` + `acc_tote_bag` | `friend_f__es-AR` |
| 23 | `boss` | Sr. Navarro | `workplace` | `workplace_office` | `morning=workplace_office`, `midday=workplace_office`, `afternoon=workplace_office`, `evening=off_stage`, `night=off_stage` | `b1` | `a2_adult` | `body_formal_suit` + `hair_side_part` + `acc_briefcase`, `acc_glasses_rect` | `boss__es-PR` |
| 24 | `coworker` | Daniela | `workplace` | `workplace_office` | `morning=workplace_office`, `midday=workplace_office`, `afternoon=workplace_office`, `evening=off_stage`, `night=off_stage` | `b1` | `a2_adult` | `body_work_shirt` + `hair_ponytail` + `acc_tote_bag` | `coworker__es-MX` |
| 25 | `spouse_f` | Lucía | `family_house` *(S10/B2 only)* | `family_house_patio` *(S10/B2 only)* | `morning=off_stage`, `midday=off_stage`, `afternoon=off_stage`, `evening=family_house_patio` *(ONLY if `level==b2`, `a2_adult`, and `requiresFlag: {"key": "chosenSpouseId", "equals": "spouse_f"}`)*, `night=off_stage` | `b2` | `a2_adult` | `body_casual_skirt` *(`body_formal_dress` + `acc_bouquet` wedding)* + `hair_long_straight` | `spouse_f__es-PR` |
| 26 | `spouse_m` | Andrés | `family_house` *(S10/B2 only)* | `family_house_patio` *(S10/B2 only)* | `morning=off_stage`, `midday=off_stage`, `afternoon=off_stage`, `evening=family_house_patio` *(ONLY if `level==b2`, `a2_adult`, and `requiresFlag: {"key": "chosenSpouseId", "equals": "spouse_m"}`)*, `night=off_stage` | `b2` | `a2_adult` | `body_work_shirt` *(`body_formal_suit` + `acc_bouquet` wedding)* + `hair_wavy_mid` | `spouse_m__es-CO` |

### 2.4 Per-Room Occupancy Verification Matrix (All 11 v1 Rooms × 5 Time Blocks)

*Notation:* In `a1_kid` mode (while Mamá is awake — `morning`, `midday`, `afternoon`, `evening`), `+mama` denotes Mamá accompanying the kid (she leads, §0.4) **only** when the room is not a quiet personal room and scheduled actor count is `< 2` (if `mama` is already scheduled in that room, she is never duplicated; if scheduled actors `== 2`, Mamá waits off-stage). Max count in every cell is explicitly verified **`<= 2`**.

| Room ID | Mode | `morning` | `midday` | `afternoon` | `evening` | `night` | Max |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `family_house_front` | `a1_kid` | `mama` **(1)** | `0 (+mama = 1)` | `mama` **(1)** | `0 (+mama = 1)` | `0` **(0)** | **1** |
| `family_house_front` | `a2_adult`/`b2` | `mama` **(1)** | `0` **(0)** | `mama` **(1)** | `0` **(0)** | `0` **(0)** | **1** |
| `family_house_living` | `a1_kid` | `0 (+mama = 1)` | `mama` **(1)** | `0 (+mama = 1)` | `papa (+mama = 2)` | `0` **(0)** | **2** |
| `family_house_living` | `a2_adult`/`b2` | `0` **(0)** | `mama` **(1)** | `0` **(0)** | `papa` **(1)** | `0` **(0)** | **1** |
| `family_house_kitchen` | `a1_kid` | `abuela (+mama = 2)` | `abuela (+mama = 2)` | `abuela (+mama = 2)` | `abuela, mama` **(2)** | `0` **(0)** | **2** |
| `family_house_kitchen` | `a2_adult`/`b2` | `abuela` **(1)** | `abuela` **(1)** | `abuela` **(1)** | `abuela, mama` **(2)** | `0` **(0)** | **2** |
| `family_house_bedroom` | `a1_kid` | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | **0** |
| `family_house_bedroom` | `a2_adult`/`b2` | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | **0** |
| `family_house_bathroom` | `a1_kid` | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | **0** |
| `family_house_bathroom` | `a2_adult`/`b2` | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | **0** |
| `family_house_patio` | `a1_kid` | `hermana, coqui_mascota` **(2)** | `0 (+mama = 1)` | `hermana, coqui_mascota` **(2)** | `coqui_mascota (+mama = 2)` | `coqui_mascota` **(1)** | **2** |
| `family_house_patio` | `a2_adult`/`b2` | `hermana, coqui_mascota` **(2)** | `0` **(0)** | `hermana, coqui_mascota` **(2)** | `coqui_mascota` + *0 or 1 chosen spouse at `b2`* **(1–2)** | `coqui_mascota` **(1)** | **2** |
| `home_living` | `a1_kid` | *gated (`a2_adult`)* | *gated* | *gated* | *gated* | *gated* | **0** |
| `home_living` | `a2_adult`/`b2` | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | **0** |
| `home_kitchen` | `a1_kid` | *gated (`a2_adult`)* | *gated* | *gated* | *gated* | *gated* | **0** |
| `home_kitchen` | `a2_adult`/`b2` | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | `0` *(quiet)* | **0** |
| `home_doorstep` | `a1_kid` | *gated (`a2_adult`)* | *gated* | *gated* | *gated* | *gated* | **0** |
| `home_doorstep` | `a2_adult`/`b2` | `duena` **(1)** | `0` **(0)** | `vecino` **(1)** | `vecina` **(1)** | `0` **(0)** | **1** |
| `colmado_interior` | `a1_kid` | `colmado_clerk (+mama = 2)` | `colmado_clerk (+mama = 2)` | `colmado_clerk (+mama = 2)` | `colmado_clerk (+mama = 2)` | `0` **(0)** | **2** |
| `colmado_interior` | `a2_adult`/`b2` | `colmado_clerk` **(1)** | `colmado_clerk` **(1)** | `colmado_clerk` **(1)** | `colmado_clerk` **(1)** | `0` **(0)** | **1** |
| `plaza_square` | `a1_kid` | `abuelo, vendor_plaza` **(2)** | `abuelo (+mama = 2)` | `vendor_plaza (+mama = 2)` | `abuelo (+mama = 2)` | `police_civic` **(1)** | **2** |
| `plaza_square` | `a2_adult`/`b2` | `abuelo, vendor_plaza` **(2)** | `abuelo, vecina` **(2)** | `vendor_plaza, vecina` **(2)** | `abuelo, vecino` **(2)** | `police_civic` **(1)** | **2** |

*Non-v1 room check:* Every remaining room referenced in Section 2.3 (`diner_interior`, `bus_stop_platform`, `clinic_reception`, `park_path`, `park_grounds`, `beach_shore`, `beach_shade`, `fort_approach`, `clothing_shop_interior`, `garage_bay`, `bank_lobby`, `pharmacy_counter`, `workplace_office`) also has **`<= 2`** actors in every time block across both `a1_kid` and `a2_adult`.

---

## 3. Room-by-Room 3D GPU Canvas Architecture & Real Meshy Sprite Placement Spec

### 3.1 Shared 3D GPU Canvas Rendering Standard (§0.7)

All Town v1 interiors (`#757`, re-rendered by `#1398`) and the Town Map (`#758`, re-rendered by `#1399`) are drawn directly on Flutter's GPU `Canvas`, with **zero runtime dependency on `coqui_scenes`** and, once `#1400` lands, none on `coqui_pixel`:

1. **Resolution & Frame Rate:** A `CustomPainter` draws at the phone's own resolution and animates at up to 60 fps; reduced motion stands idle animation still. Room positions on this page are logical positions in the `216 × 384` design space, scaled smoothly (§0.7). No pixel buffer, no `PixelView`, no `FilterQuality.none`.
2. **True 3D Geometry:**
   - **Corner camera for every room (§0.6):** two standing 3D walls meet at the far corner `(0, 0)` — back wall `y = 0` facing `+y` (lit), left wall `x = 0` facing `+x` (shaded) — with cutaway walls, slab sides, baseboards, windows and doors drawn as anti-aliased Flutter paths, plus soft shadows.
   - **One camera for every room:** the angled corner camera of §0.6 (no front-cut camera).
   - **Surface Detail:** plaster, wainscot/dado moldings, ceramic tile grout and perspective plank seams drawn with smooth gradients and anti-aliased lines — never Bayer dither, never 5-step colour ramps, never flat placeholder `fillRect()` solids.
3. **5-Time-Block Lighting:** smooth time-of-day colour grading per `(roomId, timeBlock)`, lit vs. daylight windows, smooth radial sunlight patches, warm radial `prop_desk_lamp` / street-lamp glows in `evening`/`night`, and darkened shuttered exterior windows when locked.
4. **HD Sprite Compositing:** furniture and props use the HD angled prop pictures (`128 × 128`, `TownAngledPropPack`) and characters the HD angled character pictures (`144 × 192`, `CreatorSpritePack`), each decoded once into a cached GPU `ui.Image`, drawn with `FilterQuality.medium` and `isAntiAlias = true`, placed by their foot anchors, sorted strictly back-to-front by ground depth, with a soft oval contact shadow beneath every standing actor and grounded prop. The older `48×48` / `48×64` packs (`town_world_sprites.bin`, `creator_sprites.bin`) are only a fallback where a test passes the base pack alone.
5. **Cleanup of `content/town/es/rooms/*.json`:** Taps now hit-test projected 3D boxes (§0.6); doorway rectangles come off the walkable floor; stale 4-column grid rects are dropped.

---

### 3.2 Room-by-Room Shot List (All 11 v1 Rooms)

> **Note (Dec 5, §0.6):** rooms marked "Front-cut" below are rebuilt as corner rooms. Shell materials, lighting, cast spots and prop lists stay. Doorway rectangles listed below are pre-Dec 5 picture coordinates and become floor-plan doors (§0.6).

> **Note (Dec 13, §0.7):** shell descriptions below that name pixel-engine helpers (`PpBuild`, `castShadow`, `windowOn`, `flatRoof`, `planeFace`, `drawGlints`, `e.leaves`, `e.tufts`, `KIND_GRASS`) say what to draw; each is drawn as smooth GPU `Canvas` geometry with soft shadows, at up to 60 fps.

#### Room 1: `family_house_front` — *El frente (Casa de la Familia)*
- **Camera & Shell:** Front-cut tropical porch (`CasaBase` elevation + `flatRoof` overhang). Warm cream/coral stucco wall (`z: 0..3.0`), terracotta porch tile floor (`0.5` world tile grid with grout lines), two square wooden porch pillars casting morning shadows (`castShadow`), shuttered front window (`windowOn`), raised front doorway arch at center-top.
- **5-Time-Block Lighting:** `morning` warm sunlit steps; `midday` crisp overhead shadow; `afternoon` golden side sun; `evening` warm porch lantern halo over `ov_family_front_door`; `night` indigo sky, glowing window glass.
- **Physical Doorways / Exits:**
  - `door_to_living`: `(88, 134, 40, 62)` → `family_house_living` *(glowing doorway arch + floor chevron)*.
  - `exit_to_town_map`: `(76, 352, 64, 30)` → `town_map` *(south street steps chevron)*.
- **Actor Spots:** `spawn: (108, 332)`, `mama_spot: (68, 326)` *(Day-1 `morning`: ONLY `mama`, `mama_kneeling` pose; separation `40 px`)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_bistro_chair` | `(44, 248)` | `right` | `ta_fh_front_chair` (`item_chair`) | Porch rocking/bistro seat |
| `prop_dining_table` | `(166, 252)` | `front` | `ta_fh_front_table` (`item_table`) | Small porch side table |
| `prop_glass_juice` | `(158, 232)` | `front` | `ta_fh_front_juice` (`item_juice`) | Pulsing Beat-1 cold juice on table |
| `prop_water_bottle` | `(176, 232)` | `front` | `ta_fh_front_water` (`item_water`) | Water bottle beside juice |
| `prop_houseplant` | `(32, 206)` | `front` | `ta_fh_front_flower` (`item_flower`) | Flowering porch planter |
| `prop_mailbox` | `(184, 308)` | `left` | `ta_fh_front_mailbox` (`item_house`) | Porch-edge mailbox |
| `prop_umbrella_stand` | `(136, 204)` | `front` | `ta_fh_front_umbrella` (`item_door`) | Beside front doorframe |
| `ext_sidewalk_planter` | `(40, 344)` | `front` | `—` | Front step greenery box |
| `ext_tree_shade` | `(188, 174)` | `front` | `—` | Yard shade tree edge |
| `ani_bird_tropical` | `(36, 172)` | `right` | `ta_fh_front_bird` (`item_bird`) | Ambient perched porch bird |

#### Room 2: `family_house_living` — *La sala*
- **Camera & Shell:** Corner-cut 3D `FACE = pi/4` room (`y = 0` back wall, `x = 0` left wall). Warm sand plaster walls with dark wood skirting (`0.14`) and dado trim, perspective hardwood planks, woven central rug via `planeFace`, back garden glass window/door overlooking green patio foliage.
- **5-Time-Block Lighting:** Sunbeams across wooden floorboards (`morning`/`midday`), warm amber bounce (`afternoon`), soft `prop_desk_lamp` floor cone (`evening`/`night`).
- **Physical Doorways / Exits:**
  - `door_to_front`: `(90, 352, 36, 30)` → `family_house_front` *(bottom exit chevron)*.
  - `door_to_kitchen`: `(14, 152, 24, 60)` → `family_house_kitchen` *(left-wall arch)*.
  - `door_to_patio`: `(132, 118, 36, 56)` → `family_house_patio` *(back-wall garden glass door)*.
  - `door_to_bedroom`: `(180, 148, 24, 56)` → `family_house_bedroom` *(right hallway arch)*.
  - `door_to_bathroom`: `(180, 212, 24, 50)` → `family_house_bathroom` *(lower hallway arch)*.
- **Actor Spots:** `spawn: (108, 334)`, `mama_spot: (66, 324)`, `papa: (150, 246)` *(`evening` only; `42 px` from spawn, `> 96 px` from `papa`)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_sofa` | `(72, 218)` | `front` | `ta_fh_living_sofa` (`item_sofa`) | Main family sofa |
| `prop_blanket_folded` | `(58, 206)` | `front` | `ta_fh_living_blanket` (`item_family`) | Folded throw on sofa arm |
| `prop_dining_table` | `(104, 256)` | `front` | `ta_fh_living_table` (`item_table`) | Low living-room coffee table |
| `prop_bistro_chair` | `(156, 232)` | `left` | `ta_fh_living_chair` (`item_chair`) | Papá's reading chair |
| `prop_desk_lamp` | `(168, 202)` | `front` | `ta_fh_living_lamp` (`item_lamp`) | Toggles warm floor light cone |
| `prop_radio` | `(44, 198)` | `right` | `ta_fh_living_radio` (`item_music`) | Emits music notes when tapped |
| `prop_phone` | `(104, 242)` | `front` | `ta_fh_living_phone` (`item_phone`) | Family phone on coffee table |
| `prop_laptop` | `(150, 214)` | `left` | `ta_fh_living_laptop` (`item_computer`) | Side table study laptop |
| `prop_folders` | `(46, 244)` | `front` | `ta_fh_living_book` (`item_book`) | Story papers / folders |
| `prop_fan` | `(32, 276)` | `right` | `ta_fh_living_fan` (`item_fan`) | Spinning floor fan (smooth) |
| `prop_houseplant` | `(174, 184)` | `front` | `ta_fh_living_plant` (`item_flower`) | Corner fern beside patio door |

#### Room 3: `family_house_kitchen` — *La cocina*
- **Camera & Shell:** Corner-cut 3D `FACE = pi/4` room modeled directly on `CocinaK` proportions (`CZ = 1.3` counter height, `BAND0..BAND1` pale blue ceramic backsplash tile band, cream plaster upper wall, `floorA`/`floorB` terracotta-and-cream checkerboard tiles, wood lower cupboards with brass knobs, bright patio window above sink).
- **5-Time-Block Lighting:** Sunlit window (`morning`/`midday`), warm amber dinner glow (`afternoon`/`evening`), dim midnight tile reflection (`night`).
- **Physical Doorways / Exits:**
  - `door_to_living`: `(90, 352, 36, 30)` → `family_house_living` *(bottom arch chevron)*.
- **Actor Spots:** `spawn: (108, 334)`, `abuela: (112, 224)`, `mama_spot: (64, 324)` *(Abuela by stove/counter; Mamá `44 px` left of spawn, `110 px` from Abuela)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_fridge` | `(38, 198)` | `right` | `ta_fh_kitchen_fridge` (`item_fridge`) | Tall family refrigerator |
| `prop_stove` | `(112, 192)` | `front` | `ta_fh_kitchen_stove` (`item_stove`) | Stove behind Abuela's spot |
| `prop_cooking_pot` | `(104, 166)` | `front` | `ta_fh_kitchen_pot` (`item_pot`) | Steaming pot on front burner |
| `prop_frying_pan` | `(122, 168)` | `front` | `ta_fh_kitchen_pan` (`item_food`) | Skillet on second burner |
| `prop_dining_table` | `(146, 278)` | `front` | `ta_fh_kitchen_table` (`item_table`) | Family dining table |
| `prop_bistro_chair` | `(118, 278)` | `right` | `ta_fh_kitchen_chair` (`item_chair`) | Breakfast seat |
| `prop_plate` | `(140, 258)` | `front` | `ta_fh_kitchen_plate` (`item_plate`) | Table setting plate |
| `prop_mug` | `(156, 258)` | `front` | `ta_fh_kitchen_cup` (`item_cup`) | Warm café/milk mug |
| `prop_cutlery` | `(132, 264)` | `front` | `ta_fh_kitchen_spoon` (`item_spoon`) | Spoon & fork set |
| `prop_bread` | `(148, 266)` | `front` | `ta_fh_kitchen_bread` (`item_bread`) | Fresh pan de agua loaf |
| `prop_butter` | `(164, 266)` | `front` | `ta_fh_kitchen_butter` (`item_butter`) | Butter dish beside bread |
| `prop_milk_carton` | `(56, 210)` | `front` | `ta_fh_kitchen_milk` (`item_milk`) | Chilled milk by fridge |
| `prop_cheese` | `(72, 210)` | `front` | `ta_fh_kitchen_cheese` (`item_cheese`) | Queso del país wedge |
| `prop_egg_carton` | `(76, 186)` | `front` | `ta_fh_kitchen_egg` (`item_egg`) | Egg carton on prep counter |
| `prop_rice_bag` | `(164, 196)` | `left` | `ta_fh_kitchen_rice` (`item_rice`) | Pantry rice sack |
| `prop_apple` | `(150, 186)` | `front` | `ta_fh_kitchen_apple` (`item_apple`) | Counter fruit bowl apple |
| `prop_banana` | `(158, 188)` | `front` | `ta_fh_kitchen_banana` (`item_banana`) | Ripe guineos on counter |
| `prop_orange` | `(168, 188)` | `front` | `ta_fh_kitchen_orange` (`item_orange`) | China orange beside banana |
| `prop_coffee_bag` | `(178, 194)` | `left` | `ta_fh_kitchen_coffee` (`item_coffee`) | PR coffee bag on counter |
| `prop_soup_bowl` | `(146, 252)` | `front` | `ta_fh_kitchen_soup` (`item_dinner`) | Evening warm soup/stew bowl |
| `prop_trash_bin` | `(34, 304)` | `right` | `ta_fh_kitchen_trash` (`item_trash_can`) | Kitchen zafacón |
| `prop_dirty_dishes` | `(166, 212)` | `left` | `ta_fh_kitchen_dishes` (`item_plate`) | Shown when `need_messy_home` active |

#### Room 4: `family_house_bedroom` — *El cuarto (Quiet Personal Room — `0` NPCs; bedtime exception, §0.3)*
- **Camera & Shell:** Front-cut `CasaBase` bedroom (`boards` wooden floor planks running horizontally, soft pastel plaster back wall with `0.14` white skirting board, sunlit/moonlit casement window `windowAt`).
- **5-Time-Block Lighting:** Morning dawn beam on quilt; bright daylight; golden afternoon; warm `prop_desk_lamp` pool in `evening`/`night` when `need_tired` cues sleep.
- **Physical Doorways / Exits:**
  - `door_to_living`: `(90, 352, 36, 30)` → `family_house_living` *(bottom doorway chevron)*.
- **Actor Spots:** `spawn: (108, 334)` *(Strictly **0 NPCs** in all 5 time blocks; bedtime exception: Mamá walks the kid in, puts him to bed, then leaves, §0.3)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_bed` | `(58, 226)` | `front` | `ta_fh_bedroom_bed` (`item_bed`) | First tap names la cama; second tap sleeps any time; Mamá puts the kid to bed when tired |
| `prop_blanket_folded` | `(58, 242)` | `front` | `ta_fh_bedroom_pillow` (`item_pillow`) | Cozy folded blanket at foot |
| `prop_alarm_clock` | `(98, 206)` | `front` | `ta_fh_bedroom_morning` (`item_morning`) | Bedside nightstand clock |
| `prop_desk_lamp` | `(110, 204)` | `front` | `ta_fh_bedroom_lamp` (`item_lamp`) | Toggles warm bedside glow |
| `prop_mirror_stand` | `(172, 212)` | `left` | `ta_fh_bedroom_mirror` (`item_mirror`) | Opens Character Creator wardrobe |
| `prop_clothes_rack` | `(154, 198)` | `front` | `ta_fh_bedroom_clothes` (`item_clothes`) | Kid outfit rack |
| `prop_shirt_stack` | `(148, 250)` | `front` | `ta_fh_bedroom_shirt` (`item_shirt`) | Neat clothes stack (messy cue if scattered) |
| `prop_shoebox` | `(176, 266)` | `left` | `ta_fh_bedroom_shoes` (`item_shoes`) | Footwear box beside closet |
| `prop_fan` | `(32, 276)` | `right` | `ta_fh_bedroom_fan` (`item_fan`) | Breezy bedside fan |
| `prop_houseplant` | `(128, 196)` | `front` | `ta_fh_bedroom_plant` (`item_flower`) | Windowsill potted plant |

#### Room 5: `family_house_bathroom` — *El baño (Quiet Personal Room — `0` NPCs)*
- **Camera & Shell:** Front-cut `CasaBase` bathroom (`tiles` white ceramic wall with teal dado band `z: 1.2..1.5`, cool mint/seafoam mosaic floor tiles, built-in 3D porcelain sink vanity & tiled shower partition via `fastBlock`).
- **5-Time-Block Lighting:** Crisp white daylight (`morning`/`midday`/`afternoon`), warm overhead `prop_lightbulb` bath glow (`evening`/`night`).
- **Physical Doorways / Exits:**
  - `door_to_living`: `(90, 352, 36, 30)` → `family_house_living`.
- **Actor Spots:** `spawn: (108, 334)` *(Strictly **0 NPCs** in all 5 time blocks)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_mirror_stand` | `(108, 174)` | `front` | `ta_fh_bathroom_mirror` (`item_mirror`) | Vanity mirror |
| `prop_toothbrush_soap` | `(108, 210)` | `front` | `ta_fh_bathroom_soap` (`item_soap`) | Sink vanity toothbrush & soap |
| `prop_tissue_box` | `(132, 210)` | `front` | `ta_fh_bathroom_towel` (`item_towel`) | Counter tissue / towel care |
| `prop_bucket` | `(44, 248)` | `right` | `ta_fh_bathroom_shower` (`item_shower`) | Bath wash bucket |
| `prop_mop` | `(32, 224)` | `right` | `ta_fh_bathroom_brush` (`item_brush`) | Tidy bath mop beside tub |
| `prop_trash_bin` | `(174, 250)` | `left` | `ta_fh_bathroom_trash` (`item_trash_can`) | Small bath bin |
| `prop_lightbulb` | `(108, 74)` | `front` | `ta_fh_bathroom_light` (`item_electricity`) | Ceiling bulb switch |
| `prop_houseplant` | `(168, 206)` | `left` | `ta_fh_bathroom_plant` (`item_flower`) | Humidity-loving fern |

#### Room 6: `family_house_patio` — *El patio*
- **Camera & Shell:** Outdoor sunlit backyard built with `PpBuild` stone courtyard wall, grass tufts (`e.tufts` + `e.kinds` `KIND_GRASS`), swaying palm/tree leaves (`e.leaves` + `PpBuild.palm` / `bush`), terracotta courtyard paving, and rear glass house wall with open doorway back to `family_house_living`.
- **5-Time-Block Lighting:** Bright morning dew, crisp noon sun, warm late-afternoon gold, cool dusk with coquí chorus (`evening`), starry indigo tropical night (`night`).
- **Physical Doorways / Exits:**
  - `door_to_living`: `(90, 352, 36, 30)` → `family_house_living`.
- **Actor Spots:** `spawn: (108, 334)`, `hermana: (150, 268)`, `coqui_mascota: (46, 236)` *(`ani_coqui`)*, `mama_spot: (68, 324)` *(`midday` only when `hermana` & `coqui_mascota` are at `park_path`)*, `spouse: (148, 268)` *(`b2` `S10` `evening` only, chosen partner)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `ext_tree_shade` | `(170, 178)` | `front` | `ta_fh_patio_tree` (`item_tree`) | Backyard mango/shade tree |
| `ext_sidewalk_planter` | `(44, 198)` | `front` | `ta_fh_patio_flower` (`item_flower`) | Courtyard flower planter |
| `prop_houseplant` | `(46, 242)` | `front` | `ta_fh_patio_plant` (`item_flower`) | Perch beside `ani_coqui` |
| `ani_coqui` | `(46, 236)` | `right` | `ta_fh_patio_coqui` (`item_friend`) | **`coqui_mascota` (`48×48` sprite)** |
| `prop_dining_table` | `(112, 236)` | `front` | `ta_fh_patio_table` (`item_table`) | Outdoor patio table |
| `prop_bistro_chair` | `(144, 242)` | `left` | `ta_fh_patio_chair` (`item_chair`) | Patio seat near Hermana |
| `prop_glass_juice` | `(112, 218)` | `front` | `ta_fh_patio_juice` (`item_juice`) | Refreshment on patio table |
| `prop_bucket` | `(174, 294)` | `left` | `ta_fh_patio_water` (`item_water`) | Garden watering bucket |
| `prop_broom` | `(186, 286)` | `left` | `ta_fh_patio_broom` (`item_broom`) | Sweeping patio broom |
| `ani_cat` | `(72, 262)` | `front` | `ta_fh_patio_cat` (`item_cat`) | Ambient sunny patio napper |

#### Room 7: `home_living` — *Mi apartamento: La sala (A2+ Move-In Home — `0` NPCs)*
- **Camera & Shell:** Corner-cut 3D `FACE = pi/4` starter apartment (`y = 0` back wall, `x = 0` left wall), warm ochre plaster, tiled Caribbean apartment floor (`floorA`/`floorB`), tall shuttered street window, built-in corner shelf. Starts sparse on A2 Day 1 (`prop_moving_box`, `prop_suitcase`) and populates cleanly as `ownedHomeItems` grow.
- **5-Time-Block Lighting:** Sunlit window shafts by day; `prop_desk_lamp` warm cone (`home_lamp_on`) + power-outage dimness toggle (`evening`/`night`).
- **Physical Doorways / Exits:**
  - `door_to_kitchen`: `(18, 152, 24, 58)` → `home_kitchen` *(left arch)*.
  - `door_to_doorstep`: `(90, 352, 36, 30)` → `home_doorstep` *(bottom doorway chevron)*.
- **Actor Spots:** `spawn: (108, 304)` *(Strictly **0 NPCs** in all 5 time blocks)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_sofa` | `(62, 224)` | `front` | `ta_living_sofa` (`item_sofa`) | Apartment sofa |
| `prop_bed` | `(162, 182)` | `left` | `ta_living_bed` (`item_bed`) | Alcove sleep spot (`need_tired`) |
| `prop_dining_table` | `(136, 250)` | `front` | `ta_living_table` (`item_table`) | Small dining/work table |
| `prop_bistro_chair` | `(166, 260)` | `left` | `ta_living_chair` (`item_chair`) | Chair beside table |
| `prop_desk_lamp` | `(148, 232)` | `front` | `ta_living_lamp` (`item_lamp`) | Toggles `home_lamp_on` glow |
| `prop_fan` | `(182, 212)` | `left` | `ta_living_fan` (`item_fan`) | Smoothly animated fan |
| `prop_radio` | `(124, 234)` | `front` | `ta_living_radio` (`item_radio`) | Music toggle |
| `prop_keys` | `(136, 238)` | `front` | `ta_living_key` (`item_key`) | Apartment keys from Doña Carmen |
| `prop_bills_mail` | `(114, 242)` | `front` | `ta_living_bills` (`item_utility_bill`) | Shown when `need_bills` active |
| `prop_moving_box` | `(38, 286)` | `right` | `ta_living_box` (`item_box`) | Day-1 move-in state (`!movedOut` settled) |
| `prop_suitcase` | `(58, 294)` | `front` | `ta_living_suitcase` (`item_suitcase`) | Unpacking move-in suitcase |
| `prop_houseplant` | `(96, 178)` | `front` | `ta_living_plant` (`item_flower`) | Window corner plant |

#### Room 8: `home_kitchen` — *Mi apartamento: La cocina (A2+ Compact Kitchen — `0` NPCs)*
- **Camera & Shell:** Front-cut compact kitchenette (`CocinaK` counter & pale blue tile band palette scaled to a studio galley), single wooden base cabinet run along `v = 0`, compact stove, fridge recess, tiled floor.
- **5-Time-Block Lighting:** Daylight window above sink (`morning`/`midday`/`afternoon`), warm overhead bulb + stove pilot glow (`evening`/`night`).
- **Physical Doorways / Exits:**
  - `door_to_living`: `(90, 352, 36, 30)` → `home_living` *(bottom arch chevron)*.
- **Actor Spots:** `spawn: (108, 310)` *(Strictly **0 NPCs** in all 5 time blocks)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_fridge` | `(38, 198)` | `right` | `ta_kitchen_fridge` (`item_fridge`) | Apartment fridge |
| `prop_stove` | `(104, 194)` | `front` | `ta_kitchen_stove` (`item_stove`) | Compact 2-burner stove |
| `prop_cooking_pot` | `(104, 168)` | `front` | `ta_kitchen_pot` (`item_pot`) | Simmering dinner pot |
| `prop_mug` | `(148, 238)` | `front` | `ta_kitchen_coffee` (`item_coffee`) | Morning coffee mug |
| `prop_water_bottle` | `(166, 238)` | `front` | `ta_kitchen_water` (`item_water`) | Hydration cue (`hungry`/`tired`) |
| `prop_bread` | `(132, 238)` | `front` | `ta_kitchen_bread` (`item_bread`) | Counter breakfast bread |
| `prop_coffee_bag` | `(156, 180)` | `front` | `ta_kitchen_coffee_bag` (`item_coffee`) | Countertop coffee bag |
| `prop_dirty_dishes` | `(146, 182)` | `front` | `ta_kitchen_dishes` (`item_plate`) | Shown when `need_messy_home` active |
| `prop_trash_bin` | `(180, 294)` | `left` | `ta_kitchen_trash` (`item_trash_can`) | Kitchen waste bin |
| `prop_broom` | `(32, 294)` | `right` | `ta_kitchen_broom` (`item_broom`) | Cleaning cue (`need_messy_home`) |
| `prop_mop` | `(44, 300)` | `right` | `ta_kitchen_mop` (`item_mop`) | Cleaning cue (`need_messy_home`) |

#### Room 9: `home_doorstep` — *El portal / La entrada (A2+ Exterior Landing)*
- **Camera & Shell:** 3D exterior apartment stoop & carport walkway (`PpBuild` concrete steps, iron balcony railing above, street curb, street lamp, raised mailbox post).
- **5-Time-Block Lighting:** Sunlit stucco & asphalt (`morning`..`afternoon`), warm `ext_street_lamp` halo & lit doorway lantern (`evening`/`night`).
- **Physical Doorways / Exits:**
  - `door_to_living`: `(90, 146, 36, 56)` → `home_living` *(apartment entry door)*.
  - `exit_to_town_map`: `(76, 352, 64, 30)` → `town_map` *(sidewalk exit chevron)*.
- **Actor Spots:** `spawn: (108, 318)`, `duena: (66, 232)` *(`morning`)*, `vecino: (152, 232)` *(`afternoon`)*, `vecina: (152, 236)` *(`evening`)* *(never `> 1` NPC; strictly `a2_adult`)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `ext_sidewalk_planter` | `(166, 212)` | `front` | `ta_doorstep_balcony` (`item_balcony`) | Stoop planter box |
| `ext_street_lamp` | `(186, 292)` | `left` | `ta_doorstep_lamp` (`item_street`) | Glowing curb lamp at night |
| `prop_mailbox` | `(38, 258)` | `right` | `ta_doorstep_mailbox` (`item_mail`) | Apartment mailbox |
| `prop_bills_mail` | `(46, 246)` | `front` | `ta_doorstep_bill` (`item_utility_bill`) | Raised flag/envelope when `need_bills` |
| `prop_keys` | `(84, 246)` | `front` | `ta_doorstep_key` (`item_key`) | Key handoff prop |
| `prop_phone` | `(124, 258)` | `front` | `ta_doorstep_phone` (`item_cell_phone`) | Neighbor message cue |
| `prop_umbrella_stand` | `(128, 198)` | `front` | `ta_doorstep_hallway` (`item_hallway`) | Entryway umbrella stand |
| `prop_houseplant` | `(72, 196)` | `front` | `ta_doorstep_stairs` (`item_stairs`) | Landing fern |
| `veh_car_sedan` | `(52, 336)` | `right` | `ta_doorstep_car` (`item_car`) | Carport sedan (`carport` spot) |

#### Room 10: `colmado_interior` — *El colmado (Neighborhood Grocery)*
- **Camera & Shell:** Corner-cut 3D `FACE = pi/4` interior modeled directly on `ColmadoDentro` (`RX1 = 21`, `RY1 = 12`, `WH = 3.3`): back wall (`y = 0`, lit mint plaster) with 2-tier wooden grocery shelves (`x: 2..19`), left wall (`x = 0`, shaded) with shop window (`vitrina`) + street entrance, front wooden service counter (`y = 3.5`) separating Don Luis's aisle from the customer floor, and glass beverage cooler on the right wall.
- **5-Time-Block Lighting:** Sunlit `vitrina` light patch on floor (`morning`/`midday`/`afternoon`), warm interior hanging bulbs & glowing cooler (`evening`), shuttered/closed (`night`).
- **Physical Doorways / Exits:**
  - `door_to_town_map`: `(90, 352, 36, 30)` → `town_map` *(front glass door exit chevron)*.
- **Actor Spots:** `spawn: (108, 330)`, `mama_spot: (64, 318)` *(`a1_kid` only; `44 px` from spawn)*, `colmado_clerk: (112, 186)` *(behind the 3D counter; `140.5 px` from `mama_spot`, `144 px` from `spawn`)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `prop_cash_register` | `(74, 214)` | `front` | `ta_colmado_register` (`item_money_pr`) | Left end of counter |
| `prop_paper_grocery_bag` | `(136, 214)` | `front` | `ta_colmado_bag` (`item_box`) | Slides on purchase |
| `prop_menu_board` | `(154, 118)` | `front` | `ta_colmado_special` (`item_bread`) | Daily specials board |
| `prop_bread` | `(44, 166)` | `front` | `ta_colmado_bread` (`item_bread`) | Back shelf bread |
| `prop_rice_bag` | `(70, 166)` | `front` | `ta_colmado_rice` (`item_rice`) | Back shelf rice sack |
| `prop_canned_food` | `(96, 166)` | `front` | `ta_colmado_can` (`item_can`) | Back shelf canned goods |
| `prop_coffee_bag` | `(122, 166)` | `front` | `ta_colmado_coffee` (`item_coffee`) | Back shelf café |
| `prop_egg_carton` | `(148, 166)` | `front` | `ta_colmado_egg` (`item_egg`) | Back shelf eggs |
| `prop_pastry_case` | `(104, 214)` | `front` | `ta_colmado_cake` (`item_cake`) | Counter glass pastry case |
| `prop_cake_slice` | `(118, 214)` | `front` | `ta_colmado_cake_slice` (`item_cake`) | Countertop cake slice |
| `prop_apple` | `(28, 244)` | `front` | `ta_colmado_apple` (`item_apple`) | Left produce bin row 1 |
| `prop_orange` | `(50, 244)` | `front` | `ta_colmado_orange` (`item_orange`) | Left produce bin row 1 |
| `prop_banana` | `(72, 244)` | `front` | `ta_colmado_banana` (`item_banana`) | Left produce bin row 1 |
| `prop_avocado` | `(28, 272)` | `front` | `ta_colmado_avocado` (`item_avocado`) | Left produce bin row 2 |
| `prop_tomato` | `(50, 272)` | `front` | `ta_colmado_tomato` (`item_tomato`) | Left produce bin row 2 |
| `prop_onion` | `(72, 272)` | `front` | `ta_colmado_onion` (`item_onion`) | Left produce bin row 2 |
| `prop_fridge` | `(182, 250)` | `left` | `ta_colmado_cooler` (`item_fridge`) | Right beverage cooler |
| `prop_milk_carton` | `(170, 232)` | `left` | `ta_colmado_milk` (`item_milk`) | Cooler dairy |
| `prop_butter` | `(170, 248)` | `left` | `ta_colmado_butter` (`item_butter`) | Cooler butter |
| `prop_cheese` | `(170, 264)` | `left` | `ta_colmado_cheese` (`item_cheese`) | Cooler cheese |
| `prop_water_bottle` | `(170, 280)` | `left` | `ta_colmado_water` (`item_water`) | Cooler water |
| `prop_glass_juice` | `(170, 296)` | `left` | `ta_colmado_juice` (`item_juice`) | Cooler juice |
| `prop_iced_drink` | `(170, 312)` | `left` | `ta_colmado_soda` (`item_soda`) | Cooler cold soda |
| `prop_fan` | `(184, 166)` | `left` | `ta_colmado_fan` (`item_fan`) | Corner wall fan (smooth) |

#### Room 11: `plaza_square` — *La plaza (Town Square)*
- **Camera & Shell:** Open-air colonial town square built on `PpBuild` cobblestone/terracotta plaza pavers (`planeFace` with radial stone joint pattern), tropical sky backdrop (`0..84 px`), perimeter low stone planters, central fountain basin with `Glint` water sparkles (`drawGlints`), and swaying `ext_tree_shade` foliage (`e.leaves`).
- **5-Time-Block Lighting:** Morning sky blue + cool fountain mist; bright midday zenith; warm golden late afternoon; purple dusk with glowing `ext_street_lamp`s (`evening`); starry night watch (`night`).
- **Physical Doorways / Exits:**
  - `exit_to_town_map`: `(76, 352, 64, 30)` → `town_map` *(south plaza boulevard chevron)*.
- **Actor Spots:** `spawn: (108, 328)`, `mama_spot: (66, 318)` *(only when scheduled NPC count `< 2`)*, `abuelo: (46, 232)`, `vendor_plaza: (164, 224)`, `vecina: (156, 266)`, `vecino: (154, 268)`, `police_civic: (108, 248)` *(all active combinations stay `>= 42 px` apart and strictly `<= 2` NPCs)*.
- **Meshy Sprite Placement Table:**

| Sprite ID | Anchor `(x, y)` | Facing | Touch Area (`itemId`) | Dynamic / Role |
| --- | --- | --- | --- | --- |
| `ext_plaza_fountain` | `(108, 174)` | `front` | `ta_plaza_water` (`item_water`) | Central sparkling fountain (`drawGlints`) |
| `ext_park_bench` | `(52, 238)` | `front` | `ta_plaza_bench` (`item_park_bench`) | Abuelo's shaded plaza bench |
| `ext_tree_shade` | `(32, 172)` | `front` | `ta_plaza_tree` (`item_tree`) | Swaying flamboyán/shade canopy |
| `ext_street_lamp` | `(186, 176)` | `left` | `ta_plaza_lamp` (`item_street`) | Glowing dusk/night plaza lamp |
| `ext_sidewalk_planter` | `(168, 168)` | `front` | `ta_plaza_flower` (`item_flower`) | Colonial corner flower planter |
| `veh_food_cart` | `(164, 214)` | `left` | `ta_plaza_shaved_ice` (`item_shaved_ice`) | Don Pedro's piragua/snack cart |
| `prop_iced_drink` | `(154, 218)` | `front` | `ta_plaza_iced_drink` (`item_ice_cream`) | Chilled piragua/refreshment cup |
| `prop_coffee_cup_takeaway` | `(174, 218)` | `front` | `ta_plaza_coffee` (`item_coffee`) | Takeaway café cup on cart |
| `prop_menu_board` | `(184, 238)` | `left` | `ta_plaza_kiosk` (`item_work_job`) | Cart menu board |
| `prop_trash_bin` | `(28, 286)` | `right` | `ta_plaza_trash` (`item_trash_can`) | Plaza zafacón |
| `ani_bird_pigeon` | `(90, 206)` | `right` | `ta_plaza_bird` (`item_bird`) | Ambient fountain pigeon (`48×48`) |
| `ani_dog` | `(74, 276)` | `left` | `ta_plaza_dog` (`item_dog`) | Friendly plaza dog (`48×48`) |

---

### 3.3 3D Exterior Town Map (`town_map`) Spec (For `#758`)

The Town Map replaces all `fillRect()` flat building facades in `town_map_art.dart` with a true **3D neighborhood block map drawn on Flutter's GPU `Canvas`** (`CustomPainter`, up to 60 fps, `#1399`; §0.7):

1. **3D Ground Plane & Streets:**
   - Asphalt streets with anti-aliased perspective lane markings, raised concrete sidewalks/curbs, a sandy coastal eastern edge and sea with a smooth animated shimmer beside `node_town_beach` and `node_town_fort`, and a grassy park quadrant around `node_town_park` and `node_family_house`.
   - Soft shadows across all blocks, buildings, and trees; a smooth 5-`TownTimeBlock` sky horizon gradient & warm radial `ext_street_lamp` glows in `evening`/`night`.
2. **15-Node `town_layout.json` Mapping to Verified `ext_*` Sprites:**
   - **Residential & Home Blocks:** `family_house` (`node_family_house`) & `home` (`node_home`) render `ext_apartment_home` paired with `ext_sidewalk_planter` and `ext_tree_shade` (distinct warm cream vs. terracotta trim tint + `TownSignOverlay`).
   - **Commercial & Civic Corners:** `grocery_store` (`node_grocery_store`), `diner` (`node_diner`), `clothing_shop` (`node_clothing_shop`), `bank` (`node_bank`), `clinic` (`node_clinic`), `pharmacy` (`node_pharmacy`), `garage` (`node_garage`), and `workplace` (`node_workplace`) render `ext_corner_shop` / `ext_street_set` structures with distinct roof/awning palettes and `TownSignOverlay` labels.
   - **Plaza, Park, Beach & Fort:** `town_square` (`node_town_square`) renders `ext_plaza_fountain` + `ext_park_bench` + `veh_food_cart`; `town_park` (`node_town_park`) renders `ext_tree_shade` + `ext_park_bench`; `bus_stop` (`node_bus_stop`) renders `ext_street_lamp` + `ext_park_bench` + `veh_bus`; `town_beach` (`node_town_beach`) & `town_fort` (`node_town_fort`) render coastal palms, the shimmering sea, and a flat-roofed stone fort parapet.
   - **Closed-Place Treatment (every place not open yet, Dec 5, §0.1):** A2+/B1 buildings and A1 places before their stage gate show closed dark wooden shutters, muted desaturated wall tint, and a `prop_padlock` badge sprite on the door — visibly part of the living town from Day 1 (`a1_kid`), never hidden behind an empty void.
3. **All 7 `veh_*` Sprites in Town Motion & Travel:**
   - `veh_bus`: parked/arriving at `bus_stop` (`node_bus_stop`) and transit animation along `street_market_main` / `street_residential_west`.
   - `veh_car_sedan`: parked at `home` carport / `garage` and A2+ car travel animation.
   - `veh_bicycle`: A1/A2 kid/neighbor travel along park/residential paths.
   - `veh_moto_red` & `veh_moto_smooth`: A2+ street traffic / delivery scooter along `street_market_east` & `street_office_ave`.
   - `veh_delivery_van`: parked outside `grocery_store` / `workplace` supply bay.
   - `veh_food_cart`: stationed in `town_square` (`node_town_square`) by Don Pedro.
4. **Wordless Live Need Cues & Travel Pre-Baking:**
   - Open buildings with active needs display wordless, smoothly animated cues (rising bread steam above `grocery_store`/`diner`, raised mailbox flag / envelope glint at `home`, friendly waving silhouette at `family_house`/`town_square`) plus wordless `TownNeedBadge` icons — **strictly zero numeric meters or counts**.
   - A street route highlight (a generic active travel route cue) pulses smoothly along the active `TownStreet` path during walking/riding travel, drawn as a GPU `Canvas` path (no per-tick re-bake).

---

## 4. Verified Meshy Sprite Cross-Reference (`100%` Reconciled Against `manifest.json`)

All sprite placements in this document are verified against `/Users/salimocasio/coqui-qwen/town-assets/baked/manifest.json` (`137` total baked assets):

| Category | Count | Dimensions | Runtime Pack | Verified Asset IDs |
| --- | --- | --- | --- | --- |
| **Bodies** | `14` | `48×64` | `creator_sprites.bin` | `body_apron`, `body_cardigan`, `body_casual_skirt`, `body_casual_tee`, `body_child`, `body_coat_medical`, `body_formal_dress`, `body_formal_suit`, `body_hoodie`, `body_kid_dress`, `body_kid_hoodie`, `body_kid_overalls`, `body_toddler_romper` *(saved as `body_toddler` in the local bake, §4.1)*, `body_work_shirt` |
| **Hair** | `10` | `48×64` | `creator_sprites.bin` | `hair_bob`, `hair_braids`, `hair_bun`, `hair_curly_afro`, `hair_fade`, `hair_long_straight`, `hair_ponytail`, `hair_short_messy`, `hair_side_part`, `hair_wavy_mid` |
| **Accessories** | `14` | `48×64` | `creator_sprites.bin` | `acc_backpack`, `acc_beanie`, `acc_beard_short`, `acc_bouquet`, `acc_briefcase`, `acc_cap`, `acc_glasses_rect`, `acc_glasses_round`, `acc_helmet_moto`, `acc_mustache`, `acc_sunglasses`, `acc_sunhat`, `acc_tote_bag`, `acc_umbrella` |
| **Props** | `79` | `48×48` | `town_world_sprites.bin` | `prop_alarm_clock`, `prop_apple`, `prop_avocado`, `prop_banana`, `prop_bandage_box`, `prop_bed`, `prop_bills_mail`, `prop_bistro_chair`, `prop_blanket_folded`, `prop_bread`, `prop_broom`, `prop_bucket`, `prop_butter`, `prop_cake_slice`, `prop_canned_food`, `prop_cash_register`, `prop_cheese`, `prop_clipboard`, `prop_clothes_rack`, `prop_coffee_bag`, `prop_coffee_cup_takeaway`, `prop_cooking_pot`, `prop_croissant_plate`, `prop_cutlery`, `prop_desk_lamp`, `prop_dining_table`, `prop_dirty_dishes`, `prop_egg_carton`, `prop_espresso_machine`, `prop_fan`, `prop_folders`, `prop_for_sale_sign`, `prop_fridge`, `prop_frying_pan`, `prop_gift_box`, `prop_glass_juice`, `prop_hammer`, `prop_houseplant`, `prop_iced_drink`, `prop_keys`, `prop_laptop`, `prop_lightbulb`, `prop_mailbox`, `prop_medicine_bottle`, `prop_menu_board`, `prop_milk_carton`, `prop_mirror_stand`, `prop_mop`, `prop_moving_box`, `prop_mug`, `prop_office_chair`, `prop_onion`, `prop_orange`, `prop_padlock`, `prop_paint_can`, `prop_paper_grocery_bag`, `prop_pastry_case`, `prop_phone`, `prop_plate`, `prop_radio`, `prop_rice_bag`, `prop_screwdriver`, `prop_serving_tray`, `prop_shirt_stack`, `prop_shoebox`, `prop_sofa`, `prop_soup_bowl`, `prop_stove`, `prop_suitcase`, `prop_thermometer`, `prop_tissue_box`, `prop_tomato`, `prop_toolbox`, `prop_toothbrush_soap`, `prop_trash_bin`, `prop_umbrella_stand`, `prop_water_bottle`, `prop_wedding_cake`, `prop_wrench` |
| **Exteriors** | `8` | `96×64` | `town_world_sprites.bin` | `ext_apartment_home`, `ext_corner_shop`, `ext_park_bench`, `ext_plaza_fountain`, `ext_sidewalk_planter`, `ext_street_lamp`, `ext_street_set`, `ext_tree_shade` |
| **Vehicles** | `7` | `96×64` | `town_world_sprites.bin` | `veh_bicycle`, `veh_bus`, `veh_car_sedan`, `veh_delivery_van`, `veh_food_cart`, `veh_moto_red`, `veh_moto_smooth` |
| **Animals** | `5` | `48×48` | `town_world_sprites.bin` | `ani_bird_pigeon`, `ani_bird_tropical`, `ani_cat`, `ani_coqui`, `ani_dog` |

### 4.1 Reconciliation Notes Against Pages 31 & 32

- **Kid / Toddler Bodies:** The app's `creator_manifest.json` ships 4 kid bodies: `body_child`, `body_kid_dress`, `body_kid_hoodie` and `body_kid_overalls`. The toddler body's ID is **`body_toddler_romper`**, as in the baker (`coqui/tool/town_baker/missing_assets.dart`) and pages 31 and 32. The local bake saved it under the old name `body_toddler`, and no app pack has it under either name. Rename it when it is packed (`#796`). Until then the picker offers four. Do **not** invent a separate pajama ID.
- **Unbaked Dish / Snack Concepts:** Earlier curriculum prose referenced conceptual rice-and-beans plates or standalone piragua cups that were never baked into `manifest.json`. Town v1 strictly uses verified baked proxies (`prop_rice_bag` + `prop_cooking_pot` + `prop_soup_bowl`, and `veh_food_cart` + `prop_iced_drink`). Zero unverified sprite IDs may appear in room JSONs or `feature_town` code.

---

## 5. Anti-Slop Visual & Gameplay Acceptance Checklist (Mandatory PR Gate)

Every Town implementation PR (`#757`, `#758`, `content/town/es/`, `coqui_world`, `feature_town`) must pass **both** Part A and Part B before merge.

### Part A — Automated CI / Test Gates

| # | Gate | Exact Pass Criterion |
| --- | --- | --- |
| 1 | **Zero `fillRect` Slop** | Zero `fillRect()` placeholder furniture, props, trees, or buildings in `town_room_art.dart`, `town_room_visuals.dart`, and `town_map_art.dart`. All room shells and map ground are smooth 3D GPU `Canvas` geometry (§0.7); all props/exteriors/vehicles/animals draw verified HD sprite images. |
| 2 | **100% Sprite ID Validity** | Every sprite ID referenced in `content/town/es/` and `feature_town` exists in `manifest.json` / `town_world_sprites.bin` / `creator_sprites.bin`. |
| 3 | **Animal Sprite Gate (`ani_coqui`)** | `coqui_mascota` (and any NPC with non-null `spriteId` / `ani_*`) renders via `town_world_sprites.bin` (`48×48`), never via human `CharacterCompositor`. |
| 4 | **Hard Cast Cap (`<= 2` Interior)** | Automated test across all 11 v1 rooms × all 5 `TownTimeBlock`s × (`a1_kid`, `a2_adult`, `b2`) asserts actor count `<= 2`, `== 0` in `family_house_bedroom`, `family_house_bathroom`, `home_living`, `home_kitchen`, and `== ['mama']` in Day-1 `family_house_front`. |
| 5 | **CEFR & Life-Stage Gates** | `spouse_f` / `spouse_m` never appear below `b2` or in `a1_kid` (and at most 1 matching `chosenSpouseId`); `duena` / `vecino` / `vecina` never appear in `a1_kid` or inside any bedroom/living/kitchen. |
| 6 | **Actor Separation & Bounds** | All active actor foot anchors inside `walkablePolygon` (or clerk counter strip) with `>= 28 px` Euclidean and `>= 34 px` same-band horizontal separation. |
| 7 | **Zero Grid `touchAreas` Slop** | Zero 4-column grid `touchAreas` in v1 `content/town/es/rooms/*.json`; every tappable thing and door hit-tests against its projected 3D bounding box in the active view (§0.6), and every room has walk-through doors. |
| 8 | **Engine & Repo Checks** | Smooth GPU `Canvas` rendering at up to 60 fps on the phone, with zero `PpEngine`, `PixelView`, `FilterQuality.none`, Bayer dither or 5-step ramps in `feature_town` (§0.7); `dart run tool/check_boundaries.dart`, `check_noche_tokens.py`, `dart format --output=none --set-exit-if-changed .`, `flutter analyze`, and `bash coqui/tool/test_all.sh` all pass. |
| 9 | **Pedagogical & UX Guardrails** | Zero numeric need meters/counts, zero pet names, zero honor-system buttons, zero machine-translated lesson pages or English translation walls (while preserving on-demand single-word tap meaning per root `AGENTS.md` / `#434`), max 1 due word per graded line, no scaffold allowlist or one-new-word-per-line rule (§0.4), FR/AR proof packs intact. |
| 10 | **ES Cast & Schedule Migration** | `content/town/es/npcs.json` MUST be migrated to populate `homeRoomId`, `roomSchedule`, `minLifeStage`, `spriteId`, and `requiresFlag` before Town v1 ships (enforced by a CI/unit test rejecting any unscheduled `es` NPC; fallback to `homeBuildingId` + `spots` is strictly limited to minimal `content/town/fr/` and `content/town/ar/` proof packs). |
| 11 | **Clean HUD** | The room screen shows only the §0.2 controls; the caption never reaches a 3rd row at 360 px; the mic-off toggle is absent without a speaking turn. |
| 12 | **Line bank rules** | No clip stitched; shuffled-deck picking; never the same line back to back; subtitle text equals clip text; unrecorded lines skipped. |
| 13 | **Reachability & doors** | Every tappable thing and door reachable around footprints; no spot/spawn inside a footprint; walking into a door goes through it. |

### Part B — Mandatory Visual PNG Screenshot Review Gate (Salim Sign-Off)

**Kitchen proof first (§0.6):** 4 corner views × 2 zoom steps + a short screen recording of a turn, judged on Salim's phone before any other room.

Before merging `#757` or `#758`, the PR must attach real rendered `216×384` (and scaled preview) PNG screenshots for visual inspection:

1. **Required Room PNGs (`#757`):**
   - `family_house_front` (`morning` with ONLY `mama` in `mama_kneeling` pose beside kid; `evening` with porch lantern glow).
   - `family_house_living` (`morning` with `mama`; `evening` with `papa` + warm `prop_desk_lamp` light cone).
   - `family_house_kitchen` (`morning` with `abuela` at stove/counter + `mama`, rising pot steam, Meshy table props).
   - `family_house_patio` (`morning` with `hermana` + `48×48` `ani_coqui` frog sprite perched by `prop_houseplant`, zero 3rd actor).
   - `family_house_bedroom` (`night` quiet empty room — `0` NPCs, `prop_bed` + warm lamp).
   - `colmado_interior` (`midday` with Don Luis alone behind the 3D wooden counter, Meshy shelf/produce goods, Mamá at entrance spot `>= 96 px` away).
   - `plaza_square` (`morning` with `ext_plaza_fountain`, `veh_food_cart`, `ext_park_bench`, `abuelo`, `vendor_plaza`; `night` with `ext_street_lamp` glow + `police_civic`).
2. **Required Town Map PNGs (`#758`):**
   - `town_map` (`morning` full 3D street grid with `ext_*` exteriors, golden path highlight, shuttered/padlocked locked A2+ buildings, and wordless need cues).
   - `town_map` (`evening`/`night` with street-lamp halos and lit interior windows).
   - `town_map` active travel frame showing `veh_bus` / `veh_car_sedan` / `veh_bicycle` moving cleanly along a street edge.

#### 8-Point Human Visual Inspection Rubric
1. **3D Perspective Depth:** Walls, floors, counters, and curbs read as solid 3D geometry drawn on the GPU `Canvas` with soft shadows (matching `ColmadoDentro` / `CasaBase` / `CocinaK`), never flat 2D boxes.
2. **Crisp Meshy Sprites:** Every prop, vehicle, exterior, and animal renders cleanly at proper anchor scale without clipping walls or floating in mid-air.
3. **Zero Clown-Car Crowding:** Every interior looks breathable (`0–2` actors) with clear floor space and distinct silhouettes.
4. **Coquí Is a Frog:** `ani_coqui` visibly renders as the green tree frog, never a human placeholder.
5. **Clear Doors:** Doors carry an icon + Spanish sign and are immediately obvious; the floor arrow shows only on the door Mamá is leading to.
6. **Legible Time-of-Day Mood:** Morning, midday, afternoon, evening, and night frames show clear atmospheric color/light shifts.
7. **Zero UI / Text Clutter:** only the map button, need badges, fading room title and caption on the room screen; `TownSignOverlay` sits cleanly on signboards; zero numeric need counters, zero stacked dialogue modals.
8. **Touch Alignment:** Highlight rims and tap targets sit directly on the visible Meshy props and doorways.
