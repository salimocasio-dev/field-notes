# 32. A1-in-Town Unified Curriculum, Kid + Mamá Map & A1-First Roadmap Spec

- **Story:** `#646` (`T7.1` — `lane:docs`)
- **Parent Epic:** `#519` (`T7` — A1 First: A1 Inside the Same Town World — Kid + Mamá & Retiring Legacy A1)
- **Updated:** `#934` (Dec 5, 2026 — see page 34 §0)
- **Feeds:** `#648` (`T7.2` `lane:content`), `#649` (`T7.3` `lane:feature_town`), and `#544` (`T5.3` `lane:app`)
- **Reconciled Against:** [`docs/proyecto/02-all-40-scenes.md`](02-all-40-scenes.md), [`docs/proyecto/08-build-log-a1.md`](08-build-log-a1.md), [`docs/proyecto/28-town-epics.md`](28-town-epics.md), [`docs/proyecto/30-a2-pr-lexicon.md`](30-a2-pr-lexicon.md), [`docs/proyecto/31-town-cast-voices.md`](31-town-cast-voices.md), [`content/town/es/town_layout.json`](../../content/town/es/town_layout.json), [`content/town/es/items.json`](../../content/town/es/items.json), [`content/town/es/npcs.json`](../../content/town/es/npcs.json), [`coqui/packages/core/coqui_contracts/lib/src/town.dart`](../../coqui/packages/core/coqui_contracts/lib/src/town.dart), and [`coqui/tool/town_baker/missing_assets.dart`](../../coqui/tool/town_baker/missing_assets.dart)

> **Salim's Dec 2, 2026 A1-First Override (Verbatim):**
> - `"there are no learners. its just me. A1 comes firrst."`
> - `"A1 inside the new town. reworks to fit the new design. as long as we can still use the frensh proof it can still go"`
> - `"every character needs their own voice... I think I want google for everything, no problem to re-record lines. The acting and custom voices are worth it."`

> **Dec 5, 2026 Override (page 34 §0 has Salim's words):**
> 1. Day 1 is the family house; other places open by the `>= 75%` gate and show closed on the map; the five-minute tour is dropped. ([`34-town-v1-game-design.md` §0.1](34-town-v1-game-design.md))
> 2. Clean screen: map button, fading room title, actionable need badges, one-line caption; Morning/moon/duplicate Map/Review (with companion) removed; mic-off only during a speaking turn. ([§0.2](34-town-v1-game-design.md))
> 3. Bed: first tap names "la cama", second tap sleeps any time, Mamá puts the kid to bed when tired. ([§0.3](34-town-v1-game-design.md))
> 4. Natural parent-to-toddler talk; no scaffold, no one-new-word rule; non-object words taught in real moments. ([§0.4](34-town-v1-game-design.md))
> 5. Whole-recorded line bank with many variations per family voice, shuffled-deck picking, up to `$1.00`. ([§0.5](34-town-v1-game-design.md))
> 6. True 3D corner rooms, solid furniture, walk-through doors. ([§0.6](34-town-v1-game-design.md))
> 7. Dec 13, 2026: smooth GPU Flutter `Canvas` rendering at up to 60 fps replaces the pixel engine; no pixelation, existing HD sprites and props. ([§0.7](34-town-v1-game-design.md))

> [!CAUTION]
> **Standing Guardrails (Non-Negotiable):**
> - **Spend:** every paid call needs Salim's yes to its exact figure. Approved: Wave 1 Town voice recording up to `$1.00` cumulative (Dec 5, page 34 §0.5); `$0.2962` already spent on the first 860 clips. Zero Voice Design, Azure, ElevenLabs, or Meshy credit calls. (Re-drawing the Meshy models we already have costs `$0`.)
> - **`historia/cuentos/` untouched:** Never modify or push under `historia/cuentos/`.
> - **Zero legacy A1 coupling:** Zero `coqui_scenes`, `SceneSheet`, or `feature_story` dependencies. Everything runs on `coqui_world`, `coqui_content`, `coqui_ui`, and `feature_town`, drawn with smooth GPU Flutter `Canvas` rendering at up to 60 fps (page 34 §0.7).
> - **Zero pet names:** `mi amor`, `nene`, `nena`, `cariño` are strictly banned for every character (including Mamá, Papá, Abuela, and Abuelo).
> - **Zero dating framing & zero religious phrasing:** No dating mechanics or vocabulary anywhere.
> - **Puerto Rican Spanish everywhere (`es-PR` default):** Always *ustedes* (never *vosotros*); everyday PR lexical defaults with accepted dialect synonyms.
> - **Zero translation, zero LLM, zero honor-system buttons:** No machine-translated lesson pages or English translation walls (a single word the learner taps shows its meaning, `#434`), no LLM calls, no "I said it" self-report buttons, max **1 due word per graded line**.
> - **French (`#542`) & Arabic (`#543`) proof packs 100% intact:** `content/town/fr/` (`T6.4a`) and `content/town/ar/` (`T6.4b`) run unchanged on the exact same language-agnostic engine and data-driven room screen (`T5.1`/`T5.3`).

---

## 1. Unified Town World Architecture (No Separate A1 "Place" Model)

A1 does **not** live on a separate island or in separate legacy `coqui_scenes`. A1 plays inside the **exact same connected small-town street graph** (`TownLayout`) as A2, B1, and B2. Early learners simply start at `family_house` in `a1_kid` mode while every place not open yet (A1 places before their stage gate and A2+ buildings) shows as closed on the Town map until the learner's words and CEFR progression open it.

### 1.1 Connected 15-Node Street Graph (`content/town/es/town_layout.json`)

[`content/town/es/town_layout.json`](../../content/town/es/town_layout.json) currently defines **12 nodes and 12 buildings** (`home`, `grocery_store`, `town_square`, `diner`, `clothing_shop`, `bus_stop`, `garage`, `bank`, `clinic`, `pharmacy`, `workplace`, `family_house`). To accommodate all 10 legacy A1 stages (`El parque`, `La playa`, `El fuerte`) cleanly inside the same coastal small town without inventing a separate A1 world, `T7.2` (`#648`) adds **3 unified coastal-town outdoor/landmark nodes** (also reused directly by A2 `S7` Free Time and `B1` outings) for **15 connected nodes total**:

| Node ID | Coords `(x, y)` | Building ID | Level Gate | Unlock Words | Entry Room ID | Primary Area | Status |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `node_family_house` | `(60, 140)` | `family_house` | **`a1`** *(promoted from `b2`)* | `[]` *(open from Day 1, Stage A1-1)* | `family_house_front` | `lonely` | **Existing node promoted to `a1` start**; stays open for A2 `S10` & `B2` |
| `node_home` | `(60, 240)` | `home` | `a1` *(A2 move-in target)* | `[]` | `home_living` | `tired` | Existing (1 block south of `family_house` via `street_home_north`) |
| `node_bus_stop` | `(160, 240)` | `bus_stop` | `a1` *(Stage A1-5 platform)* / `a2` transit | `[]` *(unlocked by Stage A1-4 >= 75% `met`; bus riding A2)* | `bus_stop_platform` | `bills` | Existing (teaches `La parada`, `La calle` crossing) |
| `node_grocery_store` | `(260, 240)` | `grocery_store` | `a1` | `[]` *(unlocked by Stage A1-3 >= 75% `met`)* | `colmado_interior` | `hungry` | Existing (`El colmado`: Stage A1-4 + A2 `S3`) |
| `node_diner` | `(360, 240)` | `diner` | `a1` *(Stage A1-8 family meal)* / `a2` full | `[]` *(supervised A1 entry via Stage A1-7 >= 75% `met`; `["item_lunch", "item_menu"]` gates adult A2 independent ordering once `lifeStage == 'a2_adult'`)* | `diner_interior` | `hungry` | Existing (`La fonda`: opens Stage A1-8 with Mamá, full A2 `S3`) |
| `node_town_square` | `(260, 140)` | `town_square` | `a1` | `[]` *(unlocked by Stage A1-5 >= 75% `met`)* | `plaza_square` | `lonely` | Existing (`La plaza`: Stage A1-6 + A2 `S7`) |
| `node_clothing_shop` | `(360, 140)` | `clothing_shop` | `a2` | `["item_shirt", "item_dress"]` | `clothing_shop_interior` | `messyHome` | Existing (visible locked exterior at A1-5 `Las tiendas`) |
| `node_bank` | `(260, 40)` | `bank` | `a2` | `["item_bank", "item_card"]` | `bank_lobby` | `bills` | Existing (visible locked exterior at A1-5 `Las tiendas`) |
| `node_workplace` | `(360, 40)` | `workplace` | `b1` | `["item_office", "item_interview"]` | `workplace_office` | `bills` | Existing (visible locked exterior at A1-5 `Las tiendas`) |
| `node_clinic` | `(160, 40)` | `clinic` | `a2` | `["item_appointment", "item_fever"]` | `clinic_reception` | `tired` | Existing (visible locked exterior at A1-5 `Las tiendas`) |
| `node_pharmacy` | `(60, 40)` | `pharmacy` | `a2` | `["item_pharmacy", "item_prescription"]` | `pharmacy_counter` | `tired` | Existing (visible locked exterior at A1-5 `Las tiendas`) |
| `node_garage` | `(60, 340)` | `garage` | `a2` | `["item_car", "item_gasoline"]` | `garage_bay` | `bills` | Existing (visible locked exterior; unlocked A2 `S5`) |
| **`node_town_park`** | **`(160, 140)`** | **`town_park`** | **`a1`** | **`[]`** *(unlocked by Stage A1-1 >= 75% `met`)* | **`park_path`** | **`lonely`** | **New unified coastal-town node** (A1-2 + A2 `S7` / `B1`) |
| **`node_town_beach`** | **`(460, 240)`** | **`town_beach`** | **`a1`** | **`[]`** *(unlocked by Stage A1-6 >= 75% `met`)* | **`beach_shore`** | **`lonely`** | **New unified coastal-town node** (A1-7 + A2 `S7` / `B1`) |
| **`node_town_fort`** | **`(460, 140)`** | **`town_fort`** | **`a1`** | **`[]`** *(unlocked by Stage A1-9 >= 75% `met`)* | **`fort_approach`** | **`lonely`** | **New unified coastal-town node** (A1-10 graduation + A2 `S7`) |

#### A1 Venue & Room Unlock Schedule (Places and Teaching Order, Strictly via §2.4 `>= 75%` Prior-Stage `met` Gate)
All A1-reachable buildings/nodes (`family_house`, `town_park`, `grocery_store`, `bus_stop`, `town_square`, `town_beach`, `town_fort`) carry `unlockWords: []` so no venue can ever be blocked by words taught inside that venue. **A1 progression unlocks venues and rooms strictly via the §2.4 `>= 75%` prior-stage `met` word gate:**
- `family_house`: open from Day 1; all six rooms walkable from Day 1; Day 1 teaching in `family_house_front`, `family_house_living` and `family_house_patio` (Stage A1-1)
- `town_park`: `unlockWords: []`, unlocked by Stage A1-1 `>= 75%` `met`
- `family_house_kitchen`: its words are taught from Stage A1-3 (Mamá leads there once Stage A1-2 is `>= 75%` met); the room is never locked
- `grocery_store`: `unlockWords: []`, unlocked by Stage A1-3 `>= 75%` `met`
- `bus_stop` + town street crossing: `unlockWords: []`, unlocked by Stage A1-4 `>= 75%` `met`
- `town_square`: `unlockWords: []`, unlocked by Stage A1-5 `>= 75%` `met`
- `town_beach`: `unlockWords: []`, unlocked by Stage A1-6 `>= 75%` `met`
- `diner`: opens in `a1_kid` for supervised Kid + Mamá family meals via Stage A1-7 `>= 75%` `met` (`unlockWords: []` for supervised A1 entry; existing `unlockWords: ["item_lunch", "item_menu"]` gates adult A2 independent ordering once `lifeStage == 'a2_adult'`)
- `family_house_bedroom` / `family_house_bathroom` / full-day cycle: words taught in Stage A1-9 (after Stage A1-8 is `>= 75%` met); always walkable — the kid sleeps there from Day 1 (page 34 §0.3)
- `town_fort`: `unlockWords: []`, unlocked by Stage A1-9 `>= 75%` `met`
- Places not open yet show as closed on the Town map; the map button stays.

#### New Street Edges Connecting the 3 Coastal-Town Landmarks
- `street_family_park`: `node_family_house` `(60, 140)` -> `node_town_park` `(160, 140)` (splits `street_plaza_west` cleanly through the neighborhood park).
- `street_park_plaza`: `node_town_park` `(160, 140)` -> `node_town_square` `(260, 140)`.
- `street_beach_promenade`: `node_diner` `(360, 240)` -> `node_town_beach` `(460, 240)` (coastal road east of La fonda).
- `street_coastal_fort`: `node_town_beach` `(460, 240)` -> `node_town_fort` `(460, 140)` (historic coastal fort overlook above the beach).
- `street_fort_shop_link`: `node_clothing_shop` `(360, 140)` -> `node_town_fort` `(460, 140)`.

### 1.2 `family_house` Promotion & Multi-Room Interior Layout

Previously `family_house` (`node_family_house`) was marked `lockedUntilLevel: "b2"` with a single `family_house_parlor` room. Under the A1-first unified model:
- `family_house` is promoted to `lockedUntilLevel: "a1"`, `unlockWords: []`, `entryRoomId: "family_house_front"`, serving as the **`a1_kid` starting residence** (the warm multi-generational family home with Mamá, Papá, Abuela, Abuelo, Hermana, and Bebé).
- Its rooms (`TownRoomLayout` files under `content/town/es/rooms/`) are:
  1. `family_house_front` — Front door, steps, & balcón (Stage A1-1 `El frente` + `El balcón`)
  2. `family_house_living` — Family living room / `La sala` (Stage A1-1 `La sala` + Stage A1-9 `La sala, de día` / `La noche`)
  3. `family_house_kitchen` — Family kitchen / `La cocina` (Stage A1-3 `La mesa`, `La estufa`, `La nevera`, `A comer` + Stage A1-9 evening dinner)
  4. `family_house_bedroom` — Kid's bedroom / `El cuarto` (Stage A1-9 `El cuarto` morning wakeup, dressing, & bedtime sleep)
  5. `family_house_bathroom` — Bathroom / `El baño` (Stage A1-9 `El baño` washing & brushing teeth)
  6. `family_house_patio` — Back yard / `El patio` (Stage A1-1 `El patio` & Coquí mascota spot)
- When the player grows up and moves out to A2 (`a2_adult`), `family_house` stays permanently unlocked on the map (and hosts `S10` Family & Marriage gatherings and `B2` milestones alongside `family_house_parlor` / `family_house_living`).

### 1.3 10-Stage Unified Town Mapping (`02-all-40-scenes.md` -> Unified Town)

| Stage | Legacy A1 Place (`02-all-40-scenes.md`) | Unified Town `buildingId` | Unified Town `roomId`(s) & Sub-Locations | `TownTimeBlock`s | Continuity into A2+ |
| --- | --- | --- | --- | --- | --- |
| **A1-1** | `1. La casa` | `family_house` | `family_house_front` (`El frente`, `El balcón`), `family_house_living` (`La sala`), `family_house_patio` (`El patio`) | `morning` / `midday` | Same `family_house` used in `S10` & `B2` |
| **A1-2** | `2. El parque` | `town_park` | `park_path` (`El camino`, `El banco`), `park_grounds` (`El campo`, `El lago`) | `morning` / `afternoon` | Same `town_park` used in A2 `S7` & `B1` |
| **A1-3** | `3. La cocina` | `family_house` | `family_house_kitchen` (`La mesa`, `La estufa`, `La nevera`, `A comer`) | `midday` / `evening` | Same kitchen reused for A2 `S3` family cooking tips with `abuela` |
| **A1-4** | `4. El colmado` | `grocery_store` | `colmado_interior` (`El mostrador`, `Los estantes`, `Las frutas`, `La caja`) | `midday` / `afternoon` | **Exact same** `colmado_interior` as A2 `S3` |
| **A1-5** | `5. La calle` | `bus_stop` + Town Streets | `bus_stop_platform` (`La esquina`, `La parada`, `El cruce`) + visible locked exteriors (`clothing_shop`, `bank`, `pharmacy`, `clinic`, `workplace`) teaching `Las tiendas` via sharp `TownSignOverlay` | `afternoon` | Same streets & `bus_stop` used in A2 `S5` |
| **A1-6** | `6. La plaza` | `town_square` | `plaza_square` (`El banco de la plaza`, `El reloj`, `El quiosco`, `El calendario`) | `afternoon` | **Exact same** `plaza_square` as A2 `S2`/`S7` |
| **A1-7** | `7. La playa` | `town_beach` | `beach_shore` (`La orilla`), `beach_shade` (`La sombrilla`, `La ropa`, `El cielo`) | `afternoon` / `evening` | Same `town_beach` used in A2 `S7` & `B1` |
| **A1-8** | `8. La fonda` | `diner` | `diner_interior` (`La entrada`, `El pedido`, `La comida`, `La cuenta`) | `evening` | **Exact same** `diner_interior`; A1-8 uses supervised Kid + Mamá family meals, A2 `S3` opens independent adult ordering |
| **A1-9** | `9. La casa, un día entero` | `family_house` | `family_house_bedroom` (`El cuarto`), `family_house_bathroom` (`El baño`), `family_house_living` (`La sala, de día`, `La noche`), `family_house_kitchen` | All 5 (`morning`..`night`) | Prepares daily routine & `SleepAtHome` cycle for A2 `S1` |
| **A1-10** | `10. El fuerte` | `town_fort` | `fort_approach` (`El camino al fuerte`, `La música`), `fort_wall` (`Los regalos`, `La muralla, de noche`) | `afternoon` -> `night` | Coastal landmark stays open for A2 `S7`; hosts A1 graduation & grow-up transition |

### 1.4 `TownRoomLayout` JSON Contract Expectations

Every A1 room file (`content/town/es/rooms/*.json`) conforms strictly to `TownRoomLayout` in [`town.dart`](../../coqui/packages/core/coqui_contracts/lib/src/town.dart) and `TownPackLoader` (`T6.2`):
- **Portrait frame:** `sizeW: 216`, `sizeH: 384`, `level: "a1"`, `buildingId` matching `town_layout.json`.
- **`spots`:** Named coordinates (`spawn`, `mama_spot`, `npc_*`, prop anchors) inside `216x384`.
- **`touchAreas`:** ids and metadata (`id`, `itemId`, and legacy rects) for every tappable object in that room; taps hit-test projected 3D boxes (page 34 §0.6).
- **`signAnchors`:** `TownSignAnchor` rects (`id`, `textKey`, `x`, `y`, `w`, `h`) mapped in `signs.json` and rendered via crisp Flutter `TownSignOverlay` (`NocheType.forScript` + RTL `Directionality`) — never baked into the picture.
- **`walkablePolygon`:** Non-empty polygon of `TownPoint`s still clamping player & Mamá movement without `coqui_scenes` or `SceneSheet`; the Dart floor plan adds prop footprints and grid path-finding (page 34 §0.6).
- **Doorways:** walk-through doors with icon + Spanish sign (page 34 §0.6).
- **`dynamicOverlays`:** Lightweight `TownOverlaySpec` layers (doors open/closed, lights/time-of-day tints, toys/dishes/bed state) composited on top of cached `BakedSet`s in `< 1 ms`.

---

## 2. Kid + Mamá Mode Specification (Contract for `T7.2` `#648` & `T7.3` `#649`)

### 2.1 Life Stage & Character Creator (`a1_kid`)

- **Initial Save State (`TownSave`):**
  - `worldFlags['lifeStage'] = 'a1_kid'`
  - `worldFlags['movedOut'] = false`
  - `worldFlags['a1Stage'] = 'a1_1'`
  - `currentBuildingId = 'family_house'` *(referred to as `currentPlaceId` in early draft prose)*, `currentRoomId = 'family_house_front'`
- **Kid Character Creator:**
  - On first launch in `a1_kid`, the Character Creator (`T4.2`) presents kid/toddler bodies:
    - `$0` baseline fallback (available immediately): `body_child`
    - Wave-1 target bodies (`~90–120 cr`, **0 credits spent until approved**): `body_kid_overalls`, `body_kid_dress`, `body_kid_pajamas`, optional `body_toddler_romper`
  - All 10 baseline `hair_hollow` hairstyles (`hair_bob`, `hair_braids`, `hair_bun`, `hair_curly_afro`, `hair_fade`, `hair_long_straight`, `hair_ponytail`, `hair_short_messy`, `hair_side_part`, `hair_wavy_mid`, plus `none`) scale cleanly to the child `Head` bone.
  - Kid-safe starter gear only during `a1_kid`: `acc_backpack`, `acc_cap`, `acc_glasses_round`, `acc_glasses_rect`, `acc_sunhat` (no mustache/beard/briefcase/moto helmet at A1).
  - The mirror/closet in `family_house_bedroom` lets the player change kid outfits, hair, and gear anytime via `UpdateAppearance`.

### 2.2 Mamá Companion (`mama` — Elena) & Pose Rules

- **Mamá leads:** Across all A1 stages (inside `family_house` and on outings to `town_park`, `grocery_store`, `bus_stop`, `town_square`, `town_beach`, `diner`, and `town_fort`), `mama` walks to the thing or door she is teaching, kneels and points. When the kid wanders she follows and names what is tapped. She keeps the outings list. At bedtime she takes the kid to `family_house_bedroom` (exception to the quiet personal room rule).
- **Kneeling Pose (`mama_kneeling`):** Whenever Mamá introduces a new word, holds up an object for a listening/speaking micro-beat, or speaks directly to the kid up close, her sprite switches to `TownPoseId.mamaKneeling` (`mama_kneeling` in [`skeleton.dart`](../../coqui/tool/town_baker/skeleton.dart)).

### 2.3 Warm Poke Reactions (`TapPerson('mama')`)

Tapping Mamá (`TapPerson('mama')`) **outside an active graded round** triggers a warm wave, smile, or `mama_kneeling` animation plus a short encouraging Puerto Rican Spanish line (`¡Aquí estoy!`, `¿Vamos a ver?`, `¡Qué bien!`, `Mira alrededor.`), subject to strict guardrails. While a caption is showing, tapping Mamá replays that line; otherwise the warm poke runs.
1. **Zero pet names:** `mi amor`, `nene`, `nena`, `cariño` are **strictly forbidden**.
2. **Zero dating framing:** Family warmth only.
3. **Never name a deciding word (`08-build-log-a1.md`):** During or immediately before a listening/speaking round, a poke must never spoil or speak the deciding target word.
4. **Zero tracking:** Free pokes and ambient chatter never mutate `PalabrasStore`.

### 2.4 Minimum vs. Extra Rhythm & Word-Gated Unlocks

- **Minimum (Daily Core — Real-Clock Spaced):**
  - Single-moment due-word reviews driven by `PalabrasStore` (`Skill.ear` and, once open, `Skill.mouth`), enforcing **max 1 due word per graded line**.
  - Gentle A1 family cues inside `family_house` (`hungry` snack/kitchen, `tired` bedtime/sleep, `messyHome` tidy toys/put away clothes), shown as `TownNeedBadge`s only when a due word in that area has a real tap target in an open room (page 34 §0.2) — **strictly zero adult `bills`/rent slump** during `a1_kid` (`worldFlags['lifeStage'] == 'a1_kid'`).
- **Extra (Optional Forward Progress — Strict A1 Order):**
  - Ordered new-word introductions following Stages `A1-1 → A1-10` in curriculum order (`02-all-40-scenes.md`), delivered as natural toddler talk (page 34 §0.4): every word is new at first, no scaffold allowlist or word cap; first encounters are impossible to get wrong (Mamá walks to the thing, kneels, points, it bounces as she names it); non-object words are taught in real moments ("¡Hola, Abuela! ¿Cómo estás?", "Ven", "Abre la puerta"). Max 1 due word per graded line stays.
  - Meeting a word requires acting on it (`markMet`) plus **one same-session re-check** (`needsSessionRecheck == true` → cleared by first correct check) before real-clock spacing takes over.
- **Free Tapping:** Tapping any room object or NPC outside an active challenge triggers immediate spoken word audio + bounce/sparkle with **zero tracking** and **zero wrong-tap penalty**.
- **Word-Gated Progressive Stage Unlocks:**
  - All A1-reachable venues (`family_house`, `town_park`, `grocery_store`, `bus_stop`, `town_square`, `town_beach`, `town_fort`) carry `unlockWords: []` and unlock strictly via the prior-stage gate: the next stage and its venue/rooms unlock once **`>= 75%` of the current stage's core words are `met`** (`isMet(w) == true`). `diner` also opens for supervised `a1_kid` family meals via Stage A1-7 `>= 75%` `met` (`unlockWords: []` for supervised A1 entry; `["item_lunch", "item_menu"]` gates adult A2 independent ordering once `lifeStage == 'a2_adult'`).
  - A2+ buildings (`clothing_shop`, `bank`, `clinic`, `pharmacy`, `garage`, `workplace`) remain visibly closed/shuttered along the unified Town streets with sharp `TownSignOverlay` labels until `a2_adult` + their `unlockWords` are met.
- **Top-1 Speech & Fairness Rules:**
  - `Skill.ear` always comes first; `Skill.mouth` opens per word only after **2–3 successful ear days** (or immediately if `presunta != null` from level check).
  - Garbled/low-confidence/empty ASR triggers in-character `"¿Perdón?"` or `"¿Cómo?"` with **zero penalty**.
  - `RepeatPrompt` and `WalkAway` cost **nothing**.
  - Speaking a *different valid scene item* produces an in-world reaction (`¿Un bollo?` when `"pollo"` was asked) with retry/confirm before any miss is recorded.

### 2.5 Quiet Mode Rule at A1 (Strict Prohibition on Reply Bubbles)

- **At `CefrLevel.a1`, `TownQuietReplyBubbles` are strictly forbidden and disabled in both `coqui_world` and `feature_town`.**
- Quiet mode at A1 simply mutes the microphone (`AudioPlayer` stays on) and resolves listening prompts via **direct room-object or person taps** (`SubmitListeningPick`), grading `Skill.ear` only. The mic-off toggle shows only beside the mic during a speaking turn; there is no headphones button on the room screen. Reply bubbles appear **only at `CefrLevel.a2+`** (and even there give zero progress credit).

### 2.6 Grow-Up & Move-Out Transition (`a1_kid` -> `a2_adult`)

- **Trigger Conditions (either):**
  1. **Curriculum completion:** Completing Stage `A1-10` (`El fuerte` birthday/graduation celebration) with **`>= 80%` of A1 core words `met`** and passing the A1 milestone check.
  2. **Explicit level-check skip:** Learner passes the A1 level check (`presumeSpread` spreads presumed A1 due dates deterministically across `14..21` real days via injected `Rng` so Day 2 never starves).
- **Exact 4-Step Sequence:**
  1. **Warm Family Send-Off (`family_house`):** `mama`, `papa`, `abuela`, `abuelo`, and `hermana` gather at `family_house_front` / `family_house_living` for a celebratory send-off (zero pet names; `¡Felicidades!`, `Hasta pronto`, `Aquí está tu casa`).
  2. **Character Creator (Adult Stage):** Opens automatically in adult stage (`body_casual_tee`, `body_hoodie`, `body_casual_skirt`, `body_work_shirt`, `body_cardigan`), **preserving** the player's `skinToneId`, `hairId`, `hairColorId`, `accentColorId`, and compatible gear (`acc_backpack`, `acc_cap`, `acc_glasses_*`, `acc_sunhat`).
  3. **One-Block Move-Out (`street_home_north`):** Player walks/rides one block south from `node_family_house` `(60, 140)` to `node_home` `(60, 240)` (the bare A2 apartment `home_doorstep` / `home_living`). Doña Carmen (`duena`) greets them and hands over the key (`item_key`).
  4. **A2 Activation:** Sets `worldFlags['lifeStage'] = 'a2_adult'`, `worldFlags['movedOut'] = true`, `currentBuildingId = 'home'`, `currentRoomId = 'home_living'`. Activates the full A2 5-need loop (including `bills`/rent & adult slump) and A2+ building unlock gates (`S1 → S10`), while `family_house` stays permanently open for `S10` and `B2` family visits.

### 2.7 Language-Agnostic Proof-Pack Guarantee (`#542` FR & `#543` AR)

All companion IDs (`mama`), life-stage hooks (`lifeStage`, `movedOut`), room spots (`mama_spot`), and stage word-gates live purely in pack metadata (`npcs.json`, `town_layout.json`, `rooms/*.json`, `dialogue_rules.json`) and `TownSave.worldFlags`. Zero Spanish strings, zero Spanish rules, and zero `mama` hardcodes exist in `coqui_world` or `feature_town` — keeping `content/town/fr/` (`#542`) and `content/town/ar/` (`#543`) 100% functional on the exact same engine.

---

## 3. Complete 100% A1 Curriculum & Interaction Map (`02-all-40-scenes.md` -> Unified Town)

### 3.1 PR Spanish, Existing IDs, Synonyms & Standing Rules

- **Existing A1 IDs Reused (168 items):** Every word already present at `level: "a1"` in [`content/town/es/items.json`](../../content/town/es/items.json) keeps its exact `TownItem.id` (e.g., `item_door`, `item_juice`, `item_grocery_store`, `item_banana`, `item_money_pr`, `item_bus`, `item_car`, `item_diner`, `item_shaved_ice`, `verb_wake_up`, `verb_dance`, etc.).
- **Shared Canonical A1/A2 Synonym Pairs (Zero Duplicates in Town):** Per Salim's rule (*"one thing in the town each, and saying either word counts"*), `espejuelos`/`gafas` share canonical ID `item_glasses` and `traje`/`vestido` share canonical ID `item_dress` (townspeople say PR `espejuelos`/`traje`; A1 `gafas`/`vestido` are always accepted). Note also `item_grandparent` currently covers `abuelo`/`abuela` in `items.json` (while `abuela` and `abuelo` are distinct NPCs in `npcs.json`), `item_server` covers `mesero`/`mesera`, `item_diner` covers `fonda`, `item_banana` covers `guineo` (`plátano` also has `item_plantain`), `item_park_bench` covers park `banco` vs `item_bank` (`banco` bank), `item_face` covers `cara` vs `adj_expensive` (`caro`/`cara`), `item_apple` covers `manzana` vs `item_city_block` (`cuadra`/`manzana`), `adj_strong` covers `fuerte` (strong) while `item_fort` is assigned to `el fuerte` (the fort), and `item_kitchen` is assigned to `la cocina` (the room) distinct from A2 `item_stove` (`la estufa`).
- **14 PCIC A1 Gap-Audit Words Stay in A2 (`S1`–`S2`):** Per [`docs/proyecto/30-a2-pr-lexicon.md`](30-a2-pr-lexicon.md) and `T6.3`, the 14 PCIC A1 gap words (`ayer, segundo, tercero, cero, mil, alguno, ninguno, restaurante, hijo, hija, ayudar, edad, nacionalidad, idioma`) remain `level: "a2"` in `S1`–`S2` so the audited **426 net A2 item count** stays invariant.
- **PR Spanish & `08-build-log-a1.md` Standing Rules (Enforced in `T7.2` Scripts):**
  - `allí -> allá` (taught as `allá` in everyday PR speech; `allí` accepted as synonym).
  - `taza` for hot drinks (`café`), `vaso` for cold drinks (`agua`, `jugo`).
  - `entra a` (not `entra en`); `¡Ya está!` (not bare `¡Ya!`); `Ponle sal al pollo.` (not bare `Sal para el pollo`); `Tú tienes sed` (not bare `Tienes sed` aloud); `bebé` vs `bebe` (drinks); `Le pone mantequilla al pan` (not `en el pan`); `Sí hay leche.` / `Aquí hay leche.` (not bare `Hay leche.`).
  - Avoid `viejo` of a person (`un señor`); avoid `pato` at a person (strictly the duck in the pond); avoid `huevo` idioms (`huele a huevo` / possessive `mi/tu/su huevo`) and possessive `leche`; avoid `el pájaro` beside `guineo` (`para los pájaros`).
  - Everyday PR defaults: `habichuelas`, `guineo`, `china`, `chavos`, `guagua`, `chancletas`, `peinilla`, `bizcocho`, `mantecado`, `colmado`, `fonda`, `piragua`, `bollo`, `pique`, `nevera`.
- **Additional Existing A1 Items in `items.json` Carried into Unified A1:** `item_bun` (`bollo` — A1-4 minimal-pair prop vs `pollo`), `item_fridge` (`nevera` — A1-3 `La nevera`), `item_hot_sauce` (`pique` — A1-8 `La comida`), `item_lamp` (`lámpara` — A1-9 `El cuarto`/`La noche`), `item_shaved_ice` (`piragua` — A1-6 `La plaza` / A1-7 `La playa`).

### 3.2 Complete 40-Scene Table (Stages A1-1 through A1-10)

Every comma-separated item across all 40 scenes of [`docs/proyecto/02-all-40-scenes.md`](02-all-40-scenes.md) is listed below with its unified `TownItem.id`, `ItemKind`, and in-world Town interaction.

#### Stage A1-1: `1. La casa` -> `family_house` (`family_house_front`, `family_house_living`, `family_house_patio`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **1.1 El frente** | `toca` | `verb_knock` | `word` | New A1 | Tap front door to knock (`toca la puerta`) |
| 1.1 El frente | `casa` | `item_house` | `word` | New A1 | Exterior tap on `family_house` facade |
| 1.1 El frente | `puerta` | `item_door` | `word` | Existing `a1` | Tap door / dynamic door overlay opens |
| 1.1 El frente | `abuela` | `item_grandparent` | `word` | Existing `a1` | `TapPerson('abuela')` at doorway |
| 1.1 El frente | `hola` | `phrase_hello` | `phrase` | New A1 | Greeting prompt on arrival |
| 1.1 El frente | `sí` | `adv_yes` | `word` | New A1 | Confirm offer (`¿Quieres entrar?`) |
| 1.1 El frente | `no` | `adv_no` | `word` | New A1 | Polite decline / contrast |
| 1.1 El frente | `abre` | `verb_open` | `word` | New A1 | Listening action on door/window |
| 1.1 El frente | `cierra` | `verb_close` | `word` | New A1 | Listening action on door/window |
| 1.1 El frente | `ventana` | `item_window` | `word` | Existing `a1` | Tap front window overlay |
| 1.1 El frente | `grande` | `adj_big` | `word` | New A1 | Contrast door vs small window |
| 1.1 El frente | `pequeña` | `adj_small` | `word` | New A1 | Contrast small vs big object |
| 1.1 El frente | `adiós` | `phrase_goodbye` | `phrase` | New A1 | Doorstep departure prompt |
| **1.2 El balcón** | `jugo` | `item_juice` | `word` | Existing `a1` | Cold drink choice on balcón tray |
| 1.2 El balcón | `agua` | `item_water` | `word` | Existing `a1` | Cold drink choice in `vaso` |
| 1.2 El balcón | `vaso` | `item_drinking_glass` | `word` | Existing `a1` | Cold-drink glass tap (`vaso`) |
| 1.2 El balcón | `silla` | `item_chair` | `word` | Existing `a1` | Balcón rocking chair touch area |
| 1.2 El balcón | `toma` | `verb_drink_take` | `word` | New A1 | Drink/take prompt with Mamá kneeling |
| 1.2 El balcón | `gracias` | `phrase_thank_you` | `phrase` | New A1 | Reply when Abuela hands drink |
| 1.2 El balcón | `de nada` | `phrase_youre_welcome` | `phrase` | New A1 | Abuela/Mamá response |
| 1.2 El balcón | `por favor` | `phrase_please` | `phrase` | New A1 | Requesting water or juice |
| 1.2 El balcón | `quiero` | `verb_want_1sg` | `word` | New A1 | Choosing drink (`Quiero agua`) |
| 1.2 El balcón | `¿cómo estás?` | `phrase_how_are_you` | `phrase` | New A1 | Greeting on porch |
| 1.2 El balcón | `bien` | `adv_well` | `word` | New A1 | Reply (`Estoy bien, gracias`) |
| 1.2 El balcón | `se sienta` | `verb_sit_down` | `word` | New A1 | `seated` pose on balcón chair |
| **1.3 La sala** | `mamá` | `item_mom` | `word` | New A1 | `TapPerson('mama')` (`mama_kneeling`) |
| 1.3 La sala | `papá` | `item_dad` | `word` | New A1 | `TapPerson('papa')` in `family_house_living` |
| 1.3 La sala | `abuelo` | `item_grandparent` | `word` | Existing `a1` | `TapPerson('abuelo')` in living room |
| 1.3 La sala | `hermano` | `item_brother` | `word` | New A1 | Family photo / brother spot |
| 1.3 La sala | `hermana` | `item_sister` | `word` | New A1 | `TapPerson('hermana')` |
| 1.3 La sala | `bebé` | `item_baby` | `word` | Existing `a1` | Silent baby prop in crib/arms (`bebé` vs `bebe`) |
| 1.3 La sala | `familia` | `item_family` | `word` | New A1 | Framed family portrait touch area |
| 1.3 La sala | `yo` | `pron_i` | `word` | New A1 | Self-tap / mirror introduction |
| 1.3 La sala | `tú` | `pron_you` | `word` | New A1 | Mamá pointing gently (`Tú tienes sed`) |
| 1.3 La sala | `él` | `pron_he` | `word` | New A1 | Referring to `papa` / `abuelo` |
| 1.3 La sala | `ella` | `pron_she` | `word` | New A1 | Referring to `mama` / `hermana` |
| 1.3 La sala | `soy / eres / es` | `pattern_ser_present` | `pattern` | New A1 | Expanded: `soy` (1sg), `eres` (2sg), `es` (3sg) |
| 1.3 La sala | `me llamo` | `phrase_my_name_is` | `phrase` | New A1 | Introducing self to family |
| **1.4 El patio** | `niño` | `item_boy` | `word` | New A1 | Kid spot in `family_house_patio` |
| 1.4 El patio | `niña` | `item_girl` | `word` | New A1 | `hermana` in `family_house_patio` |
| 1.4 El patio | `amigo` | `item_friend` | `word` | New A1 | Neighbor kid visiting patio |
| 1.4 El patio | `juega` | `verb_play_game` | `word` | Existing `a1` | Ball / toy play on patio grass |
| 1.4 El patio | `flor` | `item_flower` | `word` | Existing `a1` | Patio flower bed touch area |
| 1.4 El patio | `sol` | `item_sun` | `word` | New A1 | Daytime sky/sunlight spot |
| 1.4 El patio | `aquí` | `adv_here` | `word` | New A1 | Mamá kneeling beside kid (`Aquí`) |
| 1.4 El patio | `allí` *(taught as `allá`)* | `adv_there` | `word` | New A1 | PR default `allá` (`allí` accepted synonym per `02`/`08`) |
| 1.4 El patio | `ven` | `verb_come_imp` | `word` | New A1 | Mamá beckoning (`¡Ven acá/aquí!`) |
| 1.4 El patio | `mira` | `verb_look_imp` | `word` | New A1 | `coqui_mascota` on patio wall (`¡Mira!`) |
| 1.4 El patio | `vamos` | `verb_lets_go` | `word` | New A1 | Heading back inside / to park |
| 1.4 El patio | `¿qué es esto?` | `phrase_what_is_this` | `phrase` | New A1 | Kid asks Mamá while holding object |
| 1.4 El patio | `hasta mañana` | `phrase_see_you_tomorrow` | `phrase` | New A1 | End-of-day wave |

#### Stage A1-2: `2. El parque` -> `town_park` (`park_path`, `park_grounds`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **2.1 El camino** | `perro` | `item_dog` | `word` | New A1 | `ani_dog` walking on `park_path` |
| 2.1 El camino | `gato` | `item_cat` | `word` | New A1 | `ani_cat` near park wall |
| 2.1 El camino | `árbol` | `item_tree` | `word` | Existing `a1` | Shade tree (`ext_tree_flamboyan` / `ext_tree_palm`) |
| 2.1 El camino | `parque` | `item_park` | `word` | Existing `a1` | `TownSignOverlay`: `El parque` |
| 2.1 El camino | `camina` | `verb_walk` | `word` | New A1 | `walk` animation along `park_path` |
| 2.1 El camino | `corre` | `verb_run` | `word` | Existing `a1` | `run` animation (`ani_dog` / kid) |
| 2.1 El camino | `espera` | `verb_wait` | `word` | New A1 | Mamá calls `¡Espera!` when dog pulls ahead |
| 2.1 El camino | `rápido` | `adv_fast` | `word` | New A1 | Speed contrast with `ani_dog` |
| 2.1 El camino | `despacio` | `adv_slowly` | `word` | New A1 | Slow walk beside Mamá |
| 2.1 El camino | `hay` | `verb_there_is` | `word` | New A1 | Pointing out animals (`Hay un perro`) |
| 2.1 El camino | `¿dónde está?` | `phrase_where_is` | `phrase` | New A1 | Finding hidden `ani_cat` behind tree |
| 2.1 El camino | `uno` | `num_1` | `word` | New A1 | Counting trees/dogs (`1`) |
| 2.1 El camino | `dos` | `num_2` | `word` | New A1 | Counting (`2`) |
| 2.1 El camino | `tres` | `num_3` | `word` | New A1 | Counting (`3`) |
| **2.2 El campo** | `bola` | `item_ball` | `word` | New A1 | PR everyday `bola` (`pelota` accepted) |
| 2.2 El campo | `tira` | `verb_throw` | `word` | New A1 | Tossing ball across `park_grounds` |
| 2.2 El campo | `coge` | `verb_catch_take` | `word` | New A1 | PR `coge` (`coge la bola`) |
| 2.2 El campo | `salta` | `verb_jump` | `word` | New A1 | Kid & `ani_coqui` jumping |
| 2.2 El campo | `dame` | `phrase_give_me` | `phrase` | New A1 | Requesting the ball back |
| 2.2 El campo | `mi` | `pron_my` | `word` | New A1 | Possessive (`mi bola`) |
| 2.2 El campo | `tu` | `pron_your` | `word` | New A1 | Possessive (`tu bola`) |
| 2.2 El campo | `arriba` | `adv_up` | `word` | New A1 | Ball tossed up into tree/air |
| 2.2 El campo | `abajo` | `adv_down` | `word` | New A1 | Ball drops down on grass |
| 2.2 El campo | `más` | `adv_more` | `word` | New A1 | Asking for another throw |
| 2.2 El campo | `otra vez` | `phrase_again` | `phrase` | New A1 | Replay throw / jump cue |
| 2.2 El campo | `tiene` | `verb_have_3sg` | `word` | New A1 | Who has the ball (`Ella tiene la bola`) |
| **2.3 El lago** | `pájaro` | `item_bird` | `word` | New A1 | `ani_bird_tropical` / `ani_bird_pigeon` |
| 2.3 El lago | `pato` | `item_duck` | `word` | New A1 | Duck on pond ONLY (never of a person) |
| 2.3 El lago | `pez` | `item_fish_animal` | `word` | New A1 | Live fish in pond (`pez` vs food `pescado`) |
| 2.3 El lago | `vuela` | `verb_fly` | `word` | Existing `a1` | Bird flying over pond |
| 2.3 El lago | `nada` | `verb_swim` | `word` | Existing `a1` | Duck/fish swimming in pond |
| 2.3 El lago | `rojo` | `adj_red` | `word` | New A1 | Bird / boat / flower color |
| 2.3 El lago | `azul` | `adj_blue` | `word` | New A1 | Water / color pick |
| 2.3 El lago | `verde` | `adj_green` | `word` | New A1 | `ani_coqui` / leaf color |
| 2.3 El lago | `amarillo` | `adj_yellow` | `word` | New A1 | Duck / flower color |
| 2.3 El lago | `blanco` | `adj_white` | `word` | New A1 | Cloud / bird color |
| 2.3 El lago | `negro` | `adj_black` | `word` | New A1 | Cat / color contrast |
| 2.3 El lago | `¿de qué color?` | `phrase_what_color` | `phrase` | New A1 | Mamá asks color of bird/ball |
| 2.3 El lago | `¿cuál?` | `pron_which` | `word` | New A1 | Choosing between 2–3 colored items |
| **2.4 El banco** | `hombre` | `item_man` | `word` | New A1 | Park bench passerby (`un señor` polite) |
| 2.4 El banco | `mujer` | `item_woman` | `word` | New A1 | Park bench passerby (distinct from A2 `item_spouse`) |
| 2.4 El banco | `señor` | `item_sir_gentleman` | `word` | New A1 | Respectful adult address (`un señor`) |
| 2.4 El banco | `señora` | `item_madam_lady` | `word` | New A1 | Respectful adult address (`una señora`) |
| 2.4 El banco | `joven` | `adj_young` | `word` | Existing `a1` | Age contrast |
| 2.4 El banco | `viejo` | `adj_old_object` | `word` | New A1 | Old bench/hat ONLY (never of a person per `08`) |
| 2.4 El banco | `cansado` | `adj_tired` | `word` | New A1 | `tired` pose on park bench |
| 2.4 El banco | `contento` | `adj_happy_glad` | `word` | New A1 | Smiling bench reaction |
| 2.4 El banco | `triste` | `adj_sad` | `word` | New A1 | Dropped snack reaction |
| 2.4 El banco | `come` | `verb_eat` | `word` | New A1 | Eating snack on bench |
| 2.4 El banco | `bebe` | `verb_drink` | `word` | New A1 | Drinking water (`bebe` vs `bebé`) |
| 2.4 El banco | `duerme` | `verb_sleep` | `word` | New A1 | `ani_cat` sleeping on bench |

#### Stage A1-3: `3. La cocina` -> `family_house` (`family_house_kitchen`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **3.1 La mesa** | `mesa` | `item_table` | `word` | Existing `a1` | `family_house_kitchen` dining table |
| 3.1 La mesa | `plato` | `item_plate` | `word` | Existing `a1` | Colored ceramic plate on table |
| 3.1 La mesa | `taza` | `item_cup` | `word` | Existing `a1` | Hot-drink mug (`taza` vs cold `vaso`) |
| 3.1 La mesa | `cuchara` | `item_spoon` | `word` | Existing `a1` | Spoon touch area on table |
| 3.1 La mesa | `tenedor` | `item_fork` | `word` | Existing `a1` | Fork touch area on table |
| 3.1 La mesa | `cuchillo` | `item_knife` | `word` | Existing `a1` | Butter knife touch area |
| 3.1 La mesa | `comida` | `item_food` | `word` | New A1 | Platter on table |
| 3.1 La mesa | `cocina` | `item_kitchen` | `word` | New A1 | Room `family_house_kitchen` (A2 `item_stove` is `estufa`) |
| 3.1 La mesa | `pone` | `verb_put` | `word` | New A1 | Setting plates (`Pon el plato`) |
| 3.1 La mesa | `tengo hambre` | `phrase_im_hungry` | `phrase` | New A1 | `hungry` cue in `a1_kid` (`La familia tiene hambre`) |
| 3.1 La mesa | `tengo sed` | `phrase_im_thirsty` | `phrase` | New A1 | `Tú tienes sed` (per `08` rule) |
| 3.1 La mesa | `listo` | `adj_ready` | `word` | New A1 | Table set (`¡Todo listo!`) |
| **3.2 La estufa** | `arroz` | `item_rice` | `word` | Existing `a1` | `prop_rice_beans` / pot on stove |
| 3.2 La estufa | `habichuelas` | `item_beans` | `word` | Existing `a1` | PR `habichuelas` (`frijoles` syn) |
| 3.2 La estufa | `pollo` | `item_chicken` | `word` | Existing `a1` | Chicken plate (pairs w/ `bollo`) |
| 3.2 La estufa | `huevo` | `item_egg` | `word` | Existing `a1` | Egg on counter (no `huele a huevo` or possessives) |
| 3.2 La estufa | `olla` | `item_pot` | `word` | New A1 | Cooking pot on stove |
| 3.2 La estufa | `sal` | `item_salt` | `word` | Existing `a1` | `Ponle sal al pollo.` (per `08` rule) |
| 3.2 La estufa | `caliente` | `adj_hot` | `word` | New A1 | Hot pot/soup only (never of a person) |
| 3.2 La estufa | `frío` | `adj_cold` | `word` | New A1 | Cold juice/water contrast |
| 3.2 La estufa | `hace` | `verb_make_do` | `word` | New A1 | Abuela cooking (`Hace arroz`) |
| 3.2 La estufa | `huele` | `verb_smell` | `word` | New A1 | Steam aroma (`Huele rico` — never `huevo`) |
| 3.2 La estufa | `cuidado` | `phrase_careful` | `phrase` | New A1 | Hot stove safety cue (`¡Cuidado!`) |
| 3.2 La estufa | `ya` | `adv_already_now` | `word` | New A1 | Spoken in full phrase `¡Ya está!` (never bare `¡Ya!`) |
| **3.3 La nevera** | `leche` | `item_milk` | `word` | Existing `a1` | Fridge carton (`Sí hay leche.` — never possessive) |
| 3.3 La nevera | `queso` | `item_cheese` | `word` | Existing `a1` | Fridge shelf cheese |
| 3.3 La nevera | `pan` | `item_bread` | `word` | Existing `a1` | Bread loaf on counter |
| 3.3 La nevera | `mantequilla` | `item_butter` | `word` | Existing `a1` | `Le pone mantequilla al pan.` |
| 3.3 La nevera | `fruta` | `item_fruit` | `word` | New A1 | Fruit bowl on kitchen counter |
| 3.3 La nevera | `guineo` | `item_banana` | `word` | Existing `a1` | PR `guineo` (`come el guineo`) |
| 3.3 La nevera | `manzana` | `item_apple` | `word` | Existing `a1` | Apple in fruit bowl |
| 3.3 La nevera | `china` | `item_orange` | `word` | Existing `a1` | PR `china` (`naranja` accepted syn) |
| 3.3 La nevera | `no hay` | `phrase_there_is_none` | `phrase` | New A1 | Empty fridge shelf trigger |
| 3.3 La nevera | `lleno` | `adj_full` | `word` | New A1 | Full cup / full fridge |
| 3.3 La nevera | `vacío` | `adj_empty` | `word` | New A1 | Empty cup / empty fridge |
| 3.3 La nevera | `busca` | `verb_fetch_look_for` | `word` | New A1 | Spoken while going to fetch (`Busca leche`) |
| **3.4 A comer** | `café` | `item_coffee` | `word` | Existing `a1` | Adult `taza` of hot coffee |
| 3.4 A comer | `azúcar` | `item_sugar` | `word` | Existing `a1` | Sugar bowl beside coffee |
| 3.4 A comer | `me gusta` | `phrase_i_like` | `phrase` | New A1 | Reacting to meal on table |
| 3.4 A comer | `no me gusta` | `phrase_i_dont_like` | `phrase` | New A1 | Polite preference |
| 3.4 A comer | `rico` | `adj_delicious` | `word` | Existing `a1` | Tasting food |
| 3.4 A comer | `un poco` | `phrase_a_little` | `phrase` | New A1 | Portion size (`un poco de arroz`) |
| 3.4 A comer | `mucho` | `adv_a_lot` | `word` | New A1 | Portion contrast |
| 3.4 A comer | `también` | `adv_also` | `word` | New A1 | `Yo también` |
| 3.4 A comer | `quieres` | `verb_want_2sg` | `word` | New A1 | Mamá offering (`¿Quieres más?`) |
| 3.4 A comer | `¿qué quieres?` | `phrase_what_do_you_want` | `phrase` | New A1 | Choosing snack/drink |
| 3.4 A comer | `todo` | `pron_all_everything` | `word` | New A1 | `Todo está rico` |
| 3.4 A comer | `buen provecho` | `phrase_enjoy_meal` | `phrase` | Existing `a1` | Family meal blessing/greeting |

#### Stage A1-4: `4. El colmado` -> `grocery_store` (`colmado_interior`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **4.1 El mostrador** | `colmado` | `item_grocery_store` | `word` | Existing `a1` | `TownSignOverlay`: `El colmado` |
| 4.1 El mostrador | `buenos días` | `phrase_good_morning` | `phrase` | New A1 | `colmado_clerk` morning greeting |
| 4.1 El mostrador | `buenas tardes` | `phrase_good_afternoon` | `phrase` | New A1 | Afternoon greeting |
| 4.1 El mostrador | `necesito` | `verb_need_1sg` | `word` | New A1 | Errand list (`Necesito pan`) |
| 4.1 El mostrador | `esto` | `pron_this` | `word` | New A1 | Pointing near counter |
| 4.1 El mostrador | `eso` | `pron_that` | `word` | New A1 | Pointing to shelf behind Don Luis |
| 4.1 El mostrador | `¿tiene…?` | `phrase_do_you_have` | `phrase` | New A1 | Asking clerk (`¿Tiene leche?`) |
| 4.1 El mostrador | `aquí tiene` | `phrase_here_you_go` | `phrase` | New A1 | Clerk handing item over counter |
| 4.1 El mostrador | `bolsa` | `item_shopping_bag` | `word` | Existing `a1` | Paper/plastic grocery bag |
| 4.1 El mostrador | `compra` | `verb_buy` | `word` | New A1 | Buying items with Mamá |
| 4.1 El mostrador | `vende` | `verb_sell` | `word` | New A1 | Clerk selling produce |
| 4.1 El mostrador | `¿algo más?` | `phrase_anything_else` | `phrase` | New A1 | Counter follow-up |
| **4.2 Los estantes** | `cuatro` | `num_4` | `word` | New A1 | Natural `1–5` count phrases (`4`) |
| 4.2 Los estantes | `cinco` | `num_5` | `word` | New A1 | Natural `1–5` count phrases (`5`) |
| 4.2 Los estantes | `seis` | `num_6` | `word` | New A1 | Shelf stock counting (`6`) |
| 4.2 Los estantes | `siete` | `num_7` | `word` | New A1 | Shelf stock counting (`7`) |
| 4.2 Los estantes | `ocho` | `num_8` | `word` | New A1 | Shelf stock counting (`8`) |
| 4.2 Los estantes | `nueve` | `num_9` | `word` | New A1 | Shelf stock counting (`9`) |
| 4.2 Los estantes | `diez` | `num_10` | `word` | New A1 | Shelf stock counting (`10`) |
| 4.2 Los estantes | `lata` | `item_can` | `word` | New A1 | Canned beans (`lata de habichuelas`) |
| 4.2 Los estantes | `botella` | `item_bottle` | `word` | Existing `a1` | Bottled juice/water |
| 4.2 Los estantes | `caja` | `item_box` | `word` | New A1 | Cereal/cracker box on shelf |
| 4.2 Los estantes | `¿cuántos?` | `phrase_how_many` | `phrase` | New A1 | Asking count on shelf |
| 4.2 Los estantes | `otro` | `adj_another` | `word` | New A1 | Picking one more (`otro guineo`) |
| **4.3 Las frutas** | `tomate` | `item_tomato` | `word` | Existing `a1` | Produce bin |
| 4.3 Las frutas | `cebolla` | `item_onion` | `word` | Existing `a1` | Produce bin |
| 4.3 Las frutas | `papa` | `item_potato` | `word` | Existing `a1` | Produce bin |
| 4.3 Las frutas | `plátano` | `item_plantain` | `word` | Existing `a1` | Green/ripe cooking plantain |
| 4.3 Las frutas | `aguacate` | `item_avocado` | `word` | Existing `a1` | Produce bin |
| 4.3 Las frutas | `piña` | `item_pineapple` | `word` | Existing `a1` | Produce bin |
| 4.3 Las frutas | `limón` | `item_lime` | `word` | Existing `a1` | PR lime/lemon bin |
| 4.3 Las frutas | `libra` | `item_pound` | `word` | Existing `a1` | Produce scale (`una libra`) |
| 4.3 Las frutas | `medio` | `adj_half` | `word` | New A1 | `media libra` |
| 4.3 Las frutas | `fresco` | `adj_fresh` | `word` | Existing `a1` | Fresh produce vs spotted/bad |
| 4.3 Las frutas | `bueno` | `adj_good` | `word` | New A1 | Picking good fruit |
| 4.3 Las frutas | `malo` | `adj_bad` | `word` | New A1 | Putting bruised item aside |
| **4.4 La caja** | `the numbers 11 to 20` | `num_11`..`num_20` | `word` | New A1 | Expanded explicitly: `once` (`num_11`), `doce` (`num_12`), `trece` (`num_13`), `catorce` (`num_14`), `quince` (`num_15`), `dieciséis` (`num_16`), `diecisiete` (`num_17`), `dieciocho` (`num_18`), `diecinueve` (`num_19`), `veinte` (`num_20`) |
| 4.4 La caja | `peso` | `item_dollar_peso` | `word` | New A1 | PR price (`cinco pesos`) |
| 4.4 La caja | `chavos` | `item_money_pr` | `word` | Existing `a1` | PR everyday coins/money |
| 4.4 La caja | `¿cuánto es?` | `phrase_how_much_is_it` | `phrase` | New A1 | Asking total at register |
| 4.4 La caja | `caro` | `adj_expensive` | `word` | Existing `a1` | Price comparison |
| 4.4 La caja | `barato` | `adj_cheap` | `word` | Existing `a1` | Price comparison |
| 4.4 La caja | `paga` | `verb_pay` | `word` | New A1 | Paying Don Luis |
| 4.4 La caja | `cambio` | `item_change_money` | `word` | Existing `a1` | Receiving change at register |

#### Stage A1-5: `5. La calle` -> `bus_stop` (`bus_stop_platform`) & Unified Town Streets

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **5.1 La esquina** | `calle` | `item_street` | `word` | New A1 | Unified Town main street |
| 5.1 La esquina | `esquina` | `item_corner` | `word` | Existing `a1` | Street corner beside `bus_stop` |
| 5.1 La esquina | `carro` | `item_car` | `word` | Existing `a1` | `veh_car_sedan` passing |
| 5.1 La esquina | `guagua` | `item_bus` | `word` | Existing `a1` | PR `guagua` (`veh_bus`) |
| 5.1 La esquina | `bicicleta` | `item_bicycle` | `word` | Existing `a1` | `veh_bicycle` passing |
| 5.1 La esquina | `gente` | `item_people` | `word` | New A1 | Townspeople walking by |
| 5.1 La esquina | `cruza` | `verb_cross` | `word` | Existing `a1` | Crossing street with Mamá (`Mira y cruza`) |
| 5.1 La esquina | `pasa` | `verb_pass` | `word` | New A1 | Bus/car passing (`Pasa la guagua`) |
| 5.1 La esquina | `viene` | `verb_come` | `word` | New A1 | `Viene la guagua` |
| 5.1 La esquina | `va` | `verb_go_3sg` | `word` | New A1 | Vehicle/person heading east |
| 5.1 La esquina | `ahora` | `adv_now` | `word` | New A1 | Safe to cross `ahora` |
| 5.1 La esquina | `después` | `adv_after` | `word` | Existing `a1` | Sequence (`Después vamos a la plaza`) |
| **5.2 La parada** | `parada` | `item_bus_stop` | `word` | Existing `a1` | `bus_stop_platform` (`La parada`) |
| 5.2 La parada | `voy` | `verb_go_1sg` | `word` | New A1 | `Voy para la plaza` |
| 5.2 La parada | `vas` | `verb_go_2sg` | `word` | New A1 | `guagua_driver` Raúl asks |
| 5.2 La parada | `se monta` | `verb_get_on_bus` | `word` | New A1 | PR `se monta` en la guagua |
| 5.2 La parada | `se baja` | `verb_get_off` | `word` | Existing `a1` | Getting off at next stop |
| 5.2 La parada | `llega` | `verb_arrive` | `word` | New A1 | `Llega la guagua` |
| 5.2 La parada | `se va` | `verb_leave` | `word` | New A1 | `La guagua se va` |
| 5.2 La parada | `cerca` | `adv_near` | `word` | Existing `a1` | Nearby plaza vs far beach |
| 5.2 La parada | `lejos` | `adv_far` | `word` | Existing `a1` | Far landmark |
| 5.2 La parada | `temprano` | `adv_early` | `word` | Existing `a1` | Arriving early |
| 5.2 La parada | `tarde` | `adv_late` | `word` | New A1 | Running late |
| 5.2 La parada | `¿para dónde vas?` | `phrase_where_are_you_going` | `phrase` | New A1 | Driver/neighbor greeting |
| **5.3 Las tiendas** | `tienda` | `item_shop` | `word` | New A1 | Locked A2+ storefront sign (`clothing_shop`) |
| 5.3 Las tiendas | `banco` | `item_bank` | `word` | Existing `a1` | Locked A2 `bank` exterior sign |
| 5.3 Las tiendas | `farmacia` | `item_pharmacy` | `word` | Existing `a1` | Locked A2 `pharmacy` exterior sign |
| 5.3 Las tiendas | `escuela` | `item_school` | `word` | New A1 | Street sign / neighborhood landmark |
| 5.3 Las tiendas | `hospital` | `item_hospital` | `word` | New A1 | Clinic/hospital street sign (`clinic`) |
| 5.3 Las tiendas | `correo` | `item_post_office` | `word` | Existing `a1` | Post office / bank services sign |
| 5.3 Las tiendas | `edificio` | `item_building` | `word` | New A1 | Tall town building facade |
| 5.3 Las tiendas | `abierto` | `adj_open` | `word` | Existing `a1` | `El colmado` open door |
| 5.3 Las tiendas | `cerrado` | `adj_closed` | `word` | Existing `a1` | Shuttered A2+ shops along street |
| 5.3 Las tiendas | `entra` | `verb_enter` | `word` | New A1 | `Entra a` la tienda (never `entra en`) |
| 5.3 Las tiendas | `nuevo` | `adj_new` | `word` | New A1 | New sign/shopfront |
| 5.3 Las tiendas | `alto` | `adj_tall` | `word` | Existing `a1` | Tall building (`edificio alto`) |
| **5.4 El cruce** | `izquierda` | `item_left_side` | `word` | Existing `a1` | Street turn (`a la izquierda`) |
| 5.4 El cruce | `derecha` | `item_right_side` | `word` | Existing `a1` | Street turn (`a la derecha`) |
| 5.4 El cruce | `derecho` | `adv_straight_ahead` | `word` | Existing `a1` | `Sigue derecho` |
| 5.4 El cruce | `al lado de` | `prep_next_to` | `phrase` | New A1 | Relative building placement |
| 5.4 El cruce | `al frente de` | `prep_across_from` | `phrase` | New A1 | Across the street |
| 5.4 El cruce | `detrás` | `adv_behind` | `word` | Existing `a1` | Behind the bus stop |
| 5.4 El cruce | `entre` | `prep_between` | `word` | New A1 | Between two shops |
| 5.4 El cruce | `sigue` | `verb_go_straight` | `word` | Existing `a1` | Following `police_civic` directions |
| 5.4 El cruce | `dobla` | `verb_turn` | `word` | Existing `a1` | Turning at corner |
| 5.4 El cruce | `hasta` | `prep_until` | `word` | Existing `a1` | `Hasta la plaza` |
| 5.4 El cruce | `perdón` | `phrase_excuse_me` | `phrase` | New A1 | Polite street question (`Perdón...`) |

#### Stage A1-6: `6. La plaza` -> `town_square` (`plaza_square`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **6.1 El banco de la plaza** | `¿cómo te llamas?` | `phrase_whats_your_name` | `phrase` | New A1 | `abuelo` / `vendor_plaza` bench intro |
| 6.1 El banco de la plaza | `nombre` | `item_name` | `word` | New A1 | Name prompt |
| 6.1 El banco de la plaza | `mucho gusto` | `phrase_nice_to_meet_you` | `phrase` | New A1 | Polite introduction |
| 6.1 El banco de la plaza | `¿de dónde eres?` | `phrase_where_are_you_from` | `phrase` | New A1 | Asking `vendor_plaza` / neighbor |
| 6.1 El banco de la plaza | `soy de` | `phrase_im_from` | `phrase` | New A1 | `Soy de Puerto Rico` |
| 6.1 El banco de la plaza | `vivo en` | `phrase_i_live_in` | `phrase` | New A1 | `Vivo en el pueblo` |
| 6.1 El banco de la plaza | `hablo` | `verb_speak_1sg` | `word` | New A1 | `Hablo español` |
| 6.1 El banco de la plaza | `español` | `item_spanish` | `word` | New A1 | Language name |
| 6.1 El banco de la plaza | `inglés` | `item_english` | `word` | New A1 | Language name |
| 6.1 El banco de la plaza | `entiendo` | `verb_understand_1sg` | `word` | New A1 | `Entiendo` / `No entiendo` |
| 6.1 El banco de la plaza | `no sé` | `phrase_i_dont_know` | `phrase` | New A1 | Honest response |
| *(Bonus plaza bench)* | `banco` *(bench)* | `item_park_bench` | `word` | Existing `a1` | Bench in `plaza_square` (`El banco de la plaza`) |
| **6.2 El reloj** | `reloj` | `item_watch` | `word` | Existing `a1` | Plaza clock tower / watch |
| 6.2 El reloj | `hora` | `item_hour_time` | `word` | New A1 | Time prompt |
| 6.2 El reloj | `¿qué hora es?` | `phrase_what_time_is_it` | `phrase` | New A1 | Tap clock anchor |
| 6.2 El reloj | `es la una` | `phrase_its_one_oclock` | `phrase` | New A1 | 1:00 clock face |
| 6.2 El reloj | `son las` | `phrase_it_is_hours` | `phrase` | New A1 | 2:00–12:00 clock faces |
| 6.2 El reloj | `y media` | `phrase_thirty_half_past` | `phrase` | New A1 | Half past (`:30`) |
| 6.2 El reloj | `en punto` | `phrase_oclock_sharp` | `phrase` | New A1 | On the hour (`:00`) |
| 6.2 El reloj | `minuto` | `item_minute` | `word` | New A1 | Minutes on clock |
| 6.2 El reloj | `the tens from 30 to 100` | `num_30`..`num_100` | `word` | New A1 | Expanded explicitly: `treinta` (`num_30`), `cuarenta` (`num_40`), `cincuenta` (`num_50`), `sesenta` (`num_60`), `setenta` (`num_70`), `ochenta` (`num_80`), `noventa` (`num_90`), `cien` (`num_100`) |
| **6.3 El quiosco** | `trabajo` | `item_work_job` | `word` | New A1 | Plaza kiosk jobs board |
| 6.3 El quiosco | `trabaja` | `verb_work_3sg` | `word` | New A1 | Who works where |
| 6.3 El quiosco | `maestra` | `item_teacher` | `word` | New A1 | Illustrated on kiosk poster / `abuelo` & `mama` dialogue |
| 6.3 El quiosco | `doctor` | `item_doctor` | `word` | New A1 | `doctor` Dra. Morales visiting kiosk |
| 6.3 El quiosco | `cocinero` | `item_cook` | `word` | New A1 | `fonda_cook` Cheo on kiosk / plaza break |
| 6.3 El quiosco | `policía` | `item_police` | `word` | Existing `a1` | `police_civic` Oficial Vega in plaza |
| 6.3 El quiosco | `estudiante` | `item_student` | `word` | New A1 | `hermana` Sofía with `acc_backpack` |
| 6.3 El quiosco | `vendedor` | `item_vendor` | `word` | New A1 | `vendor_plaza` Don Pedro at `veh_food_cart` |
| 6.3 El quiosco | `¿en qué trabajas?` | `phrase_what_is_your_job` | `phrase` | New A1 | Kiosk question |
| 6.3 El quiosco | `¿cuántos años tienes?` | `phrase_how_old_are_you` | `phrase` | New A1 | Asking age |
| 6.3 El quiosco | `tengo … años` | `pattern_i_am_years_old` | `pattern` | New A1 | Answering age with A1 numbers |
| **6.4 El calendario** | `lunes` | `item_monday` | `word` | New A1 | Plaza week strip sign |
| 6.4 El calendario | `martes` | `item_tuesday` | `word` | New A1 | Week strip |
| 6.4 El calendario | `miércoles` | `item_wednesday` | `word` | New A1 | Week strip |
| 6.4 El calendario | `jueves` | `item_thursday` | `word` | New A1 | Week strip |
| 6.4 El calendario | `viernes` | `item_friday` | `word` | New A1 | Week strip |
| 6.4 El calendario | `sábado` | `item_saturday` | `word` | New A1 | Week strip |
| 6.4 El calendario | `domingo` | `item_sunday` | `word` | New A1 | Week strip |
| 6.4 El calendario | `hoy` | `adv_today` | `word` | New A1 | Today marker on strip |
| 6.4 El calendario | `mañana` | `adv_tomorrow` | `word` | New A1 | Tomorrow plan cue |
| 6.4 El calendario | `día` | `item_day` | `word` | New A1 | Day counter |
| 6.4 El calendario | `semana` | `item_week` | `word` | New A1 | Full 7-day strip |
| 6.4 El calendario | `fin de semana` | `item_weekend` | `word` | Existing `a1` | Saturday + Sunday highlight |

#### Stage A1-7: `7. La playa` -> `town_beach` (`beach_shore`, `beach_shade`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **7.1 La orilla** | `playa` | `item_beach` | `word` | Existing `a1` | `TownSignOverlay`: `La playa` |
| 7.1 La orilla | `mar` | `item_sea` | `word` | Existing `a1` | Ocean water touch area |
| 7.1 La orilla | `arena` | `item_sand` | `word` | New A1 | Beach sand touch area |
| 7.1 La orilla | `ola` | `item_wave` | `word` | New A1 | Shoreline wave sprite |
| 7.1 La orilla | `bote` | `item_small_boat` | `word` | New A1 | Small fishing/toy boat on water |
| 7.1 La orilla | `flota` | `verb_float` | `word` | New A1 | Boat floating on water |
| 7.1 La orilla | `puedo` | `verb_can_1sg` | `word` | New A1 | `Puedo nadar` |
| 7.1 La orilla | `puedes` | `verb_can_2sg` | `word` | New A1 | Mamá asks `¿Puedes nadar?` |
| 7.1 La orilla | `hace calor` | `phrase_its_hot_weather` | `phrase` | New A1 | Sunny beach weather |
| 7.1 La orilla | `hondo` | `adj_deep` | `word` | New A1 | Deep water warning (`Está hondo`) |
| 7.1 La orilla | `mojado` | `adj_wet` | `word` | New A1 | Wet towel / wet feet |
| 7.1 La orilla | `seco` | `adj_dry` | `word` | New A1 | Dry towel contrast |
| **7.2 La sombrilla** | `cabeza` | `item_head` | `word` | Existing `a1` | Body tap / sunhat cue |
| 7.2 La sombrilla | `cara` | `item_face` | `word` | Existing `a1` | Body tap |
| 7.2 La sombrilla | `ojo` | `item_eye` | `word` | Existing `a1` | Body tap |
| 7.2 La sombrilla | `boca` | `item_mouth` | `word` | Existing `a1` | Body tap |
| 7.2 La sombrilla | `nariz` | `item_nose` | `word` | Existing `a1` | Body tap |
| 7.2 La sombrilla | `oreja` | `item_ear` | `word` | New A1 | Body tap |
| 7.2 La sombrilla | `pelo` | `item_hair` | `word` | New A1 | Body tap (A2 `cabello` standalone) |
| 7.2 La sombrilla | `mano` | `item_hand` | `word` | New A1 | Body tap |
| 7.2 La sombrilla | `brazo` | `item_arm` | `word` | Existing `a1` | Body tap |
| 7.2 La sombrilla | `pierna` | `item_leg` | `word` | Existing `a1` | Body tap |
| 7.2 La sombrilla | `pie` | `item_foot` | `word` | Existing `a1` | Body tap (`item_foot`) |
| 7.2 La sombrilla | `me duele` | `phrase_it_hurts` | `phrase` | New A1 *(links `verb_hurt` `doler` `a1`)* | `Me duele el pie` under beach umbrella |
| **7.3 La ropa** | `camisa` | `item_shirt` | `word` | Existing `a1` | Beach shirt |
| 7.3 La ropa | `pantalón` | `item_pants` | `word` | Existing `a1` | `item_pants` (`pantalones`/`pantalón`) |
| 7.3 La ropa | `vestido` *(PR `traje`)* | `item_dress` | `word` | Shared canonical (`a2` in `items.json`) | **Shared canonical pair:** one dress item (`traje`/`vestido`, both accepted; never duplicated) |
| 7.3 La ropa | `zapatos` | `item_shoes` | `word` | New A1 | Dry shoes beside towel |
| 7.3 La ropa | `chancletas` | `item_sandals` | `word` | Existing `a1` | PR `chancletas` |
| 7.3 La ropa | `sombrero` | `item_hat` | `word` | New A1 | `acc_sunhat` on towel/head |
| 7.3 La ropa | `gafas` *(PR `espejuelos`)* | `item_glasses` | `word` | Shared canonical (`a2` in `items.json`) | **Shared canonical pair:** one glasses item (`espejuelos`/`gafas`, both accepted; never duplicated) |
| 7.3 La ropa | `traje de baño` | `item_swimsuit` | `word` | New A1 | Swimwear on beach chair |
| 7.3 La ropa | `toalla` | `item_towel` | `word` | Existing `a1` | Beach towel |
| 7.3 La ropa | `se pone` | `verb_put_on` | `word` | Existing `a1` | Putting on hat/shirt |
| 7.3 La ropa | `se quita` | `verb_take_off` | `word` | Existing `a1` | Taking off sandals |
| 7.3 La ropa | `tiene puesto` | `phrase_is_wearing` | `phrase` | New A1 | Checking what Hermana/Mamá is wearing |
| **7.4 El cielo** | `cielo` | `item_sky` | `word` | New A1 | Sky backdrop above `beach_shade` |
| 7.4 El cielo | `nube` | `item_cloud` | `word` | Existing `a1` | Cloud sprite |
| 7.4 El cielo | `lluvia` | `item_rain` | `word` | Existing `a1` | Rain dynamic overlay |
| 7.4 El cielo | `está lloviendo` | `phrase_its_raining` | `phrase` | New A1 *(links `verb_rain` `llover` `a1`)* | Weather turn at beach |
| 7.4 El cielo | `viento` | `item_wind` | `word` | Existing `a1` | Palm fronds swaying |
| 7.4 El cielo | `hace frío` | `phrase_its_cold_weather` | `phrase` | New A1 | Putting shirt on after rain |
| 7.4 El cielo | `luna` | `item_moon` | `word` | New A1 | Evening/night sky overlay |
| 7.4 El cielo | `estrella` | `item_star` | `word` | New A1 | Stars in night sky |
| 7.4 El cielo | `noche` | `item_night` | `word` | New A1 | Sunset -> night shift |
| 7.4 El cielo | `bonito` | `adj_pretty` | `word` | New A1 | Pretty sunset sky |
| 7.4 El cielo | `feo` | `adj_ugly` | `word` | New A1 | Stormy grey cloud contrast |
| 7.4 El cielo | `¿cómo está el tiempo?` | `phrase_hows_the_weather` | `phrase` | New A1 | Weather check before packing up |

#### Stage A1-8: `8. La fonda` -> `diner` (`diner_interior`, Kid + Mamá Supervised Family Meal)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **8.1 La entrada** | `fonda` | `item_diner` | `word` | Existing `a1` | `TownSignOverlay`: `La fonda` |
| 8.1 La entrada | `mesero` | `item_server` | `word` | Existing `a1` | Server role (`item_server` covers `mesero`/`mesera`) |
| 8.1 La entrada | `mesera` | `item_server` | `word` | Existing `a1` | `fonda_mesera` Marisol greets Kid + Mamá |
| 8.1 La entrada | `menú` | `item_menu` | `word` | Existing `a1` | Picture menu on counter/table |
| 8.1 La entrada | `para dos` | `phrase_for_two` | `phrase` | New A1 | `Una mesa para dos` (Kid + Mamá) |
| 8.1 La entrada | `libre` | `adj_free_time` | `word` | Existing `a1` | Open table vs taken |
| 8.1 La entrada | `ocupado` | `adj_busy` | `word` | Existing `a1` | Occupied table |
| 8.1 La entrada | `adelante` | `adv_ahead` | `word` | Existing `a1` | Marisol welcoming (`¡Adelante!`) |
| 8.1 La entrada | `bienvenido` | `phrase_welcome` | `phrase` | New A1 | Doorway greeting |
| 8.1 La entrada | `un momento` | `phrase_one_moment` | `phrase` | New A1 | Waiting for open table |
| 8.1 La entrada | `con` | `prep_with` | `word` | New A1 | `Arroz con habichuelas` |
| 8.1 La entrada | `sin` | `prep_without` | `word` | New A1 | `Agua sin hielo` |
| **8.2 El pedido** | `sopa` | `item_soup` | `word` | Existing `a1` | Bowl of chicken soup |
| 8.2 El pedido | `carne` | `item_meat` | `word` | New A1 | Meat dish on menu (`fonda_cook` Cheo) |
| 8.2 El pedido | `pescado` | `item_fish_food` | `word` | Existing `a1` | Fried fish plate |
| 8.2 El pedido | `ensalada` | `item_salad` | `word` | Existing `a1` | Side salad |
| 8.2 El pedido | `tostones` | `item_tostones` | `word` | New A1 | PR fried green plantains |
| 8.2 El pedido | `mofongo` | `item_mofongo` | `word` | New A1 | PR mofongo hero dish |
| 8.2 El pedido | `bebida` | `item_drink` | `word` | New A1 | Drink menu header |
| 8.2 El pedido | `refresco` | `item_soda` | `word` | Existing `a1` | Cold soda |
| 8.2 El pedido | `limonada` | `item_lemonade` | `word` | New A1 | Cold lemonade |
| 8.2 El pedido | `para mí` | `phrase_for_me` | `phrase` | New A1 | Kid ordering own plate |
| 8.2 El pedido | `para él` | `phrase_for_him` | `phrase` | New A1 | Ordering for Papá/Abuelo |
| 8.2 El pedido | `me da` | `phrase_may_i_have` | `phrase` | New A1 | Polite order (`¿Me da agua?`) |
| **8.3 La comida** | `salado` | `adj_salty` | `word` | Existing `a1` | Tasting food |
| 8.3 La comida | `dulce` | `adj_sweet` | `word` | Existing `a1` | Sweet dessert/juice |
| 8.3 La comida | `picante` | `adj_spicy` | `word` | Existing `a1` | PR `pique` (`item_hot_sauce`) |
| 8.3 La comida | `delicioso` | `adj_tasty_delicious` | `word` | New A1 | Praise (`¡Qué delicioso!`) |
| 8.3 La comida | `mejor` | `adj_better` | `word` | New A1 | Comparing flavor |
| 8.3 La comida | `menos` | `adv_less` | `word` | New A1 | `menos sal` |
| 8.3 La comida | `bastante` | `adv_enough` | `word` | Existing `a1` | `Tengo bastante` |
| 8.3 La comida | `prueba` | `verb_taste` | `word` | Existing `a1` | Tasting the mofongo |
| 8.3 La comida | `falta` | `verb_missing_needed` | `word` | New A1 | `Falta una servilleta` |
| 8.3 La comida | `está bien` | `phrase_its_okay_fine` | `phrase` | New A1 | Checking on meal |
| 8.3 La comida | `servilleta` | `item_napkin` | `word` | Existing `a1` | Napkin on table |
| 8.3 La comida | `hielo` | `item_ice` | `word` | New A1 | Ice cubes in glass |
| **8.4 La cuenta** | `cuenta` | `item_restaurant_bill` | `word` | Existing `a1` | Mamá reviews check (`La cuenta`) |
| 8.4 La cuenta | `tarjeta` | `item_card` | `word` | Existing `a1` | Mamá pays by card |
| 8.4 La cuenta | `efectivo` | `item_cash` | `word` | Existing `a1` | Cash payment contrast |
| 8.4 La cuenta | `propina` | `item_tip` | `word` | Existing `a1` | Tip left on tray |
| 8.4 La cuenta | `total` | `item_total` | `word` | New A1 | Total on bill |
| 8.4 La cuenta | `postre` | `item_dessert` | `word` | Existing `a1` | Dessert menu |
| 8.4 La cuenta | `flan` | `item_flan` | `word` | New A1 | PR flan slice |
| 8.4 La cuenta | `mantecado` | `item_ice_cream` | `word` | Existing `a1` | PR `mantecado` (`helado` syn) |
| 8.4 La cuenta | `nada más` | `phrase_nothing_else` | `phrase` | New A1 | Finishing order |
| 8.4 La cuenta | `estoy lleno` | `phrase_im_full` | `phrase` | New A1 | Full after dessert |
| 8.4 La cuenta | `hasta luego` | `phrase_see_you_later` | `phrase` | New A1 | Leaving `La fonda` |
| 8.4 La cuenta | `buenas noches` | `phrase_good_evening` | `phrase` | New A1 | Evening goodbye |

#### Stage A1-9: `9. La casa, un día entero` -> `family_house` (`family_house_bedroom`, `family_house_bathroom`, `family_house_living`, `family_house_kitchen`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **9.1 El cuarto** | `cuarto` | `item_bedroom` | `word` | Existing `a1` | `family_house_bedroom` (`tired` core) |
| 9.1 El cuarto | `cama` | `item_bed` | `word` | Existing `a1` | Kid's bed (`SleepAtHome` anchor) |
| 9.1 El cuarto | `almohada` | `item_pillow` | `word` | New A1 | Pillow on bed |
| 9.1 El cuarto | `ropa` | `item_clothes` | `word` | New A1 | Closet / outfit bin (links Character Creator mirror) |
| 9.1 El cuarto | `luz` | `item_electricity` | `word` | Existing `a1` | Morning window / bedroom lamp (`item_lamp`) |
| 9.1 El cuarto | `se despierta` | `verb_wake_up` | `word` | Existing `a1` | `morning` timeBlock cue |
| 9.1 El cuarto | `se levanta` | `verb_get_up` | `word` | Existing `a1` | Getting out of bed |
| 9.1 El cuarto | `se viste` | `verb_get_dressed` | `word` | Existing `a1` | Putting on `body_kid_*` |
| 9.1 El cuarto | `la mañana` | `item_morning` | `word` | New A1 | `TownTimeBlock.morning` |
| 9.1 El cuarto | `a las siete` | `phrase_at_seven` | `phrase` | New A1 | Alarm clock / wakeup time |
| 9.1 El cuarto | `primero` | `adv_first` | `word` | New A1 | Routine order (`Primero me levanto`) |
| 9.1 El cuarto | `tiene sueño` | `phrase_is_sleepy` | `phrase` | New A1 | `tired` pose cue |
| **9.2 El baño** | `baño` | `item_bathroom` | `word` | New A1 | `family_house_bathroom` |
| 9.2 El baño | `ducha` | `item_shower` | `word` | New A1 | Shower stall touch area |
| 9.2 El baño | `jabón` | `item_soap` | `word` | Existing `a1` | Soap bar on sink |
| 9.2 El baño | `cepillo` | `item_brush` | `word` | New A1 | Toothbrush on sink |
| 9.2 El baño | `dientes` | `item_tooth` | `word` | Existing `a1` | Brushing teeth (`verb_brush_teeth` `cepillarse`) |
| 9.2 El baño | `espejo` | `item_mirror` | `word` | New A1 | Bathroom mirror touch area |
| 9.2 El baño | `peinilla` | `item_comb` | `word` | New A1 | PR `peinilla` (`peine` accepted syn) |
| 9.2 El baño | `se baña` | `verb_shower` | `word` | Existing `a1` | Shower animation/overlay |
| 9.2 El baño | `se lava` | `verb_wash` | `word` | Existing `a1` | Washing hands/face |
| 9.2 El baño | `limpio` | `adj_clean` | `word` | Existing `a1` | Clean hands/room |
| 9.2 El baño | `sucio` | `adj_dirty` | `word` | Existing `a1` | Muddy hands/shoes contrast |
| **9.3 La sala, de día** | `estudia` | `verb_study` | `word` | New A1 | Afternoon reading at table |
| 9.3 La sala, de día | `lee` | `verb_read` | `word` | New A1 | Opening picture book |
| 9.3 La sala, de día | `escribe` | `verb_write` | `word` | New A1 | Notebook & pencil |
| 9.3 La sala, de día | `libro` | `item_book` | `word` | New A1 | Book on living room table |
| 9.3 La sala, de día | `papel` | `item_paper` | `word` | New A1 | Drawing/writing paper |
| 9.3 La sala, de día | `teléfono` | `item_phone` | `word` | New A1 | Family phone on table |
| 9.3 La sala, de día | `computadora` | `item_computer` | `word` | New A1 | Laptop/computer on desk |
| 9.3 La sala, de día | `llama` | `verb_call` | `word` | New A1 | Calling `abuela` on phone |
| 9.3 La sala, de día | `escucha` | `verb_listen` | `word` | New A1 | Listening to radio/music |
| 9.3 La sala, de día | `habla` | `verb_speak` | `word` | New A1 | Talking with family |
| 9.3 La sala, de día | `la tarde` | `item_afternoon` | `word` | New A1 | `TownTimeBlock.afternoon` |
| 9.3 La sala, de día | `a veces` | `phrase_sometimes` | `phrase` | Existing `a1` | Frequency adverb |
| **9.4 La noche** | `cena` | `item_dinner` | `word` | Existing `a1` | Evening family meal |
| 9.4 La noche | `televisión` | `item_television` | `word` | New A1 | Living room TV |
| 9.4 La noche | `ve` | `verb_watch_see` | `word` | New A1 | Watching TV / seeing stars |
| 9.4 La noche | `prende` | `verb_turn_on` | `word` | Existing `a1` | Turning on `lámpara` / TV |
| 9.4 La noche | `apaga` | `verb_turn_off` | `word` | Existing `a1` | Turning off light before sleep |
| 9.4 La noche | `se acuesta` | `verb_go_to_bed` | `word` | Existing `a1` | Getting into bed (`SleepAtHome`) |
| 9.4 La noche | `descansa` | `verb_rest` | `word` | Existing `a1` | Resting before sleep |
| 9.4 La noche | `la noche` | `item_the_night` | `word` | New A1 | `TownTimeBlock.night` |
| 9.4 La noche | `antes` | `adv_before` | `word` | Existing `a1` | `Antes de dormir` |
| 9.4 La noche | `siempre` | `adv_always` | `word` | New A1 | Daily bedtime routine |
| 9.4 La noche | `nunca` | `adv_never` | `word` | New A1 | Routine contrast |
| 9.4 La noche | `todos los días` | `phrase_every_day` | `phrase` | New A1 | Daily habit |

#### Stage A1-10: `10. El fuerte` -> `town_fort` (`fort_approach`, `fort_wall`)

| Scene | Word / Phrase (`02-all-40-scenes.md`) | `TownItem.id` | Kind | Status in `items.json` | Unified Town Interaction & Cue |
| --- | --- | --- | --- | --- | --- |
| **10.1 El camino al fuerte** | `fuerte` | `item_fort` | `word` | New A1 *(also `adj_strong` `fuerte` `a1`)* | Coastal stone fort (`El fuerte` landmark) |
| 10.1 El camino al fuerte | `muralla` | `item_fort_wall` | `word` | New A1 | Stone wall overlooking sea |
| 10.1 El camino al fuerte | `bandera` | `item_flag` | `word` | New A1 | Flag flying on fort tower |
| 10.1 El camino al fuerte | `fiesta` | `item_party` | `word` | Existing `a1` | Graduation/birthday celebration |
| 10.1 El camino al fuerte | `invita` | `verb_invite` | `word` | Existing `a1` | Inviting neighbors & family |
| 10.1 El camino al fuerte | `trae` | `verb_bring` | `word` | Existing `a1` | Bringing bizcocho/music |
| 10.1 El camino al fuerte | `voy a (comer, tomar, dormir)` | `pattern_voy_a_inf` | `pattern` | New A1 | Expanded explicitly: `voy a comer`, `voy a tomar`, `voy a dormir` |
| 10.1 El camino al fuerte | `vamos a (jugar, bailar)` | `pattern_vamos_a_inf` | `pattern` | New A1 | Expanded explicitly: `vamos a jugar`, `vamos a bailar` |
| 10.1 El camino al fuerte | `¿quieres venir?` | `phrase_want_to_come` | `phrase` | New A1 | Inviting Hermana / Abuelo |
| 10.1 El camino al fuerte | `¿cuándo?` | `pron_when` | `word` | New A1 | Asking party time |
| 10.1 El camino al fuerte | `¿quién?` | `pron_who` | `word` | New A1 | Asking who is coming |
| 10.1 El camino al fuerte | `juntos` | `adj_together` | `word` | Existing `a1` | Family celebrating together |
| **10.2 La música** | `música` | `item_music` | `word` | Existing `a1` | Celebration music |
| 10.2 La música | `canción` | `item_song` | `word` | Existing `a1` | Birthday song |
| 10.2 La música | `baila` | `verb_dance` | `word` | Existing `a1` | Family dancing on plaza/fort |
| 10.2 La música | `canta` | `verb_sing` | `word` | Existing `a1` | Singing together |
| 10.2 La música | `guitarra` | `item_guitar` | `word` | Existing `a1` | `abuelo` / `vendor_plaza` guitar |
| 10.2 La música | `tambor` | `item_drum` | `word` | New A1 | Bomba/plena drum prop |
| 10.2 La música | `se ríe` | `verb_laugh` | `word` | Existing `a1` | Happy laughter |
| 10.2 La música | `feliz` | `adj_happy` | `word` | New A1 | Party emotion |
| 10.2 La música | `divertido` | `adj_fun` | `word` | Existing `a1` | Fun celebration |
| 10.2 La música | `¿quieres bailar?` | `phrase_want_to_dance` | `phrase` | New A1 | Family dance invite |
| 10.2 La música | `claro` | `adv_of_course` | `word` | New A1 | Enthusiastic yes |
| 10.2 La música | `¡qué bueno!` | `phrase_how_good` | `phrase` | New A1 | Celebration exclamation |
| **10.3 Los regalos** | `regalo` | `item_gift` | `word` | Existing `a1` | Wrapped birthday/milestone gift |
| 10.3 Los regalos | `cumpleaños` | `item_birthday` | `word` | Existing `a1` | Birthday milestone |
| 10.3 Los regalos | `bizcocho` | `item_cake` | `word` | Existing `a1` | PR `bizcocho` birthday cake |
| 10.3 Los regalos | `vela` | `item_candle` | `word` | New A1 | Cake candle |
| 10.3 Los regalos | `da` | `verb_give` | `word` | New A1 | Giving the present |
| 10.3 Los regalos | `recibe` | `verb_receive` | `word` | Existing `a1` | Receiving the present |
| 10.3 Los regalos | `para ti` | `phrase_for_you` | `phrase` | New A1 | Mamá handing gift (`Para ti`) |
| 10.3 Los regalos | `sorpresa` | `item_surprise` | `word` | New A1 | Surprise gift reveal |
| 10.3 Los regalos | `¡felicidades!` | `phrase_congratulations` | `phrase` | New A1 | Birthday & grow-up milestone |
| 10.3 Los regalos | `mes` | `item_month` | `word` | Existing `a1` | Month check |
| 10.3 Los regalos | `año` | `item_year` | `word` | New A1 | Growing up a year |
| **10.4 La muralla, de noche** | `porque` | `conj_because` | `word` | New A1 | Explaining why |
| 10.4 La muralla, de noche | `¿por qué?` | `phrase_why` | `phrase` | New A1 | Asking why |
| 10.4 La muralla, de noche | `pero` | `conj_but` | `word` | New A1 | Contrast (`pero`) |
| 10.4 La muralla, de noche | `todos` | `pron_everyone` | `word` | New A1 | Whole cast gathered at fort wall |
| 10.4 La muralla, de noche | `nadie` | `pron_nobody` | `word` | New A1 | Contrast (`nadie`) |
| 10.4 La muralla, de noche | `alguien` | `pron_someone` | `word` | New A1 | Someone knocking/calling |
| 10.4 La muralla, de noche | `nos vemos` | `phrase_see_you` | `phrase` | New A1 | Townspeople heading home |
| 10.4 La muralla, de noche | `hasta pronto` | `phrase_see_you_soon` | `phrase` | New A1 | Warm send-off |
| 10.4 La muralla, de noche | `gracias por venir` | `phrase_thanks_for_coming` | `phrase` | New A1 | Closing celebration line -> A1 final check |

---

## 4. A1 Character Cast & Voice Mapping + Exact Wave 1 (A1-First) Gemini 3.8 Flash TTS Batch Cost Estimate

### 4.1 Wave 1 A1 `es-PR` Cast Mapping (13 Unique Voices — Zero New Voice Slots)

All 13 Wave 1 A1 Spanish characters map 1-to-1 to their existing `<character_id>__es-PR` slots in [`docs/proyecto/31-town-cast-voices.md`](31-town-cast-voices.md) (zero duplicate voices in any venue; zero slots beyond the 30-voice Cast Bible):

| # | `character_id` | Name & Role | Voice Slot (`es-PR`) | Modifier Pair | A1 Stages & Venues |
| --- | --- | --- | --- | --- | --- |
| 1 | `mama` | **Mamá (Elena)** | `mama__es-PR` | `metro_everyday` | Companion across all A1 stages (`A1-1`–`A1-10`; `mama_kneeling` pose) |
| 2 | `papa` | **Papá (Carlos)** | `papa__es-PR` | `metro_everyday` | `A1-1`, `A1-3`, `A1-9`, `A1-10` (`family_house` & fort) |
| 3 | `abuela` | **Abuela (Doña Rosa)** | `abuela__es-PR` | `island_elder` | `A1-1`, `A1-3`, `A1-9`, `A1-10` (`family_house` front, kitchen, fort) |
| 4 | `abuelo` | **Abuelo (Don Héctor)** | `abuelo__es-PR` | `island_elder` | `A1-1`, `A1-6` (`town_square`), `A1-10` (`town_fort`) |
| 5 | `hermana` | **Hermana (Sofía)** | `hermana__es-PR` | `youth_lively` | `A1-1` (`family_house_patio`), `A1-2` (`town_park`), `A1-6` (`estudiante`), `A1-7` (`town_beach`), `A1-10` |
| 6 | `coqui_mascota` | **El Coquí** | `coqui_mascota__es-PR` | `youth_lively` | `A1-1` (`El patio`), `A1-2` (`El parque`), `A1-7`, `A1-10` (`ani_coqui`) |
| 7 | `colmado_clerk` | **Don Luis** | `colmado_clerk__es-PR` | `metro_everyday` | `A1-4` (`El colmado`), `A1-10` |
| 8 | `guagua_driver` | **Raúl** | `guagua_driver__es-PR` | `metro_everyday` | `A1-5` (`La calle` / `La parada`), `A1-10` |
| 9 | `police_civic` | **Oficial Vega** | `police_civic__es-PR` | `professional_clear` | `A1-5` (`El cruce`), `A1-6` (`El quiosco`), `A1-10` |
| 10 | `vendor_plaza` | **Don Pedro** | `vendor_plaza__es-PR` | `island_elder` | `A1-6` (`La plaza` / `vendedor`), `A1-7` (`town_beach` `piragua`), `A1-10` |
| 11 | `fonda_mesera` | **Marisol** | `fonda_mesera__es-PR` | `metro_everyday` | `A1-8` (`La fonda` dining room with Kid + Mamá), `A1-10` |
| 12 | `fonda_cook` | **Cheo** | `fonda_cook__es-PR` | `metro_everyday` | `A1-6` (`cocinero`), `A1-8` (`La fonda` counter), `A1-10` |
| 13 | `doctor` | **Dra. Morales** | `doctor__es-PR` | `professional_clear` | `A1-6` (`El quiosco` — `doctor`), `A1-5` (`clinic` sign intro), `A1-10` |

- **Silent / Shared-Speaker A1 Roles (No Extra Voice Slots):**
  - `bebé`: Silent visual prop in `family_house_living` (`mama`/`abuela` speak around the baby).
  - `maestra` & `estudiante` (`A1-6` `El quiosco`): Introduced naturally through `mama`, `abuelo`, and `hermana` (`acc_backpack`), requiring zero extra voice IDs.

### 4.2 Exact Wave 1 (A1-First) Gemini 3.8 Flash TTS Batch Cost Estimate

Metering & pricing (matching [`docs/proyecto/31-town-cast-voices.md`](31-town-cast-voices.md) Section 6 to `$0.0001`; calculations use unrounded intermediate values so 4-dp displayed rows have at most `$0.0001` rounding tolerance):
- **Metering:** `25 audio tokens / sec`; `45 text input tokens / batch clip`; Voice Design auditions `80 text input tokens + 8.0s × 3 takes` (`24.0s` Standard audio per created voice).
- **Through Dec 31, 2026:** Batch `$0.25 / 1M` text + `$4.50 / 1M` audio (`$0.001125 / 10s`); Standard `$0.50 / 1M` text + `$9.00 / 1M` audio (`$0.00225 / 10s`).
- **Jan 1, 2027+:** Batch `$0.50 / 1M` text + `$9.00 / 1M` audio (`$0.00225 / 10s`); Standard `$1.00 / 1M` text + `$18.00 / 1M` audio (`$0.0045 / 10s`).

| Component | Clips / Takes | Duration | Through Dec 31, 2026 | Jan 1, 2027+ |
| --- | --- | --- | --- | --- |
| **A1 `es-PR` Kid + Mamá Package (`Stages A1-1`–`A1-10`)** | | | | |
| Free-tap & standalone A1 item words (`1.5s` avg) | 500 | 750s (12.50m) | `$0.0844` audio + `$0.0056` text = **`$0.0900`** | `$0.1687` audio + `$0.0112` text = **`$0.1800`** |
| Natural `1–5` A1 count phrases (`25 items × 5`, `2.2s` avg, never stitched) | 125 | 275s (4.58m) | `$0.0309` audio + `$0.0014` text = **`$0.0323`** | `$0.0619` audio + `$0.0028` text = **`$0.0647`** |
| Mamá kneeling intros, warm pokes, listening/speaking prompts, corrections, `¿Perdón?`, & A1 L4D2 lines (`3.5s` avg) | 1,090 | 3,815s (63.58m) | `$0.4292` audio + `$0.0123` text = **`$0.4415`** | `$0.8584` audio + `$0.0245` text = **`$0.8829`** |
| **A1 `es-PR` Subtotal** *(w/ 25% retake buffer)* | **1,715** | **4,840s (80.67m)** | **`$0.5638`** *(w/ 25% buffer: **`$0.7047`**)* | **`$1.1276`** *(w/ 25% buffer: **`$1.4095`**)* |
| **`T6.4a` FR Proof Pack** (`20 × 1.5s` + `30 × 2.2s` + `30 × 3.2s`) | 80 | 192s (3.20m) | **`$0.0225`** *(w/ 25% buffer: `$0.0281`)* | **`$0.0450`** *(w/ 25% buffer: `$0.0563`)* |
| **`T6.4b` AR Proof Pack** (`20 × 1.5s` + `30 × 2.2s` + `30 × 3.2s`) | 80 | 192s (3.20m) | **`$0.0225`** *(w/ 25% buffer: `$0.0281`)* | **`$0.0450`** *(w/ 25% buffer: `$0.0563`)* |
| **Wave 1 Batch Subtotal** *(w/ 25% buffer)* | **1,875** | **5,224s (87.07m)** | **`$0.6088`** *(w/ 25% buffer: **`$0.7610`**)* | **`$1.2176`** *(w/ 25% buffer: **`$1.5220`**)* |
| **Wave 1 Voice Design Auditions (17 voices: 13 A1 `es-PR` + 2 FR + 2 AR × 3 takes × 8s @ Standard)** | 51 takes | 408s (6.80m) | **`$0.0938`** | **`$0.1877`** |
| **Total Wave 1 (A1-First Launch All-In w/ Auditions + 25% Buffer)** | **1,875 clips + 51 takes** | **5,632s (93.87m)** | **`$0.8548`** *(~$0.85)* | **`$1.7097`** *(~$1.71)* |

**Spend status (Dec 5, 2026):** `$0.2962` is spent on the first 860 Wave 1 clips. Salim approved up to `$1.00` cumulative (`"800 lines sounds light. i approve as many lines as needed up to $1 to do this right."`) for the line bank of page 34 §0.5. About `$0.70` is left. The recorder refuses runs that would cross `$1.00` (`#932`, `#933`). The line list and exact figure go to Salim before each run. The batch price doubles on Jan 1, 2027. The table above is the Dec 2 estimate, kept for the record. `historia/cuentos/` untouched.

---

## 5. Wave-1 Meshy Kid / Toddler Outfits Confirmation (`$0` Credits Spent Until Approved)

Reconciled directly against [`coqui/tool/town_baker/missing_assets.dart`](../../coqui/tool/town_baker/missing_assets.dart) (`kid_toddler_bodies`):

- **Immediate `$0`-Credit Baseline (Already in `7 Town Assets (Meshy)/`):**
  - `body_child` — 24-bone rigged child body already present in Drive, providing an immediate `$0`-credit baseline so `T7.3` (`#649`) can implement, bake, and test `a1_kid` Character Creator & `family_house` gameplay before spending any Meshy credits.
- **Wave-1 Missing Kid / Toddler Rigged Bodies (`3–4` rigged 24-bone GLBs · `~90–120 cr` — `0` Meshy credits spent until Salim approves):**
  1. `body_kid_overalls` *(required)* — Toddler/kid overalls & romper body (24-bone rig)
  2. `body_kid_dress` *(required)* — Kid skirt/dress body (24-bone rig; player option + A1 `hermana`)
  3. `body_kid_pajamas` *(required)* — Kid hoodie/pajamas body (24-bone rig; player option + Stage A1-9 morning/night)
  4. `body_toddler_romper` *(optional)* — Toddler proportion variant body (24-bone rig)
- **Hair, Gear & Props Compatibility:**
  - All 10 baseline `hair_hollow` hairstyles + kid-safe starter gear (`acc_backpack`, `acc_cap`, `acc_glasses_round`, `acc_glasses_rect`, `acc_sunhat`) scale cleanly onto the child `Head` bone.
  - `prop_rice_beans` and `prop_piragua` remain in optional `home_pr_props` Wave 2 (`0` credits spent).

---

## 6. Salim Sign-Off Gate (Required Before `T7.2`, `T7.3`, TTS, or Meshy Spend)

> **Status note (Dec 5, 2026):** voice spend after this gate: `$0.29` approved Dec 3, raised to up to `$1.00` cumulative Dec 5 (page 34 §0.5). The kid-body Meshy item is unchanged by Dec 5. The checkboxes below are the Dec 2 record.

No content recording (`T7.2` audio synthesis), Meshy generation, or paid API execution may proceed until Salim approves the checkboxes below:

- [ ] **Unified A1-in-Town Curriculum & Room Map Approved (`T7.2` `#648`):** 15-node unified `TownLayout` (`family_house` promoted to `a1` start + `town_park`, `town_beach`, `town_fort`), 10-stage mapping (`A1-1`–`A1-10`), and 100% of `02-all-40-scenes.md` mapped with zero legacy `coqui_scenes` dependency.
- [ ] **Kid + Mamá & Grow-Up Transition Spec Approved (`T7.3` `#649`):** `a1_kid` start, `mama_kneeling` + zero-pet-name warm pokes, `>= 75%` stage unlock, strict A1 no-Quiet-bubbles rule, and 4-step `a1_kid -> a2_adult` move-out to `home`.
- [ ] **Wave 1 Gemini 3.8 Flash TTS Spend Authorization (pick one):**
  - [ ] **Hold at `$0.00`** (build `T7.2` & `T7.3` using silent/fake manifest only)
  - [ ] **Approve Wave 1 (A1-First Launch: A1 Kid + Mamá `es-PR` + `T6.4a` FR + `T6.4b` AR + 17 auditions, w/ 25% buffer):** **`$0.8548`** *(~$0.85)* in 2026 / **`$1.7097`** *(~$1.71)* in 2027+
- [ ] **Wave-1 Meshy Kid / Toddler Bodies Authorization (pick one):**
  - [ ] **Hold at `0` credits** (use existing `$0` baseline `body_child` fallback for `T7.3`)
  - [ ] **Approve Wave-1 Kid/Toddler Bodies (`3–4` rigged bodies: `body_kid_overalls`, `body_kid_dress`, `body_kid_pajamas`, optional `body_toddler_romper`):** **`~90–120 cr`**
